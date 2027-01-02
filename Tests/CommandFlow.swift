import Foundation

// Exercise the app's planner, local jobs and turn accounting together. No
// microphone, provider, clipboard, real Downloads folder or app is involved.
@main @MainActor struct CommandFlowTests {
    private static func plan(_ words: String, spoken: Bool = true, automatic: Bool = true,
                             attached: Bool = false, deep: Bool = false,
                             resolve: (Speech.Quick) -> InstantCommand? = { _ in
                                 fatalError("Unexpected device request")
                             }) -> CommandPlan? {
        let text = spoken ? Speech.spokenInput(words) : words
        return CommandPlan(text, spoken: spoken, automatic: automatic, attached: attached,
            deep: deep, continuingTask: true, personalKeys: [], selectedRoutine: nil,
            consent: Speech.consent(text), resolveDevice: resolve)
    }

    private static func route(_ words: String, automatic: Bool = true, attached: Bool = false) -> AutoRoute {
        guard let command = plan(words, automatic: automatic, attached: attached),
              case .routed(let result) = command.operation else { fatalError("Missing route for \(words)") }
        if result.handledOnDevice {
            precondition(result.text.isEmpty && !command.canReferenceTarget && command.resetCloudContext)
        }
        return result
    }

    private static func checkRouting() {
        let chat = "What type of laptop should I buy?"
        precondition(route(chat).destination == .local)
        guard case .selectedProvider? = plan(chat, automatic: false)?.operation,
              case .follow(.closeApp)? = plan("Usko close karo")?.operation,
              case .missing(.accessibility)? = plan("Scroll down", resolve: { _ in nil })?.operation
        else { fatalError("Provider, target or permission fallback changed") }
        precondition(plan("Okay") == nil)
        precondition(route("Ask Groq, what is the time right now?").destination == .groq)
        precondition(route("What's the date of today?", attached: true).destination == .groq)
        precondition(plan("Remember that my project is Pine")?.display == "Personal memory")
        precondition(plan("Save my current workspace as Coding")?.display == "Workspace")

        for automatic in [true, false] {
            for (words, body) in [("WhatsApp Sam saying Meet at gate four", "Meet at gate four"),
                                  ("Sam ko WhatsApp pe bhejo ki main late hoon", "main late hoon")] {
                let local = route(words, automatic: automatic)
                guard case .dictation(.message(let name, let draft, let app)) = local.destination else {
                    fatalError("Message missed the dedicated review route")
                }
                precondition(local.reviewedLiteral && name == "Sam" && draft == body)
                precondition(DictationIntent.matchesApp(app, id: "net.whatsapp.WhatsApp"))
                precondition(!DictationIntent.matchesApp(app, id: "com.apple.MobileSMS"))
                precondition(route("Ask Groq, " + words, automatic: automatic).destination == .dictation(.clarify))
                precondition(route(words, automatic: automatic, attached: true).destination == .dictation(.attachment))
            }
        }
    }

    private static func checkFiles() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = home.appendingPathComponent("Downloads")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }
        for name in ["One.pdf", "Two.pdf", "Three.pdf", "Four.txt"] {
            try Data(name.utf8).write(to: folder.appendingPathComponent(name))
        }
        guard case .search(.files(let root, let filter)) = route("Find all my PDF files in Downloads").destination,
              root == .downloads,
              let list = LocalSearch.scan(.init(root, filter: filter), home: home)?.selection(now: 10),
              list.buttons.count == 3,
              case .search(.copyPath(let number)) = route("Doosri file ka path copy karo").destination,
              let original = LocalSearch.Review(.copyPath, number: number, selection: list, now: 11),
              case .choose(let replacement) = ResultCorrection.parse("Nahi, teesri wali"),
              let changed = LocalSearch.Review(replacing: original, with: replacement, now: 12)
        else { fatalError("Could not review and correct the file selection") }
        precondition(original.number == 2 && changed.number == 3 && changed.changed)
        precondition(changed.deadline == original.deadline && !changed.active(at: original.deadline))
        precondition(changed.file.absolute != original.file.absolute)
        let blocked = changed.file.copyReviewedPath(revision: 5, currentRevision: { 6 }) { _ in
            fatalError("Clipboard revision changed")
        }
        precondition(blocked == .clipboardChanged)
        var writes: [String] = []
        let copied = changed.file.copyReviewedPath(revision: 5, currentRevision: { 5 }) {
            writes.append($0)
            return true
        }
        precondition(copied == .copied && writes == [list.target(3, now: 13)!.absolute])
    }

    private static func checkCancellation() async {
        let turns = CommandTurns()
        let scope = ActionScope()
        turns.begin(spoken: true, source: .talk)
        let cancellable = InstantCommand(now: "Fixture", what: "") {
            await Task.yield()
            scope.stop()
            return (true, "cancelled", "cancelled")
        }
        await ActionScope.$current.withValue(scope) {
            await turns.perform(cancellable, for: turns.id, active: { true }) { _ in
                fatalError("Delivered after the action scope stopped")
            }
            precondition(ActionScope.stopped)
            let stale = InstantCommand(now: "Fixture", what: "") { fatalError("Started a cancelled job") }
            await turns.perform(stale, for: turns.id, active: { true }) { _ in fatalError() }
        }
        precondition(!ActionScope.stopped)
    }

    private static func checkTurns() async throws {
        var now: TimeInterval = 0
        let turns = CommandTurns(now: { now })
        var report: [String: Any] = [:]
        turns.live.send = { report = $0 }
        turns.live.request(["action": "start"], canStart: true, canLogWake: true)
        defer { turns.live.clear() }
        let series: [(String, String, LiveCheck.Source)] = [
            ("What is the time right now?", "time", .talk),
            ("Kairo, what's the date of today?", "date", .wake),
            ("Kya time ho raha hai?", "time", .follow)
        ]
        for (words, item, source) in series {
            if source == .follow {
                let window = FollowUpWindow(spoken: true, completed: true, enabled: true, seconds: 20, now: now)
                precondition(window?.next(words, now: now + 1, answeringQuestion: false, explicit: false) == .submit)
            }
            for automatic in [true, false] {
                for deep in [false, true] {
                    for spoken in [true, false] {
                        guard let request = plan(words, spoken: spoken, automatic: automatic, deep: deep),
                              case .instant(let job, _) = request.operation, job.aloud,
                              job.now == (item == "time" ? "The time" : "The date") else {
                            fatalError("Clock request left the device")
                        }
                        precondition(request.resetCloudContext == automatic)
                    }
                }
            }
            guard case .instant(let job, _)? = plan(words)?.operation else { fatalError("Missing clock reply") }
            turns.begin(spoken: true, source: source)
            now += 0.25
            let before = Date()
            var delivered = 0
            await turns.perform(job, for: turns.id, active: { true }) { result in
                delivered += 1
                precondition(result.ok && [before, Date()].contains { instant in
                    let answer = Speech.told(item, at: instant)
                    return result.en == answer.en && result.hi == answer.hi
                })
            }
            precondition(delivered == 1)
            if source == .talk {
                turns.live.request(["action": "rate", "id": report["id"]!, "number": 1, "rating": "worked"],
                                   canStart: false, canLogWake: false)
            }
        }
        turns.begin(spoken: false, source: nil)
        await turns.perform(.clock("time"), for: turns.id, active: { true }) { precondition($0.ok) }
        turns.begin(spoken: true, source: .talk)
        let prior = turns.id
        let late = InstantCommand(now: "Fixture", what: "") {
            turns.invalidate()
            turns.begin(spoken: true, source: .wake)
            return (true, "late", "late")
        }
        await turns.perform(late, for: prior, active: { true }) { _ in fatalError("Late reply delivered") }
        let never = InstantCommand(now: "Fixture", what: "") { fatalError("Ran retired job") }
        await turns.perform(never, for: prior, active: { true }) { _ in fatalError() }
        await turns.perform(never, for: turns.id, active: { false }) { _ in fatalError() }
        let failed = InstantCommand(now: "Fixture", what: "") { (false, "", "") }
        await turns.perform(failed, for: turns.id, active: { true }) { precondition(!$0.ok) }

        let empty = FollowUpWindow.hasReply(said: " ", shown: "\n", toolSucceeded: false)
        let action = FollowUpWindow.hasReply(said: "", shown: "", toolSucceeded: true)
        turns.begin(spoken: true, source: .follow)
        turns.live.finish(turns.id, .model(stopped: false, failed: false, hasReply: empty))
        precondition(LiveCheck.End.model(stopped: false, failed: false, hasReply: action) == .ended)
        precondition(LiveCheck.End.model(stopped: false, failed: true, hasReply: true) == .issue)
        precondition(LiveCheck.End.model(stopped: true, failed: true, hasReply: false) == .interrupted)
        let rows = report["rows"] as! [[String: Any]]
        precondition(rows.compactMap { $0["status"] as? String } == ["ended", "ended", "ended", "interrupted", "issue", "issue"])
        precondition(rows.prefix(3).compactMap { $0["source"] as? String } == ["talk", "wake", "follow"])
        precondition(report["timed"] as? Int == 3 && report["worked"] as? Int == 1 && report["median"] as? Int == 250)
        let payload = String(decoding: try JSONSerialization.data(withJSONObject: report), as: UTF8.self)
        for (words, _, _) in series { precondition(!payload.localizedCaseInsensitiveContains(words)) }
    }

    static func main() async throws {
        checkRouting()
        try WorkflowTests.check()
        try StudyTests.check()
        try await NoteTests.run()
        try checkFiles()
        await checkCancellation()
        try await checkTurns()
        print("Passed command routing, clock replies, private reviews, corrections, interruptions and live timing.")
    }
}
