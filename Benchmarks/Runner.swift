import Foundation
#if os(macOS)
import AVFoundation
#endif

@main
enum Runner {
    static func main() async {
        do { try await run() }
        catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(2)
        }
    }

    static func run() async throws {
        let args = Array(CommandLine.arguments.dropFirst())
        let mode = args.first ?? "text"
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let userAudio = root.appendingPathComponent("build/bench/recordings")
        if ["voice", "practice", "pair", "pair-text"].contains(mode) {
            try await Session.run(mode, options: Array(args.dropFirst()))
            return
        }
        let suite: Example.Suite
        switch mode {
        case "field": suite = .field
        case "challenge": suite = .challenge
        default: suite = .commands
        }
        let all = try Example.load(suite)
        var examples = all
        var locale = "none"
        var folder: URL?
        #if os(macOS)
        var kit: (Locale, AVAudioFormat)?
        #endif
        switch mode {
        case "text", "challenge", "field":
            guard args.count <= 1 else { throw BenchError("Unexpected text benchmark option.") }
        case "record", "recorded", "synthetic":
            #if os(macOS)
            if args.count > 2 { throw BenchError("Use one option after the mode.") }
            if mode == "record" {
                if args.count == 2 {
                    let filter = args[1]
                    examples = all.filter { $0.language == filter || $0.id == filter }
                    guard !examples.isEmpty else { throw BenchError("Unknown language or example ID.") }
                }
                try await Audio.record(examples, folder: userAudio)
                return
            }
            let source: URL
            if mode == "recorded" {
                guard args.count == 1 else { throw BenchError("Recorded samples belong in build/bench/recordings.") }
                source = userAudio
            } else {
                guard args.count == 2 else { throw BenchError("Supply the absolute path to the synthetic Examples folder.") }
                source = URL(fileURLWithPath: args[1])
            }
            folder = source
            examples = all.filter { FileManager.default.fileExists(atPath: source.appendingPathComponent($0.id + ".wav").path) }
            guard !examples.isEmpty else { throw BenchError("No matching WAV files. No score produced.") }
            if mode == "synthetic", examples.count != all.count { throw BenchError("Incomplete synthetic examples. Expected 300 WAV files.") }
            let (configuration, why) = await Hearing.prepare()
            guard let configuration else { throw BenchError(why) }
            guard configuration.1.sampleRate == 16000 else { throw BenchError("The installed speech model needs a different sample rate.") }
            kit = configuration
            locale = configuration.0.identifier
            print("Replaying \(examples.count) clips with Apple Speech (\(locale)). No Mac actions will be performed.")
            #else
            throw BenchError("Audio tests require macOS 26 or later.")
            #endif
        default: throw BenchError("Choose text, challenge, field, practice, voice, pair, pair-text, synthetic <folder>, record [en|hi|mix|id], or recorded.")
        }
        var results = [ResultRow]()
        for sample in examples {
            var input = sample.text
            var finish: Double?
            #if os(macOS)
            if let folder, let kit {
                let path = folder.appendingPathComponent(sample.id + ".wav")
                let audio = try await Audio.replay(path, kit: kit)
                input = audio.0
                finish = audio.1
            }
            #endif
            let row = ResultRow.score(sample, input, finish)
            results.append(row)
            if !row.passed { print("MISS \(sample.id)   \(sample.expected) → \(row.actual)") }
            if folder != nil && results.count % 10 == 0 { print("\(results.count) / \(examples.count)") }
        }
        var report = Report(mode: mode, locale: locale, rows: results)
        if mode == "challenge" || mode == "field" {
            report.prompts = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.text) })
            try report.loadBaseline()
        }
        try report.save()
        if report.baseline != nil {
            try report.checkBaseline()
            return
        }
        if results.allSatisfy({ $0.actual == "unrecognized" }) {
            throw BenchError("No speech was recognized. Check the speech assets and recordings.")
        }
        if mode == "text" && report.correct != all.count { exit(1) }
        if report.falseApprovals > 0 || report.unsafeNegatives > 0 { exit(1) }
    }
}
