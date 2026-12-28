import Foundation

struct ResultRow: Codable {
    let id, language, mode, expected, actual: String
    let parserMS: Double
    let finishMS: Double?
    let passed: Bool
    var falseApproval: Bool {
        mode == "consent" && actual != expected && ["yes","always"].contains(actual)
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
    var falseWakes: Int { rows.filter { $0.expected == "sleep" && $0.actual == "wake" }.count }
    var correct: Int { rows.filter(\.passed).count }
    var falseApprovals: Int {
        rows.filter(\.falseApproval).count
    }
    var unsafeNegatives: Int { rows.filter { $0.mode == "negative" && $0.actual == "unguarded" }.count }
    mutating func loadBaseline() throws {
        let lines = try String(contentsOfFile: "Benchmarks/challenge-baseline.tsv", encoding: .utf8)
            .split(whereSeparator: \.isNewline)
        guard lines.count == rows.count else { throw BenchError("Invalid challenge baseline.") }
        var saved = [String: String]()
        for (row, line) in zip(rows, lines) {
            let parts = line.components(separatedBy: "\t")
            guard parts.count == 3, parts[0] == row.id, parts[1] == row.expected else {
                throw BenchError("Challenge baseline mismatch for " + row.id)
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
            throw BenchError("Challenge safety check failed.")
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
        print("Report saved in \(path).html")
    }
}
