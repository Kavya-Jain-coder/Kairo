import Foundation
import AVFoundation
import Speech

/// One stretch of speech being turned into text by Apple's on-device recogniser.
final class Hearing {
    private let feedIn: AsyncStream<AnalyzerInput>.Continuation, analyzer: SpeechAnalyzer, format: AVAudioFormat
    private var reader: Task<Bool, Never>!, starter: Task<Void, Never>!
    private let lock = NSLock(); private var settled = "", loose = ""
    private var text: String { lock.withLock { settled + loose } }

    init(_ locale: Locale, _ format: AVAudioFormat, hints: [String], onText: @escaping (String) -> Void) {
        let (stream, c) = AsyncStream<AnalyzerInput>.makeStream(); feedIn = c; self.format = format
        let t = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        let a = SpeechAnalyzer(modules: [t], options: .init(priority: .userInitiated, modelRetention: .processLifetime)); analyzer = a
        reader = Task { [weak self] in
            do { for try await r in t.results { guard let self else { return false }; let s = String(r.text.characters); self.lock.withLock { if r.isFinal { self.settled += s; self.loose = "" } else { self.loose = s } }; onText(self.text) }; return !Task.isCancelled } catch { return false }
        }
        starter = Task {
            let ctx = AnalysisContext(); ctx.contextualStrings[.general] = hints; try? await a.setContext(ctx)
            try? await a.start(inputSequence: stream)
        }
    }
    func feed(_ s: [Float]) {
        guard !s.isEmpty, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count)) else { return }; b.frameLength = b.frameCapacity
        if let p = b.int16ChannelData { for i in 0..<s.count { p[0][i] = Int16(max(-1, min(1, s[i])) * 32767) } } else if let p = b.floatChannelData { for i in 0..<s.count { p[0][i] = s[i] } }
        feedIn.yield(AnalyzerInput(buffer: b))
    }
    /// A timeout or provisional transcript cannot authorize an action.
    func finish() async -> String {
        feedIn.finish(); let (done, go) = AsyncStream<Bool>.makeStream()
        Task {
            await self.starter.value
            do {
                try await self.analyzer.finalizeAndFinishThroughEndOfInput()
                go.yield(await self.reader.value)
            } catch { go.yield(false) }
        }
        let limit = Task { try? await Task.sleep(nanoseconds: 1_800_000_000); if !Task.isCancelled { go.yield(false) } }
        defer { limit.cancel(); go.finish() }
        for await complete in done {
            guard complete else { cancel(); return "" }
            return lock.withLock { loose.isEmpty ? settled : "" }
        }
        return ""
    }
    func cancel() { feedIn.finish(); reader.cancel(); let a = analyzer; Task { await a.cancelAndFinishNow() } }

    /// Shared by the app and the separate offline voice benchmark.
    static func prepare() async -> ((Locale, AVAudioFormat)?, String) {
        var found: (Locale, AVAudioFormat)?, why = "This Mac has no speech recogniser for its language."
        var loc: Locale? // in India, the recogniser that follows Hindi and English mixed in one sentence
        for id in (Locale.current.region?.identifier == "IN" || Locale.preferredLanguages.contains { $0.hasPrefix("hi") } ? ["mul-IN", "hi-IN"] : []) + [Locale.current.identifier, "en-GB"] where loc == nil { loc = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)) }
        if SpeechTranscriber.isAvailable, let loc {
            let t = SpeechTranscriber(locale: loc, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
            do {
                if let r = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await r.downloadAndInstall() }
                if let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) { found = (loc, f) } else { why = "The speech recogniser is not available." }
            } catch { why = "The speech recogniser could not be downloaded. Check the connection and try again." }
        }
        return (found, why)
    }
}
