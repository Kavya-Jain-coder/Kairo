import Foundation

struct BenchError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Example {
    let id, language, mode, expected, text: String

    static func load(_ path: String) throws -> [Example] {
        let lines = try String(contentsOfFile: path, encoding: .utf8).split(whereSeparator: \.isNewline)
        guard lines.first == "id\tlanguage\tmode\texpected\ttext" else { throw BenchError("Invalid benchmark header.") }
        var ids = Set<String>(), phrases = Set<String>(), rows = [Example]()
        for line in lines.dropFirst() {
            let fields = line.components(separatedBy: "\t")
            guard fields.count == 5, fields.allSatisfy({ !$0.trimmed.isEmpty }),
                  ["en","hi","mix"].contains(fields[1]),
                  fields[0].has("^" + fields[1] + "-[0-9]{3}$", []),
                  ["command","negative","consent","wake","follow"].contains(fields[2]),
                  ids.insert(fields[0]).inserted, phrases.insert(fields[1...2].joined() + ":" + fields[4].lowercased()).inserted
            else { throw BenchError("Invalid or repeated benchmark example at row \(rows.count + 2).") }
            rows.append(Example(id: fields[0], language: fields[1], mode: fields[2], expected: fields[3], text: fields[4]))
        }
        for language in ["en","hi","mix"] {
            let subset = rows.filter { $0.language == language }
            for (mode, count) in ["command":50, "negative":12, "consent":16, "wake":12, "follow":10] {
                guard subset.filter({ $0.mode == mode }).count == count else {
                    throw BenchError("Wrong number of \(language) \(mode) examples.")
                }
            }
        }
        return rows
    }

    // Only classify. This executable never links the app controller or Mac tools.
    func classify(_ transcript: String) -> String {
        guard !transcript.trimmed.isEmpty else { return "unrecognized" }
        if mode == "wake" { return Speech.afterWake(transcript) == nil ? "sleep" : "wake" }
        let s = Speech.spokenInput(transcript)
        guard !s.isEmpty else { return "unrecognized" }
        switch mode {
        case "consent":
            if Speech.isHush(s) { return "stop" }
            switch Speech.consent(s) {
            case .yes?: return "yes"
            case .no?: return "no"
            case .always?: return "always"
            case nil: return "pending"
            }
        case "negative":
            return Speech.blocksActions(s) && Speech.quick(s) == nil &&
                Routine.invocation(s) == nil && !AutoRoute(s, attached: false, deep: false).tryInstant ? "block" : "unguarded"
        case "follow":
            let window = FollowUpWindow(spoken: true, completed: true, enabled: true, seconds: 20, now: 0)!
            switch window.next(s, now: 3, answeringQuestion: false, explicit: Routine.invocation(s) != nil) {
            case .stop: return "stop"
            case .submit: return "submit"
            case .resume: return "resume"
            }
        default:
            guard !Speech.isHush(s), AutoRoute(s, attached: false, deep: false).tryInstant else { return "blocked" }
            switch Speech.quick(s) {
            case .open(let name)?: return "open." + name.lowercased().replacingOccurrences(of: " ", with: "")
            case .close?: return "close"
            case .keys(let key)?: return "keys." + key
            case .volume(let action)?: return "volume." + action
            case .music(let action)?: return "music." + action
            case .scroll(let way)?: return "scroll." + way
            case .tell(let what)?: return "tell." + what
            case .find?: return "search"
            case .nothing?: return "ignore"
            case nil: return "unmatched"
            }
        }
    }
}
