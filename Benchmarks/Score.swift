import Foundation

struct BenchError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Example {
    let id, language, mode, expected, text: String
    var details: [String] = []

    enum Suite: String {
        case commands, challenge, goals, field
        var counts: [String: Int] {
            switch self {
            case .commands: return ["command":50, "negative":12, "consent":16, "wake":12, "follow":10]
            case .challenge: return ["command":12, "negative":5, "consent":5, "wake":4, "follow":4]
            case .field: return ["command":8, "negative":5, "consent":6, "manual":3, "wake":4,
                                 "follow":4, "search":5, "dictation":3, "routine":2]
            case .goals: return ["command":2, "negative":1, "consent":1, "wake":1, "follow":1]
            }
        }
    }

    static func load(_ suite: Suite) throws -> [Example] {
        let path = "Benchmarks/" + suite.rawValue + ".tsv"
        let lines = try String(contentsOfFile: path, encoding: .utf8).split(whereSeparator: \.isNewline)
        guard lines.first == "id\tlanguage\tmode\texpected\ttext" else { throw BenchError("Invalid benchmark header.") }
        var ids = Set<String>(), phrases = Set<String>(), rows = [Example]()
        for line in lines.dropFirst() {
            let fields = line.components(separatedBy: "\t")
            guard fields.count == 5, fields.allSatisfy({ !$0.trimmed.isEmpty }),
                  ["en","hi","mix"].contains(fields[1]),
                  fields[0].has("^" + fields[1] + "-[0-9]{3}$", []),
                  suite.counts[fields[2]] != nil,
                  ids.insert(fields[0]).inserted, phrases.insert(fields[1...2].joined() + ":" + fields[4].lowercased()).inserted
            else { throw BenchError("Invalid or repeated benchmark example at row \(rows.count + 2).") }
            let target = fields[3].components(separatedBy: "|")
            rows.append(Example(id: fields[0], language: fields[1], mode: fields[2],
                                expected: target[0], text: fields[4], details: Array(target.dropFirst())))
        }
        for language in ["en","hi","mix"] {
            let subset = rows.filter { $0.language == language }
            for (mode, count) in suite.counts {
                guard subset.filter({ $0.mode == mode }).count == count else {
                    throw BenchError("Wrong number of \(language) \(mode) examples.")
                }
            }
        }
        if suite != .commands {
            var original = try load(.commands)
            if suite == .field {
                original += try load(.challenge)
                original += try load(.goals)
            }
            func normalized(_ s: String) -> String { Routine.normalize(s.precomposedStringWithCanonicalMapping) }
            let old = Set(original.map { normalized($0.text) })
            let previousIDs = Set(original.map(\.id))
            guard rows.allSatisfy({ !previousIDs.contains($0.id) && !old.contains(normalized($0.text)) }),
                  Set(rows.map { normalized($0.text) }).count == rows.count else {
                throw BenchError("Repeated ID or phrase in the new suite.")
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
        case "search", "dictation", "routine":
            return classifyRoute(s)
        case "consent", "manual":
            switch PermissionReply.evaluate(transcript, manual: mode == "manual") {
            case .allowOnce: return "yes"
            case .deny: return "no"
            case .stop: return "stop"
            case .pending: return "pending"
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
