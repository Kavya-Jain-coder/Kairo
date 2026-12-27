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
