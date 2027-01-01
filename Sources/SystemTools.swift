import AppKit
import CoreAudio
import EventKit

extension MacTools {
    private func script(_ lines: String, _ args: [String] = [], app: String) async throws -> String {
        let r = await Self.run("/usr/bin/osascript", ["-e", lines] + args, timeout: 130)
        if r.code == 0 { return r.out.trimmed }
        if r.err.contains("-1743") { throw Fail("macOS has not allowed Kairo to control \(app). The person can turn it on in System Settings > Privacy & Security > Automation > Kairo.") }
        throw Fail("\(app) refused: \(r.err.clipped(200))")
    }

    // MARK: The machine

    func status(_ a: Args) async throws -> [Out] {
        let t = Telemetry(); _ = await t.sample(); try? await Task.sleep(nanoseconds: 700_000_000); let r = await t.sample(), v = ProcessInfo.processInfo.operatingSystemVersion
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
    func volume(_ a: Args) async throws -> [Out] {
        try ActionScope.check()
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
    func display(_ a: Args) async throws -> [Out] {
        if let b = num(a, "brightness"), !Screen.setBrightness(Float(min(100, max(0, b)) / 100)) { throw Fail("This display does not let apps change its brightness.") }
        if let d = flag(a, "dark_mode"), !Screen.setDark(d) { throw Fail("macOS did not allow changing the appearance.") }
        try? await Task.sleep(nanoseconds: 250_000_000)
        let now = "Brightness \(Screen.brightness.map { "\(Int(($0 * 100).rounded()))%" } ?? "unknown"), \(Screen.isDark ? "dark" : "light") mode."
        if flag(a, "sleep") == true { let r = await Self.run("/usr/bin/pmset", ["displaysleepnow"]); if r.code != 0 { throw Fail("The display did not go to sleep.") }; return [.text("The display is going to sleep.")] }
        return [.text(now)]
    }

    // MARK: Music

    func music(_ a: Args) async throws -> [Out] {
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
    func calendar(_ a: Args) async throws -> [Out] {
        guard let f = Self.date(str(a, "from")), let t = Self.date(str(a, "to")), t > f else { throw Fail("Those dates could not be understood.") }
        try await calendars(.event); let list = events.events(matching: events.predicateForEvents(withStart: f, end: t, calendars: nil)).sorted { $0.startDate < $1.startDate }.prefix(80)
        let df = DateFormatter(); df.locale = Locale(identifier: "en_GB"); df.dateFormat = "EEE d MMM HH:mm"; let day = DateFormatter(); day.locale = df.locale; day.dateFormat = "EEE d MMM"
        return [.text(list.isEmpty ? "No events in that period." : list.map { e in "\(e.isAllDay ? day.string(from: e.startDate) + " (all day)" : df.string(from: e.startDate) + " to " + df.string(from: e.endDate).suffix(5)): \(e.title ?? "Untitled")\(e.location.map { $0.isEmpty ? "" : ", at \($0.clipped(80))" } ?? "") [\(e.calendar.title)]" }.joined(separator: "\n"))]
    }
    func addEvent(_ a: Args) async throws -> [Out] {
        guard let s = Self.date(str(a, "start")) else { throw Fail("That start time could not be understood.") }
        try await calendars(.event); let e = EKEvent(eventStore: events); e.title = str(a, "title"); e.isAllDay = flag(a, "all_day") ?? false; e.startDate = s; e.endDate = Self.date(str(a, "end")).flatMap { $0 > s ? $0 : nil } ?? s.addingTimeInterval(3600)
        e.location = str(a, "location"); e.notes = str(a, "notes"); guard let c = events.defaultCalendarForNewEvents else { throw Fail("There is no default calendar.") }; e.calendar = c; try ActionScope.check(); try events.save(e, span: .thisEvent)
        return [.text("Added \"\(e.title ?? "")\" to \(c.title), \(e.startDate.formatted(date: .complete, time: .shortened)).")]
    }
    func reminders(_ a: Args) async throws -> [Out] {
        try await calendars(.reminder)
        let list: [String] = await withCheckedContinuation { k in events.fetchReminders(matching: events.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) { r in
            k.resume(returning: (r ?? []).sorted { ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture) }.prefix(80).map { "\($0.title ?? "Untitled")\($0.dueDateComponents?.date.map { ", due \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "") [\($0.calendar.title)]" }) } }
        return [.text(list.isEmpty ? "No unfinished reminders." : list.joined(separator: "\n"))]
    }
    func addReminder(_ a: Args) async throws -> [Out] {
        let due = str(a, "due"), when = Self.date(due); if !due.isEmpty, when == nil { throw Fail("That due time could not be understood.") }
        try await calendars(.reminder); let r = EKReminder(eventStore: events); r.title = str(a, "title"); guard let c = events.defaultCalendarForNewReminders() else { throw Fail("There is no default reminders list.") }; r.calendar = c
        if let when { r.dueDateComponents = Calendar.current.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute], from: when); r.addAlarm(EKAlarm(absoluteDate: when)) }
        try ActionScope.check(); try events.save(r, commit: true); return [.text("Added to \(c.title)\(when.map { ", due \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "").")]
    }
    func note(_ a: Args) async throws -> [Out] {
        func html(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\n", with: "<br>") }
        _ = try await script("on run a\ntell application \"Notes\" to make new note with properties {body:(item 1 of a)}\nend run", ["<h1>\(html(str(a, "title")))</h1><div>\(html(str(a, "body")))</div>"], app: "Notes")
        return [.text("The note \"\(str(a, "title"))\" is in Notes.")]
    }
    func listShortcuts(_ a: Args) async throws -> [Out] {
        let r = await Self.run("/usr/bin/shortcuts", ["list"]); if r.code != 0 { throw Fail("Shortcuts did not answer: \(r.err.clipped(160))") }
        return [.text(r.out.trimmed.isEmpty ? "The person has no shortcuts." : r.out.trimmed.clipped(6000))]
    }
    func runShortcut(_ a: Args) async throws -> [Out] {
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
