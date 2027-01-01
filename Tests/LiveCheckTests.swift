import Foundation

@main struct LiveCheckTests {
    @MainActor static func main() {
        var now: TimeInterval = 0
        let turns = CommandTurns(now: { now })
        let check = turns.live
        var updates = [[String: Any]]()
        check.send = { updates.append($0) }

        func value<T>(_ field: String, _ expected: T, line: Int = #line) where T: Equatable {
            precondition((updates.last?[field] as? T) == expected, "Wrong \(field) at \(line)")
        }
        func rows() -> [[String: Any]] { updates.last?["rows"] as? [[String: Any]] ?? [] }
        func key() -> String { updates.last?["id"] as? String ?? "" }
        func request(_ action: String, _ number: Int = 0, _ rating: String = "", token: String? = nil, permitted: Bool = true) {
            check.request(["action": action, "id": token ?? key(), "number": number, "rating": rating, "text": "Private example"],
                          canStart: permitted, canLogWake: permitted)
        }
        func turn(_ n: Int, _ source: LiveCheck.Source, _ length: Double, _ end: LiveCheck.End) {
            check.begin(source, turn: n)
            now += length
            check.finish(n, end)
        }

        // Use the same allocator as Kairo.ask, including controller interruptions.
        // Never provide a hand-picked ID to begin a measured turn here.
        request("start")
        for source in [LiveCheck.Source.talk, .wake, .follow] {
            turns.begin(spoken: true, source: source)
            now += 0.25
            check.finish(turns.id, .ended)
        }
        request("rate", 1, "worked")
        value("timed", 3)
        value("median", 250)
        value("worked", 1)
        precondition(rows().map { $0["status"] as? String } == ["ended", "ended", "ended"])
        turns.begin(spoken: true, source: .talk)
        let previous = turns.id
        turns.invalidate()
        turns.begin(spoken: true, source: .wake)
        check.finish(previous, .ended)
        precondition(rows()[3]["status"] as? String == "interrupted" && rows()[4]["status"] as? String == "running")
        check.finish(turns.id, .issue)
        turns.begin(spoken: false, source: .talk)
        check.finish(turns.id, .ended)
        turns.begin(spoken: true, source: nil)
        check.finish(turns.id, .ended)
        precondition(rows().count == 5 && rows()[4]["status"] as? String == "issue")
        value("timed", 3)
        check.clear()
        updates.removeAll()
        now = 0
        print("Passed controller turn IDs, timing, ratings, interruption, stale completions and typed exclusions.")

        turn(0, .talk, 2, .ended)
        check.empty(.wake)
        precondition(updates.isEmpty)
        request("start", permitted: false)
        value("id", "")
        value("refused", true)
        request("start")
        let original = key()
        precondition(!original.isEmpty)
        request("start")
        value("id", original)
        check.empty(.follow)
        precondition(rows().isEmpty)
        check.begin(.talk, turn: 1)
        request("miss")
        request("rate", 1, "worked")
        check.finish(99, .ended)
        precondition(rows().count == 1 && rows()[0]["status"] as? String == "running")
        now += 0.1
        check.finish(1, .ended)
        check.finish(1, .issue)
        value("worked", 0)
        value("median", 100)
        request("rate", 1, "worked")
        request("rate", 1, "accidental")
        value("worked", 1)
        value("accidental", 0)
        turn(2, .wake, 0.401, .ended)
        value("median", 251)
        request("rate", 2, "accidental")
        value("accidental", 1)
        value("timed", 1)
        value("median", 100)
        turn(3, .follow, 2, .issue)
        turn(4, .talk, 3, .interrupted)
        value("timed", 1)
        check.empty(.wake)
        request("rate", 5, "worked")
        value("worked", 1)
        request("rate", 5, "accidental")
        value("accidental", 2)
        check.empty(.talk)
        request("rate", 6, "missed")
        request("miss", permitted: false)
        value("missed", 1)
        request("miss")
        value("missed", 2)
        request("rate", 7, "worked")
        request("remove", 1)
        precondition(rows().count == 7)
        request("remove", 7)
        value("missed", 1)
        turn(5, .talk, 0.8, .ended)
        request("rate", 7, "worked")
        value("worked", 1)
        request("finish")
        value("running", false)
        request("rate", 8, "worked")
        value("worked", 2)
        request("rate", 8, "unrated")
        value("worked", 1)
        request("rate", 2, "missed")
        value("missed", 2)
        value("median", 401)
        request("miss")
        turn(6, .talk, 1, .ended)
        precondition(rows().count == 7)
        request("clear")
        value("id", "")
        value("elapsed", 0)
        precondition(rows().isEmpty)
        request("start")
        request("clear", token: original)
        value("running", true)
        check.begin(.wake, turn: 7)
        request("finish")
        check.finish(7, .ended)
        value("timed", 0)
        precondition(rows().first?["status"] as? String == "cutoff")
        check.clear()
        request("start")
        let old = key()
        now += 600
        check.empty(.talk)
        value("running", false)
        value("elapsed", 600000)
        precondition(rows().isEmpty)
        check.clear()
        request("start")
        for i in 1...21 { turn(i, .talk, 0.2, .ended) }
        value("running", false)
        value("timed", 20)
        value("median", 200)
        precondition(rows().count == 20)
        request("rate", 1, "worked", token: old)
        value("worked", 0)

        let fields: Set = ["id", "running", "elapsed", "timed", "median", "rows", "t", "worked", "missed", "accidental", "refused"]
        for update in updates {
            precondition(Set(update.keys).isSubset(of: fields))
            for row in update["rows"] as! [[String: Any]] {
                precondition(Set(row.keys).isSubset(of: ["number", "source", "status", "rating", "ms"]))
            }
            let data = try! JSONSerialization.data(withJSONObject: update)
            precondition(!String(decoding: data, as: UTF8.self).contains("Private example"))
        }
        print("Passed live voice check timing, ratings, wake events, privacy, expiry and stale updates.")
    }
}
