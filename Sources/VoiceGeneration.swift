/// Switching speakers invalidates old player callbacks. Sentences still
/// being synthesized belong to the same reply until it is cancelled.
struct VoiceGeneration: Sendable {
    private(set) var reply: UInt64 = 0
    private(set) var output: UInt64 = 0
    private var reportedFailure = false

    mutating func changeOutput() { output &+= 1 }

    mutating func stop() {
        reply &+= 1
        changeOutput()
        reportedFailure = false
    }

    mutating func shouldReportFailure() -> Bool {
        guard !reportedFailure else { return false }
        reportedFailure = true
        return true
    }
}
