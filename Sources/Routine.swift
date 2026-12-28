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

    static func invocation(_ text: String) -> String? {
        guard DictationIntent.parse(text) == nil, !Speech.blocksActions(text) else { return nil }
        let s = normalize(Speech.afterWake(text, first: true) ?? text)
        for start in ["run routine ", "start routine ", "routine chalao ", "रूटीन चलाओ "] where s.hasPrefix(start) {
            return String(s.dropFirst(start.count))
        }
        for end in [" routine chalao", " रूटीन चलाओ"] where s.hasSuffix(end) {
            return String(s.dropLast(end.count))
        }
        return nil
    }

    func plan() throws -> [Step] {
        guard (1...40).contains(name.count), name.has("^[\\p{L}\\p{N}][\\p{L}\\p{M}\\p{N} '-]*$"),
              !Speech.isNamed(name) else { throw Issue("Use a short name without the wake word, like Study time.") }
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
