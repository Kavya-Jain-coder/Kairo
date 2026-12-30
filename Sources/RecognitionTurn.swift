/// A recognizer can still call back after stop, a new command, or a timeout.
/// Only one final result may leave the current turn. Mutated on the listening queue.
struct RecognitionTurn {
    struct ID: Equatable, Sendable { fileprivate let value: UInt64 }
    private var current = ID(value: 0)
    private enum Phase { case idle, listening, finalizing }
    private var phase = Phase.idle

    mutating func start() -> ID {
        invalidate()
        phase = .listening
        return current
    }

    func acceptsPartial(_ id: ID) -> Bool {
        id == current && phase == .listening
    }

    mutating func finish() -> ID? {
        guard phase == .listening else { return nil }
        phase = .finalizing
        return current
    }

    mutating func consume(_ id: ID) -> Bool {
        guard phase == .finalizing, id == current else { return false }
        phase = .idle
        return true
    }

    mutating func invalidate() {
        current = ID(value: current.value &+ 1)
        phase = .idle
    }
}

/// Keep only whether the last two spoken chunks contained our own name.
/// A stopped reply and a naturally completed reply share the same echo tail.
struct PlaybackEcho {
    enum State { case quiet, playing, named }
    private var previous = false, current = false, until = 0.0

    mutating func update(_ chunk: String?, now: Double) {
        if let chunk {
            previous = now < until && current
            current = Speech.isNamed(chunk)
            until = .infinity
        } else if until == .infinity {
            until = now + 1.5
        }
    }

    func state(at now: Double) -> State {
        guard now < until else { return .quiet }
        return previous || current ? .named : .playing
    }
}

/// Standby only. A partial name may extend the pause or interrupt a speaker,
/// but only a settled name can open a new listening window or submit a request.
struct WakeReview {
    enum Decision { case ignore, listen, submit }
    private(set) var echo: PlaybackEcho.State
    private(set) var candidate = false
    private(set) var interrupted = false
    private var mixed = false

    init(echo: PlaybackEcho.State) { self.echo = echo }

    mutating func overlap(_ other: PlaybackEcho.State) {
        if other == .named || echo == .quiet { echo = other }
    }

    /// Return true once if a speaker needs to be silenced for a possible interruption.
    mutating func preview(_ text: String) -> Bool {
        guard echo != .named else { return false }
        let call = Speech.afterWake(text, first: true) != nil
        candidate = call
        guard echo == .playing, !interrupted, call || Speech.isNamed(text) else { return false }
        mixed = !call
        interrupted = true
        return true
    }

    func decide(_ final: String) -> Decision {
        guard echo != .named else { return .ignore }
        guard Speech.afterWake(final, first: true) != nil else {
            // Discard overlapping audio. Never forward conversation before a later call.
            return Speech.afterWake(final) == nil ? .ignore : .listen
        }
        return mixed || Speech.spokenInput(final).isEmpty ? .listen : .submit
    }
}
