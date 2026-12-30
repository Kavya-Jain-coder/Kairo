import Foundation

struct Settings: Codable {
    var name = "", sound = "", voice = "george", speed = 1.0
    var voiceOn = true, deep = false, wake = false, follow = false, widget = true
    var welcomePending = true
    var showWindowOnLaunch = false
    func opensWindow(login: Bool, floating: Bool, welcome: Bool) -> Bool {
        !login && (!floating || welcome || showWindowOnLaunch)
    }
    var replyLanguage = ReplyLanguage.auto, briefReplies = false
    var followSeconds = FollowUpWindow.standard
    var routines: [Routine] = []
    var allowed: [String: String] = [:] // permission id -> what it lets Kairo do
    var service = Service() // who does the thinking
    var automatic = false
    var replyGuidance: String { replyLanguage.guidance(brief: briefReplies) }
    var canSwitch: Bool { service.id == "groq" && service.validEndpoint && !service.model.isEmpty }
    init() {}
    init(from d: Decoder) throws { // a missing or damaged key keeps its default
        let c = try d.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ v: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? v }
        name = get(.name, name); sound = get(.sound, sound); voice = get(.voice, voice); speed = get(.speed, speed)
        voiceOn = get(.voiceOn, voiceOn); deep = get(.deep, deep); wake = get(.wake, wake)
        // Pre-follow-up settings used true. An explicit invalid value should fail closed.
        follow = c.contains(.follow) ? get(.follow, false) : true
        allowed = get(.allowed, allowed); service = get(.service, service)
        replyLanguage = get(.replyLanguage, .auto)
        briefReplies = get(.briefReplies, false)
        let seconds = get(.followSeconds, followSeconds)
        if FollowUpWindow.durations.contains(seconds) { followSeconds = seconds }
        // Old versions stored device-wide permission for every file or clipboard.
        for key in ["files.read", "files.find", "clipboard"] { allowed[key] = nil }
        routines = get(.routines, [])
        automatic = get(.automatic, false) && canSwitch
        widget = get(.widget, widget)
        showWindowOnLaunch = get(.showWindowOnLaunch, false)
        // An existing settings file predates Quick start. Never opt it into wake listening.
        welcomePending = get(.welcomePending, false)
    }
}
struct Memory: Codable { var id: String, text: String, at: Date }
struct Alarm: Codable { var id: String, label: String, at: Date }

/// Everything Kairo keeps, as plain JSON that only this user account can read.
final class Store {
    static let shared = Store()
    static let dir: URL = {
        var base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Kairo")
        #if PROBE
        if let p = ProcessInfo.processInfo.environment["KAIRO_HOME"] { base = URL(fileURLWithPath: p) }
        #endif
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return base
    }()

    var settings: Settings { didSet { write(settings, "settings.json") } }
    var memory: [Memory] { didSet { write(memory, "memory.json") } }
    var alarms: [Alarm] { didSet { write(alarms, "timers.json") } }

    private init() {
        func read<T: Decodable>(_ name: String, _ fallback: T) -> T { (try? JSONDecoder().decode(T.self, from: Data(contentsOf: Self.dir.appendingPathComponent(name)))) ?? fallback }
        settings = read("settings.json", Settings()); memory = read("memory.json", []); alarms = read("timers.json", [])
    }
    private func write<T: Encodable>(_ v: T, _ name: String) {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; guard let d = try? e.encode(v) else { return }
        Self.save(d, name)
    }
    @discardableResult static func save(_ d: Data, _ name: String) -> URL {
        let u = dir.appendingPathComponent(name); try? d.write(to: u, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path); return u
    }
}

/// Hop to the main thread, where all UI and turn-taking state lives.
func onMain(_ f: @escaping @MainActor () -> Void) { DispatchQueue.main.async { MainActor.assumeIsolated(f) } }
