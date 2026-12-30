// Only the practice controller and capture code are linked. These fakes cannot
// access the hardware. The real parser is exercised in Tests/main.swift.
import Foundation

struct Ears { static var authorized = false }
struct WorkspaceIntent { static let speechHints = ["workspace"] }
extension String { var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }
struct PracticePreview {
    let label: String
    let comparable = true, protective = false
    static func read(_ text: String) -> Self { Self(label: "Test · " + text) }
}
final class Hearing {
    static var samples = 0
    init(_ locale: Locale, _ format: Int, hints: [String], onText: @escaping (String) -> Void) {
        onText("Never display partial words")
    }
    static func prepare() async -> ((Locale, Int)?, String) { ((.current, 1), "") }
    func feed(_ chunk: [Float]) { Self.samples += chunk.count }
    func cancel() {}
    func finish() async -> String { "Final" }
}
final class Mic {
    static var opened = 0, closed = 0
    let device = 1
    static func best() -> Int? { 1 }
    static func open(on queue: DispatchQueue, give: @escaping ([Float]) -> Void) throws -> Mic {
        opened += 1
        queue.async { give(Array(repeating: 0, count: 81_000)) }
        return Mic()
    }
    func close() { Self.closed += 1 }
}

@main struct PracticeTest {
    @MainActor static func main() async {
        let session = PracticeSession()
        var steps: [String] = [], words: [String] = []
        session.send = { event in
            precondition(event["t"] as? String == "practice")
            steps.append(event["step"] as! String)
            words.append(event["text"] as! String)
        }
        func send(_ action: String, id: String = "first") {
            session.request(["action": action, "id": id, "text": "Typed"])
        }
        func waitFor(_ step: String) async {
            for _ in 0..<160 {
                if steps.last == step { return }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            fatalError("Practice never reached " + step)
        }
        send("record")
        session.open("first")
        send("record", id: "stale")
        send("ask")
        send("approve")
        precondition(steps == ["ready"])
        send("record")
        precondition(steps.last == "problem" && Mic.opened == 0)
        send("type")
        precondition(words.last == "Typed")
        Ears.authorized = true
        send("record")
        send("cancel")
        await Task.yield()
        precondition(steps.last == "cancelled" && Mic.opened == 0)
        send("record")
        await waitFor("listening")
        send("type")
        send("record")
        precondition(steps.last == "listening")
        session.close()
        precondition(Mic.closed == 1 && !session.active)
        session.open("second")
        send("record")
        precondition(steps.last == "ready")
        Hearing.samples = 0
        send("record", id: "second")
        await waitFor("heard")
        precondition(Hearing.samples == 80_000 && Mic.opened == 2 && Mic.closed == 2)
        precondition(words.last == "Final" && !words.contains("Never display partial words"))
        precondition(steps.filter { $0 == "heard" }.count == 1)
        session.close()
        print("Passed simulated practice capture, cancellation, stale sessions and final-only delivery.")
    }
}
