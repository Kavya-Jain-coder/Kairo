import Foundation

/// Synthetic, same-process comparisons. No sound device, models, or Mac tools.
@main
enum PerformanceCheck {
    static let chunks = (0..<16).map { level in
        (0..<512).map { Float($0 + level) }
    }
    static let commands = ["What time is it?", "samay batao", "Time kya hai?", "Open Notes"]

    static func main() {
        print("Synthetic operations only · median of 7 rounds · lower is better")
        compare("Wake history · 50000 writes", old: { history(false) }, new: { history(true) })
        compare("Voice command parsing · 240 requests", old: { parse(false) }, new: { parse(true) })
        let blocks = 1875 // 60 seconds of 512-sample input at 16 kHz.
        var normal = MeterCadence(), saving = MeterCadence()
        let full = (0..<blocks).reduce(0) { n, _ in n + (normal.due(samples: 512, lowPower: false) ? 1 : 0) }
        let low = (0..<blocks).reduce(0) { n, _ in n + (saving.due(samples: 512, lowPower: true) ? 1 : 0) }
        precondition(full == 1440 && low == 720)
        print("Listening meter · 60 s synthetic · previous \(blocks) · normal \(full) · low power \(low) visual updates")
    }

    static func compare<T: Equatable>(_ label: String, old: () -> T, new: () -> T) {
        var before = [Double](), after = [Double]()
        func timed(_ run: () -> T, _ totals: inout [Double]) -> T {
            let start = ProcessInfo.processInfo.systemUptime
            let result = run()
            totals.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            return result
        }
        precondition(old() == new(), "Outputs differ during warmup")
        for round in 0..<7 {
            if round.isMultiple(of: 2) {
                precondition(timed(old, &before) == timed(new, &after), "Outputs differ")
            } else {
                precondition(timed(new, &after) == timed(old, &before), "Outputs differ")
            }
        }
        print(label + String(format: " · old %.2f ms · new %.2f ms", before.sorted()[3], after.sorted()[3]))
    }

    static func history(_ optimized: Bool) -> [Float] {
        var buffer = AudioHistory(), previous: [Float] = []
        for index in 0..<50000 {
            let chunk = chunks[index % chunks.count]
            if optimized { buffer.append(chunk) }
            else {
                previous.append(contentsOf: chunk)
                if previous.count > 9600 { previous.removeFirst(previous.count - 9600) }
            }
        }
        return optimized ? buffer.ordered : previous
    }

    static func parse(_ optimized: Bool) -> [Speech.Quick?] {
        (0..<240).map { index in
            let command = commands[index % commands.count]
            let first = Speech.quick(command)
            if first == .nothing || optimized { return first }
            return Speech.quick(command)
        }
    }
}
