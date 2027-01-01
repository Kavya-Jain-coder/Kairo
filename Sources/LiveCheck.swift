import Foundation

/// An optional, in-memory observer. Only enum values, elapsed time and turn
/// numbers enter here. No access to the mic, transcript, tools or chat history.
@MainActor final class LiveCheck {
    enum Source: String { case talk, wake, follow }
    enum End: String {
        case ended, issue, interrupted

        static func model(stopped: Bool, failed: Bool, hasReply: Bool) -> Self {
            if stopped { return .interrupted }
            return failed || !hasReply ? .issue : .ended
        }
    }
    private enum Rating: String { case worked, missed, accidental, unrated }
    private enum Status: String { case running, ended, issue, interrupted, empty, missedWake, cutoff }
    private struct Row {
        let number: Int
        let source: Source
        var status: Status
        var rating: Rating = .unrated
        var ms: Int?
        var payload: [String: Any] {
            var fields: [String: Any] = ["number": number, "source": source.rawValue,
                "status": status.rawValue, "rating": rating.rawValue]
            if let ms { fields["ms"] = ms }
            return fields
        }
    }

    static let limit = 20
    static let seconds = 600
    var send: ([String: Any]) -> Void = { _ in }
    private let now: () -> TimeInterval
    private var id = ""
    private var started: TimeInterval?
    private var elapsed = 0
    private var timer: Task<Void, Never>?
    private var rows: [Row] = []
    private var next = 0
    private var pending: (turn: Int, time: TimeInterval)?
    private var running: Bool { started != nil }

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.now = now
    }

    func request(_ message: [String: Any], canStart: Bool, canLogWake: Bool) {
        guard let action = message["action"] as? String else { return }
        if action == "start" {
            guard id.isEmpty, canStart else { return publish(refused: true) }
            id = UUID().uuidString
            started = now()
            let key = id
            timer = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(Self.seconds)) } catch { return }
                guard let self, self.id == key else { return }
                self.stop()
            }
            return publish()
        }
        guard !id.isEmpty, message["id"] as? String == id else { return }
        if action == "clear" { return clear() }
        expire()
        switch action {
        case "finish": stop()
        case "miss":
            guard running, pending == nil, canLogWake else { return publish(refused: true) }
            add(.wake, .missedWake, .missed)
        case "rate", "remove":
            guard let number = message["number"] as? Int,
                  let index = rows.firstIndex(where: { $0.number == number }) else { return }
            let row = rows[index]
            if action == "remove" {
                guard row.status == .missedWake else { return }
                rows.remove(at: index)
            } else {
                guard let choice = message["rating"] as? String, let rating = Rating(rawValue: choice),
                      row.status != .running, row.status != .missedWake,
                      rating != .accidental || row.source == .wake,
                      rating != .worked || row.status != .empty else { return }
                rows[index].rating = rating
            }
            publish()
        default: break
        }
    }

    func begin(_ source: Source, turn: Int) {
        expire()
        guard running, pending == nil else { return }
        pending = (turn, now())
        add(source, .running)
    }

    func empty(_ source: Source) {
        expire()
        // A follow-up window usually expires in silence. It isn't a task.
        guard running, pending == nil, source != .follow else { return }
        add(source, .empty)
    }

    func finish(_ turn: Int, _ end: End) {
        expire()
        guard running, let active = pending, active.turn == turn else { return }
        pending = nil
        let index = rows.count - 1
        switch end {
        case .ended: rows[index].status = .ended
        case .issue: rows[index].status = .issue
        case .interrupted: rows[index].status = .interrupted
        }
        rows[index].ms = milliseconds(since: active.time)
        update()
    }

    func clear() {
        guard !id.isEmpty else { return }
        timer?.cancel()
        timer = nil
        started = nil
        pending = nil
        next = 0
        elapsed = 0
        rows.removeAll()
        id = ""
        publish()
    }

    private func add(_ source: Source, _ status: Status, _ rating: Rating = .unrated) {
        next += 1
        rows.append(Row(number: next, source: source, status: status, rating: rating))
        update()
    }

    private func update() {
        if rows.count >= Self.limit && pending == nil { stop() } else { publish() }
    }

    private func expire() {
        if let started, now() - started >= Double(Self.seconds) { stop() }
    }

    private func milliseconds(since start: TimeInterval) -> Int {
        Int((min(Double(Self.seconds), max(0, now() - start)) * 1000).rounded())
    }

    private func stop() {
        guard let start = started else { return }
        elapsed = milliseconds(since: start)
        started = nil
        timer?.cancel()
        timer = nil
        if pending != nil {
            rows[rows.count - 1].status = .cutoff
            pending = nil
        }
        publish()
    }

    private func publish(refused: Bool = false) {
        let times = rows.compactMap { row -> Int? in
            row.status == .ended && row.rating != .accidental ? row.ms : nil
        }.sorted()
        var data: [String: Any] = ["t": "liveCheck", "id": id, "running": running,
            "elapsed": started.map { milliseconds(since: $0) } ?? elapsed,
            "rows": rows.map(\.payload), "refused": refused, "timed": times.count,
            "worked": rows.filter { $0.rating == .worked }.count,
            "missed": rows.filter { $0.rating == .missed }.count,
            "accidental": rows.filter { $0.rating == .accidental }.count]
        if !times.isEmpty {
            data["median"] = (times[(times.count - 1) / 2] + times[times.count / 2] + 1) / 2
        }
        send(data)
    }
}

/// The controller and the measurement use one ID. Start only after the previous
/// task has been interrupted. Invalidating a turn also retires stale callbacks.
@MainActor final class CommandTurns {
    private(set) var id = 0
    let live: LiveCheck

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        live = LiveCheck(now: now)
    }

    func begin(spoken: Bool, source: LiveCheck.Source?) {
        id += 1
        if spoken, let source { live.begin(source, turn: id) }
    }

    func invalidate() {
        live.finish(id, .interrupted)
        id += 1
    }
}
