import Foundation

/// Each request owns one cancellation flag. A new request cannot revive old work.
final class ActionScope: @unchecked Sendable {
    @TaskLocal static var current: ActionScope?
    private let lock = NSLock()
    private var cancelled = false
    private var attemptedSend = false
    func reserveSend() -> Bool {
        lock.withLock {
            guard !cancelled, !attemptedSend else { return false }
            attemptedSend = true
            return true
        }
    }
    var sendStarted: Bool { lock.withLock { attemptedSend } }
    var stopped: Bool { lock.withLock { cancelled } }
    func stop() { lock.withLock { cancelled = true } }
    static var stopped: Bool { Task.isCancelled || current?.stopped == true }
    static func check() throws {
        if stopped { throw CancellationError() }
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
    static func outcome(before: String, after: String?) -> String {
        if !before.isEmpty, let after, after.isEmpty {
            return "The draft cleared after Send. Delivery is not confirmed."
        }
        return "Send was attempted, but the result could not be verified. Tell the person to check the chat. Do not retry."
    }
}
