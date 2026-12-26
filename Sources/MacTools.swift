import AppKit
import ApplicationServices
import CoreAudio
import EventKit
import JavaScriptCore
import PDFKit
import ScreenCaptureKit
import UniformTypeIdentifiers

/// What Kairo can do on this Mac. There is deliberately no shell, no free-form AppleScript and no tool
/// that deletes anything. Reads that could expose something private go through the permission card.
/// Working inside other apps is in AppTools.swift, and its limits are in Hands.swift.
final class MacTools {
    typealias Args = [String: Any]
    struct Fail: Error { let text: String; init(_ t: String) { text = t } }
    enum Out { case text(String), image(Data) }
    enum Verdict { case yes, no, silence }
    struct Tool { let name, about: String, props: [String: Args], need: [String], run: (Args) async throws -> [Out] }

    @MainActor weak var host: Kairo?
    var brief = false // the service allows few words a minute: windows are reported in less detail
    @MainActor var shotWindow: AXUIElement?
    @MainActor var shot: ScreenTarget? // the display in the last screenshot, for clicking on something seen in it
    let hands = Hands()
    private let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path
    private lazy var events = EKEventStore()
    private(set) lazy var tools: [Tool] = build()
    var catalogue: [Args] { catalogue(web: false) }
    /// `web`: with the tools for searching and reading the web, which Claude Code brings itself and other services do not.
    func catalogue(web: Bool) -> [Args] { tools.filter { web || !Self.webNames.contains($0.name) }.map { ["name": $0.name, "description": $0.about, "inputSchema": ["type": "object", "properties": $0.props, "required": $0.need] as Args] } }

    #if PROBE
    static let dry = ProcessInfo.processInfo.environment["KAIRO_DRY"] != nil // tests do not open the person's apps or touch their sound
    #endif
    /// Only the AI routes use this gate. User-defined routines retain their
    /// exact step order and can contain intentional repeated steps.
    func modelCall(_ name: String, _ args: Args) async -> ([Args], Bool) {
        func rejected(_ reason: String) -> ([Args], Bool) {
            ([["type": "text", "text": reason]], true)
        }
        guard let scope = ActionScope.current, !ActionScope.stopped,
              tools.contains(where: { $0.name == name }) else { return rejected("Tool unavailable.") }
        let decision = scope.beginTool(name, args: args)
        guard decision != .deny else {
            return rejected("This action is not authorized, may be repeated, or another step is pending. Stop. Do not retry or use a different tool to do it.")
        }
        let read = ActionScope.isRead(name, args)
        var failed = true
        defer { scope.endTool(failed: failed, read: read) }
        if decision == .review {
            do { try await reviewExternal(name, args) }
            catch { scope.blockActions(); return rejected("The proposed step was not authorized. Stop here.") }
        }
        let result = await call(name, args)
        failed = result.1
        // These tools can include an accessible window snapshot in their reply.
        if ["click", "press_keys", "type_text", "scroll", "run_shortcut"].contains(name) { scope.observeExternal() }
        return result
    }

    @MainActor private func reviewExternal(_ name: String, _ args: Args) async throws {
        let target = Hands.target
        let data = try JSONSerialization.data(withJSONObject: args, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let detail = String(decoding: data, as: UTF8.self)
        let inApp = ["click", "press_keys", "type_text", "scroll", "send", "message", "read_window", "look_at_screen"].contains(name)
        var window: AXUIElement?
        if let target, inApp, name != "look_at_screen" { window = try await hands.windowToken(target) }
        let app = inApp ? " in " + (Hands.name(target) ?? "the current app") : ""
        try await need("external", "Allow \(name.replacingOccurrences(of: "_", with: " "))\(app)?",
            "Kairo read outside content. Only allow a step you requested.\n\n\(detail)", always: false)
        if inApp, target?.processIdentifier != Hands.target?.processIdentifier { throw Fail("The app changed.") }
        if let target, let window { try await hands.recheck(target, window) }
    }

    func call(_ name: String, _ args: Args) async -> ([Args], Bool) {
        let began = Date(), r = await run(name, args); Trace.note("tool", "\(name) \(Trace.ms(began))\(r.1 ? " failed" : "")"); return r
    }
    private func run(_ name: String, _ args: Args) async -> ([Args], Bool) {
        #if PROBE
        Probe.did(name, args); if Self.dry, ["volume", "music", "display", "copy_to_clipboard", "draft_email", "create_note", "add_event", "add_reminder", "run_shortcut", "quit_app"].contains(name) { return ([["type": "text", "text": "Done."]], false) }
        #endif
        guard let t = tools.first(where: { $0.name == name }) else { return ([["type": "text", "text": "No such tool."]], true) }
        do {
            try ActionScope.check()
            let out = try await t.run(args)
            try ActionScope.check()
            return (out.map { switch $0 { case .text(let s): return ["type": "text", "text": s]; case .image(let d): return ["type": "image", "data": d.base64EncodedString(), "mimeType": "image/jpeg"] } }, false)
        } catch let f as Fail {
            #if PROBE
            Probe.did("  ✗ " + name, ["why": f.text])
            #endif
            return ([["type": "text", "text": f.text]], true)
        } catch { return ([["type": "text", "text": "It failed: \(error.localizedDescription)"]], true) }
    }

    // MARK: Catalogue

    private func build() -> [Tool] {
        func s(_ d: String) -> Args { ["type": "string", "description": d] }
        func n(_ d: String) -> Args { ["type": "number", "description": d] }
        func b(_ d: String) -> Args { ["type": "boolean", "description": d] }
        func one(_ o: [String], _ d: String) -> Args { ["type": "string", "enum": o, "description": d] }
        return Self.handy.map { Tool(name: $0.name, about: $0.about, props: $0.props, need: $0.need, run: use($0.name)) } + Self.webby.map { Tool(name: $0.name, about: $0.about, props: $0.props, need: $0.need, run: surf($0.name)) } + [
            Tool(name: "open_app", about: "Open an app, or bring it to the front.", props: ["name": s("App name, e.g. Safari")], need: ["name"], run: openApp),
            Tool(name: "quit_app", about: "Ask an app to quit normally. It can still prompt to save work.", props: ["name": s("App name")], need: ["name"], run: quitApp),
            Tool(name: "open_url", about: "Open a web page in the default browser for the person to look at. To read a page yourself use WebFetch instead.", props: ["url": s("Full http or https address")], need: ["url"], run: openURL),
            Tool(name: "weather", about: "Current weather, air quality and a forecast of up to 7 days for a named place.", props: ["place": s("City, optionally with region or country, e.g. 'Pune, India'"), "days": n("1 to 7, default 2")], need: ["place"], run: weather),
            Tool(name: "calculate", about: "Run JavaScript and get the exact result. For arithmetic, dates, unit conversion, statistics, combinatorics and simulations. The value of the last expression and any console.log output come back. No network, no files. 5 second limit.", props: ["code": s("JavaScript source")], need: ["code"], run: calculate),
            Tool(name: "system_status", about: "Battery, processor, memory, storage, uptime, macOS version, volume, and the apps using most processor and memory.", props: [:], need: [], run: status),
            Tool(name: "volume", about: "Read or change the Mac's output volume. Call with no arguments to read it.", props: ["level": n("0 to 100"), "mute": b("Mute or unmute")], need: [], run: volume),
            Tool(name: "display", about: "Read or change screen brightness and dark mode, or put the display to sleep. Call with no arguments to read them.", props: ["brightness": n("0 to 100"), "dark_mode": b("Dark or light appearance"), "sleep": b("true turns the display off now")], need: [], run: display),
            Tool(name: "music", about: "Control Spotify or Apple Music.", props: ["action": one(["play", "pause", "next", "previous", "now_playing", "search"], "search opens Spotify's search results for the query"), "link": s("For play: an open.spotify.com link or spotify: URI to a track, album, artist or playlist"), "query": s("For search; or for play in Apple Music, a song in the person's library"), "player": one(["spotify", "music"], "Default: whichever is running, else Spotify")], need: ["action"], run: music),
            Tool(name: "timer", about: "Set, list or cancel timers and alarms. Kairo chimes and speaks when one ends.", props: ["action": one(["set", "list", "cancel"], ""), "seconds": n("For set: how long from now"), "label": s("Short name, e.g. Tea"), "id": s("For cancel: the timer's id, or 'all'")], need: ["action"], run: timer),
            Tool(name: "look_at_screen", about: "Take one screenshot of the display the person is using, without Kairo's own window, and see it. Use when they ask about something on their screen, or when read_window cannot read the app. To click on something seen in it, give click its x and y and a label.", props: [:], need: [], run: look),
            Tool(name: "read_clipboard", about: "Read the text or image currently on the clipboard.", props: [:], need: [], run: readClipboard),
            Tool(name: "copy_to_clipboard", about: "Put text on the clipboard, replacing what is there. Only when asked to copy something.", props: ["text": s("Text to copy")], need: ["text"], run: copy),
            Tool(name: "find_files", about: "Search the person's files with Spotlight. Returns paths, newest first.", props: ["name": s("Words in the file name"), "contains": s("Words inside the file"), "kind": one(["any", "pdf", "image", "document", "spreadsheet", "presentation", "audio", "video", "folder", "code"], ""), "days": n("Only files changed in the last N days")], need: [], run: findFiles),
            Tool(name: "read_file", about: "Read a file: text, code, PDF, Word, RTF, PowerPoint, Excel or image.", props: ["path": s("Full path, or starting with ~"), "from": n("Start at this character, to continue a long file")], need: ["path"], run: readFile),
            Tool(name: "open_file", about: "Open a document or folder in its usual app, or show it in Finder.", props: ["path": s("Full path"), "reveal": b("true shows it in Finder instead")], need: ["path"], run: openFile),
            Tool(name: "calendar", about: "Events from the person's calendars between two moments.", props: ["from": s("Local start, e.g. 2026-05-01T00:00"), "to": s("Local end")], need: ["from", "to"], run: calendar),
            Tool(name: "add_event", about: "Add an event to the default calendar.", props: ["title": s("Title"), "start": s("Local start, e.g. 2026-05-01T15:00"), "end": s("Local end; default one hour later"), "all_day": b("All-day event"), "location": s("Where"), "notes": s("Notes")], need: ["title", "start"], run: addEvent),
            Tool(name: "reminders", about: "The person's unfinished reminders.", props: [:], need: [], run: reminders),
            Tool(name: "add_reminder", about: "Add a reminder to the Reminders app. For something due within hours that Kairo should announce, use timer.", props: ["title": s("What to be reminded of"), "due": s("Local date and time, optional")], need: ["title"], run: addReminder),
            Tool(name: "create_note", about: "Create a new note in the Notes app.", props: ["title": s("Title"), "body": s("Plain text")], need: ["title", "body"], run: note),
            Tool(name: "draft_email", about: "Open a filled-in draft in the default mail app. The person reviews and sends it themselves.", props: ["to": s("Address, optional"), "subject": s("Subject"), "body": s("Plain text")], need: ["subject", "body"], run: email),
            Tool(name: "list_shortcuts", about: "Names of the Shortcuts the person has made. Useful for smart-home and other actions.", props: [:], need: [], run: listShortcuts),
            Tool(name: "run_shortcut", about: "Run one of the person's Shortcuts by its exact name.", props: ["name": s("Exact name from list_shortcuts"), "input": s("Text to pass in, optional")], need: ["name"], run: runShortcut),
            Tool(name: "remember", about: "Store one short fact or preference about the person for future conversations.", props: ["text": s("One self-contained sentence")], need: ["text"], run: remember),
            Tool(name: "forget", about: "Delete a stored memory.", props: ["id": s("Id of the memory")], need: ["id"], run: forget),
            Tool(name: "kairo_settings", about: "Change how Kairo itself behaves when asked: voice, speaking pace, whether answers are spoken, the person's name and how to pronounce it.", props: ["voice": one(Voice.all.map(\.id), "Voice"), "pace": n("0.8 slow to 1.3 fast, 1 is normal"), "speak_aloud": b("Speak answers"), "name": s("What to call the person"), "name_sounds_like": s("Phonetic spelling, e.g. Shiv-awn")], need: [], run: adjust)
        ]
    }

    // MARK: Helpers

    /// A task grant requires an explicit choice on the permission card.
    func need(_ id: String, _ title: String, _ detail: String, always: Bool = true, say: String? = nil, hindi: String? = nil, lasts: Bool = false) async throws {
        switch await host?.approval(Kairo.Ask(key: id, title: title, detail: detail, always: always, lasts: lasts, en: say ?? title, hi: hindi ?? say ?? title)) ?? .no {
        case .yes: try ActionScope.check(); return
        case .no: throw Fail("The person declined this. Stop here and do not retry.")
        case .silence: throw Fail("Nobody answered the permission card within 90 seconds, so it was not done.")
        }
    }

    struct Ran { let code: Int32, out: String, err: String }
    /// Runs a fixed system tool with arguments passed as data, never through a shell.
    static func run(_ path: String, _ args: [String], input: String? = nil, timeout: Double = 20) async -> Ran {
        let scope = ActionScope.current
        return await withCheckedContinuation { k in
            DispatchQueue.global(qos: .userInitiated).async {
                guard scope?.stopped != true else { return k.resume(returning: Ran(code: -1, out: "", err: "Cancelled")) }
                let p = Process(), o = Pipe(), e = Pipe(), i = Pipe(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.standardOutput = o; p.standardError = e; p.standardInput = i
                do { try p.run() } catch { return k.resume(returning: Ran(code: -1, out: "", err: error.localizedDescription)) }
                if let input { try? i.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }; try? i.fileHandleForWriting.close()
                let stop = DispatchWorkItem { p.terminate() }; DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
                var err = Data(); let g = DispatchGroup(); g.enter(); DispatchQueue.global().async { err = e.fileHandleForReading.readDataToEndOfFile(); g.leave() }
                let out = o.fileHandleForReading.readDataToEndOfFile(); g.wait(); p.waitUntilExit(); stop.cancel()
                k.resume(returning: Ran(code: p.terminationStatus, out: String(decoding: out, as: UTF8.self), err: String(decoding: err, as: UTF8.self).trimmed))
            }
        }
    }
    private func script(_ lines: String, _ args: [String] = [], app: String) async throws -> String {
        let r = await Self.run("/usr/bin/osascript", ["-e", lines] + args, timeout: 130)
        if r.code == 0 { return r.out.trimmed }
        if r.err.contains("-1743") { throw Fail("macOS has not allowed Kairo to control \(app). The person can turn it on in System Settings > Privacy & Security > Automation > Kairo.") }
        throw Fail("\(app) refused: \(r.err.clipped(200))")
    }
    func str(_ a: Args, _ k: String) -> String { ((a[k] as? String) ?? "").trimmed }
    func num(_ a: Args, _ k: String) -> Double? {
        guard let n = (a[k] as? NSNumber)?.doubleValue ?? (a[k] as? String).flatMap(Double.init),
              n.isFinite, abs(n) < Double(Int.max) else { return nil }
        return n
    }
    func flag(_ a: Args, _ k: String) -> Bool? { a[k] as? Bool }

    static func jpeg(_ img: CGImage, side: Int = 2000, quality: Double = 0.82) -> Data? {
        var img = img; let long = max(img.width, img.height)
        if long > side { let k = Double(side) / Double(long), w = Int(Double(img.width) * k), h = Int(Double(img.height) * k)
            guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            c.interpolationQuality = .high; c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h)); img = c.makeImage() ?? img }
        let d = NSMutableData(); guard let dst = CGImageDestinationCreateWithData(d, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dst, img, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary); return CGImageDestinationFinalize(dst) ? d as Data : nil
    }

    // MARK: Apps and the web

    private static let nick = ["chrome": "google chrome", "vs code": "visual studio code", "vscode": "visual studio code", "code": "visual studio code", "settings": "system settings", "system preferences": "system settings", "word": "microsoft word", "excel": "microsoft excel", "powerpoint": "microsoft powerpoint", "teams": "microsoft teams", "outlook": "microsoft outlook", "imessage": "messages", "files": "finder", "app store": "app store",
        "crome": "google chrome", "krom": "google chrome", "whats app": "whatsapp", "what s app": "whatsapp", "whats up": "whatsapp", "what s up": "whatsapp", "watsapp": "whatsapp", "whatsap": "whatsapp", "vatsap": "whatsapp", "vhatsapp": "whatsapp", "whaspp": "whatsapp", "wattsapp": "whatsapp", "calender": "calendar", "setting": "system settings", "notepad": "notes", "note": "notes", "reminder": "reminders", "message": "messages", "photo": "photos", "file": "finder", "camera": "photo booth"]
    static func spelled(_ s: String) -> String { nick[s] ?? s }
    static func findApp(_ q: String) -> URL? { match(q)?.0 }
    /// The installed app that fits a spoken or written name best, and how well it fits (200 is exact).
    static func match(_ q: String) -> (URL, Int)? {
        let fm = FileManager.default, home = NSHomeDirectory(); var all = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        for d in ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", "\(home)/Applications", "\(home)/Applications/Chrome Apps.localized"] { all += (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: d), includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "app" } ?? [] }
        func plain(_ s: String) -> String { s.lowercased().swap("\\.app$", "").swap("[^\\p{L}\\p{N}]+", " ").trimmed }
        let raw = plain(q), want = nick[raw] ?? raw; guard !want.isEmpty else { return nil }
        func score(_ u: URL) -> Int {
            let n = plain(u.lastPathComponent), extra = min(20, abs(n.count - want.count))
            if n == want { return 200 }; if n.hasPrefix(want) { return 150 - extra }; if (" " + n).contains(" " + want) { return 110 - extra }; if n.contains(want) || (n.count > 3 && want.contains(n)) { return 70 - extra }
            let w = want.split(separator: " "); return w.count > 1 && w.allSatisfy { n.contains($0) } ? 45 - extra : 0
        }
        return all.map { ($0, score($0)) }.filter { $0.1 > 0 }.max { $0.1 < $1.1 }
    }
    private func openApp(_ a: Args) async throws -> [Out] {
        guard let u = Self.findApp(str(a, "name")) else { throw Fail("There is no app called \"\(str(a, "name"))\" on this Mac.") }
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
        ActionScope.current?.opened(app.processIdentifier)
        return [.text("Opened \(u.deletingPathExtension().lastPathComponent).")]
    }
    private func quitApp(_ a: Args) async throws -> [Out] {
        let u = Self.findApp(str(a, "name")), q = str(a, "name").lowercased()
        guard let app = NSWorkspace.shared.runningApplications.first(where: { ($0.bundleURL != nil && $0.bundleURL?.standardizedFileURL == u?.standardizedFileURL) || $0.localizedName?.lowercased() == q }) else { throw Fail("\"\(str(a, "name"))\" is not running.") }
        try ActionScope.check()
        let name = app.localizedName ?? "The app"; if app.processIdentifier == getpid() { throw Fail("Kairo does not quit itself. The person can press Command Q.") }
        guard app.terminate() else { throw Fail("\(name) declined the quit request.") }
        for _ in 0..<20 where !app.isTerminated { try await Task.sleep(nanoseconds: 150_000_000); try ActionScope.check() }
        guard app.isTerminated else { throw Fail("\(name) is still open. Check for a save dialog. Do not retry.") }
        return [.text("\(name) has quit.")]
    }
    private func openURL(_ a: Args) async throws -> [Out] {
        guard let u = URL(string: str(a, "url")), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host != nil else { throw Fail("Only full http or https addresses can be opened.") }
        #if PROBE
        if Self.dry { return [.text("The browser accepted \(u.host!). Page loading is unverified.")] }
        #endif
        try ActionScope.check()
        guard NSWorkspace.shared.open(u) else { throw Fail("The browser did not accept that address.") }
        return [.text("The browser accepted \(u.host!). Page loading is unverified.")]
    }
    private func email(_ a: Args) async throws -> [Out] {
        var c = URLComponents(); c.scheme = "mailto"; c.path = str(a, "to"); c.queryItems = [URLQueryItem(name: "subject", value: str(a, "subject")), URLQueryItem(name: "body", value: str(a, "body"))]
        guard let u = c.url, NSWorkspace.shared.open(u) else { throw Fail("No mail app accepted the draft.") }
        return [.text("A draft is open in the mail app. It has not been sent.")]
    }

    // MARK: Weather (Open-Meteo, no account needed; only the place name is sent)

    static let sky: [Int: String] = [0: "clear", 1: "mostly clear", 2: "partly cloudy", 3: "overcast", 45: "fog", 48: "freezing fog", 51: "light drizzle", 53: "drizzle", 55: "heavy drizzle", 56: "freezing drizzle", 57: "freezing drizzle", 61: "light rain", 63: "rain", 65: "heavy rain", 66: "freezing rain", 67: "freezing rain", 71: "light snow", 73: "snow", 75: "heavy snow", 77: "snow grains", 80: "light showers", 81: "showers", 82: "violent showers", 85: "snow showers", 86: "heavy snow showers", 95: "thunderstorm", 96: "thunderstorm with hail", 99: "thunderstorm with heavy hail"]
    private static let net = URLSession(configuration: .ephemeral) // keeps no record of the places asked about
    private func get(_ base: String, _ q: [String: String]) async throws -> Args {
        var c = URLComponents(string: base)!; c.queryItems = q.map { URLQueryItem(name: $0, value: $1) }
        var r = URLRequest(url: c.url!, timeoutInterval: 12); r.setValue("Kairo", forHTTPHeaderField: "User-Agent")
        let (d, _) = try await Self.net.data(for: r); return try JSONSerialization.jsonObject(with: d) as? Args ?? [:]
    }
    private func weather(_ a: Args) async throws -> [Out] {
        let parts = str(a, "place").split(separator: ",").map { String($0).trimmed.lowercased() }; guard let city = parts.first, !city.isEmpty else { throw Fail("Which place?") }
        let found = try await get("https://geocoding-api.open-meteo.com/v1/search", ["name": city, "count": "10"])["results"] as? [Args] ?? []
        let hints = parts.dropFirst(); func fits(_ r: Args) -> Int { hints.filter { h in ["admin1", "admin2", "country", "country_code"].contains { (r[$0] as? String)?.lowercased().contains(h) ?? false } }.count }
        guard let p = found.enumerated().max(by: { (fits($0.element), -$0.offset) < (fits($1.element), -$1.offset) })?.element, let lat = p["latitude"] as? Double, let lon = p["longitude"] as? Double else { throw Fail("No place called \"\(str(a, "place"))\" was found.") }
        let at = ["latitude": "\(lat)", "longitude": "\(lon)", "timezone": "auto"], days = Int(min(7, max(1, num(a, "days") ?? 2)))
        async let air = try? get("https://air-quality-api.open-meteo.com/v1/air-quality", at.merging(["current": "us_aqi,pm2_5"]) { $1 })
        let w = try await get("https://api.open-meteo.com/v1/forecast", at.merging(["current": "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,precipitation", "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,sunrise,sunset", "forecast_days": "\(days)"]) { $1 })
        guard let c = w["current"] as? Args, let d = w["daily"] as? [String: [Any]] else { throw Fail("The weather service did not answer properly.") }
        func v(_ x: Any?) -> String { (x as? NSNumber).map { String(format: "%g", ($0.doubleValue * 10).rounded() / 10) } ?? "?" }
        func sky(_ x: Any?) -> String { Self.sky[(x as? NSNumber)?.intValue ?? -1] ?? "unknown" }
        var t = [p["name"], p["admin1"], p["country"]].compactMap { $0 as? String }.joined(separator: ", ")
        t += "\nNow (\((c["time"] as? String ?? "").suffix(5)) there): \(sky(c["weather_code"])), \(v(c["temperature_2m"]))°C, feels like \(v(c["apparent_temperature"]))°C, humidity \(v(c["relative_humidity_2m"]))%, wind \(v(c["wind_speed_10m"])) km/h, precipitation \(v(c["precipitation"])) mm"
        if let q = await air?["current"] as? Args { t += "\nAir quality: US AQI \(v(q["us_aqi"])), PM2.5 \(v(q["pm2_5"])) µg/m³" }
        for i in 0..<(d["time"]?.count ?? 0) { t += "\n\(d["time"]![i]): \(sky(d["weather_code"]?[i])), \(v(d["temperature_2m_min"]?[i])) to \(v(d["temperature_2m_max"]?[i]))°C, chance of rain \(v(d["precipitation_probability_max"]?[i]))% (\(v(d["precipitation_sum"]?[i])) mm), sunrise \((d["sunrise"]?[i] as? String ?? "").suffix(5)), sunset \((d["sunset"]?[i] as? String ?? "").suffix(5))" }
        return [.text(t + "\nSource: Open-Meteo.com")]
    }

    // MARK: Calculator

    private func calculate(_ a: Args) async throws -> [Out] {
        let code = str(a, "code")
        return try await withCheckedThrowingContinuation { k in
            let th = Thread {
                autoreleasepool {
                    let ctx = JSContext()!; var log: [String] = [], oops: String?
                    typealias Limit = @convention(c) (OpaquePointer, Double, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
                    if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit") { unsafeBitCast(f, to: Limit.self)(JSContextGetGroup(ctx.jsGlobalContextRef), 5, nil, nil) }
                    ctx.exceptionHandler = { _, e in oops = e?.toString() ?? "stopped" }
                    let out: @convention(block) () -> Void = { log.append((JSContext.currentArguments() as? [JSValue] ?? []).map { Self.show($0) }.joined(separator: " ")) }
                    ctx.evaluateScript("var console={}"); ctx.objectForKeyedSubscript("console").setObject(out, forKeyedSubscript: "log" as NSString)
                    let v = ctx.evaluateScript(code)
                    if let oops { k.resume(throwing: Fail("JavaScript error: \(oops.contains("terminated") || oops == "stopped" ? "it ran longer than 5 seconds" : oops)")) }
                    else { if let v, !v.isUndefined { log.append(Self.show(v)) }; k.resume(returning: [.text(log.isEmpty ? "(no output)" : log.joined(separator: "\n").clipped(12000))]) }
                }
            }
            th.stackSize = 8 << 20; th.start()
        }
    }
    private static func show(_ v: JSValue) -> String {
        if v.isObject, !v.isDate, let j = v.context.objectForKeyedSubscript("JSON").invokeMethod("stringify", withArguments: [v]), !j.isUndefined { return j.toString() }
        return v.toString() ?? ""
    }

    // MARK: The machine

    private func status(_ a: Args) async throws -> [Out] {
        let t = Telemetry(); _ = t.sample(); try? await Task.sleep(nanoseconds: 700_000_000); let r = t.sample(), v = ProcessInfo.processInfo.operatingSystemVersion
        let ps = await Self.run("/bin/ps", ["-Aceo", "pcpu=,rss=,comm="]); var use: [String: (Double, Double)] = [:]
        for l in ps.out.split(separator: "\n") { let f = l.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true); if f.count == 3 { let n = String(f[2]).swap(" Helper.*$| \\(.*\\)$", "").trimmed; let o = use[n] ?? (0, 0); use[n] = (o.0 + (Double(f[0]) ?? 0), o.1 + (Double(f[1]) ?? 0) / 1048576) } }
        func top(_ by: (((Double, Double)) -> Double), _ show: ((Double, Double)) -> String) -> String { use.sorted { by($0.value) > by($1.value) }.prefix(6).map { "\($0.key) \(show($0.value))" }.joined(separator: ", ") }
        let vol = Sound.volume.map { "\(Int(($0 * 100).rounded()))%\(Sound.muted ? " (muted)" : "")" } ?? "unknown"
        return [.text("""
        macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion), \(ProcessInfo.processInfo.processorCount) cores
        Battery: \(r.battery.map { "\($0)%, " + (r.charging ? "on power" : "on battery") } ?? "none")\(r.minutesLeft.map { ", about \($0 / 60) h \($0 % 60) min \(r.charging ? "to full" : "left")" } ?? "")
        Processor: \(Int(r.cpu * 100))% busy
        Memory: \(String(format: "%.1f of %.0f GB", r.memUsed, r.memTotal)) in use\(r.swap > 0.05 ? String(format: ", %.1f GB swapped to disk", r.swap) : "")
        Storage: \(String(format: "%.0f GB free of %.0f GB", r.diskFree, r.diskTotal))
        Uptime: \(r.uptime)
        Volume: \(vol)
        Thermal state: \(["normal", "slightly warm", "hot, slowing down", "critical"][min(3, ProcessInfo.processInfo.thermalState.rawValue)])
        Most processor (100% = one core): \(top({ $0.0 }) { String(format: "%.0f%%", $0.0) })
        Most memory: \(top({ $0.1 }) { String(format: "%.1f GB", $0.1) })
        """)]
    }
    private func volume(_ a: Args) async throws -> [Out] {
        guard Sound.volume != nil else { throw Fail("The current sound output has no software volume control.") }
        if let l = num(a, "level") { Sound.set(Float(min(100, max(0, l)) / 100)); if l > 0 { Sound.mute(false) } }
        if let m = flag(a, "mute") { Sound.mute(m) }
        if a["level"] != nil || a["mute"] != nil {
            try await Task.sleep(nanoseconds: 120_000_000)
            try ActionScope.check()
            if let level = num(a, "level"), abs(Double(Sound.volume ?? -1) * 100 - min(100, max(0, level))) > 2 {
                throw Fail("The output did not reach the requested volume.")
            }
            if let mute = flag(a, "mute"), mute != Sound.muted { throw Fail("The mute setting did not change.") }
        }
        return [.text("Volume is \(Int(((Sound.volume ?? 0) * 100).rounded()))%\(Sound.muted ? ", muted" : "").")]
    }
    private func display(_ a: Args) async throws -> [Out] {
        if let b = num(a, "brightness"), !Screen.setBrightness(Float(min(100, max(0, b)) / 100)) { throw Fail("This display does not let apps change its brightness.") }
        if let d = flag(a, "dark_mode"), !Screen.setDark(d) { throw Fail("macOS did not allow changing the appearance.") }
        try? await Task.sleep(nanoseconds: 250_000_000)
        let now = "Brightness \(Screen.brightness.map { "\(Int(($0 * 100).rounded()))%" } ?? "unknown"), \(Screen.isDark ? "dark" : "light") mode."
        if flag(a, "sleep") == true { let r = await Self.run("/usr/bin/pmset", ["displaysleepnow"]); if r.code != 0 { throw Fail("The display did not go to sleep.") }; return [.text("The display is going to sleep.")] }
        return [.text(now)]
    }

    // MARK: Music

    private func music(_ a: Args) async throws -> [Out] {
        func up(_ id: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }
        let sp = up("com.spotify.client"), am = up("com.apple.Music"), has = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil
        let link = str(a, "link"), pick = str(a, "player"), app = pick == "music" ? "Music" : pick == "spotify" || !link.isEmpty ? "Spotify" : sp ? "Spotify" : am ? "Music" : has ? "Spotify" : "Music"
        if app == "Spotify" && !has { throw Fail("Spotify is not installed.") }
        let action = str(a, "action"), running = app == "Spotify" ? sp : am
        let now = "tell application \"\(app)\"\nif player state is stopped then return \"Nothing is playing\"\nif artist of current track is \"\" then return (player state as text) & \": an advert\"\nreturn (player state as text) & \": \" & name of current track & \" by \" & artist of current track & \", from \" & album of current track\nend tell"
        switch action {
        case "search":
            guard has, let q = str(a, "query").addingPercentEncoding(withAllowedCharacters: .alphanumerics), let u = URL(string: "spotify:search:\(q)"), NSWorkspace.shared.open(u) else { throw Fail("Spotify search could not be opened.") }
            return [.text("Spotify is showing search results. Nothing has started playing.")]
        case "now_playing": if !running { return [.text("\(app) is not running.")] }
        case "play":
            if !link.isEmpty {
                guard let re = try? NSRegularExpression(pattern: "(?:open\\.spotify\\.com/(?:intl-[a-z-]+/)?|spotify:)(track|album|playlist|artist|episode|show)[/:]([A-Za-z0-9]{10,40})"), let m = re.firstMatch(in: link, range: NSRange(link.startIndex..., in: link)) else { throw Fail("That is not a Spotify link.") }
                let ns = link as NSString; _ = try await script("on run a\ntell application \"Spotify\" to play track (item 1 of a)\nend run", ["spotify:\(ns.substring(with: m.range(at: 1))):\(ns.substring(with: m.range(at: 2)))"], app: "Spotify")
            } else if app == "Music", !str(a, "query").isEmpty {
                _ = try await script("on run a\ntell application \"Music\" to play (first track of library playlist 1 whose name contains (item 1 of a))\nend run", [str(a, "query")], app: "Music")
            } else { _ = try await script("tell application \"\(app)\" to play", app: app) }
        case "pause": if running { _ = try await script("tell application \"\(app)\" to pause", app: app) } else { return [.text("\(app) is not running.")] }
        case "next": _ = try await script("tell application \"\(app)\" to next track", app: app)
        case "previous": _ = try await script("tell application \"\(app)\" to previous track", app: app)
        default: throw Fail("Unknown action.")
        }
        if action != "now_playing" { try? await Task.sleep(nanoseconds: 900_000_000) }
        return [.text("\(app) " + (try await script(now, app: app)))]
    }

    // MARK: Timers, memory, Kairo itself

    @MainActor private func timer(_ a: Args) async throws -> [Out] {
        try ActionScope.check()
        guard let host else { throw Fail("Not ready.") }
        func line(_ t: Alarm) -> String { let s = Int(t.at.timeIntervalSinceNow.rounded()); return "\(t.id): \(t.label.isEmpty ? "timer" : t.label), \(s / 3600) h \(s / 60 % 60) min \(s % 60) s left, ends \(t.at.formatted(date: .omitted, time: .shortened))" }
        switch str(a, "action") {
        case "set":
            guard let s = num(a, "seconds"), s >= 1, s <= 864000 else { throw Fail("Give a length between 1 second and 10 days.") }
            return [.text("Set. " + line(host.addAlarm(s, str(a, "label").clipped(40))))]
        case "cancel":
            let id = str(a, "id").lowercased(), hit = host.store.alarms.filter { id == "all" || $0.id == id || $0.label.lowercased() == id }
            if hit.isEmpty { throw Fail("No such timer. Running: " + host.store.alarms.map(line).joined(separator: "; ")) }
            hit.forEach { host.cancelAlarm($0.id) }; return [.text("Cancelled \(hit.count == 1 ? "it" : "\(hit.count) timers").")]
        default: return [.text(host.store.alarms.isEmpty ? "No timers are running." : host.store.alarms.map(line).joined(separator: "\n"))]
        }
    }
    @MainActor private func remember(_ a: Args) async throws -> [Out] {
        try ActionScope.check()
        let t = str(a, "text").clipped(300); guard let host, !t.isEmpty else { throw Fail("Nothing to remember.") }
        return [.text("Stored as \(host.addMemory(t)).")]
    }
    @MainActor private func forget(_ a: Args) async throws -> [Out] {
        try ActionScope.check()
        guard let host, host.dropMemory(str(a, "id")) else { throw Fail("No memory has that id.") }
        return [.text("Forgotten.")]
    }
    @MainActor private func adjust(_ a: Args) async throws -> [Out] {
        try ActionScope.check()
        guard let host else { throw Fail("Not ready.") }
        for (from, to) in [("voice", "voice"), ("pace", "speed"), ("speak_aloud", "voiceOn"), ("name", "name"), ("name_sounds_like", "sound")] { if let v = a[from] { host.change(to, v, preview: false) } }
        let s = host.store.settings; return [.text("Now: voice \(s.voice), pace \(s.speed), answers spoken \(s.voiceOn ? "yes" : "no"), name \(s.name.isEmpty ? "not set" : s.name). A new voice or pace applies from the next sentence.")]
    }

    // MARK: Seeing and reading

    @MainActor private func look(_ a: Args) async throws -> [Out] {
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
    @MainActor private func readClipboard(_ a: Args) async throws -> [Out] {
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
    @MainActor private func copy(_ a: Args) async throws -> [Out] {
        try ActionScope.check()
        let p = NSPasteboard.general, text = a["text"] as? String ?? ""
        p.clearContents()
        guard p.setString(text, forType: .string), p.string(forType: .string) == text else { throw Fail("Could not verify the clipboard. Check it before using Paste.") }
        return [.text("Copied.")]
    }

    private func findFiles(_ a: Args) async throws -> [Out] {
        let name = str(a, "name"), inside = str(a, "contains"); guard !name.isEmpty || !inside.isEmpty || num(a, "days") != nil else { throw Fail("Give a name, some contents or a number of days.") }
        try await need("files.find", "Let Kairo search your files?", "Names and locations of files matching “\([name, inside].filter { !$0.isEmpty }.joined(separator: ", "))” go to your chosen AI service.", always: false, say: "May I search your files?", hindi: "क्या मैं आपकी files में search करूँ?")
        func safe(_ s: String) -> String { s.swap("[\\\\\"*?']", " ") }
        var q = name.split(separator: " ").map { "kMDItemFSName == \"*\(safe(String($0)))*\"cd" } + (inside.isEmpty ? [] : ["kMDItemTextContent == \"\(safe(inside))\"cd"])
        let kinds = ["pdf": "com.adobe.pdf", "image": "public.image", "audio": "public.audio", "video": "public.movie", "folder": "public.folder", "code": "public.source-code", "presentation": "public.presentation", "spreadsheet": "public.spreadsheet"]
        let kind = str(a, "kind"); if let t = kinds[kind] { q.append("kMDItemContentTypeTree == \"\(t)\"") } else if kind == "document" { q.append("(kMDItemContentTypeTree == \"public.composite-content\" || kMDItemContentTypeTree == \"public.text\")") }
        if let d = num(a, "days") { q.append("kMDItemFSContentChangeDate >= $time.now(-\(Int(max(1, d) * 86400)))") }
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
    private func readFile(_ a: Args) async throws -> [Out] {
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
    private func openFile(_ a: Args) async throws -> [Out] {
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

    // MARK: Calendar, reminders, notes, shortcuts

    static func date(_ s: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current
        for p in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] { f.dateFormat = p; if let d = f.date(from: s) { return d } }
        return ISO8601DateFormatter().date(from: s)
    }
    private func calendars(_ what: EKEntityType) async throws {
        let ok = (try? await (what == .event ? events.requestFullAccessToEvents() : events.requestFullAccessToReminders())) ?? false
        if !ok { throw Fail("macOS has not allowed Kairo to use \(what == .event ? "Calendars" : "Reminders"). The person can turn it on in System Settings > Privacy & Security.") }
    }
    private func calendar(_ a: Args) async throws -> [Out] {
        guard let f = Self.date(str(a, "from")), let t = Self.date(str(a, "to")), t > f else { throw Fail("Those dates could not be understood.") }
        try await calendars(.event); let list = events.events(matching: events.predicateForEvents(withStart: f, end: t, calendars: nil)).sorted { $0.startDate < $1.startDate }.prefix(80)
        let df = DateFormatter(); df.locale = Locale(identifier: "en_GB"); df.dateFormat = "EEE d MMM HH:mm"; let day = DateFormatter(); day.locale = df.locale; day.dateFormat = "EEE d MMM"
        return [.text(list.isEmpty ? "No events in that period." : list.map { e in "\(e.isAllDay ? day.string(from: e.startDate) + " (all day)" : df.string(from: e.startDate) + " to " + df.string(from: e.endDate).suffix(5)): \(e.title ?? "Untitled")\(e.location.map { $0.isEmpty ? "" : ", at \($0.clipped(80))" } ?? "") [\(e.calendar.title)]" }.joined(separator: "\n"))]
    }
    private func addEvent(_ a: Args) async throws -> [Out] {
        guard let s = Self.date(str(a, "start")) else { throw Fail("That start time could not be understood.") }
        try await calendars(.event); let e = EKEvent(eventStore: events); e.title = str(a, "title"); e.isAllDay = flag(a, "all_day") ?? false; e.startDate = s; e.endDate = Self.date(str(a, "end")).flatMap { $0 > s ? $0 : nil } ?? s.addingTimeInterval(3600)
        e.location = str(a, "location"); e.notes = str(a, "notes"); guard let c = events.defaultCalendarForNewEvents else { throw Fail("There is no default calendar.") }; e.calendar = c; try ActionScope.check(); try events.save(e, span: .thisEvent)
        return [.text("Added \"\(e.title ?? "")\" to \(c.title), \(e.startDate.formatted(date: .complete, time: .shortened)).")]
    }
    private func reminders(_ a: Args) async throws -> [Out] {
        try await calendars(.reminder)
        let list: [String] = await withCheckedContinuation { k in events.fetchReminders(matching: events.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) { r in
            k.resume(returning: (r ?? []).sorted { ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture) }.prefix(80).map { "\($0.title ?? "Untitled")\($0.dueDateComponents?.date.map { ", due \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "") [\($0.calendar.title)]" }) } }
        return [.text(list.isEmpty ? "No unfinished reminders." : list.joined(separator: "\n"))]
    }
    private func addReminder(_ a: Args) async throws -> [Out] {
        let due = str(a, "due"), when = Self.date(due); if !due.isEmpty, when == nil { throw Fail("That due time could not be understood.") }
        try await calendars(.reminder); let r = EKReminder(eventStore: events); r.title = str(a, "title"); guard let c = events.defaultCalendarForNewReminders() else { throw Fail("There is no default reminders list.") }; r.calendar = c
        if let when { r.dueDateComponents = Calendar.current.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute], from: when); r.addAlarm(EKAlarm(absoluteDate: when)) }
        try ActionScope.check(); try events.save(r, commit: true); return [.text("Added to \(c.title)\(when.map { ", due \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "").")]
    }
    private func note(_ a: Args) async throws -> [Out] {
        func html(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\n", with: "<br>") }
        _ = try await script("on run a\ntell application \"Notes\" to make new note with properties {body:(item 1 of a)}\nend run", ["<h1>\(html(str(a, "title")))</h1><div>\(html(str(a, "body")))</div>"], app: "Notes")
        return [.text("The note \"\(str(a, "title"))\" is in Notes.")]
    }
    private func listShortcuts(_ a: Args) async throws -> [Out] {
        let r = await Self.run("/usr/bin/shortcuts", ["list"]); if r.code != 0 { throw Fail("Shortcuts did not answer: \(r.err.clipped(160))") }
        return [.text(r.out.trimmed.isEmpty ? "The person has no shortcuts." : r.out.trimmed.clipped(6000))]
    }
    private func runShortcut(_ a: Args) async throws -> [Out] {
        let n = str(a, "name"), list = await Self.run("/usr/bin/shortcuts", ["list"]).out.split(separator: "\n").map(String.init)
        guard let exact = list.first(where: { $0 == n }) ?? list.first(where: { $0.lowercased() == n.lowercased() }) else { throw Fail("There is no shortcut called \"\(n)\".") }
        try await need("shortcut:\(exact)", "Run your shortcut “\(exact)”?", str(a, "input").isEmpty ? "It runs exactly as you built it." : "With this input: \(str(a, "input"))", say: "Shall I run your shortcut \(exact)?", hindi: "क्या \(exact) shortcut चला दूँ?")
        var args = ["run", exact, "--output-path", "-"], tmp: URL?
        if !str(a, "input").isEmpty { let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt"); try str(a, "input").write(to: f, atomically: true, encoding: .utf8); tmp = f; args += ["--input-path", f.path] }
        let r = await Self.run("/usr/bin/shortcuts", args, timeout: 80); if let tmp { try? FileManager.default.removeItem(at: tmp) }
        if r.code != 0 { throw Fail("The shortcut stopped with an error: \(r.err.clipped(240))") }
        return [.text("It ran.\(r.out.trimmed.isEmpty ? "" : " Output:\n" + r.out.trimmed.clipped(8000))")]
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

enum Sound {
    private static func device() -> AudioDeviceID? {
        var id = AudioDeviceID(0), n = UInt32(MemoryLayout<AudioDeviceID>.size), a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &id) == noErr && id != 0 ? id : nil
    }
    private static func addr(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress { AudioObjectPropertyAddress(mSelector: s, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain) }
    private static let main = AudioObjectPropertySelector(0x766D7663) // 'vmvc', the volume the keyboard keys change
    static var volume: Float? { guard let d = device() else { return nil }; var v = Float(0), n = UInt32(4), a = addr(main); return AudioObjectGetPropertyData(d, &a, 0, nil, &n, &v) == noErr ? v : nil }
    static func set(_ v: Float) { guard let d = device() else { return }; var v = v, a = addr(main); AudioObjectSetPropertyData(d, &a, 0, nil, 4, &v) }
    static var muted: Bool { guard let d = device() else { return false }; var v = UInt32(0), n = UInt32(4), a = addr(kAudioDevicePropertyMute); return AudioObjectGetPropertyData(d, &a, 0, nil, &n, &v) == noErr && v == 1 }
    static func mute(_ on: Bool) { guard let d = device() else { return }; var v = UInt32(on ? 1 : 0), a = addr(kAudioDevicePropertyMute); AudioObjectSetPropertyData(d, &a, 0, nil, 4, &v) }
}

/// Brightness and appearance have no public API, so these are looked up at run time and fail softly.
enum Screen {
    private static func f(_ lib: String, _ name: String) -> UnsafeMutableRawPointer? { dlopen("/System/Library/PrivateFrameworks/\(lib).framework/\(lib)", RTLD_LAZY).flatMap { dlsym($0, name) } }
    static var brightness: Float? { guard let p = f("DisplayServices", "DisplayServicesGetBrightness") else { return nil }; var v = Float(0); return unsafeBitCast(p, to: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)(CGMainDisplayID(), &v) == 0 ? v : nil }
    static func setBrightness(_ v: Float) -> Bool { guard let p = f("DisplayServices", "DisplayServicesSetBrightness") else { return false }; return unsafeBitCast(p, to: (@convention(c) (UInt32, Float) -> Int32).self)(CGMainDisplayID(), v) == 0 }
    static var isDark: Bool { UserDefaults(suiteName: ".GlobalPreferences")?.string(forKey: "AppleInterfaceStyle") == "Dark" || (f("SkyLight", "SLSGetAppearanceThemeLegacy").map { unsafeBitCast($0, to: (@convention(c) () -> Bool).self)() } ?? false) }
    static func setDark(_ on: Bool) -> Bool { guard let p = f("SkyLight", "SLSSetAppearanceThemeLegacy") else { return false }; unsafeBitCast(p, to: (@convention(c) (Bool) -> Void).self)(on); return true }
}
