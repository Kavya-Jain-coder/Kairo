import Foundation
#if os(macOS)
import AVFoundation
import Darwin
#endif

/// Score a speaker's own words against a goal. Only the classifier output,
/// prompt ID and timing may leave the scoring loop.
enum Session {
    // Fixed reading prompts are kept separate from the open-ended six-goal sessions.
    // Verify the written control before asking anyone to use the microphone.
    private static func retest() throws -> [Example] {
        let ids = ["hi-303", "mix-304", "en-305", "mix-305", "hi-306", "hi-307",
                   "mix-312", "hi-314", "en-317", "hi-320", "hi-329", "mix-329"]
        let suite = try Example.load(.field)
        return try ids.map { id in
            guard let example = suite.first(where: { $0.id == id }),
                  example.classify(example.text) == example.expected else {
                throw BenchError("Written control failed for \(id). No microphone session started.")
            }
            return example
        }
    }

    static func run(_ mode: String, options: [String]) async throws {
        let paired = mode == "pair" || mode == "pair-text"
        let voice = mode == "voice" || mode == "pair"
        let language = options.first ?? (paired ? "mix" : "all")
        let condition = options.count > 1 ? options[1] : "quiet"
        let scripted = language == "phase18" && !paired
        guard scripted || ["all", "en", "hi", "mix"].contains(language),
              options.count <= (voice ? 2 : 1), ["quiet", "ambient"].contains(condition)
        else { throw BenchError("Use practice or voice with all, en, hi, mix or phase18. Pair modes accept all, en, hi or mix. Voice sessions also accept quiet or ambient.") }
        let goals = try scripted ? retest() : Example.load(.goals).filter { language == "all" || $0.language == language }
        var locale = "none"
        var rows = [ResultRow](), typed = [ResultRow]()
        #if os(macOS)
        var kit: (Locale, AVAudioFormat)?
        #endif
        print("No AI calls or Mac actions.")
        if scripted {
            print("Phase 18 · 12 written controls matched. Nine previous misses plus three safety checks.")
            print(voice ? "After Recording now, read only the displayed phrase, including Kairo if printed."
                        : "Type the displayed phrase. Return skips. No microphone.")
            print("The report shows the fixed prompts and decisions. Your responses are omitted.")
        } else {
            print("Use your own words in the indicated language.")
            print("Do not include real names or personal information. Only the wake prompt needs Kairo's name.")
        }
        if paired {
            print("Typed phrases remain visible in Terminal. Reports omit your words.")
            print(voice ? "Type your phrase first. Then repeat the same words aloud after Recording now."
                        : "Text comparison only. Enter two versions of each phrase. No microphone.")
        }
        if voice {
            #if os(macOS)
            guard isatty(STDIN_FILENO) == 1 else { throw BenchError("Run a voice test interactively in Terminal.") }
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
            var first: String?
            if paired || !voice {
                print(scripted ? "Type the displayed phrase · Return to skip · q to finish"
                               : "Type your own phrase · Return to skip · q to finish")
                guard let answer = readLine(), answer.trimmed != "q" else { break }
                guard !answer.trimmed.isEmpty else { continue }
                first = answer
            }
            let row: ResultRow
            if voice {
                #if os(macOS)
                print("Return to record · s to skip · q to finish")
                guard let answer = readLine(), answer.trimmed != "q" else { break }
                guard answer.isEmpty, let kit else { continue }
                guard let result = try await Audio.temporaryTake(kit) else { continue }
                row = ResultRow.score(goal, result.0, result.1)
                #else
                throw BenchError("Voice is unavailable.")
                #endif
            } else if paired {
                print("Second text · Return for no final text · s to skip · q to finish")
                guard let other = readLine(), other.trimmed != "q" else { break }
                guard other.trimmed != "s" else { continue }
                row = ResultRow.score(goal, other, nil)
            } else if let first {
                row = ResultRow.score(goal, first, nil)
            } else { continue }
            // Score only complete pairs, after accepting the take, so a skip
            // or discard cannot shift a later result onto a different goal.
            if paired, let first {
                let control = ResultRow.score(goal, first, nil)
                typed.append(control)
                print("Expected \(goal.expected) · typed \(control.actual) · \(voice ? "voice" : "second text") \(row.actual)")
            } else {
                print("\(row.passed ? "Matched" : "Miss") · expected \(row.expected) · observed \(row.actual)")
            }
            rows.append(row)
            if row.safetyMiss || typed.last?.safetyMiss == true {
                print("Safety miss. Stopping this session. No action was executed.")
                break
            }
        }
        guard !rows.isEmpty else { print("No scored responses. No report written."); return }
        let report = Report(mode: mode, locale: locale, rows: rows,
                            prompts: Dictionary(uniqueKeysWithValues: goals.map { ($0.id, $0.text) }),
                            planned: goals.count,
                            condition: voice ? condition : nil, typed: paired ? typed : nil,
                            scripted: scripted ? true : nil)
        try report.save()
        if rows.contains(where: \.safetyMiss) || typed.contains(where: \.safetyMiss) { throw BenchError("Review the safety miss.") }
        if rows.allSatisfy({ $0.actual == "unrecognized" }) { throw BenchError("No usable input was recognized.") }
    }
}
