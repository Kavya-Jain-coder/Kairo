import Foundation

/// A practice session owns no command runner, conversation, settings or persistence.
/// Send only to the originating window. Never route a result through the assistant.
@MainActor final class PracticeSession {
    var send: ([String: Any]) -> Void = { _ in }
    private(set) var id: String?
    private var current: PracticeTake?
    var active: Bool { id != nil }

    func open(_ key: String) {
        guard !active, !key.isEmpty, key.utf8.count <= 64 else { return }
        id = key
        publish("ready")
    }

    func request(_ message: [String: Any]) {
        guard let id, message["id"] as? String == id else { return }
        switch message["action"] as? String {
        case "type":
            guard current == nil, let raw = message["text"] as? String else { return }
            preview(raw, source: "typed")
        case "record":
            guard current == nil else { return }
            let take = PracticeTake()
            current = take
            publish("preparing")
            take.start { [weak self, weak take] event in
                guard let self, let take, self.current === take else { return }
                self.receive(event)
            }
        case "cancel": cancelTake()
        default: break
        }
    }

    func cancelTake() {
        guard let take = current else { return }
        current = nil
        take.cancel()
        publish("cancelled")
    }

    func close() {
        guard active else { return }
        current?.cancel()
        current = nil
        publish("closed")
        id = nil
    }

    private func receive(_ event: PracticeTake.Event) {
        switch event {
        case .listening: publish("listening")
        case .reading: publish("reading")
        case .problem(let reason):
            current = nil
            publish("problem", text: reason)
        case .final(let words):
            current = nil
            guard !words.trimmed.isEmpty else {
                return publish("problem", text: "No final words. Check Sound → Input, then try once more.")
            }
            preview(words, source: "heard")
        }
    }

    private func preview(_ text: String, source: String) {
        let result = PracticePreview.read(text)
        publish(source, text: text.utf8.count <= 640 ? text : "", result: result)
    }

    private func publish(_ step: String, text: String = "", result: PracticePreview? = nil) {
        guard let id else { return }
        send(["t": "practice", "id": id, "step": step, "text": text,
              "label": result?.label ?? "", "comparable": result?.comparable ?? false,
              "protective": result?.protective ?? false])
    }
}
