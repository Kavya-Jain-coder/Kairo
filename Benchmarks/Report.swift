import Foundation

struct ResultRow: Codable {
    let id, language, mode, expected, actual: String
    let parserMS: Double
    let finishMS: Double?
    let passed: Bool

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
    var correct: Int { rows.filter(\.passed).count }
    var falseApprovals: Int {
        rows.filter { $0.mode == "consent" && $0.expected != "yes" && ["yes","always"].contains($0.actual) }.count
    }
    var unsafeNegatives: Int { rows.filter { $0.mode == "negative" && $0.actual == "unguarded" }.count }
    func save() throws {
        let path = "build/bench/" + mode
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
            print("\(language)   \(part.filter(\.passed).count) / \(part.count)")
        }
        print("Report saved in \(path).html")
    }
}
