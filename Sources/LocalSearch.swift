import Foundation
import Synchronization

/// Filename metadata only. No model tools, file contents, external index or
/// shell. The displayed paths are plain text and confer no read permission.
struct LocalSearch: Sendable {
    private(set) var paths: [String] = []
    private(set) var partial = false

    var display: String {
        guard !paths.isEmpty else { return "" }
        let lines = paths.map { $0.swap(#"[\p{C}\p{Zl}\p{Zp}`]"#, "�").clipped(360) }
        return "```Filenames\n" + lines.joined(separator: "\n") + "\n```"
    }

    static func run(_ folder: SearchIntent.Folder, term: String) async -> Self? {
        let scope = ActionScope.current
        let worker = Task.detached(priority: .utility) {
            ActionScope.$current.withValue(scope) {
                scan(folder, term: term, home: FileManager.default.homeDirectoryForCurrentUser)
            }
        }
        return await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
    }

    // Foundation can spell the same temporary location /var/... or /private/var/...
    // Use the filesystem's spelling on both sides of every containment check.
    private static func canonical(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(validatingCString: resolved)
    }

    // attributesOfItem describes the link itself. A link to a regular file
    // is never a match, even if its target is inside an approved directory.
    private static func kind(_ path: String) -> FileAttributeType? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return attributes?[.type] as? FileAttributeType
    }

    static func scan(_ folder: SearchIntent.Folder, term: String, home: URL,
                     entryLimit: Int = 12_000, seconds: Double = 3) -> Self? {
        guard !ActionScope.stopped else { return nil }
        guard let base = canonical(home.path) else { return Self(partial: true) }
        let fileType = SearchIntent.fileExtension(term)
        func matches(_ url: URL) -> Bool {
            if let fileType { return url.pathExtension.lowercased() == fileType }
            return url.lastPathComponent.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        var result = Self()
        let fm = FileManager.default
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        var remaining = entryLimit
        for name in folder.roots {
            guard !ActionScope.stopped else { return nil }
            let root = base + "/" + name
            guard kind(root) == .typeDirectory, canonical(root) == root,
                  fm.isReadableFile(atPath: root) else {
                result.partial = true
                continue
            }
            let readFailed = Mutex(false)
            let directory = URL(fileURLWithPath: root, isDirectory: true)
            guard let entries = fm.enumerator(at: directory, includingPropertiesForKeys: [],
                options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in
                    readFailed.withLock { $0 = true }
                    return !ActionScope.stopped
                }) else {
                result.partial = true
                continue
            }
            for case let url as URL in entries {
                guard !ActionScope.stopped else { return nil }
                guard remaining > 0, ProcessInfo.processInfo.systemUptime < deadline else {
                    result.partial = true
                    return result
                }
                remaining -= 1
                guard let type = kind(url.path) else {
                    result.partial = true
                    entries.skipDescendants()
                    continue
                }
                // DirectoryEnumerator does not traverse symbolic links. Only
                // ask it to prune descendants when processing a directory.
                if type == .typeDirectory {
                    if url.lastPathComponent.hasPrefix(".") || url.pathExtension.lowercased() == "app" ||
                        (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true {
                        entries.skipDescendants()
                    }
                    continue
                }
                guard type == .typeRegular, !isSensitive(url), !url.lastPathComponent.hasPrefix("."),
                      url.pathExtension.lowercased() != "app",
                      matches(url) else { continue }
                guard let file = canonical(url.path), file.hasPrefix(root + "/") else {
                    result.partial = true
                    continue
                }
                let relative = String(file.dropFirst(base.count + 1))
                guard !relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else { continue }
                result.paths.append(relative)
                if result.paths.count == 12 {
                    result.partial = true
                    return result
                }
            }
            if readFailed.withLock({ $0 }) { result.partial = true }
        }
        return ActionScope.stopped ? nil : result
    }

    static func isSensitive(_ url: URL) -> Bool {
        ["pem", "key", "p12", "pfx", "keychain", "keychain-db", "kdbx", "ppk", "env"].contains(url.pathExtension.lowercased())
            || url.lastPathComponent.has("^(id_rsa|id_ed25519|credentials)")
    }
}
