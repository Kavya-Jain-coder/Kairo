import Foundation

/// Only a fixed role and a catalog entry can become an app launch. A free-text
/// fact is always data, even if the value looks like a command or a file path.
struct PreferredApp: Equatable, Sendable {
    let role: String
    let name: String
    let bundleID: String
    let aliases: [String]

    private init(_ role: String, _ name: String, _ bundleID: String, _ aliases: String...) {
        self.role = role
        self.name = name
        self.bundleID = bundleID
        self.aliases = aliases
    }

    static let catalog = [
        PreferredApp("browser", "Safari", "com.apple.Safari", "सफारी", "सफ़ारी"),
        PreferredApp("browser", "Chrome", "com.google.Chrome", "Google Chrome", "क्रोम"),
        PreferredApp("browser", "Firefox", "org.mozilla.firefox", "Mozilla Firefox"),
        PreferredApp("browser", "Edge", "com.microsoft.edgemac", "Microsoft Edge"),
        PreferredApp("browser", "Brave", "com.brave.Browser", "Brave Browser"),
        PreferredApp("browser", "Arc", "company.thebrowser.Browser"),
        PreferredApp("editor", "VS Code", "com.microsoft.VSCode", "Visual Studio Code", "VSCode", "वीएस कोड"),
        PreferredApp("editor", "Cursor", "com.todesktop.230313mzl4w4u92"),
        PreferredApp("editor", "TextEdit", "com.apple.TextEdit", "Text Edit"),
        PreferredApp("editor", "Xcode", "com.apple.dt.Xcode", "X Code"),
        PreferredApp("editor", "Zed", "dev.zed.Zed"),
        PreferredApp("notes app", "Notes", "com.apple.Notes", "Apple Notes", "नोट्स"),
        PreferredApp("notes app", "Obsidian", "md.obsidian"),
        PreferredApp("notes app", "Notion", "notion.id"),
        PreferredApp("notes app", "Bear", "net.shinyfrog.bear")
    ]
    static func find(_ role: String, _ name: String) -> Self? {
        catalog.first { app in
            app.role == role && ([app.name] + app.aliases).contains { $0.lowercased() == name.lowercased() }
        }
    }
    static func isRole(_ label: String) -> Bool { catalog.contains { $0.role == label } }
}

struct PersonalEntry: Equatable, Codable, Sendable {
    let label: String
    let value: String

    static func key(_ raw: String) -> String {
        let label = raw.lowercased().trimmed.swap(#" +"#, " ")
        switch label {
        case "ब्राउज़र", "ब्राउजर": return "browser"
        case "एडिटर", "code editor": return "editor"
        case "नोट्स ऐप", "notes application": return "notes app"
        case "प्रोजेक्ट": return "project"
        default: return label
        }
    }

    static func validLabel(_ key: String) -> Bool {
        key.count <= 32 && key.has(#"^[\p{L}][\p{L}\p{M}\p{N} -]*$"#) &&
            !key.has(#"\b(?:is|as|and|or|then|aur|phir|hai|है|और|फिर)\b"#)
    }

    static func validated(_ label: String, _ text: String) throws -> Self {
        let key = key(label), value = text.trimmed
        guard validLabel(key), !value.isEmpty, value.count <= 120,
              label.utf8.count <= 256, text.utf8.count <= 1024,
              !(label + text).has(#"[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]"#) else {
            throw MemoryIssue.invalid
        }
        let combined = key + " " + value
        guard !combined.has(#"\b(?:passwords?|passcodes?|passphrases?|pins?|otp|api[ _-]?key|secret|token|cvv|private key|credit card|debit card|पासवर्ड|ओटीपी|पिन)\b|(?:\d[ -]?){12}|\b(?:sk-|ghp_|gsk_)[a-zA-Z0-9_-]{8,}"#) else {
            throw MemoryIssue.sensitive
        }
        if PreferredApp.isRole(key) {
            guard let app = PreferredApp.find(key, value) else { throw MemoryIssue.unknownApp }
            return Self(label: key, value: app.name)
        }
        return Self(label: key, value: value)
    }
}

enum MemoryIssue: String, Error {
    case invalid = "Use a short label and one line of up to 120 characters."
    case sensitive = "Keep passwords, keys and financial details out of memory."
    case reserved = "Use Preferred apps to set a browser, editor or notes app."
    case unknownApp = "Choose a supported app for this role in Settings → Personal memory."
    case missing = "No matching memory. Check the label in Settings → Personal memory."
    case duplicate = "That label already exists. Edit its saved value instead."
    case unchanged = "That value is already saved."
    case full = "Memory is full. Forget an entry before adding another."
    case stale = "Memory changed. Review the current entry and try again."
    case unreadable = "Could not read personal.json safely. The file was left untouched."
    case write = "Could not save personal memory. Check available disk space and permissions."
}

struct PersonalBook: Codable, Equatable {
    static let limit = 32
    private(set) var entries: [PersonalEntry] = []
    private(set) var revision = UUID().uuidString

    struct Change {
        let revision: String
        let before: PersonalEntry?
        let after: PersonalEntry?
        var title: String { after == nil ? "Forget this memory?" : before == nil ? "Remember on this Mac?" : "Update this memory?" }
        var detail: String {
            var lines = [String]()
            if let before { lines.append("Current · My \(before.label) → \(before.value)") }
            if let after {
                lines.append("New · My \(after.label) → \(after.value)")
                if PreferredApp.isRole(after.label) { lines.append("“Open my \(after.label)” will open \(after.value).") }
            }
            return lines.joined(separator: "\n")
        }
    }

    func entry(_ key: String) -> PersonalEntry? { entries.first { $0.label == PersonalEntry.key(key) } }

    // A save from the editor must name the item being edited. Voice replacement
    // requests instead show both values on a one-time screen-only card.
    func change(_ old: String?, to item: PersonalEntry?) throws -> Change {
        let before = old.flatMap { entry($0) }
        if old != nil && before == nil { throw MemoryIssue.missing }
        if let item {
            if let existing = entry(item.label), existing != before { throw MemoryIssue.duplicate }
            if before == nil && entries.count >= Self.limit { throw MemoryIssue.full }
        }
        guard before != item else { throw MemoryIssue.unchanged }
        return Change(revision: revision, before: before, after: item)
    }

    func editorChange(_ message: [String: Any]) throws -> Change {
        guard let token = message["revision"] as? String, token == revision,
              let old = message["id"] as? String else { throw MemoryIssue.stale }
        let action = message["action"] as? String
        if action == "forget" {
            guard !old.isEmpty else { throw MemoryIssue.invalid }
            return try change(old, to: nil)
        }
        guard action == "save" || action == "saveApp",
              let label = message["label"] as? String, let value = message["value"] as? String else {
            throw MemoryIssue.invalid
        }
        let key = PersonalEntry.key(label)
        let isApp = PreferredApp.isRole(key)
        guard isApp == (action == "saveApp"),
              old.isEmpty || (isApp ? old == key : !PreferredApp.isRole(PersonalEntry.key(old)))
            else { throw MemoryIssue.reserved }
        return try change(old.isEmpty ? nil : old, to: PersonalEntry.validated(label, value))
    }

    func applying(_ edit: Change) throws -> Self {
        guard revision == edit.revision else { throw MemoryIssue.stale }
        var book = self
        if let before = edit.before {
            guard let index = entries.firstIndex(of: before) else { throw MemoryIssue.stale }
            book.entries.remove(at: index)
        }
        if let after = edit.after { book.entries.insert(after, at: 0) }
        book.revision = UUID().uuidString
        try book.validate()
        return book
    }

    func validate() throws {
        guard UUID(uuidString: revision) != nil, entries.count <= Self.limit,
              Set(entries.map(\.label)).count == entries.count else { throw MemoryIssue.unreadable }
        for entry in entries {
            guard try PersonalEntry.validated(entry.label, entry.value) == entry else { throw MemoryIssue.unreadable }
        }
    }
}

/// Independent of settings.json and legacy AI memories. Do not replace a file
/// on read failure or publish a new in-memory value until the write succeeds.
final class PersonalLibrary {
    private let url: URL
    private var original: Data?
    private var book = PersonalBook()
    private(set) var unavailable = false
    var snapshot: PersonalBook { book }

    init(url: URL) {
        self.url = url
        do {
            if let data = try disk() {
                let decoded = try JSONDecoder().decode(PersonalBook.self, from: data)
                try decoded.validate()
                book = decoded
                original = data
            }
        } catch { unavailable = true }
    }

    private func disk() throws -> Data? {
        let fm = FileManager.default
        if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil { throw MemoryIssue.unreadable }
        guard fm.fileExists(atPath: url.path) else { return nil }
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize, size <= 256 * 1024 else { throw MemoryIssue.unreadable }
        return try Data(contentsOf: url)
    }

    func commit(_ change: PersonalBook.Change) throws {
        guard !unavailable else { throw MemoryIssue.unreadable }
        let next = try book.applying(change)
        let fm = FileManager.default
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".personal-" + UUID().uuidString)
        do {
            guard try disk() == original else { unavailable = true; throw MemoryIssue.stale }
            let data = try JSONEncoder().encode(next)
            guard fm.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw MemoryIssue.write }
            defer { try? fm.removeItem(at: temporary) }
            guard try Data(contentsOf: temporary) == data, rename(temporary.path, url.path) == 0 else { throw MemoryIssue.write }
            original = data
            book = next
        } catch let issue as MemoryIssue { throw issue }
        catch { throw MemoryIssue.write }
    }
}
