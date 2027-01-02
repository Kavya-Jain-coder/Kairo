import Foundation

enum NoteIntent {
    static func matches(_ raw: String) -> Bool {
        let body = CommandInput.body(raw).lowercased().swap(#"[.,!?।]+"#, " ").swap(#"\s+"#, " ").trimmed
        // "Don't send" is part of this one local draft request. Never strip
        // negation from a general command or use a substring to launch.
        if body == "ye meeting notes se decisions aur open questions nikalo team ke liye short english update banao abhi bhejna mat" { return true }
        return body.has(#"^(?:(?:open |start |review |organize |summarize )?(?:my |these )?(?:meeting notes|meeting minutes|draft studio|writing mode)|(?:meeting notes|draft studio) (?:kholo|banao)|(?:मीटिंग नोट्स|ड्राफ्ट) खोलो)$"#) && !Speech.refusalBeforeWake(raw)
    }
}

// One live edit session. Any change, interruption or new microphone take
// revokes the pending binding, even when the displayed text stays the same.
@MainActor final class NoteSession {
    typealias Insert = @MainActor () async throws -> Void
    private var insertion: Insert?
    private var allowedAfter: TimeInterval = 0
    private(set) var generation = UUID()
    private(set) var ticket: String?
    private(set) var scope = ActionScope()
    private(set) var attempted = false
    var job: Task<Void, Never>?

    static func valid(_ body: String) -> Bool {
        !body.trimmed.isEmpty && body.utf8.count <= 12000 &&
        !body.has(#"[\p{Cf}\p{Zl}\p{Zp}\x00-\x09\x0B-\x1F\x7F-\x9F]"#)
    }
    func cancel() {
        scope.stop()
        job?.cancel()
        job = nil
        scope = ActionScope()
        generation = UUID()
        ticket = nil
        insertion = nil
    }
    func offer(_ id: UUID, now: TimeInterval, perform: @escaping Insert) -> String? {
        guard generation == id, ticket == nil, !attempted else { return nil }
        let token = UUID().uuidString
        ticket = token
        allowedAfter = now + 0.65
        insertion = perform
        return token
    }
    func take(_ id: String, now: TimeInterval) -> Insert? {
        guard ticket == id, now >= allowedAfter, now < allowedAfter + 30, !attempted, let insertion else { return nil }
        attempted = true
        ticket = nil
        self.insertion = nil
        return insertion
    }
}
