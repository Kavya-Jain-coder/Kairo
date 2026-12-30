import AVFoundation
import Accelerate

/// 32 log-spaced loudness bands for the particle core, from any stretch of sound.
final class Bands {
    private let n = 1024, fft = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!, window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 1024, isHalfWindow: false)
    private let edges: [Int]; private var held = [Float](repeating: 0, count: 32)
    init(rate: Double) { edges = (0...32).map { i in max(1, min(511, Int(80 * pow(7600.0 / 80, Double(i) / 32) / rate * 1024))) } }
    func read(_ s: ArraySlice<Float>, gain: Float = 1) -> (Float, [Float]) {
        var x = [Float](repeating: 0, count: n); for (i, v) in s.prefix(n).enumerated() { x[i] = v * gain }
        let level = min(1, vDSP.rootMeanSquare(x) * 5.5); x = vDSP.multiply(x, window)
        var re = [Float](repeating: 0, count: n / 2), im = re, mag = re
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var c = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            x.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &c, 1, vDSP_Length(n / 2)) }
            fft.forward(input: c, output: &c); vDSP_zvabs(&c, 1, &mag, 1, vDSP_Length(n / 2)) } }
        for b in 0..<32 { let lo = edges[b], hi = max(lo + 1, edges[b + 1]), m = mag[lo..<min(512, hi)].max() ?? 0, db = 20 * log10(m / 256 + 1e-6), v = min(1, max(0, (db + 58 + Float(b) * 0.35) / 50)); held[b] = max(v, held[b] * 0.78) }
        return (level, held)
    }
}

/// Kairo's voice: Kokoro, a neural voice that runs on this Mac. Text streams in, sentences are
/// synthesised one ahead of the other, and each is announced as it starts to sound.
/// All state lives on the main thread; only synthesis runs on `work`.
final class Voice {
    struct Persona { let id, name, note: String, sid, hindi: Int32 }
    static let all = [Persona(id: "george", name: "George", note: "British, warm", sid: 26, hindi: 33), Persona(id: "fable", name: "Fable", note: "British, storyteller", sid: 25, hindi: 34), Persona(id: "lewis", name: "Lewis", note: "British, deep", sid: 27, hindi: 34), Persona(id: "daniel", name: "Daniel", note: "British, crisp", sid: 24, hindi: 33), Persona(id: "emma", name: "Emma", note: "British, clear", sid: 21, hindi: 31)]
    enum Chime { case listen, heard, done, alarm, fail }

    var onChunk: @MainActor (String, Double) -> Void = { _, _ in }, onQuiet: @MainActor () -> Void = {}, onLevel: @MainActor (Float, [Float]) -> Void = { _, _ in }
    // Cancellation ends echo suppression without triggering a follow-up.
    var onStop: () -> Void = {}
    var onOutputFailure: @MainActor () -> Void = {}
    var persona = "george", speed = 1.0, name = "", sound = "", hindi = false // Hindi replies use a voice that was trained on Hindi

    private struct Clip { let text: String, samples: [Float] }
    private static let rate = 24000.0
    private let work = DispatchQueue(label: "kairo.voice", qos: .userInitiated), format = AVAudioFormat(standardFormatWithSampleRate: Voice.rate, channels: 1)!
    private let engine = AVAudioEngine(), player = AVAudioPlayerNode(), fx = AVAudioPlayerNode(), bands = Bands(rate: Voice.rate)
    private var tts: OpaquePointer?, tried = false                       // on `work`
    private var chunker = Chunker(), open = false, making = 0, letters = 0
    private var generation = VoiceGeneration()
    private var playback = PlaybackStart()
    private var clips: [Clip] = [], began = Date(), meter: Timer?, rest: DispatchWorkItem?, unload: DispatchWorkItem?, wired = false

    var sounding: Bool { !clips.isEmpty }
    var active: Bool { !clips.isEmpty || making > 0 || open }

    /// Seconds of speech ready or being made.
    private var ahead: Double { max(0, clips.reduce(0) { $0 + Double($1.samples.count) } / Self.rate - (clips.isEmpty ? 0 : Date().timeIntervalSince(began))) + Double(letters) / 15 }

    // MARK: Speaking

    func preload() {
        work.async { self.load() }
        // A follow-up can time out with no synthesis and no later settle().
        scheduleUnload()
    }
    func prepareForLaunch() {
        guard !active else { return }
        preload()
        _ = wake()
        doze() // A cancelled greeting must not keep the device or model awake.
    }

    func begin() {
        stop()
        open = true
        preload()
        // Bring up the audio device while the first sentence is being made.
        // A transient failure here is retried when the actual clip arrives.
        _ = wake()
    }
    func feed(_ d: String) { open = true; chunker.hurry = ahead < 4; for p in chunker.feed(d) { make(p) } }
    func finishSentence() { chunker.hurry = ahead < 4; for p in chunker.flush() { make(p) } }
    func flush() { finishSentence(); open = false; settle() }
    func say(_ text: String) { begin(); feed(text); flush() }

    func stop() {
        onStop()
        generation.stop(); playback.resetClip(); chunker = Chunker(); open = false; making = 0; letters = 0; let was = sounding; clips = []; meter?.invalidate(); meter = nil
        if was { player.volume = 0; player.stop(); player.volume = 1; onMain { self.onLevel(0, [Float](repeating: 0, count: 32)) } }
        doze()
    }

    private func make(_ text: String) {
        making += 1; letters += text.count; if text.has("\\p{Devanagari}", []) { hindi = true }; let t = generation.reply, who = Self.all.first { $0.id == persona } ?? Self.all[0], sid = hindi ? who.hindi : who.sid, sp = Float(speed), line = Speech.speakable(text, name: name, sound: sound)
        work.async { [weak self] in
            guard let self, DispatchQueue.main.sync(execute: { self.generation.reply == t }) else { return }
            let s = line.has("[\\p{L}\\p{N}]") ? self.synth(line, sid, sp) : [Float](repeating: 0, count: 2400)
            DispatchQueue.main.async { guard self.generation.reply == t else { return }; self.making -= 1; self.letters -= text.count; self.play(Clip(text: text, samples: s)) }
        }
    }

    private func play(_ c: Clip) {
        guard !c.samples.isEmpty else { reportFailure(); settle(); return }
        clips.append(c)
        guard !playback.waiting else { return }
        if clips.count > 1 && !engine.isRunning { return recoverOutput() }
        guard wake() else { return recoverOutput() }
        schedule(c, first: clips.count == 1)
        if clips.count == 1 { start(c) }
        if !player.isPlaying { player.play() }
    }

    private func reportFailure() {
        if generation.shouldReportFailure() {
            let id = generation.reply
            onMain { if self.generation.reply == id { self.onOutputFailure() } }
        }
    }

    private func recoverOutput() {
        guard sounding, !playback.waiting else { return }
        generation.changeOutput()
        player.stop()
        guard playback.requestRetry() else {
            clips.removeAll()
            reportFailure()
            settle()
            return
        }
        let token = generation.output
        // Let Core Audio finish changing routes. A stop or a newer reply
        // invalidates this retry, including clips still being synthesized.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.generation.output == token, let first = self.clips.first else { return }
            self.playback.resume()
            guard self.wake() else { return self.recoverOutput() }
            for (index, clip) in self.clips.enumerated() { self.schedule(clip, first: index == 0) }
            if self.meter == nil { self.start(first) } else { self.began = Date() }
            self.player.play()
        }
    }

    private func schedule(_ c: Clip, first: Bool) {
        let t = generation.output
        let lead = first ? playback.leadIn(at: ProcessInfo.processInfo.systemUptime, rate: Self.rate) : 0
        let frames = AVAudioFrameCount(lead + c.samples.count)
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        b.frameLength = frames
        let channel = b.floatChannelData![0]
        if lead > 0 { channel.update(repeating: 0, count: lead) }
        c.samples.withUnsafeBufferPointer { channel.advanced(by: lead).update(from: $0.baseAddress!, count: c.samples.count) }
        player.scheduleBuffer(b, completionCallbackType: .dataPlayedBack) { [weak self] _ in DispatchQueue.main.async {
            guard let self, self.generation.output == t, !self.clips.isEmpty else { return }
            guard self.engine.isRunning else { return self.recoverOutput() }
            self.playback.resetClip()
            self.clips.removeFirst()
            if let n = self.clips.first { self.start(n) } else { self.settle() }
        } }
    }
    private func start(_ c: Clip) {
        began = Date()
        let id = generation.reply, duration = Double(c.samples.count) / Self.rate
        onMain { if self.generation.reply == id { self.onChunk(c.text, duration) } }
        if meter == nil { let m = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in self?.measure() }; RunLoop.main.add(m, forMode: .common); meter = m }
    }
    private func measure() {
        guard let c = clips.first else { return }; let i = min(c.samples.count, Int(Date().timeIntervalSince(began) * Self.rate)); let (l, b) = bands.read(c.samples[i...], gain: 1.5); onMain { self.onLevel(l, b) }
    }
    private func settle() {
        guard clips.isEmpty else { return }; meter?.invalidate(); meter = nil; guard !open, making == 0 else { return }
        let id = generation.reply
        onMain {
            guard self.generation.reply == id, !self.active else { return }
            self.onLevel(0, [Float](repeating: 0, count: 32))
            self.onQuiet()
        }
        doze()
    }

    // MARK: Sound output

    private func wake() -> Bool {
        rest?.cancel()
        if !wired {
            wired = true; engine.attach(player); engine.attach(fx); engine.connect(player, to: engine.mainMixerNode, format: format); engine.connect(fx, to: engine.mainMixerNode, format: format)
            #if PROBE
            if ProcessInfo.processInfo.environment["KAIRO_LOUD"] == nil { engine.mainMixerNode.outputVolume = 0 }
            #endif
            _ = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in // headphones came or went
                self?.recoverOutput()
            }
        }
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() } catch { return false }
            playback.engineStarted(at: ProcessInfo.processInfo.systemUptime)
        }
        return true
    }
    private func doze() { // let the sound hardware sleep soon, and hand back the model's memory later
        rest?.cancel(); let r = DispatchWorkItem { [weak self] in guard let self, !self.active else { return }; if self.wired { self.player.stop(); self.fx.stop(); self.engine.stop() } }; rest = r; DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: r)
        scheduleUnload()
    }

    private func scheduleUnload() {
        unload?.cancel()
        let u = DispatchWorkItem { [weak self] in
            guard let self, !self.active else { return }
            self.work.async {
                if let t = self.tts { SherpaOnnxDestroyOfflineTts(t); self.tts = nil }
                self.tried = false
            }
        }
        unload = u
        let info = ProcessInfo.processInfo
        let delay = Performance.voiceIdleSeconds(memory: info.physicalMemory, lowPower: info.isLowPowerModeEnabled)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: u)
    }

    func chime(_ c: Chime) {
        let notes: [(Double, Double, Float)] // start, pitch, loudness
        switch c {
        case .listen: notes = [(0, 659.3, 0.10), (0.075, 987.8, 0.11)]
        case .heard: notes = [(0, 987.8, 0.05), (0.07, 784, 0.05)]
        case .done: notes = [(0, 880, 0.06), (0.065, 1318.5, 0.07)]
        case .fail: notes = [(0, 329.6, 0.10), (0.13, 246.9, 0.10)]
        case .alarm: notes = (0..<3).flatMap { r in [(0.0, 784.0), (0.13, 987.8), (0.26, 1174.7), (0.39, 1568.0)].map { (Double(r) * 1.05 + $0.0, $0.1, Float(0.16)) } }
        }
        let len = (notes.map(\.0).max() ?? 0) + 0.55; var s = [Float](repeating: 0, count: Int(len * Self.rate))
        for (t0, f, a) in notes { let i0 = Int(t0 * Self.rate); for i in i0..<min(s.count, i0 + Int(0.5 * Self.rate)) { let t = Double(i - i0) / Self.rate, env = min(1, t / 0.006) * exp(-t * 9); s[i] += a * Float(env * (sin(2 * .pi * f * t) + 0.22 * sin(4 * .pi * f * t) + 0.08 * sin(6 * .pi * f * t))) } }
        guard wake(), let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count)) else { return }; b.frameLength = b.frameCapacity; s.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }
        fx.scheduleBuffer(b); fx.play(); if !active { doze() }
    }

    // MARK: Synthesis (on `work`)

    #if PROBE
    func render(_ t: String) -> [Float] { let who = Self.all.first { $0.id == persona } ?? Self.all[0], sid = t.has("\\p{Devanagari}", []) ? who.hindi : who.sid; return work.sync { synth(Speech.speakable(t, name: name, sound: sound), sid, Float(speed)) } }
    #endif

    static var models: URL { Bundle.main.resourceURL!.appendingPathComponent("models") }
    private func load() {
        guard tts == nil, !tried else { return }; tried = true
        let d = Self.models.appendingPathComponent("kokoro").path; guard FileManager.default.fileExists(atPath: d + "/model.onnx") else { return }
        var held: [UnsafeMutablePointer<CChar>] = []; func c(_ s: String) -> UnsafePointer<CChar> { let p = strdup(s)!; held.append(p); return UnsafePointer(p) }
        var k = SherpaOnnxOfflineTtsConfig(); k.model.kokoro.model = c(d + "/model.onnx"); k.model.kokoro.voices = c(d + "/voices.bin"); k.model.kokoro.tokens = c(d + "/tokens.txt"); k.model.kokoro.data_dir = c(d + "/espeak-ng-data"); k.model.kokoro.lexicon = c(d + "/lexicon-gb-en.txt"); k.model.kokoro.length_scale = 1 // no `lang`: that would bypass the British lexicon
        k.model.num_threads = 4; k.model.provider = c("cpu"); k.max_num_sentences = 1; k.silence_scale = 0.2
        tts = SherpaOnnxCreateOfflineTts(&k); held.forEach { free($0) }
    }
    private func synth(_ text: String, _ sid: Int32, _ speed: Float) -> [Float] {
        load(); guard let tts else { return Self.system(text, speed, "the model did not load") }
        var g = SherpaOnnxGenerationConfig(); g.sid = sid; g.speed = speed; g.silence_scale = 0.2
        guard let a = SherpaOnnxOfflineTtsGenerateWithConfig(tts, text, &g, nil, nil) else {
            return Self.system(text, speed, "nothing was synthesised")
        }
        defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(a) }
        guard a.pointee.n > 0, let samples = a.pointee.samples else {
            return Self.system(text, speed, "empty render")
        }
        let pcm = Array(UnsafeBufferPointer(start: samples, count: Int(a.pointee.n)))
        let tail = text.has("[.!?…][\"')]*$") ? 0.24 : 0.07
        let trimmed = SpeechSamples.trim(pcm, tail: tail, rate: Self.rate)
        return trimmed.isEmpty ? Self.system(text, speed, "silent render") : trimmed
    }
    /// Fallback if the neural voice cannot load: the voice built into macOS.
    private static func system(_ text: String, _ speed: Float, _ why: String) -> [Float] {
        NSLog("Neural voice unavailable (%@), using the macOS voice", why)
        let u = AVSpeechUtterance(string: text), synth = AVSpeechSynthesizer(), done = DispatchSemaphore(value: 0), out = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!; var s: [Float] = [], conv: AVAudioConverter?
        u.voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == (text.has("\\p{Devanagari}", []) ? "hi-IN" : "en-GB") }.max { $0.quality.rawValue < $1.quality.rawValue }; u.rate = AVSpeechUtteranceDefaultSpeechRate * speed
        synth.write(u) { b in
            guard let b = b as? AVAudioPCMBuffer, b.frameLength > 0 else { done.signal(); return }; if conv == nil { conv = AVAudioConverter(from: b.format, to: out) }
            guard let c = conv, let o = AVAudioPCMBuffer(pcmFormat: out, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * rate / b.format.sampleRate) + 64) else { return }
            var given = false; c.convert(to: o, error: nil) { _, st in if given { st.pointee = .noDataNow; return nil }; given = true; st.pointee = .haveData; return b }
            s += UnsafeBufferPointer(start: o.floatChannelData![0], count: Int(o.frameLength))
        }
        guard done.wait(timeout: .now() + 12) == .success else { return [] }
        return SpeechSamples.trim(s, tail: 0.2, rate: rate)
    }
}
