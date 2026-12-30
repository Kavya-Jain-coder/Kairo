import Foundation

/// One short recording, separate from the assistant's wake and command pipeline.
/// The main queue owns this mic, including all buffer delivery and cancellation.
@MainActor final class PracticeTake {
    enum Event { case listening, reading, final(String), problem(String) }
    private var job: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var mic: Mic?
    private var speech: Hearing?
    private var cancelled = false
    private var samples = 0

    func start(_ show: @escaping @MainActor (Event) -> Void) {
        guard job == nil, !cancelled else { return }
        #if PROBE
        if ProcessInfo.processInfo.environment["KAIRO_FAKE_MIC"] != nil {
            return show(.problem("Practice recording is disabled with simulated microphone input."))
        }
        #endif
        guard Ears.authorized else {
            return show(.problem("For voice, allow the microphone in Settings → Mac first. Typing still works."))
        }
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard let self, !Task.isCancelled, !cancelled else { return }
            cancel()
            show(.problem("Speech setup took too long. Check the connection and try again."))
        }
        job = Task { [weak self] in
            let (available, why) = await Hearing.prepare()
            guard let self, !Task.isCancelled, !cancelled else { return }
            timeout?.cancel()
            guard let (locale, format) = available else { return show(.problem(why)) }
            guard Ears.authorized else { return show(.problem("Microphone access is off.")) }
            let hearing = Hearing(locale, format, hints: ["Kairo", "काइरो"] + WorkspaceIntent.speechHints) { _ in }
            speech = hearing
            do {
                mic = try Mic.open(on: .main) { [weak self] chunk in
                    guard let self, !self.cancelled, self.mic != nil else { return }
                    // Bound the audio even if the main queue is briefly delayed.
                    let count = min(chunk.count, 80_000 - self.samples)
                    guard count > 0 else { return }
                    self.samples += count
                    hearing.feed(count == chunk.count ? chunk : Array(chunk.prefix(count)))
                }
            } catch {
                cancel()
                return show(.problem("Could not start the microphone. Check Sound → Input."))
            }
            show(.listening)
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, !cancelled, let device = mic?.device else { return }
            mic?.close()
            mic = nil
            guard Mic.best() == device, Ears.authorized, samples > 0 else {
                cancel()
                return show(.problem("Microphone input changed or stopped. Try again."))
            }
            show(.reading)
            let words = await hearing.finish()
            guard !Task.isCancelled, !cancelled else { return }
            speech = nil
            show(.final(words))
        }
    }

    func cancel() {
        cancelled = true
        timeout?.cancel()
        job?.cancel()
        mic?.close()
        mic = nil
        speech?.cancel()
        speech = nil
    }
}
