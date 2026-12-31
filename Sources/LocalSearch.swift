import Foundation
import Synchronization

/// Filename metadata only. No model tools, file contents, external index or
/// shell. The displayed paths are plain text and confer no read permission.
struct LocalSearch: Sendable {
    // Resolve relative dates once, before showing the review. Waiting across
    // midnight or a time zone change must not change what the person approved.
    struct Request: Sendable {
        let folder: SearchIntent.Folder
        let filter: FileQuery
        let dates: Range<Date>?
        let timeZone: TimeZone

        init(_ folder: SearchIntent.Folder, filter: FileQuery,
             now: Date = Date(), calendar: Calendar = .current) {
            self.folder = folder
            self.filter = filter
            timeZone = calendar.timeZone
            if let day = filter.day {
                let start = calendar.startOfDay(for: now)
                let other = calendar.date(byAdding: .day, value: day == .today ? 1 : -1, to: start) ?? start
                dates = min(start, other)..<max(start, other)
            } else {
                dates = nil
            }
        }

        var review: String {
            var lines = ["Folders — " + folder.roots.joined(separator: ", ")]
            if let ext = filter.type { lines.append("File extension — ." + ext) }
            if let name = filter.name { lines.append("Name contains “\(name)”") }
            if let dates {
                let formatter = DateFormatter()
                formatter.dateStyle = .medium
                formatter.timeZone = timeZone
                lines.append("Modified on " + formatter.string(from: dates.lowerBound))
            }
            if let order = filter.order {
                lines.append("Last modified · \(order.rawValue) first · up to \(filter.limit)")
            }
            lines.append("No contents are read. Results stay in this window.")
            return lines.joined(separator: "\n")
        }

        func matches(_ url: URL) -> Bool {
            if let ext = filter.type, url.pathExtension.lowercased() != ext { return false }
            guard let name = filter.name else { return true }
            return url.lastPathComponent.range(of: name, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    private struct Hit: Sendable {
        let path: String
        let modified: Date?
    }
    private var hits: [Hit] = []
    private var timeZone: TimeZone = .current
    private(set) var partial = false
    var paths: [String] { hits.map(\.path) }

    // Keep only the requested best matches. A later directory can still
    // contain the newest file. Identical times use a stable path tie break.
    private mutating func include(_ hit: Hit, filter: FileQuery) {
        guard let order = filter.order, let time = hit.modified else {
            hits.append(hit)
            return
        }
        let index = hits.firstIndex { previous in
            guard let stamp = previous.modified else { return true }
            if time == stamp { return hit.path < previous.path }
            return order == .newest ? time > stamp : time < stamp
        } ?? hits.count
        guard index < filter.limit else { return }
        hits.insert(hit, at: index)
        if hits.count > filter.limit { hits.removeLast() }
    }

    // Keep filenames separate from Markdown, including when the window reloads.
    var rows: [[String: String]] {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.timeZone = timeZone
        return hits.map { hit in
            let clean = hit.path.swap(#"[\p{C}\p{Zl}\p{Zp}`]"#, "�")
            return ["path": clean, "modified": hit.modified.map { formatter.string(from: $0) } ?? ""]
        }
    }

    static func run(_ request: Request) async -> Self? {
        let scope = ActionScope.current
        let worker = Task.detached(priority: .utility) {
            ActionScope.$current.withValue(scope) {
                scan(request, home: FileManager.default.homeDirectoryForCurrentUser)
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

    static func scan(_ request: Request, home: URL,
                     entryLimit: Int = 12_000, seconds: Double = 3) -> Self? {
        guard !ActionScope.stopped else { return nil }
        guard let base = canonical(home.path) else { return Self(partial: true) }
        let filter = request.filter
        var result = Self()
        result.timeZone = request.timeZone
        let fm = FileManager.default
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        var remaining = entryLimit
        for name in request.folder.roots {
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
                guard let attributes = try? fm.attributesOfItem(atPath: url.path),
                      let type = attributes[.type] as? FileAttributeType else {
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
                      request.matches(url) else { continue }
                var modified: Date?
                if filter.usesDates {
                    guard let stamp = attributes[.modificationDate] as? Date else {
                        result.partial = true
                        continue
                    }
                    if let dates = request.dates, !dates.contains(stamp) { continue }
                    modified = stamp
                }
                guard let file = canonical(url.path), file.hasPrefix(root + "/") else {
                    result.partial = true
                    continue
                }
                let relative = String(file.dropFirst(base.count + 1))
                guard !relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else { continue }
                result.include(Hit(path: relative, modified: modified), filter: filter)
                if filter.order == nil && result.hits.count == filter.limit {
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
