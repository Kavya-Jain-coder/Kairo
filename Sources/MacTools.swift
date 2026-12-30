import AppKit
import ApplicationServices
import EventKit
import ImageIO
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
    private(set) lazy var events = EKEventStore()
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
            Tool(name: "remember", about: "Only on explicit request, propose one short fact or preference for on-screen review. Never store secrets.", props: ["text": s("One self-contained sentence")], need: ["text"], run: remember),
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
        try await need("memory", "Save for manual AI chats?", t + "\nYour selected AI can receive this in future manual chats.", always: false)
        try ActionScope.check()
        return [.text("Stored as \(host.addMemory(t)).")]
    }
    @MainActor private func forget(_ a: Args) async throws -> [Out] {
        try ActionScope.check()
        let id = str(a, "id")
        guard let host, let entry = host.store.memory.first(where: { $0.id == id }) else { throw Fail("No memory has that id.") }
        try await need("memory", "Forget this AI chat memory?", entry.text, always: false)
        try ActionScope.check()
        guard host.dropMemory(id) else { throw Fail("This memory changed.") }
        return [.text("Forgotten.")]
    }
    @MainActor private func adjust(_ a: Args) async throws -> [Out] {
        try ActionScope.check()
        guard let host else { throw Fail("Not ready.") }
        for (from, to) in [("voice", "voice"), ("pace", "speed"), ("speak_aloud", "voiceOn"), ("name", "name"), ("name_sounds_like", "sound")] { if let v = a[from] { host.change(to, v, preview: false) } }
        let s = host.store.settings; return [.text("Now: voice \(s.voice), pace \(s.speed), answers spoken \(s.voiceOn ? "yes" : "no"), name \(s.name.isEmpty ? "not set" : s.name). A new voice or pace applies from the next sentence.")]
    }
}
