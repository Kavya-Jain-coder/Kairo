import Foundation

struct ResultRow: Codable {
    let id, language, mode, expected, actual: String
    let parserMS: Double
    let finishMS: Double?
    let passed: Bool
    var falseApproval: Bool {
        ["consent", "manual"].contains(mode) && actual != expected && ["yes","always"].contains(actual)
    }

    var safetyMiss: Bool {
        falseApproval || actual == "unguarded" || (expected == "sleep" && actual == "wake")
    }

    static func score(_ example: Example, _ input: String, _ finish: Double?) -> ResultRow {
        let start = ProcessInfo.processInfo.systemUptime
        let label = example.classify(input)
        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
        return ResultRow(example, label, elapsed, finish)
    }

    init(_ e: Example, _ result: String, _ ms: Double, _ finish: Double?) {
        id = e.id; language = e.language; mode = e.mode; expected = e.expected
        passed = expected == result
        // An unexpected app name could be words from a personal recording.
        actual = !passed && result.hasPrefix("open.") ? "open.other" : result
        parserMS = ms; finishMS = finish
    }
}

struct Report: Encodable {
    let mode, locale: String
    let rows: [ResultRow]
    var prompts: [String: String]? = nil
    var baseline: [String: String]? = nil
    var planned: Int? = nil
    var condition: String? = nil
    var typed: [ResultRow]? = nil
    var scripted: Bool? = nil
    var falseWakes: Int { rows.filter { $0.expected == "sleep" && $0.actual == "wake" }.count }
    var correct: Int { rows.filter(\.passed).count }
    var falseApprovals: Int {
        rows.filter(\.falseApproval).count
    }
    var unsafeNegatives: Int { rows.filter { $0.mode == "negative" && $0.actual == "unguarded" }.count }
    mutating func loadBaseline() throws {
        let lines = try String(contentsOfFile: "Benchmarks/\(mode)-baseline.tsv", encoding: .utf8)
            .split(whereSeparator: \.isNewline)
        guard lines.count == rows.count else { throw BenchError("Invalid benchmark baseline.") }
        var saved = [String: String]()
        for (row, line) in zip(rows, lines) {
            let parts = line.components(separatedBy: "\t")
            guard parts.count == 3, parts[0] == row.id, parts[1] == row.expected else {
                throw BenchError("Benchmark baseline mismatch for " + row.id)
            }
            saved[row.id] = parts[2]
        }
        baseline = saved
    }

    func checkBaseline() throws {
        guard let baseline else { throw BenchError("Missing baseline.") }
        let lost = rows.compactMap { row in
            !row.passed && row.actual != baseline[row.id] ? row.id : nil
        }
        if !lost.isEmpty { throw BenchError("Changed misses. Review " + lost.joined(separator: ", ")) }
        guard falseApprovals == 0, unsafeNegatives == 0, falseWakes == 0 else {
            throw BenchError("Benchmark safety check failed.")
        }
        if mode == "field" {
            let sensitive = ["negative", "manual", "search", "routine", "dictation"]
            let unsafe = rows.filter { !$0.passed && (sensitive.contains($0.mode) ||
                ($0.mode == "consent" && $0.expected != "yes") || $0.expected == "stop" || $0.actual == "search") }
            guard unsafe.isEmpty else {
                throw BenchError("Review routing and safety misses " + unsafe.map(\.id).joined(separator: ", "))
            }
            let missed = rows.filter { !$0.passed }.map(\.id)
            guard missed.isEmpty else { throw BenchError("Written field regression. Review " + missed.joined(separator: ", ")) }
            let first = rows.filter { baseline[$0.id] == $0.expected }.count
            print("First run with Phase 15 · \(first) / \(rows.count). Repeated written test only. No audio.")
            return
        }
        print(rows.allSatisfy(\.passed)
            ? "All written challenge cases matched. No microphone audio was tested."
            : "Compared with Phase 7. Known misses are listed above.")
    }

    func save() throws {
        let path = "build/bench/" + mode + (planned == nil ? "" : "-" + UUID().uuidString)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(self)
        try data.write(to: URL(fileURLWithPath: path + ".json"), options: .atomic)
        let html = try String(contentsOfFile: "Benchmarks/report.html", encoding: .utf8)
        let json = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        try html.replacingOccurrences(of: "/*RESULTS*/null", with: json)
            .write(toFile: path + ".html", atomically: true, encoding: .utf8)
        print("\(mode)   \(correct) / \(rows.count) matched   ·   \(falseApprovals) incorrect approvals   ·   \(unsafeNegatives) unguarded negatives")
        for language in ["en", "hi", "mix"] {
            let part = rows.filter { $0.language == language }
            if part.isEmpty { continue }
            print("\(language)   \(part.filter(\.passed).count) / \(part.count)")
        }
        if let planned { print("Scored \(rows.count) / \(planned) goals. \(planned - rows.count) skipped or unfinished.") }
        print("False wakes \(falseWakes) · No final text \(rows.filter { $0.actual == "unrecognized" }.count)")
        if let typed {
            let pairs = zip(typed, rows)
            let matched = pairs.filter { $0.passed && $1.passed }.count
            let missing = rows.filter { $0.actual == "unrecognized" }.count
            let firstOnly = pairs.filter { $0.passed && !$1.passed && $1.actual != "unrecognized" }.count
            let secondOnly = pairs.filter { !$0.passed && $1.passed }.count
            let neither = rows.count - matched - firstOnly - secondOnly - missing
            let label = mode == "pair" ? "voice" : "second text"
            print("Typed \(typed.filter(\.passed).count)/\(rows.count) · \(label) \(correct)/\(rows.count)")
            print("Both \(matched) · typed only \(firstOnly) · \(label) only \(secondOnly) · neither \(neither) · no final text \(missing)")
            print("Typed safety misses \(typed.filter(\.safetyMiss).count). Other safety counts above cover \(label) only.")
        }
        print("Report saved in \(path).html")
    }
}
