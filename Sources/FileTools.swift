import ImageIO
import AppKit
import ApplicationServices
import PDFKit
import ScreenCaptureKit
import UniformTypeIdentifiers

extension MacTools {
    private var home: String { FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path }

    // MARK: Seeing and reading

    @MainActor func look(_ a: Args) async throws -> [Out] {
        try ActionScope.check()
        #if PROBE
        if let p = ProcessInfo.processInfo.environment["KAIRO_SCREEN"], let i = NSImage(contentsOfFile: p)?.cgImage(forProposedRect: nil, context: nil, hints: nil), let d = Self.jpeg(i) { return [.image(d)] }
        #endif
        guard CGPreflightScreenCaptureAccess() else {
            host?.wantScreen()
            throw Fail("macOS has not allowed Kairo to see the screen yet. The switch is in System Settings > Privacy & Security > Screen & System Audio Recording, which is opening now; after it is turned on, macOS reopens Kairo. Tell the person this in one short sentence and stop there.")
        }
        shot = nil; shotWindow = nil
        let target = Hands.target
        if let target, ActionScope.current?.accepts(target.processIdentifier) == false { throw Fail("The active app changed. Please ask again.") }
        if let target, Hands.isClosed(target.bundleIdentifier ?? "") { throw Fail("This app is private. Switch apps first.") }
        var original: AXUIElement?
        if let target, Hands.allowed { original = try? await hands.windowToken(target) }
        try ActionScope.check()
        let here = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? CGMainDisplayID()
        let all = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let d = all.displays.first(where: { $0.displayID == here }) ?? all.displays.first else { throw Fail("No display was found.") }
        let f = SCContentFilter(display: d, excludingApplications: all.applications.filter { $0.processID == getpid() || Hands.isClosed($0.bundleIdentifier) }, exceptingWindows: []), c = SCStreamConfiguration()
        let k = min(2, 2000 / Double(max(d.width, d.height))); c.width = Int(Double(d.width) * k); c.height = Int(Double(d.height) * k); c.showsCursor = true
        guard let j = Self.jpeg(try await SCScreenshotManager.captureImage(contentFilter: f, configuration: c)) else { throw Fail("The screenshot could not be encoded.") }
        try ActionScope.check()
        guard let target, Hands.target?.processIdentifier == target.processIdentifier else { throw Fail("The active app changed. Look again.") }
        if let original, let current = try? await hands.windowToken(target), CFEqual(original, current) {
            try ActionScope.check()
            shotWindow = original
        }
        try ActionScope.check()
        shot = ScreenTarget(bounds: CGDisplayBounds(d.displayID), pid: target.processIdentifier, captured: ProcessInfo.processInfo.systemUptime)
        return [.image(j)]
    }
    @MainActor func readClipboard(_ a: Args) async throws -> [Out] {
        let p = NSPasteboard.general, count = p.changeCount
        try await need("clipboard:\(count)", "Let Kairo read your clipboard?", "Only the current item goes to your chosen AI service.", always: false, say: "May I read your clipboard?", hindi: "क्या मैं आपका clipboard पढ़ लूँ?", lasts: true)
        let changed = Fail("The clipboard changed. Ask again for the new item.")
        guard p.changeCount == count else { throw changed }
        if let s = p.string(forType: .string), !s.isEmpty {
            guard p.changeCount == count else { throw changed }
            return [.text(s.clipped(60000))]
        }
        if let i = NSImage(pasteboard: p)?.cgImage(forProposedRect: nil, context: nil, hints: nil), let d = Self.jpeg(i) {
            guard p.changeCount == count else { throw changed }
            return [.image(d)]
        }
        throw Fail("The clipboard has no text or image on it.")
    }
    @MainActor func copy(_ a: Args) async throws -> [Out] {
        try ActionScope.check()
        let p = NSPasteboard.general, text = a["text"] as? String ?? ""
        p.clearContents()
        guard p.setString(text, forType: .string), p.string(forType: .string) == text else { throw Fail("Could not verify the clipboard. Check it before using Paste.") }
        return [.text("Copied.")]
    }

    func findFiles(_ a: Args) async throws -> [Out] {
        let name = str(a, "name"), inside = str(a, "contains"); guard !name.isEmpty || !inside.isEmpty || num(a, "days") != nil else { throw Fail("Give a name, some contents or a number of days.") }
        try await need("files.find", "Let Kairo search your files?", "Names and locations of files matching “\([name, inside].filter { !$0.isEmpty }.joined(separator: ", "))” go to your chosen AI service.", always: false, say: "May I search your files?", hindi: "क्या मैं आपकी files में search करूँ?")
        func safe(_ s: String) -> String { s.swap("[\\\\\"*?']", " ") }
        var q = name.split(separator: " ").map { "kMDItemFSName == \"*\(safe(String($0)))*\"cd" } + (inside.isEmpty ? [] : ["kMDItemTextContent == \"\(safe(inside))\"cd"])
        let kinds = ["pdf": "com.adobe.pdf", "image": "public.image", "audio": "public.audio", "video": "public.movie", "folder": "public.folder", "code": "public.source-code", "presentation": "public.presentation", "spreadsheet": "public.spreadsheet"]
        let kind = str(a, "kind"); if let t = kinds[kind] { q.append("kMDItemContentTypeTree == \"\(t)\"") } else if kind == "document" { q.append("(kMDItemContentTypeTree == \"public.composite-content\" || kMDItemContentTypeTree == \"public.text\")") }
        if let d = num(a, "days") { q.append("kMDItemFSContentChangeDate >= $time.now(-\(Int(max(1, d) * 86400)))") }
        let home = self.home
        let r = await Self.run("/usr/bin/mdfind", ["-onlyin", home, q.joined(separator: " && ")])
        let hits = r.out.split(separator: "\n").map(String.init).filter { p in let rel = p.dropFirst(home.count + 1); return !rel.hasPrefix("Library/") && !rel.split(separator: "/").contains { $0.hasPrefix(".") || $0 == "node_modules" } }
        func date(_ p: String) -> Date { (try? URL(fileURLWithPath: p).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let list = hits.prefix(3000).map { ($0, date($0)) }.sorted { $0.1 > $1.1 }.prefix(25)
        if list.isEmpty { return [.text("Nothing matched.")] }
        return [.text("\(hits.count) match\(hits.count == 1 ? "" : "es"), newest first:\n" + list.map { "\($0.0)  (changed \($0.1.formatted(date: .abbreviated, time: .shortened)))" }.joined(separator: "\n"))]
    }

    /// Only ordinary documents: nothing hidden, no app data, no key files.
    private func resolve(_ p: String) throws -> URL {
        let u = URL(fileURLWithPath: (p as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL
        guard FileManager.default.fileExists(atPath: u.path) else { throw Fail("There is no file at \(p).") }
        return u
    }
    private func fit(_ u: URL) throws {
        guard u.path.hasPrefix(home + "/") || u.path.hasPrefix("/Volumes/") || u.path.hasPrefix("/Applications/") else { throw Fail("Kairo only reads files in the person's home folder and on external drives.") }
        let rel = u.path.hasPrefix(home + "/") ? u.path.dropFirst(home.count + 1).split(separator: "/") : u.path.split(separator: "/")
        let app = rel.first == "Library" && !(rel.count > 1 && ["Mobile Documents", "CloudStorage"].contains(String(rel[1])))
        if app || rel.contains(where: { $0.hasPrefix(".") }) || ["pem", "key", "p12", "pfx", "keychain", "keychain-db", "kdbx", "ppk", "env"].contains(u.pathExtension.lowercased()) || u.lastPathComponent.has("^(id_rsa|id_ed25519|credentials)") { throw Fail("Kairo does not read hidden files, app data or key files.") }
    }
    func readFile(_ a: Args) async throws -> [Out] {
        let u = try resolve(str(a, "path")), key = try FileAccess.key(u)
        if ActionScope.current?.granted(key) != true {
            try fit(u)
            try await need(key, "Read this file?", "\(u.path)\nOnly this file goes to your chosen AI service.", always: false, say: "May I read \(u.lastPathComponent)?", hindi: "क्या मैं ये file पढ़ लूँ?", lasts: true)
        }
        try ActionScope.check()
        guard try FileAccess.key(u) == key else { throw Fail("The file changed. Select it again.") }
        let result = try await readContents(u, a)
        try ActionScope.check()
        guard try FileAccess.key(u) == key else { throw Fail("The file changed during the read. Select it again.") }
        return result
    }
    private func readContents(_ u: URL, _ a: Args) async throws -> [Out] {
        let from = Int(max(0, num(a, "from") ?? 0)), type = UTType(filenameExtension: u.pathExtension) ?? .data
        var isDir: ObjCBool = false; if FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue, !type.conforms(to: .package) {
            return [.text(try FileManager.default.contentsOfDirectory(atPath: u.path).filter { !$0.hasPrefix(".") }.sorted().prefix(300).joined(separator: "\n"))] }
        if type.conforms(to: .image) {
            guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1800, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary), let d = Self.jpeg(i) else { throw Fail("That image could not be read.") }
            return [.image(d)]
        }
        var text = "", note = ""
        if type.conforms(to: .pdf) {
            guard let pdf = PDFDocument(url: u) else { throw Fail("That PDF could not be opened.") }; if pdf.isLocked { throw Fail("That PDF is locked with a password.") }
            text = (0..<pdf.pageCount).map { "[page \($0 + 1)]\n" + (pdf.page(at: $0)?.string ?? "") }.joined(separator: "\n"); note = "\(pdf.pageCount) pages. "
            if text.count < pdf.pageCount * 60 { // a scan: look at the pages instead
                let pages = (0..<min(4, pdf.pageCount)).compactMap { pdf.page(at: $0)?.thumbnail(of: NSSize(width: 1400, height: 1400), for: .mediaBox).cgImage(forProposedRect: nil, context: nil, hints: nil) }.compactMap { Self.jpeg($0, side: 1500) }
                return [.text("A scanned PDF, \(pdf.pageCount) page\(pdf.pageCount == 1 ? "" : "s"). Images of the first \(pages.count):")] + pages.map { .image($0) }
            }
        } else if ["docx", "doc", "rtf", "rtfd", "odt"].contains(u.pathExtension.lowercased()) {
            text = try await MainActor.run { try NSAttributedString(url: u, options: [:], documentAttributes: nil).string }
        } else if ["pptx", "xlsx"].contains(u.pathExtension.lowercased()) { text = try await Office.read(u) } else {
            let h = try FileHandle(forReadingFrom: u), d = try h.read(upToCount: 4 << 20) ?? Data(); try? h.close()
            guard !d.prefix(8000).contains(0), let s = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) else { throw Fail("\(u.lastPathComponent) is not a kind of file Kairo can read.") }
            text = s
        }
        let cap = 50000, part = String(text.dropFirst(from).prefix(cap)); if part.isEmpty { throw Fail(from > 0 ? "That is past the end of the file." : "The file has no readable text.") }
        let more = text.count > from + cap ? "\n\n[Characters \(from) to \(from + cap) of \(text.count). Call again with from: \(from + cap) for more.]" : ""
        return [.text("\(u.lastPathComponent). \(note)\n\n\(part)\(more)")]
    }
    func openFile(_ a: Args) async throws -> [Out] {
        let u = try resolve(str(a, "path")), type = (try? u.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? .data
        try ActionScope.check()
        if flag(a, "reveal") == true { NSWorkspace.shared.activateFileViewerSelecting([u]); return [.text("Shown in Finder.")] }
        // opening these would run them
        let runs: [UTType] = [.executable, .script, .shellScript, .appleScript, .application, .diskImage, .systemPreferencesPane]
        if runs.contains(where: { type.conforms(to: $0) }) || ["command", "tool", "terminal", "pkg", "mpkg", "workflow", "action", "jar", "scpt", "webloc", "inetloc", "fileloc", "url", "shortcut", "mobileconfig"].contains(u.pathExtension.lowercased()) || (FileManager.default.isExecutableFile(atPath: u.path) && !type.conforms(to: .directory)) { throw Fail("Kairo does not open programs or scripts. It can show the file in Finder.") }
        try ActionScope.check()
        guard NSWorkspace.shared.open(u) else { throw Fail("No app could open it.") }
        return [.text("Opened \(u.lastPathComponent).")]
    }
}

/// Text out of PowerPoint and Excel files, which are zipped XML.
enum Office {
    static func read(_ u: URL) async throws -> String {
        func part(_ p: String) async -> String { await MacTools.run("/usr/bin/unzip", ["-p", u.path, p]).out }
        func plain(_ s: String) -> String { s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "&amp;", with: "&") }
        func all(_ re: String, _ s: String) -> [[String]] { (try? NSRegularExpression(pattern: re, options: [.dotMatchesLineSeparators]))?.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { m in (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" } } ?? [] }
        let names = await MacTools.run("/usr/bin/unzip", ["-Z1", u.path]).out.split(separator: "\n").map(String.init)
        func numbered(_ re: String) -> [String] { names.filter { $0.has(re) }.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
        var out = ""
        if u.pathExtension.lowercased() == "pptx" {
            for (i, n) in numbered("^ppt/slides/slide\\d+\\.xml$").prefix(200).enumerated() { out += "[slide \(i + 1)]\n" + all("<a:p[ >].*?</a:p>", await part(n)).map { all("<a:t>([^<]*)</a:t>", $0[0]).map { plain($0[1]) }.joined() }.filter { !$0.isEmpty }.joined(separator: "\n") + "\n\n" }
        } else {
            let shared = all("<si>(.*?)</si>", await part("xl/sharedStrings.xml")).map { all("<t[^>]*>([^<]*)</t>", $0[1]).map { plain($0[1]) }.joined() }
            for (i, n) in numbered("^xl/worksheets/sheet\\d+\\.xml$").prefix(12).enumerated() {
                out += "[sheet \(i + 1)]\n"
                for row in all("<row[^>]*>(.*?)</row>", await part(n)).prefix(3000) {
                    out += all("<c r=\"([A-Z]+)\\d+\"([^>]*?)(?:/>|>(.*?)</c>)", row[1]).compactMap { c in
                        let v = all("<v>([^<]*)</v>", c[3]).first?[1] ?? all("<t[^>]*>([^<]*)</t>", c[3]).first?[1] ?? ""; if v.isEmpty { return nil }
                        return c[1] + "=" + (c[2].contains("t=\"s\"") ? (Int(v).flatMap { $0 < shared.count ? shared[$0] : nil } ?? v) : plain(v))
                    }.joined(separator: "\t") + "\n"
                }
            }
        }
        if out.trimmed.isEmpty { throw MacTools.Fail("No text was found in that file.") }
        return out
    }
}
