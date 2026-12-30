import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Fractional coordinates relative to the display's usable rectangle. The
/// display identifier is an optional hint, never a reason to move offscreen.
struct DeskLayout: Codable, Equatable, Sendable {
    let display: UInt32
    let x, y, w, h: Double

    var valid: Bool {
        (0...1).contains(x) && (0...1).contains(y) && (0.01...1).contains(w) &&
            (0.01...1).contains(h) && x + w <= 1.0001 && y + h <= 1.0001
    }
    init?(window: CGRect, usable: CGRect, display: UInt32) {
        guard usable.width >= 100, usable.height >= 100, window.width >= 60, window.height >= 60,
              usable.intersects(window) else { return nil }
        self.display = display
        w = min(1, Double(window.width / usable.width))
        h = min(1, Double(window.height / usable.height))
        x = min(1 - w, max(0, Double((window.minX - usable.minX) / usable.width)))
        y = min(1 - h, max(0, Double((window.minY - usable.minY) / usable.height)))
        if !valid { return nil }
    }
    func frame(in screen: CGRect) -> CGRect {
        let width = min(screen.width, max(240, (CGFloat(w) * screen.width).rounded()))
        let height = min(screen.height, max(160, (CGFloat(h) * screen.height).rounded()))
        let left = screen.minX + (CGFloat(x) * screen.width).rounded()
        let top = screen.minY + (CGFloat(y) * screen.height).rounded()
        return CGRect(x: min(screen.maxX - width, left), y: min(screen.maxY - height, top),
                      width: width, height: height)
    }
    var label: String { "\(Int((w * 100).rounded()))% × \(Int((h * 100).rounded()))% · \(Int((x * 100).rounded()))% from left, \(Int((y * 100).rounded()))% from top" }
}

enum DeskPolicy {
    static let chrome = "com.google.Chrome"
    static let safari = "com.apple.Safari"
    static let readers: Set<String> = ["com.apple.TextEdit", "com.apple.Preview", "com.microsoft.VSCode",
                                       "com.apple.dt.Xcode", "com.apple.iWork.Pages", "com.apple.iWork.Numbers", "com.apple.iWork.Keynote"]
    static func printable(_ value: String) -> Bool {
        !value.isEmpty && !value.has(#"[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]"#)
    }
    // Do not retain links with credentials, query parameters, fragments or
    // local hosts. Never strip parts and then silently open a different URL.
    static func link(_ raw: String) -> Bool {
        guard raw.utf8.count <= 1024, raw.has(#"^https://[a-z0-9.-]+(?:/[a-z0-9._~!$&'()*+,=:@/-]*)?$"#),
              let url = URL(string: raw), let host = url.host?.lowercased(), url.absoluteString == raw,
              !host.has(#"(?:^|\.)(?:localhost|local|internal|lan|home|arpa)$"#),
              DeskPolicy.printable(raw), !raw.has(#"/\.{1,2}(?:/|$)"#),
              !raw.has(#"/(?:auth|login|logout|signout|reset|verify|invite|oauth|token|unsubscribe)(?:/|$)"#)
        else { return false }
        let labels = host.components(separatedBy: ".")
        return labels.count > 1 && labels.last?.has("^[a-z]{2,24}$") == true &&
            labels.allSatisfy { $0.has("^[a-z0-9-]{1,63}$") && !$0.hasPrefix("-") && !$0.hasSuffix("-") }
    }
}

struct DeskFile: Codable, Equatable, Sendable {
    let path: String
    let volume: UInt64
    let inode: UInt64
    static func permitted(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        let extensions = ["txt","rtf","md","pdf","png","jpg","jpeg","swift","py","js","ts","css","java","c","cpp","h","json","csv","pages","numbers","key"]
        return path.hasPrefix("/") && DeskPolicy.printable(path) && path.utf8.count <= 1024 &&
            url.standardizedFileURL.path == path && !path.contains("/.") && extensions.contains(url.pathExtension.lowercased())
    }
    static func identify(_ url: URL) -> Self? {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost",
              permitted(url.path), url.resolvingSymlinksInPath().path == url.path,
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let volume = attrs[.systemNumber] as? NSNumber, let inode = attrs[.systemFileNumber] as? NSNumber else { return nil }
        return Self(path: url.path, volume: volume.uint64Value, inode: inode.uint64Value)
    }
    var matches: Bool { Self.identify(URL(fileURLWithPath: path)) == self }
}

struct DeskApp: Codable, Equatable, Sendable {
    let id: String
    let path: String
    var layout: DeskLayout?
    var document: DeskFile?
    var links: [String] = []
    var name: String { URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent }
    var browser: Bool { id == DeskPolicy.chrome || id == DeskPolicy.safari }
    var valid: Bool {
        let roots = ["/Applications/", "/System/Applications/", NSHomeDirectory() + "/Applications/",
                     "/System/Cryptexes/App/System/Applications/"]
        guard path == "/System/Library/CoreServices/Finder.app" || roots.contains(where: { path.hasPrefix($0) }), path.hasSuffix(".app"), !path.contains("/."),
              path.utf8.count <= 1024, DeskPolicy.printable(path), URL(fileURLWithPath: path).standardizedFileURL.path == path,
              id.has(#"^[a-z0-9][a-z0-9.-]{1,160}$"#), layout?.valid != false,
              links.count <= 12, links.isEmpty || browser, Set(links).count == links.count,
              links.allSatisfy(DeskPolicy.link) else { return false }
        guard let document else { return true }
        return DeskPolicy.readers.contains(id) && DeskFile.permitted(document.path)
    }
    var count: Int { 1 + links.count + (document == nil ? 0 : 1) + (layout == nil ? 0 : 1) }
}

struct DeskSnapshot: Codable, Equatable, Sendable {
    let name: String
    var apps: [DeskApp]
    var key: String { WorkspaceIntent.key(name) }
    var count: Int { apps.reduce(0) { $0 + $1.count } }
    var valid: Bool {
        WorkspaceIntent.valid(name) && (1...16).contains(apps.count) && apps.allSatisfy(\.valid)
            && Set(apps.map(\.id)).count == apps.count
    }
    // Only opaque indices return from the web view. Rebuild from the exact
    // native preview, never from paths, app identifiers or URLs supplied at commit.
    func chosen(_ tokens: [String]) throws -> Self {
        var keys = Set(tokens)
        guard !keys.isEmpty, keys.count == tokens.count else { throw DeskIssue.selection }
        var result = [DeskApp]()
        for (i, var app) in apps.enumerated() where keys.remove("a\(i)") != nil {
            if app.layout != nil && keys.remove("w\(i)") == nil { app.layout = nil }
            if app.document != nil && keys.remove("d\(i)") == nil { app.document = nil }
            app.links = app.links.enumerated().compactMap { index, link in keys.remove("t\(i)-\(index)") == nil ? nil : link }
            result.append(app)
        }
        let selected = Self(name: name, apps: result)
        guard keys.isEmpty, selected.valid else { throw DeskIssue.selection }
        return selected
    }
}

enum DeskIssue: String, Error {
    case selection = "Choose between 1 and 16 apps and review their items."
    case invalid = "Choose a short workspace name using letters, digits, spaces or hyphens."
    case unknown = "No workspace matched that exact name. Check Settings → Workspaces."
    case full = "You have 12 workspaces. Forget one before adding another."
    case stale = "The workspace changed. Reopen the review."
    case unreadable = "Cannot read workspaces.json safely. No changes were made."
    case write = "Could not save the workspace. Check free space and permissions."
}

struct DeskBook: Codable, Equatable {
    private(set) var entries = [DeskSnapshot]()
    var valid: Bool {
        entries.count <= 12 && Set(entries.map(\.key)).count == entries.count && entries.allSatisfy(\.valid)
    }
    func entry(_ name: String) -> DeskSnapshot? { entries.first { $0.key == WorkspaceIntent.key(name) } }
    func editing(_ name: String, replacing expected: DeskSnapshot?, with next: DeskSnapshot?) throws -> Self {
        guard entry(name) == expected, next != nil || expected != nil else { throw DeskIssue.stale }
        var book = self
        book.entries.removeAll { $0.key == WorkspaceIntent.key(name) }
        if let next {
            guard next.key == WorkspaceIntent.key(name), next.valid else { throw DeskIssue.invalid }
            guard book.entries.count < 12 else { throw DeskIssue.full }
            book.entries.insert(next, at: 0)
        }
        return book
    }
}

/// This file is independent of settings, AI history and personal.json.
final class DeskLibrary {
    private let url: URL
    private var original: Data?
    private(set) var book = DeskBook()
    private(set) var unavailable = false

    init(url: URL) {
        self.url = url
        do {
            if let data = try disk() {
                let loaded = try JSONDecoder().decode(DeskBook.self, from: data)
                guard loaded.valid else { throw DeskIssue.unreadable }
                original = data
                book = loaded
            }
        } catch { unavailable = true }
    }
    private func disk() throws -> Data? {
        let fm = FileManager.default
        if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil { throw DeskIssue.unreadable }
        guard fm.fileExists(atPath: url.path) else { return nil }
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize, size < 1024 * 1024 else { throw DeskIssue.unreadable }
        return try Data(contentsOf: url)
    }
    func verify() throws {
        guard !unavailable else { throw DeskIssue.unreadable }
        do { guard try disk() == original else { throw DeskIssue.stale } }
        catch { unavailable = true; throw DeskIssue.stale }
    }
    func commit(_ next: DeskBook) throws {
        guard next.valid else { throw DeskIssue.invalid }
        try verify()
        let fm = FileManager.default
        let temp = url.deletingLastPathComponent().appendingPathComponent(".desk-" + UUID().uuidString)
        do {
            let data = try JSONEncoder().encode(next)
            guard data.count < 1024 * 1024,
                  fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw DeskIssue.write }
            defer { try? fm.removeItem(at: temp) }
            guard try Data(contentsOf: temp) == data, rename(temp.path, url.path) == 0 else { throw DeskIssue.write }
            original = data
            book = next
        } catch { throw DeskIssue.write }
    }
}

struct DeskReview {
    enum Mode: String { case capture, resume, remove }
    let mode: Mode
    let original: DeskSnapshot?
    var snapshot: DeskSnapshot
    var id = UUID().uuidString
    var selected: [String]
    var loading = false
    var message = ""
    var shownAt = ProcessInfo.processInfo.systemUptime

    init(mode: Mode, snapshot: DeskSnapshot, original: DeskSnapshot?) {
        self.mode = mode
        self.snapshot = snapshot
        self.original = original
        selected = snapshot.apps.indices.prefix(16).map { "a\($0)" }
        if mode != .capture {
            for (i, app) in snapshot.apps.enumerated() {
                if app.layout != nil { selected.append("w\(i)") }
                if app.document != nil { selected.append("d\(i)") }
                selected += app.links.indices.map { "t\(i)-\($0)" }
            }
        }
    }

    mutating func renew(_ notice: String, loading: Bool = false) {
        message = notice
        self.loading = loading
        id = UUID().uuidString
        shownAt = ProcessInfo.processInfo.systemUptime
    }

    func matches(_ token: String, now: TimeInterval) -> Bool {
        token == id && !loading && (0.45...180).contains(now - shownAt)
    }

    // Never read names, file paths or browser links aloud during review.
    func prompt(hindi: Bool) -> String {
        switch mode {
        case .capture where original == nil:
            return hindi ? "ऐप्स चुनिए और सेव सिलेक्टेड पर क्लिक कीजिए।" : "Choose your apps, then click Save selected."
        case .resume:
            return hindi ? "ऐप्स जाँचिए और रिज़्यूम सिलेक्टेड पर क्लिक कीजिए।" : "Review the apps, then click Resume selected."
        default:
            return hindi ? "वर्कस्पेस जाँचिए और आगे बढ़ने के लिए कंटिन्यू पर क्लिक कीजिए।" : "Review the workspace, then click Continue."
        }
    }

    var payload: [String: Any] {
        let rows = snapshot.apps.enumerated().map { i, app -> [String: Any] in
            var items = [[String: String]]()
            if let layout = app.layout { items.append(["id": "w\(i)", "kind": "Window", "value": layout.label]) }
            if let file = app.document { items.append(["id": "d\(i)", "kind": "Document", "value": file.path]) }
            for (j, link) in app.links.enumerated() {
                items.append(["id": "t\(i)-\(j)", "kind": "Tab", "value": link])
            }
            return ["id": "a\(i)", "name": app.name, "path": app.path, "items": items,
                    "chrome": app.id == DeskPolicy.chrome, "browser": app.browser]
        }
        return ["t": "deskReview", "id": id, "mode": mode.rawValue, "name": snapshot.name,
                "replacing": mode == .capture && original != nil, "rows": rows, "selected": selected,
                "loading": loading, "message": message]
    }
}
