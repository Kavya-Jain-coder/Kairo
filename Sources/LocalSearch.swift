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

    static func scan(_ folder: SearchIntent.Folder, term: String, home: URL,
                     entryLimit: Int = 12_000, seconds: Double = 3) -> Self? {
        var result = Self()
        let fm = FileManager.default
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey, .isPackageKey]
        let base = home.resolvingSymlinksInPath().standardizedFileURL
        var remaining = entryLimit
        for name in folder.roots {
            guard !ActionScope.stopped else { return nil }
            let root = base.appendingPathComponent(name, isDirectory: true)
            guard let info = try? root.resourceValues(forKeys: keys), info.isDirectory == true,
                  info.isSymbolicLink == false, root.resolvingSymlinksInPath().path == root.path,
                  fm.isReadableFile(atPath: root.path) else {
                result.partial = true
                continue
            }
            let readFailed = Mutex(false)
            guard let entries = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys),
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
                guard let values = try? url.resourceValues(forKeys: keys) else {
                    result.partial = true
                    entries.skipDescendants()
                    continue
                }
                if values.isSymbolicLink != false || values.isPackage == true || url.pathExtension.lowercased() == "app" {
                    entries.skipDescendants()
                    continue
                }
                guard values.isRegularFile == true, !isSensitive(url),
                      url.lastPathComponent.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil,
                      url.path.hasPrefix(root.path + "/"), url.resolvingSymlinksInPath().path == url.path else { continue }
                result.paths.append(String(url.path.dropFirst(base.path.count + 1)))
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
