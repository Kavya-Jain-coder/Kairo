import Foundation

/// Each request owns one cancellation flag. A new request cannot revive old work.
final class ActionScope: @unchecked Sendable {
    @TaskLocal static var current: ActionScope?
    private let lock = NSLock()
    private var cancelled = false
    private var attemptedSend = false
    private var grants = Set<String>()
    private var writes = Set<String>()
    private var activeTool = false
    private var external = false
    private var blocked = false
    let informational: Bool

    private var launchedPID: Int32?
    var verifiedLaunch: Int32? { lock.withLock { cancelled || blocked || informational ? nil : launchedPID } }
    private var targetPID: Int32?
    init(informational: Bool = false, targetPID: Int32? = nil) {
        self.informational = informational
        self.targetPID = targetPID
    }

    // Only a verified launch may move an existing request to another app.
    func opened(_ pid: Int32) { lock.withLock { if !cancelled { targetPID = pid; launchedPID = pid } } }
    func accepts(_ pid: Int32) -> Bool {
        lock.withLock {
            guard !cancelled, !blocked, !informational else { return false }
            if targetPID == nil { targetPID = pid }
            return targetPID == pid
        }
    }

    func allows(_ choice: String, task: Bool, always: Bool) -> Bool {
        lock.withLock {
            !cancelled && !blocked && !informational &&
                (choice == "once" || choice == "task" && task || choice == "always" && always)
        }
    }
    func grant(_ key: String) { lock.withLock { if !cancelled { grants.insert(key) } } }
    func granted(_ key: String) -> Bool { lock.withLock { !cancelled && grants.contains(key) } }
    func revoke(_ key: String) { lock.withLock { _ = grants.remove(key) } }

    // All model providers pass through the same per-turn gate. A second tool
    // must not overtake a pending decision or an unfinished external read.
    enum Decision: Equatable { case allow, review, deny }
    func observeExternal() { lock.withLock { external = true } }
    func blockActions() { lock.withLock { blocked = true } }
    static func isRead(_ name: String, _ args: [String: Any]) -> Bool {
        switch name {
        case "calculate", "system_status", "weather", "web_search", "read_page", "read_window",
             "look_at_screen", "read_clipboard", "find_files", "read_file", "calendar",
             "reminders", "list_shortcuts": return true
        case "timer": return args["action"] as? String == "list"
        case "music": return args["action"] as? String == "now_playing"
        case "volume", "display": return args.isEmpty
        default: return false
        }
    }
    func beginTool(_ name: String, args: [String: Any]) -> Decision {
        lock.withLock {
            guard !cancelled, !blocked, !activeTool, !attemptedSend,
                  !informational || name == "calculate" else { return .deny }
            let read = Self.isRead(name, args)
            if !read && ["click", "press_keys", "message", "send", "add_event", "add_reminder", "create_note",
                         "draft_email", "timer", "run_shortcut", "remember", "type_text"].contains(name) {
                guard JSONSerialization.isValidJSONObject(args), let data = try? JSONSerialization.data(withJSONObject: args, options: .sortedKeys),
                      writes.insert(name + ":" + data.base64EncodedString()).inserted else { return .deny }
            }
            activeTool = true
            let needsReview = external && !["calculate", "system_status", "read_file",
                "read_clipboard", "find_files"].contains(name)
            if !["calculate", "system_status", "volume", "display"].contains(name) { external = external || read }
            return needsReview ? .review : .allow
        }
    }
    func endTool(failed: Bool, read: Bool) {
        lock.withLock {
            activeTool = false
            if failed && !read { blocked = true }
        }
    }
    func reserveSend() -> Bool {
        lock.withLock {
            guard !cancelled, !blocked, !informational, !attemptedSend else { return false }
            attemptedSend = true
            return true
        }
    }
    var sendStarted: Bool { lock.withLock { attemptedSend } }
    var stopped: Bool { lock.withLock { cancelled } }
    func stop() {
        lock.withLock {
            cancelled = true
            grants.removeAll()
            writes.removeAll()
        }
    }
    static var stopped: Bool { Task.isCancelled || current?.stopped == true }
    static func check() throws {
        if stopped { throw CancellationError() }
    }
}

/// A grant is tied to the resolved path and observed file version.
enum FileAccess {
    static func key(_ url: URL) throws -> String {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let info = try FileManager.default.attributesOfItem(atPath: path)
        guard path == url.path, let device = info[.systemNumber] as? NSNumber,
              let inode = info[.systemFileNumber] as? NSNumber,
              let date = info[.modificationDate] as? Date, let size = info[.size] as? NSNumber
        else { throw CocoaError(.fileReadUnknown) }
        return "files.read:\(device):\(inode):\(date.timeIntervalSince1970):\(size):\(path)"
    }
}

/// A screenshot is usable once, by the same application and only briefly.
struct ScreenTarget {
    let bounds: CGRect
    let pid: Int32
    let captured: TimeInterval
    func usable(by app: Int32, at now: TimeInterval) -> Bool {
        pid == app && (0...30).contains(now - captured)
    }
}

/// Compare the complete draft rather than a substring or a stale typing buffer.
enum Draft {
    static func recipient(_ name: String, matches header: String) -> Bool {
        func normalize(_ s: String) -> String {
            s.lowercased().swap("[^\\p{L}\\p{M}\\p{N}]+", " ").trimmed
        }
        let wanted = normalize(name)
        return !wanted.isEmpty && wanted == normalize(header)
    }

    static func matches(_ actual: String, _ expected: String) -> Bool {
        !actual.trimmed.isEmpty && actual.replacingOccurrences(of: "\r\n", with: "\n").trimmed == expected.trimmed
    }
    static func typed(_ text: String, before: String, after: String, replace: Bool) -> Bool {
        let insertion = text.replacingOccurrences(of: "\r\n", with: "\n")
        let value = after.replacingOccurrences(of: "\r\n", with: "\n")
        if replace { return !insertion.isEmpty && value == insertion }
        guard !insertion.isEmpty, value != before else { return false }
        // An insertion can replace a selection anywhere in the original field.
        let original = before.replacingOccurrences(of: "\r\n", with: "\n")
        var start = value.startIndex
        while let range = value.range(of: insertion, range: start..<value.endIndex) {
            let left = value[..<range.lowerBound], right = value[range.upperBound...]
            if left.count + right.count <= original.count && original.hasPrefix(left) && original.hasSuffix(right) { return true }
            start = value.index(after: range.lowerBound)
        }
        return false
    }
    static func outcome(before: String, after: String?) -> String {
        if !before.isEmpty, let after, after.isEmpty {
            return "The draft cleared after Send. Delivery is not confirmed."
        }
        return "Send was attempted, but the result could not be verified. Tell the person to check the chat. Do not retry."
    }
}
