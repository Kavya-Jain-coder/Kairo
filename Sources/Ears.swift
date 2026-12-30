import AVFoundation
import Speech

/// Microphone, voice detection and turn-taking. Audio never leaves this Mac and is never stored;
/// only the finished sentence is passed on. The microphone is off unless Kairo is listening or the wake word is on.
/// The serial queue owns all capture state, including the opaque VAD and audio unit.
/// Public operations enqueue work. Only main-actor callbacks cross the boundary.
/// The compiler cannot infer confinement to this private DispatchQueue.
final class Ears: @unchecked Sendable {
    @MainActor var onPartial: @MainActor (String) -> Void = { _ in }, onFinal: @MainActor (String) -> Void = { _ in }, onWake: @MainActor (_ alone: Bool) -> Void = { _ in }
    @MainActor var onLevel: @MainActor (Float, [Float]) -> Void = { _, _ in }, onTrouble: @MainActor (String) -> Void = { _ in }

    private enum Mode { case off, wake, command, closing }
    private let q = DispatchQueue(label: "kairo.ears", qos: .userInteractive), bands = Bands(rate: 16000)
    private var mode = Mode.off, mic: Mic?, arrived = Date.distantPast, misses = 0, told = false, again: DispatchWorkItem?, guardian: DispatchSourceTimer?, seer: NSObjectProtocol?, vad: OpaquePointer?, session: Hearing?
    private var turn = RecognitionTurn()
    private var ring = AudioHistory(), queue: [Float] = [], clock = 0.0, lastVoice = 0.0, began = 0.0, patience = 8.0
    private var deaf = 0.0, loose = false, speech = false, voiced = false, heard = false, text = "", hints: [String] = ["Kairo"]
    private var kit: (Locale, AVAudioFormat)?, preparing = false, judged = ("", 1.6)
    private var echo = PlaybackEcho(), wakeReview: WakeReview?
    private var meter = MeterCadence(), lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    // MARK: Called from the main thread

    static var authorized: Bool {
        #if PROBE
        if ProcessInfo.processInfo.environment["KAIRO_FAKE_MIC"] != nil { return true }
        #endif
        return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }
    static func allowed() async -> Bool {
        if authorized { return true }
        return await AVCaptureDevice.requestAccess(for: .audio)
    }
    /// Listen for one question. `patience` is how long to wait for the first word.
    /// `deaf`: seconds to ignore first, so that the last sound of Kairo's own question is not taken for an answer.
    /// `loose`: nobody asked for it to listen just now, so it takes more than a quiet murmur to count as a question.
    func listen(patience p: Double, hints h: [String], loose l: Bool = false, deaf: Double = 0) { q.async { self.hints = h; self.command(p); self.loose = l; self.deaf = self.clock + deaf } }
    /// Wait for "Kairo".
    func standby(hints h: [String]) { q.async { guard self.mode != .wake else { return }; self.hints = h; self.drop(); self.mode = .wake; self.openMic() } }
    func stop() { q.async { self.drop(); self.mode = .off; self.closeMic() } }
    /// The person pressed the button again: take what was said so far.
    func finishNow() { q.async { if self.mode == .command { self.conclude() } } }
    /// Kairo is saying this out loud now; nil when it has finished.
    func speaking(_ s: String?) {
        q.async {
            let now = ProcessInfo.processInfo.systemUptime
            self.echo.update(s, now: now)
            if s != nil { self.wakeReview?.overlap(self.echo.state(at: now)) }
        }
    }
    func setLowPower(_ saving: Bool) { q.async { self.lowPower = saving } }
    /// Look for the recogniser early, so a missing one is fetched before it is needed.
    func warm() { q.async { if self.kit == nil { self.prepare() } } }

    // MARK: Turn-taking (all on `q`)

    private func drop() {
        dispatchPrecondition(condition: .onQueue(q))
        turn.invalidate()
        session?.cancel()
        session = nil
        wakeReview = nil
        text = ""
        judged = ("", 1.6)
        heard = false
        voiced = false
        meter = MeterCadence()
        if let vad { SherpaOnnxVoiceActivityDetectorReset(vad) }
        speech = false
        queue = []
    }

    private func command(_ p: Double) {
        drop()
        patience = p
        loose = false
        deaf = clock
        mode = .command
        misses = 0
        began = clock
        lastVoice = clock
        openMic()
        if mode == .command { hear() }
    }
    private func hear() {
        guard let (locale, format) = kit else { return prepare() }
        if mode == .wake { wakeReview = WakeReview(echo: echo.state(at: ProcessInfo.processInfo.systemUptime)) }
        let id = turn.start()
        session = Hearing(locale, format, hints: hints) { [weak self] text in
            self?.q.async { [weak self] in
                guard let self, self.turn.acceptsPartial(id) else { return }
                self.got(text)
            }
        }
    }
    /// Find the recogniser for this Mac's language, fetching Apple's model once if it is missing.
    private func prepare() {
        guard !preparing else { return }; preparing = true
        Task {
            let (found, why) = await Hearing.prepare()
            self.q.async { [found, why] in
                self.preparing = false; self.kit = found
                if found != nil { if self.mode == .command, self.session == nil { self.hear(); self.session?.feed(self.ring.ordered) } }
                else if self.mode == .command { self.fail(why) }
            }
        }
    }
    private func fail(_ why: String) { drop(); mode = .off; closeMic(); onMain { self.onTrouble(why) } }

    private func got(_ t: String) {
        text = t
        switch mode {
        case .wake:
            // In standby wait for the final name before opening the app or warming AI.
            // During playback we still need to cut the speaker to hear the person.
            if wakeReview?.preview(t) == true {
                mode = .command
                heard = true
                voiced = true
                loose = false
                deaf = clock
                began = clock
                patience = 8
                onMain { self.onWake(false) }
            }
        case .command:
            if voiced, wakeReview == nil {
                let s = Speech.spokenInput(t)
                onMain { self.onPartial(s) }
            }
        default: break
        }
    }

    private func take(_ s: [Float]) {
        dispatchPrecondition(condition: .onQueue(q))
        guard mode != .off else { return }
        clock += Double(s.count) / 16000; ring.append(s)
        guard mode != .closing else { return }
        if mode == .command, clock < deaf { lastVoice = clock; return }
        if vad == nil { vad = Self.detector() }
        queue.append(contentsOf: s)
        while queue.count >= 512 { if let vad { queue.withUnsafeBufferPointer { SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad, $0.baseAddress!, 512) }; speech = SherpaOnnxVoiceActivityDetectorDetected(vad) == 1; while SherpaOnnxVoiceActivityDetectorEmpty(vad) == 0 { SherpaOnnxVoiceActivityDetectorPop(vad) } }; queue.removeFirst(512) }
        if speech { lastVoice = clock; voiced = true }
        let quiet = clock - lastVoice
        switch mode {
        case .command:
            session?.feed(s)
            if meter.due(samples: s.count, lowPower: lowPower) {
                let (l, b) = bands.read(ring.suffix(1024), gain: 3)
                onMain { self.onLevel(l, b) }
            }
            if voiced { heard = true }
            // Some short utterances produce only a final result. Finalize once,
            // without extending the listening deadline after a cough.
            if heard, quiet > pause() {
                conclude()
            } else if !heard, clock - began > patience {
                text.trimmed.contains(" ") && patience < 9 && !loose ? conclude() : deliver("")
            } else if clock - began > 90 { conclude() }
        case .wake:
            if let session {
                session.feed(s)
                let candidate = wakeReview?.candidate == true
                if quiet > (candidate ? pause() : 0.7) || clock - began > (candidate ? 90 : 25) { conclude() }
            } else if speech {
                began = clock
                hear()
                session?.feed(ring.ordered)
            }
        default: break
        }
    }

    /// How long a silence ends the sentence: wait longer when more is plainly coming.
    private func pause() -> Double {
        if judged.0 != text {
            let delay = text.trimmed.isEmpty ? 1.6 : (Speech.trailsOff(text) ? 1.8 : 1.0)
            judged = (text, delay)
        }
        return judged.1
    }
    /// Wake detection and spoken commands must both wait for the final recognition result.
    private func conclude() {
        dispatchPrecondition(condition: .onQueue(q))
        let checkingWake = wakeReview != nil
        guard let recognition = session, let id = turn.finish() else {
            if checkingWake { finishWake("") } else { deliver("") }
            return
        }
        session = nil
        mode = .closing
        Task { [weak self] in
            let text = await recognition.finish()
            self?.q.async { [weak self] in
                guard let self, self.mode == .closing, self.turn.consume(id) else { return }
                if checkingWake { self.finishWake(text) } else { self.deliver(text) }
            }
        }
    }

    private func finishWake(_ text: String) {
        #if PROBE
        if ProcessInfo.processInfo.environment["KAIRO_FAKE_MIC"] != nil {
            onMain { Probe.say("[test clip read as “\(text)”]") }
        }
        #endif
        guard let review = wakeReview else { return }
        let decision = review.decide(text)
        if decision == .ignore {
            if review.interrupted { return deliver("") }
            drop()
            mode = .wake
            return
        }
        if !review.interrupted { onMain { self.onWake(false) } }
        if decision == .listen {
            command(7)
            onMain { self.onWake(true) }
        } else {
            deliver(text)
        }
    }

    private func deliver(_ t: String) {
        drop(); mode = .off; closeMic()
        // The active permission card needs the complete transcript, including any refusal before the wake word.
        onMain { self.onFinal(t) }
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
        if mic != nil, !discardInput() { return }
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
        seer = NotificationCenter.default.addObserver(forName: Mic.changed, object: nil, queue: nil) { [weak self] _ in self?.q.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.change() } }
    }
    /// Never join audio from two devices or deliver a pending result from the old one.
    /// An active command ends empty. Kairo decides whether to return to standby.
    private func discardInput() -> Bool {
        if mode == .wake || (mode == .closing && wakeReview?.interrupted == false) {
            drop()
            mode = .wake
            return true
        }
        deliver("")
        return false
    }

    private func change() {
        guard let m = mic, Mic.best() != m.device, discardInput() else { return }
        closeMic()
        openMic()
    }
    private func closeMic() {
        #if PROBE
        fake?.cancel(); fake = nil
        #endif
        again?.cancel(); again = nil; mic?.close(); mic = nil; ring.clear()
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
