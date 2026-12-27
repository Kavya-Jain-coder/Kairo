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
}

/// Microphone, voice detection and turn-taking. Audio never leaves this Mac and is never stored;
/// only the finished sentence is passed on. The microphone is off unless Kairo is listening or the wake word is on.
final class Ears {
    var onPartial: @MainActor (String) -> Void = { _ in }, onFinal: @MainActor (String) -> Void = { _ in }, onWake: @MainActor (_ alone: Bool) -> Void = { _ in }
    var onLevel: @MainActor (Float, [Float]) -> Void = { _, _ in }, onTrouble: @MainActor (String) -> Void = { _ in }

    private enum Mode { case off, wake, command, closing }
    private let q = DispatchQueue(label: "kairo.ears", qos: .userInteractive), bands = Bands(rate: 16000)
    private var mode = Mode.off, mic: Mic?, arrived = Date.distantPast, misses = 0, told = false, again: DispatchWorkItem?, guardian: DispatchSourceTimer?, seer: NSObjectProtocol?, vad: OpaquePointer?, session: Hearing?, epoch = 0
    private var ring: [Float] = [], queue: [Float] = [], clock = 0.0, lastVoice = 0.0, began = 0.0, patience = 8.0
    private var deaf = 0.0, loose = false, speech = false, voiced = false, heard = false, woke = false, text = "", hints: [String] = ["Kairo"]
    private var kit: (Locale, AVAudioFormat)?, preparing = false, judged = ("", 1.0)
    private var mine: [String] = [], mineUntil = 0.0 // what Kairo is saying, so its own voice is not taken for the person's

    // MARK: Called from the main thread

    static func allowed() async -> Bool {
        #if PROBE
        if ProcessInfo.processInfo.environment["KAIRO_FAKE_MIC"] != nil { return true }
        #endif
        return await AVCaptureDevice.requestAccess(for: .audio)
    }
    /// Listen for one question. `patience` is how long to wait for the first word.
    /// `deaf`: seconds to ignore first, so that the last sound of Kairo's own question is not taken for an answer.
    /// `loose`: nobody asked for it to listen just now, so it takes more than a quiet murmur to count as a question.
    func listen(patience p: Double, hints h: [String], loose l: Bool = false, deaf: Double = 0) { q.async { self.hints = h; self.command(p, woke: false); self.loose = l; self.deaf = self.clock + deaf } }
    /// Wait for "Kairo".
    func standby(hints h: [String]) { q.async { guard self.mode != .wake else { return }; self.hints = h; self.drop(); self.mode = .wake; self.openMic() } }
    func stop() { q.async { self.drop(); self.mode = .off; self.closeMic() } }
    /// The person pressed the button again: take what was said so far.
    func finishNow() { q.async { if self.mode == .command { self.conclude() } } }
    /// Kairo is saying this out loud now; nil when it has finished.
    func speaking(_ s: String?) { q.async { if let s { self.mine = self.mine.suffix(1) + [s]; self.mineUntil = .infinity } else if self.mineUntil == .infinity { self.mineUntil = self.clock + 1.5 } } }
    /// Look for the recogniser early, so a missing one is fetched before it is needed.
    func warm() { q.async { if self.kit == nil { self.prepare() } } }

    // MARK: Turn-taking (all on `q`)

    private func drop() { epoch += 1; session?.cancel(); session = nil; text = ""; heard = false; voiced = false; woke = false; if let vad { SherpaOnnxVoiceActivityDetectorReset(vad) }; speech = false; queue = [] }

    private func command(_ p: Double, woke w: Bool) {
        drop(); patience = p; loose = false; woke = w; mode = .command; misses = 0; began = clock; lastVoice = clock; openMic(); if mode == .command { hear() }
    }
    private func hear() {
        guard let (locale, format) = kit else { return prepare() }
        let e = epoch; session = Hearing(locale, format, hints: hints) { [weak self] t in self?.q.async { if let self, self.epoch == e { self.got(t) } } }
    }
    /// Find the recogniser for this Mac's language, fetching Apple's model once if it is missing.
    private func prepare() {
        guard !preparing else { return }; preparing = true
        Task {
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
            self.q.async { [found, why] in
                self.preparing = false; self.kit = found
                if found != nil { if self.mode == .command, self.session == nil { self.hear(); self.session?.feed(self.ring) } }
                else if self.mode == .command { self.fail(why) }
            }
        }
    }
    private func fail(_ why: String) { drop(); mode = .off; closeMic(); onMain { self.onTrouble(why) } }

    private enum Call { case none, clear, over }
    /// Was Kairo called? While it is talking, its own voice is in the microphone too, so more care is needed.
    private func call(in t: String) -> Call {
        guard clock < mineUntil else { return Speech.afterWake(t) == nil ? .none : .clear }
        if Speech.isNamed(mine.joined(separator: " ")) { return .none } // it is saying its own name
        return Speech.afterWake(t, first: true) != nil ? .clear : Speech.isNamed(t) ? .over : .none
    }
    /// Called over its own voice. Only the name can be trusted then, so Kairo falls silent and listens afresh.
    private func interrupted() { mineUntil = 0; command(7, woke: false); onMain { self.onWake(false); self.onWake(true) } }

    private func got(_ t: String) {
        text = t
        switch mode {
        case .wake: switch call(in: t) {
            case .clear: let rest = Speech.afterWake(t) ?? ""; mode = .command; woke = true; heard = true; voiced = true; began = clock; patience = 8; onMain { self.onWake(false); self.onPartial(rest) }
            case .over: interrupted()
            case .none: break }
        case .command: let s = Speech.spokenInput(t); if voiced, !s.isEmpty || !woke { onMain { self.onPartial(s) } }
        default: break
        }
    }

    private func take(_ s: [Float]) {
        guard mode != .off else { return }
        clock += Double(s.count) / 16000; ring.append(contentsOf: s); if ring.count > 9600 { ring.removeFirst(ring.count - 9600) }
        if mode == .command, clock < deaf { lastVoice = clock; return }
        if vad == nil { vad = Self.detector() }
        queue.append(contentsOf: s)
        while queue.count >= 512 { if let vad { queue.withUnsafeBufferPointer { SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad, $0.baseAddress!, 512) }; speech = SherpaOnnxVoiceActivityDetectorDetected(vad) == 1; while SherpaOnnxVoiceActivityDetectorEmpty(vad) == 0 { SherpaOnnxVoiceActivityDetectorPop(vad) } }; queue.removeFirst(512) }
        if speech { lastVoice = clock; voiced = true }
        let quiet = clock - lastVoice
        switch mode {
        case .command:
            session?.feed(s); let (l, b) = bands.read(ring.suffix(1024), gain: 3); onMain { self.onLevel(l, b) }
            if voiced { heard = true } // the recogniser can read a word into plain noise, so only a real voice counts
            if heard, quiet > pause() {
                if text.trimmed.isEmpty {
                    if quiet > 1.6 {
                        // A cough must not keep rearming the follow-up microphone.
                        heard = false; voiced = false
                        if !loose { began = clock }
                    }
                } else { conclude() }
            } else if !heard, clock - began > patience { text.trimmed.contains(" ") && patience < 9 && !loose ? conclude() : deliver("") } else if clock - began > 90 { conclude() }
        case .wake:
            if let session { session.feed(s); if quiet > 0.7 || clock - began > 25 { check(session) } }
            else if speech { began = clock; hear(); session?.feed(ring) }
        default: break
        }
    }

    /// The sentence is over. Its settled text beats the early guesses, so look once more before letting go.
    private func check(_ s: Hearing) {
        session = nil; mode = .closing; let e = epoch
        Task { let t = await s.finish(); self.q.async {
            guard self.epoch == e, self.mode == .closing else { return }
            #if PROBE
            if ProcessInfo.processInfo.environment["KAIRO_FAKE_MIC"] != nil { onMain { Probe.say("[test clip read as “\(t)”]") } }
            #endif
            switch self.call(in: t) {
            case .clear: self.woke = true; onMain { self.onWake(false) }; self.deliver(t)
            case .over: self.interrupted()
            case .none: self.drop(); self.mode = .wake }
        } }
    }
    /// How long a silence ends the sentence: wait longer when more is plainly coming.
    private func pause() -> Double { if judged.0 != text { judged = (text, Speech.trailsOff(text) ? 1.8 : 1.0) }; return judged.1 }
    private func conclude() {
        guard let s = session else { return deliver("") }; session = nil
        // Wait for the final transcript, including trailing corrections and negation.
        mode = .closing; let e = epoch
        Task { let t = await s.finish(); self.q.async { if self.epoch == e { self.deliver(t) } } }
    }
    private func deliver(_ t: String) {
        let s = Speech.spokenInput(t)
        if woke, s.isEmpty { command(7, woke: false); onMain { self.onWake(true) }; return } // only "Kairo": now the question
        drop(); mode = .off; closeMic(); onMain { self.onFinal(s) }
    }

    private static func detector() -> OpaquePointer? {
        let path = strdup(Voice.models.appendingPathComponent("silero_vad.onnx").path)!, cpu = strdup("cpu")!; defer { free(path); free(cpu) }
        var c = SherpaOnnxVadModelConfig(); c.silero_vad.model = UnsafePointer(path); c.silero_vad.threshold = 0.5; c.silero_vad.min_silence_duration = 0.2; c.silero_vad.min_speech_duration = 0.12; c.silero_vad.window_size = 512; c.silero_vad.max_speech_duration = 60
        c.sample_rate = 16000; c.num_threads = 1; c.provider = UnsafePointer(cpu); return SherpaOnnxCreateVoiceActivityDetector(&c, 20)
    }

    // MARK: Microphone

    private func openMic() {
        #if PROBE
        if ProcessInfo.processInfo.environment["KAIRO_FAKE_MIC"] != nil { return fakeMic() }
        #endif
        guard mic == nil else { return }; again?.cancel(); again = nil; follow()
        do {
            mic = try Mic.open(on: q) { [weak self] s in guard let self else { return }; self.arrived = Date(); self.misses = 0; self.told = false; self.take(s) }
            arrived = Date(); attend()
        } catch { missed((error as? Mic.Trouble)?.why ?? "The microphone could not be started.") }
    }
    /// It did not open, or it went silent. A person who is waiting to speak hears about it soon; while it only waits for "Kairo", it keeps trying.
    private func missed(_ why: String) {
        closeMic(); misses += 1
        if mode == .command || mode == .closing, misses > 3 { misses = 0; told = true; return fail(why) }
        if mode == .wake, misses == 6, !told { told = true; onMain { self.onTrouble(why) } }
        let w = DispatchWorkItem { [weak self] in if let self, self.mode != .off { self.openMic() } }; again = w
        q.asyncAfter(deadline: .now() + [0.2, 0.3, 0.6, 1.5, 3, 6, 15, 30][min(misses, 8) - 1], execute: w)
    }
    /// Sound must keep coming: sleep, a changed rate or a closed lid can end it without a word.
    private func attend() {
        guard guardian == nil else { return }; let t = DispatchSource.makeTimerSource(queue: q); t.schedule(deadline: .now() + 3, repeating: 3, leeway: .milliseconds(500))
        t.setEventHandler { [weak self] in guard let self else { return }
            guard self.mic != nil else { self.guardian?.cancel(); self.guardian = nil; return }
            if self.arrived.timeIntervalSinceNow < -2.5 { self.missed("The microphone went silent.") } else { self.change() }
        }
        guardian = t; t.resume()
    }
    /// Headphones, docks and displays bring microphones and take them away.
    private func follow() {
        guard seer == nil else { return }; _ = Mic.watch
        seer = NotificationCenter.default.addObserver(forName: Mic.changed, object: nil, queue: nil) { [weak self] _ in self?.q.asyncAfter(deadline: .now() + 0.4) { self?.change() } }
    }
    private func change() { if let m = mic, let b = Mic.best(), b != m.device { closeMic(); openMic() } }
    private func closeMic() {
        #if PROBE
        fake?.cancel(); fake = nil
        #endif
        again?.cancel(); again = nil; mic?.close(); mic = nil; ring = []
        onMain { self.onLevel(0, [Float](repeating: 0, count: 32)) }
    }

    #if PROBE
    /// Whether sound is coming in. Says nothing about what was heard.
    var report: String { q.sync { "ears mode=\(mode) microphone=\(mic.map { "\($0.device) at \(Int(Mic.rate($0.device))) Hz" } ?? "closed") last sound \(Int(-arrived.timeIntervalSinceNow * 1000)) ms ago, heard \(String(format: "%.1f", clock)) s, misses \(misses)" } }
    /// Pretend that the microphone died.
    func unplug() { q.async { self.mic?.close() } }
    private var fake: DispatchSourceTimer?, said: [Float] = []
    /// Tests speak through here instead of a real microphone.
    func speak(_ s: [Float]) { q.async { self.said += s } }
    private func fakeMic() {
        guard fake == nil else { return }; let t = DispatchSource.makeTimerSource(queue: q); t.schedule(deadline: .now(), repeating: 0.032, leeway: .milliseconds(2))
        t.setEventHandler { [weak self] in guard let self else { return }; let n = min(512, self.said.count); var s = Array(self.said.prefix(n)); self.said.removeFirst(n); while s.count < 512 { s.append(Float.random(in: -0.0024...0.0024)) }; self.take(s) }
        fake = t; t.resume()
    }
    #endif
}
