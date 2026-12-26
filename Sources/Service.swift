import Foundation

/// Where the thinking is done. Jarvis can think with the Claude plan of whoever is signed in to Claude Code on this Mac,
/// or with any service the person has a key for: Anthropic's own API, or anything that speaks the widely copied
/// "chat completions" format (OpenAI, Google Gemini, Groq, OpenRouter, Mistral, DeepSeek, xAI, Together, Ollama on this Mac).
struct Service: Codable, Equatable {
    var id = "claude-code", wire = "cli", base = "", model = ""
    init() {}
    init(id: String, wire: String, base: String, model: String) { self.id = id; self.wire = wire; self.base = base; self.model = model }
    init(from d: Decoder) throws { // a missing or damaged key keeps its default
        let c = try d.container(keyedBy: CodingKeys.self)
        func get(_ k: CodingKeys, _ v: String) -> String { ((try? c.decodeIfPresent(String.self, forKey: k)) ?? nil) ?? v }
        id = get(.id, id); wire = get(.wire, wire); base = get(.base, base); model = get(.model, model)
        if !["cli", "anthropic", "openai"].contains(wire) || (wire != "cli" && (URL(string: base)?.host == nil || model.isEmpty)) { self = Service() }
    }

    struct Preset { let id, name, wire, base: String; let key: Bool; let keys: String }
    /// Every address here was checked to answer; none of the model names are guessed: they are fetched from the service with the person's key.
    static let presets: [Preset] = [
        Preset(id: "claude-code", name: "Claude, on your Claude plan (needs Claude Code)", wire: "cli", base: "", key: false, keys: ""),
        Preset(id: "anthropic", name: "Claude, with an Anthropic API key", wire: "anthropic", base: "https://api.anthropic.com/v1", key: true, keys: "platform.claude.com"),
        Preset(id: "openai", name: "OpenAI", wire: "openai", base: "https://api.openai.com/v1", key: true, keys: "platform.openai.com/api-keys"),
        Preset(id: "gemini", name: "Google Gemini", wire: "openai", base: "https://generativelanguage.googleapis.com/v1beta/openai", key: true, keys: "aistudio.google.com/apikey"),
        Preset(id: "groq", name: "Groq", wire: "openai", base: "https://api.groq.com/openai/v1", key: true, keys: "console.groq.com/keys"),
        Preset(id: "openrouter", name: "OpenRouter", wire: "openai", base: "https://openrouter.ai/api/v1", key: true, keys: "openrouter.ai/keys"),
        Preset(id: "mistral", name: "Mistral", wire: "openai", base: "https://api.mistral.ai/v1", key: true, keys: "console.mistral.ai"),
        Preset(id: "deepseek", name: "DeepSeek", wire: "openai", base: "https://api.deepseek.com/v1", key: true, keys: "platform.deepseek.com"),
        Preset(id: "xai", name: "xAI", wire: "openai", base: "https://api.x.ai/v1", key: true, keys: "console.x.ai"),
        Preset(id: "together", name: "Together", wire: "openai", base: "https://api.together.xyz/v1", key: true, keys: "api.together.ai"),
        Preset(id: "ollama", name: "Ollama, on this Mac (no key, nothing leaves the Mac)", wire: "openai", base: "http://localhost:11434/v1", key: false, keys: ""),
        Preset(id: "custom", name: "Another service (OpenAI-compatible address)", wire: "openai", base: "", key: true, keys: "")
    ]
    var preset: Preset { Self.presets.first { $0.id == id } ?? Self.presets[0] }
    /// "Claude Opus 5.6", or the model's own name with the service it comes from.
    var label: String { wire == "cli" ? Brain.modelName : model.swap("^models/", "") }
    var source: String { wire == "cli" ? "through Claude Code, on your own Claude plan" : id == "ollama" ? "from Ollama on this Mac" : "from \(id == "custom" ? (URL(string: base)?.host ?? "your service") : preset.name.swap(",.*$| \\(.*$", "")), with your own key" }
    /// How the model should introduce itself if asked.
    var who: String { wire == "cli" ? "Claude, made by Anthropic" : "the model “\(label)”, reached \(source.swap("your own key", "the person's own key").swap("your service", "their own service"))" }

    func request(_ path: String, key: String) -> URLRequest? {
        guard let u = URL(string: base.swap("/+$", "") + path) else { return nil }
        var r = URLRequest(url: u); r.setValue("application/json", forHTTPHeaderField: "content-type")
        if wire == "anthropic" { r.setValue(key, forHTTPHeaderField: "x-api-key"); r.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version") }
        else if !key.isEmpty { r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        return r
    }
    /// The models this key may use, asked from the service itself. Throws what the service said when the key or address is wrong.
    func models(key: String) async throws -> [String] {
        guard var r = request("/models" + (wire == "anthropic" ? "?limit=100" : ""), key: key) else { throw Remote.Failure("That address is not valid.") }
        r.timeoutInterval = 15
        let (d, resp) = try await URLSession.shared.data(for: r); let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw Remote.Failure(Remote.reason(d, code, self)) }
        let list = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["data"] as? [[String: Any]] ?? ((try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]]) ?? []
        return list.compactMap { $0["id"] as? String }.filter { !$0.has("embed|whisper|tts|dall-e|image|moderation|rerank|audio|realtime|transcribe|speech|guard|aqa") }
    }
}

/// The person's keys, in a file of their own that only their account can read. Never in settings, never in a log, never shown to a model.
enum Keys {
    private static let file = "keys.json"
    private static func all() -> [String: String] { (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: Store.dir.appendingPathComponent(file)))) ?? [:] }
    static func get(_ id: String) -> String {
        #if PROBE
        if let k = ProcessInfo.processInfo.environment["JARVIS_KEY"] { return k }
        #endif
        return all()[id] ?? ""
    }
    static func set(_ id: String, _ key: String) {
        var a = all(); a[id] = key.trimmed.isEmpty ? nil : key.trimmed; guard let d = try? JSONEncoder().encode(a) else { return }
        var u = Store.save(d, file); var v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v)
    }
}

/// What Jarvis needs from whatever does the thinking.
protocol Thinking: AnyObject {
    var on: @MainActor (Brain.Event, Int) -> Void { get set }
    func connect(_ mcp: URL)
    func warm()
    func think(deep on: Bool)
    func ask(_ text: String, turn: Int)
    func interrupt()
    func reset()
    func quit()
}
extension Brain: Thinking {}
