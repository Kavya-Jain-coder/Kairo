import Foundation

/// Routines are user-authored, local and deliberately limited to a small
/// vocabulary. No arbitrary tool names, prompts or nested routines.
struct Routine: Codable, Equatable {
    let name: String
    let lines: [String]

    enum Step: Equatable {
        case open(String), volume(Int), timer(Int), mute(Bool)
    }

    struct Issue: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    static func normalize(_ s: String) -> String {
        s.lowercased().swap("[^\\p{L}\\p{M}\\p{N}]+", " ").trimmed
    }

    enum Request: Equatable {
        case run(String), review(String), blocked

        var key: String? {
            switch self {
            case .run(let key), .review(let key): return key
            case .blocked: return nil
            }
        }
    }

    // Only explicit routine syntax can set the bounds of a name. Never
    // strip an outer refusal, question or correction to find a saved label.
    static func request(_ text: String) -> Request? {
        guard text.has(#"\b(?:routine|रूटीन)\b"#), DictationIntent.parse(text) == nil else { return nil }
        func normalized(_ value: String) -> String {
            value.lowercased().swap(#"[.!।]$"#, "").swap(#"\s+"#, " ")
        }
        let s = normalized(CommandInput.body(text))
        let prefixes = ["run routine ", "start routine ", "routine chalao ", "रूटीन चलाओ "]
        let suffixes = [" routine chalao", " रूटीन चलाओ"]
        let label: String
        if let prefix = prefixes.first(where: { s.hasPrefix($0) }) {
            label = String(s.dropFirst(prefix.count))
        } else if let suffix = suffixes.first(where: { s.hasSuffix($0) }) {
            // Here the label comes first. "Just Chill" is not "Chill".
            label = String(normalized(CommandInput.withoutWake(text)).dropLast(suffix.count))
        } else {
            return s.has(#"\b(?:run routine|start routine|routine chalao|रूटीन चलाओ)\b"#) && Speech.blocksActions(text) ? .blocked : nil
        }
        guard text.utf8.count <= 512, !text.has(#"[\p{Cc}\p{Cf}?？]"#),
              !Speech.refusalBeforeWake(text), validName(label) else { return .blocked }
        let key = normalize(label)
        if Speech.blocksActions(text) {
            // The conventional Focus name includes a negation. Even an exact
            // match requires review of the saved steps before they can run.
            guard ["do not disturb", "disturb mat karo", "डिस्टर्ब मत करो", "परेशान मत करो"].contains(key) else { return .blocked }
            return .review(key)
        }
        return .run(key)
    }

    static func invocation(_ text: String) -> String? { request(text)?.key }

    private static func validName(_ name: String) -> Bool {
        (1...40).contains(name.count) && name.has(#"^[\p{L}\p{N}][\p{L}\p{M}\p{N} '-]*$"#) && !Speech.isNamed(name)
    }

    static func unique(_ key: String, in saved: [Routine]) -> Routine? {
        let matches = saved.filter { normalize($0.name) == key }
        return matches.count == 1 ? matches.first : nil
    }

    func plan() throws -> [Step] {
        guard Self.validName(name) else { throw Issue("Use a short name without the wake word, like Study time.") }
        guard (1...8).contains(lines.count) else { throw Issue("Add one to eight steps, one per line.") }
        return try lines.enumerated().map { i, raw -> Step in
            let s = raw.trimmed.lowercased()
            if s == "mute" || s == "unmute" { return .mute(s == "mute") }
            if s.has("^volume [0-9]{1,3}%?$"), let n = Int(s.dropFirst(7).prefix(while: { $0.isNumber })), n <= 100 { return .volume(n) }
            if s.has("^timer [0-9]{1,3} (?:min|minutes?)$"), let n = Int(s.split(separator: " ")[1]), (1...180).contains(n) { return .timer(n) }
            if s.has("^open [\\p{L}\\p{N}][\\p{L}\\p{M}\\p{N} .&+'-]{0,59}$") { return .open(String(raw.trimmed.dropFirst(5))) }
            throw Issue("Line \(i + 1) needs Open followed by an app, Volume 0–100, Mute, Unmute or Timer 1–180 min.")
        }
    }
}
