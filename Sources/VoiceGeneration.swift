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

/// A configuration change can complete a queued buffer before the speaker
/// played it. Keep that clip until playback succeeds or one restart fails.
struct PlaybackStart: Sendable {
    private(set) var waiting = false
    private var retried = false
    private var readyAt = 0.0

    mutating func engineStarted(at uptime: Double) { readyAt = uptime + 0.20 }
    func leadIn(at uptime: Double, rate: Double) -> Int {
        Int(max(0, min(0.20, readyAt - uptime)) * rate)
    }

    mutating func requestRetry() -> Bool {
        guard !retried else { return false }
        waiting = true
        retried = true
        return true
    }

    mutating func resume() { waiting = false }
    mutating func resetClip() { retried = false; waiting = false }
}

/// Shared by Kokoro and the macOS fallback. A silent render is not a reply.
enum SpeechSamples {
    static func trim(_ samples: [Float], tail: Double, rate: Double) -> [Float] {
        guard samples.allSatisfy({ $0.isFinite }),
              let a = samples.firstIndex(where: { abs($0) > 0.012 }),
              let b = samples.lastIndex(where: { abs($0) > 0.008 }) else { return [] }
        var out = Array(samples[max(0, a - 480)..<min(samples.count, b + 960)])
        for i in 0..<min(120, out.count) {
            out[i] *= Float(i) / 120
            out[out.count - 1 - i] *= Float(i) / 120
        }
        return out + [Float](repeating: 0, count: Int(tail * rate))
    }
}
