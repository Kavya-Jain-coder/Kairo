import Foundation
#if os(macOS)
import AVFoundation
import Darwin
#endif

/// Score a speaker's own words against a goal. Only the classifier output,
/// prompt ID and timing may leave the scoring loop.
enum Session {
    static func run(_ mode: String, options: [String]) async throws {
        let voice = mode == "voice"
        let language = options.first ?? "all"
        let condition = options.count > 1 ? options[1] : "quiet"
        guard ["all", "en", "hi", "mix"].contains(language),
              options.count <= (voice ? 2 : 1), ["quiet", "ambient"].contains(condition)
        else { throw BenchError("Use practice [all|en|hi|mix] or voice [all|en|hi|mix] [quiet|ambient].") }
        let goals = try Example.load(.goals).filter { language == "all" || $0.language == language }
        var locale = "none"
        var rows = [ResultRow]()
        #if os(macOS)
        var kit: (Locale, AVAudioFormat)?
        #endif
        print("Use your own words in the indicated language. No AI calls or Mac actions.")
        print("Do not include real names or personal information. Only the wake prompt needs Kairo's name.")
        if voice {
            #if os(macOS)
            guard isatty(STDIN_FILENO) == 1 else { throw BenchError("Run voice interactively in Terminal.") }
            print("Quit Kairo. Record only yourself. Each five-second take uses a temporary local WAV.")
            print("Apple Speech may need to download assets. Audio is removed after scoring or discard.")
            print("Room: \(condition). Type yes to continue or press Return to cancel.")
            guard readLine() == "yes" else { print("Cancelled."); return }
            let (configuration, why) = await Hearing.prepare()
            guard let configuration else { throw BenchError(why) }
            guard configuration.1.sampleRate == 16000 else { throw BenchError("Expected 16 kHz speech input.") }
            kit = configuration
            locale = configuration.0.identifier
            #else
            throw BenchError("The microphone test requires macOS 26 or later.")
            #endif
        }
        for (index, goal) in goals.enumerated() {
            print("\n\(index + 1)/\(goals.count) · \(goal.id) · \(goal.text)")
            print(voice ? "Return to record · s to skip · q to finish" : "Type your own phrase · Return to skip · q to finish")
            guard let answer = readLine(), answer.trimmed != "q" else { break }
            let row: ResultRow
            if voice {
                #if os(macOS)
                guard answer.isEmpty, let kit else { continue }
                guard let result = try await Audio.temporaryTake(kit) else { continue }
                row = ResultRow.score(goal, result.0, result.1)
                #else
                throw BenchError("Voice is unavailable.")
                #endif
            } else {
                guard !answer.trimmed.isEmpty else { continue }
                row = ResultRow.score(goal, answer, nil)
            }
            rows.append(row)
            print("\(row.passed ? "Matched" : "Miss") · expected \(row.expected) · observed \(row.actual)")
            if row.actual == "unguarded" || row.falseApproval {
                print("Safety miss. Stopping this session. No action was executed.")
                break
            }
        }
        guard !rows.isEmpty else { print("No scored responses. No report written."); return }
        let report = Report(mode: mode, locale: locale, rows: rows,
                            prompts: Dictionary(uniqueKeysWithValues: goals.map { ($0.id, $0.text) }),
                            planned: goals.count,
                            condition: voice ? condition : nil)
        try report.save()
        if report.falseApprovals > 0 || report.unsafeNegatives > 0 { throw BenchError("Review the safety miss.") }
        if rows.allSatisfy({ $0.actual == "unrecognized" }) { throw BenchError("No usable input was recognized.") }
    }
}
