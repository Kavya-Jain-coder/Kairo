import AppKit

extension MacTools {
    // MARK: Apps and the web

    private static let nick = ["chrome": "google chrome", "vs code": "visual studio code", "vscode": "visual studio code", "code": "visual studio code", "settings": "system settings", "system preferences": "system settings", "word": "microsoft word", "excel": "microsoft excel", "powerpoint": "microsoft powerpoint", "teams": "microsoft teams", "outlook": "microsoft outlook", "imessage": "messages", "files": "finder", "app store": "app store",
        "crome": "google chrome", "krom": "google chrome", "whats app": "whatsapp", "what s app": "whatsapp", "whats up": "whatsapp", "what s up": "whatsapp", "watsapp": "whatsapp", "whatsap": "whatsapp", "vatsap": "whatsapp", "vhatsapp": "whatsapp", "whaspp": "whatsapp", "wattsapp": "whatsapp", "calender": "calendar", "setting": "system settings", "notepad": "notes", "note": "notes", "reminder": "reminders", "message": "messages", "photo": "photos", "file": "finder", "camera": "photo booth"]
    static func spelled(_ s: String) -> String { nick[s] ?? s }
    static func findApp(_ q: String) -> URL? { match(q)?.0 }
    /// The installed app that fits a spoken or written name best, and how well it fits (200 is exact).
    static func match(_ q: String) -> (URL, Int)? { resolve(q, unique: false) }

    static func plannedApp(_ name: String) -> (URL, String)? {
        let aliases = ["नोट्स": "Notes", "कैलकुलेटर": "Calculator", "सफारी": "Safari", "क्रोम": "Chrome"]
        guard let (url, _) = resolve(aliases[name] ?? name, unique: true),
              let id = Bundle(url: url)?.bundleIdentifier, !Hands.isClosed(id) else { return nil }
        return (url, id)
    }

    private static func resolve(_ q: String, unique: Bool) -> (URL, Int)? {
        let fm = FileManager.default, home = NSHomeDirectory(); var all = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        for d in ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", "\(home)/Applications", "\(home)/Applications/Chrome Apps.localized"] { all += (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: d), includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "app" } ?? [] }
        func plain(_ s: String) -> String { s.lowercased().swap("\\.app$", "").swap("[^\\p{L}\\p{N}]+", " ").trimmed }
        let raw = plain(q), want = nick[raw] ?? raw; guard !want.isEmpty else { return nil }
        func score(_ u: URL) -> Int {
            let n = plain(u.lastPathComponent), extra = min(20, abs(n.count - want.count))
            if n == want { return 200 }; if n.hasPrefix(want) { return 150 - extra }; if (" " + n).contains(" " + want) { return 110 - extra }; if n.contains(want) || (n.count > 3 && want.contains(n)) { return 70 - extra }
            let w = want.split(separator: " "); return w.count > 1 && w.allSatisfy { n.contains($0) } ? 45 - extra : 0
        }
        if unique {
            let matches = all.filter { score($0) == 200 }
            guard matches.count == 1, let one = matches.first else { return nil }
            return (one, 200)
        }
        let minimum = SearchIntent.exactApp(want) ? 200 : 1
        return all.map { ($0, score($0)) }.filter { $0.1 >= minimum }.max { $0.1 < $1.1 }
    }
    func openApp(_ a: Args) async throws -> [Out] {
        guard let u = Self.findApp(str(a, "name")) else { throw Fail("There is no app called \"\(str(a, "name"))\" on this Mac.") }
        return try await launch(u)
    }

    @MainActor func preferred(_ choice: PreferredApp) -> Instant? {
        guard !Hands.isClosed(choice.bundleID),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: choice.bundleID),
              Bundle(url: url)?.bundleIdentifier == choice.bundleID else { return nil }
        return Instant(now: "Opening", what: choice.name, exactApp: url) { [self] in
            do {
                _ = try await launch(url, expected: choice.bundleID)
                return (true, "Opened \(choice.name).", "\(choice.name) खोल दिया।")
            } catch { return (false, "", "") }
        }
    }

    func launch(_ u: URL, expected: String? = nil) async throws -> [Out] {
        if let expected, Bundle(url: u)?.bundleIdentifier != expected { throw Fail("App changed.") }
        #if PROBE
        if Self.dry { return [.text("Opened \(u.deletingPathExtension().lastPathComponent).")] }
        #endif
        try ActionScope.check()
        let app = try await NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration())
        for _ in 0..<100 where NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier { try ActionScope.check(); try await Task.sleep(nanoseconds: 50_000_000) } // in front before anything is typed
        try ActionScope.check()
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
            throw Fail("The requested app did not come to the front. Stop and ask the person to select it.")
        }
        if let expected {
            guard app.bundleIdentifier == expected, app.bundleURL?.standardizedFileURL == u.standardizedFileURL
                else { throw Fail("Could not verify the preferred app.") }
        }
        ActionScope.current?.opened(app.processIdentifier)
        return [.text("Opened \(u.deletingPathExtension().lastPathComponent).")]
    }
    func quitApp(_ a: Args) async throws -> [Out] {
        let u = Self.findApp(str(a, "name")), q = str(a, "name").lowercased()
        guard let app = NSWorkspace.shared.runningApplications.first(where: { ($0.bundleURL != nil && $0.bundleURL?.standardizedFileURL == u?.standardizedFileURL) || $0.localizedName?.lowercased() == q }) else { throw Fail("\"\(str(a, "name"))\" is not running.") }
        try ActionScope.check()
        let name = app.localizedName ?? "The app"; if app.processIdentifier == getpid() { throw Fail("Kairo does not quit itself. The person can press Command Q.") }
        guard app.terminate() else { throw Fail("\(name) declined the quit request.") }
        for _ in 0..<20 where !app.isTerminated { try await Task.sleep(nanoseconds: 150_000_000); try ActionScope.check() }
        guard app.isTerminated else { throw Fail("\(name) is still open. Check for a save dialog. Do not retry.") }
        return [.text("\(name) has quit.")]
    }
    func openURL(_ a: Args) async throws -> [Out] {
        guard let u = URL(string: str(a, "url")), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host != nil else { throw Fail("Only full http or https addresses can be opened.") }
        #if PROBE
        if Self.dry { return [.text("The browser accepted \(u.host!). Page loading is unverified.")] }
        #endif
        try ActionScope.check()
        guard NSWorkspace.shared.open(u) else { throw Fail("The browser did not accept that address.") }
        return [.text("The browser accepted \(u.host!). Page loading is unverified.")]
    }
    func email(_ a: Args) async throws -> [Out] {
        var c = URLComponents(); c.scheme = "mailto"; c.path = str(a, "to"); c.queryItems = [URLQueryItem(name: "subject", value: str(a, "subject")), URLQueryItem(name: "body", value: str(a, "body"))]
        guard let u = c.url, NSWorkspace.shared.open(u) else { throw Fail("No mail app accepted the draft.") }
        return [.text("A draft is open in the mail app. It has not been sent.")]
    }
}
