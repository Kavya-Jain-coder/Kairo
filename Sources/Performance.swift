/// The most recent 600 ms at 16 kHz. Capture writes at most two spans.
/// Only the recognizer needs a contiguous copy of the full history.
struct AudioHistory: Sendable {
    private var samples = [Float](repeating: 0, count: 9600)
    private var end = 0
    private var count = 0

    mutating func append(_ input: [Float]) {
        let capacity = samples.count
        let n = min(input.count, capacity)
        guard n > 0 else { return }
        let first = min(n, capacity - end)
        let start = input.count - n
        samples.replaceSubrange(end..<(end + first), with: input[start..<(start + first)])
        if first < n { samples.replaceSubrange(0..<(n - first), with: input[(start + first)...]) }
        end = (end + n) % capacity
        count = min(capacity, count + n)
    }

    func suffix(_ n: Int) -> ArraySlice<Float> {
        let size = min(count, max(0, n))
        if size <= end { return samples[(end - size)..<end] }
        return samples.suffix(size - end) + samples.prefix(end)
    }

    var ordered: [Float] { Array(suffix(count)) }

    mutating func clear() {
        samples.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        end = 0
        count = 0
    }
}

enum Performance {
    static func voiceIdleSeconds(memory: UInt64, lowPower: Bool) -> Double {
        if lowPower { return 30 }
        return memory <= 8 * 1024 * 1024 * 1024 ? 45 : 120
    }

    static func orbFPS(visible: Bool, calm: Bool, reduceMotion: Bool, lowPower: Bool) -> Double {
        guard visible else { return 0 }
        if !calm { return 30 }
        if reduceMotion || lowPower { return 0 }
        return 8
    }
}
