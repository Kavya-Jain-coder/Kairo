import Foundation

/// One actor owns approval revisions, the step cursor and every side effect
/// dispatch. Only the rendered action ID can issue the next effect.
@MainActor final class WorkflowRun {
    typealias Step = WorkflowPlan.Step
    enum Stage: String { case preview, running, folder, results, checking, paused, uncertain, complete, cancelled }
    enum Effect {
        case render, cancel, finish
        case execute(Step), search(LocalSearch.Request), reveal(URL)
    }
    private(set) var steps: [Step]
    private(set) var stage: Stage = .preview
    private(set) var index = 0
    private(set) var id = UUID().uuidString
    private(set) var note = "Review the order. File searches and workspaces need separate approval."
    private(set) var picked: Int?
    private(set) var completed = 0
    private var allowAfter: TimeInterval
    private var pausedAfter = false
    private var skipped = Set<Int>()
    private var outcomes = [Int: String]()
    private var request: LocalSearch.Request?
    private var rows: [[String: String]] = []
    private var selection: LocalSearch.Selection?
    private var review: LocalSearch.Review?
    private var resultDeadline: TimeInterval = 0
    private(set) var expires: TimeInterval
    private let deadline: TimeInterval
    private let bindings: (Step) -> String?
    private var targets: [String?]

    init(_ steps: [Step], now: TimeInterval, resolve: @escaping (Step) -> String?) {
        precondition(WorkflowPlan.valid(steps))
        self.steps = steps
        bindings = resolve
        targets = steps.map(resolve)
        allowAfter = now + 0.45
        deadline = now + 600
        expires = now + 180
    }

    var current: Step? { steps.indices.contains(index) ? steps[index] : nil }
    var isLive: Bool { stage != .cancelled && stage != .complete && stage != .uncertain }
    var summary: String {
        steps.indices.map { i in
            let status = outcomes[i] ?? (skipped.contains(i) ? "Skipped" : "Not run")
            return "Step \(i + 1) · \(status)"
        }.joined(separator: "\n")
    }
    func matchesTarget(_ detail: String) -> Bool {
        steps.indices.contains(index) && targets[index] == detail
    }

    private var remaining: [Int] { steps.indices.filter { $0 >= index && !skipped.contains($0) } }
    private var canStart: Bool { !remaining.isEmpty && remaining.allSatisfy { targets[$0] != nil } }
    private var wantsFile: Bool {
        if case .files(_, _, .some)? = current { return true }
        return false
    }

    var payload: [String: Any] {
        let editable = stage == .preview || stage == .paused
        let items: [[String: Any]] = steps.indices.map { i in
            let skippedStep = skipped.contains(i)
            let status = outcomes[i] ?? (skippedStep ? "Skipped" : targets[i] == nil ? "Needs edit" : "Pending")
            return ["title": steps[i].title, "detail": targets[i] ?? "Unavailable. Edit or skip this step.",
                    "status": status, "edit": editable && i >= index, "skip": skippedStep]
        }
        var action = ""
        switch stage {
        case .preview: action = "Run plan"
        case .paused: action = "Resume"
        case .checking: action = "Selection correct · continue"
        case .folder: action = "Allow search"
        case .results: action = wantsFile ? "Show in Finder" : "Continue"
        default: break
        }
        let enabled = editable ? canStart : stage == .checking || stage == .folder || (stage == .results && (!wantsFile || review != nil))
        var data: [String: Any] = ["t":"taskPlan", "id":id, "stage":stage.rawValue, "items":items,
            "index":index, "note":note, "action":action, "enabled":enabled, "pausing":pausedAfter,
            "choices":rows, "finder":wantsFile, "selected":picked ?? 0]
        if stage == .folder, let request { data["scope"] = request.review }
        if let review { data["path"] = review.file.relative }
        return data
    }

    private func move(_ next: Stage, _ message: String, _ now: TimeInterval) {
        stage = next
        id = UUID().uuidString
        note = message
        expires = min(deadline, (next == .results || next == .checking) ? resultDeadline : now + 180)
        allowAfter = now + 0.45
        if next != .results && next != .checking {
            rows = []
            selection = nil
            review = nil
            picked = nil
        }
        if next != .folder { request = nil }
    }

    private func pause(_ message: String, at now: TimeInterval) -> Effect {
        pausedAfter = false
        targets = steps.map(bindings)
        move(.paused, message, now)
        return .render
    }

    func cancel(now: TimeInterval) {
        guard isLive else { return }
        if stage == .checking || (stage == .running && current != nil) {
            outcomes[index] = "Interrupted · check the result before trying again"
        }
        move(.cancelled, "Stopped", now)
    }

    // The action and its ID are consumed before any asynchronous work begins.
    func accept(_ token: String, action: String, number: Int = 0, text: String = "",
                now: TimeInterval) -> Effect? {
        guard token == id, isLive else { return nil }
        if action == "cancel" || now >= expires { cancel(now: now); return .cancel }
        if action == "pause" {
            if stage == .running || stage == .checking {
                guard !pausedAfter else { return nil }
                pausedAfter = true
                note = "Pausing after this step. Already started actions may finish."
                return .render
            }
            return pause("Paused. Review the remaining steps before resuming.", at: now)
        }
        if action == "choose", stage == .results, wantsFile {
            return choose(number, at: now)
        }
        if stage == .preview || stage == .paused {
            if action == "edit" || action == "skip" {
                return edit(action, row: number, text: text, now: now)
            }
        }
        guard action == "confirm", now >= allowAfter else { return nil }
        switch stage {
        case .preview, .paused:
            guard canStart else { return nil }
            return advance(now)
        case .checking:
            guard let review, review.active(at: now), review.file.verifiedURL() != nil else {
                return ended(id, verified: false, message: "File changed after Finder request", now: now)
            }
            return complete("Finder selection confirmed", now)
        case .folder:
            guard let request else { return nil }
            move(.running, "Reading filenames on this Mac…", now)
            return .search(request)
        case .results:
            if !wantsFile { return complete("List reviewed", now) }
            guard let review, review.active(at: now), let url = review.file.verifiedURL() else {
                return pause("The file changed or expired. Resume to review a fresh search.", at: now)
            }
            move(.checking, "Check that Finder selected the path below. Stop if it did not.", now)
            rows = []
            return .reveal(url)
        default: return nil
        }
    }

    func sentToFinder(_ token: String, now: TimeInterval) -> Effect? {
        guard token == id, stage == .checking else { return nil }
        return now < expires ? .render : .cancel
    }

    /// Speech can narrow or suspend the plan, never authorize execution.
    func control(_ token: String, words: String, now: TimeInterval) -> Effect? {
        guard token == id, isLive else { return nil }
        if now >= expires { cancel(now: now); return .cancel }
        let s = CommandInput.body(words).lowercased().swap(#"[.!।]$"#, "")
        if stage == .results, wantsFile, case .choose(let n) = ResultCorrection.parse(s) {
            return accept(token, action: "choose", number: n, now: now)
        }
        if ["pause", "pause plan", "pause karo", "रुको", "पॉज़ करो"].contains(s) {
            return accept(token, action: "pause", now: now)
        }
        if ["skip timer", "skip the timer", "timer hata do", "टाइमर हटा दो"].contains(s),
           let i = remaining.first(where: { if case .timer = steps[$0] { return true }; return false }),
           stage != .running {
            if stage == .checking {
                // Finder already received the reveal. Keep that verification
                // pending and retire the old confirmation instead of retrying.
                skipped.insert(i)
                move(.checking, "Timer skipped. Verify the selected file in Finder.", now)
                return .render
            }
            if stage != .preview && stage != .paused { _ = pause("Paused", at: now) }
            return edit("skip", row: i + 1, text: "", now: now)
        }
        if ["cancel", "cancel plan", "stop", "बंद करो"].contains(s) || Speech.consent(words) == .no ||
            Speech.blocksActions(words) || ResultCorrection.parse(s) == .cancel {
            return accept(token, action: "cancel", now: now)
        }
        return nil
    }

    private func edit(_ action: String, row: Int, text: String, now: TimeInterval) -> Effect? {
        guard row > 0, row <= steps.count, row - 1 >= index else { return nil }
        let i = row - 1
        if action == "skip" {
            if skipped.contains(i) { skipped.remove(i) } else { skipped.insert(i) }
        } else {
            guard let replacement = WorkflowPlan.step(text) else { return pause("Use one supported step, like “Timer 20 min”.", at: now) }
            var edited = steps
            edited[i] = replacement
            guard WorkflowPlan.valid(edited) else { return pause("Only one timer is supported per plan.", at: now) }
            steps = edited
            skipped.remove(i)
        }
        return pause("Plan updated. Check the remaining steps.", at: now)
    }

    private func advance(_ now: TimeInterval) -> Effect {
        guard let next = remaining.first else {
            index = steps.count
            move(.complete, "Plan complete", now)
            return .finish
        }
        index = next
        if pausedAfter { return pause("Paused at the next step.", at: now) }
        guard let target = targets[next], target == bindings(steps[next]) else {
            return pause("The target changed. Check the new details.", at: now)
        }
        if case .files(let folder, let query, _) = steps[next] {
            move(.folder, "Allow a filename search for this step only?", now)
            request = LocalSearch.Request(folder, filter: query)
            return .render
        }
        move(.running, "Running step \(next + 1) of \(steps.count)…", now)
        return .execute(steps[next])
    }

    func searched(_ token: String, result: LocalSearch?, now: TimeInterval) -> Effect? {
        guard token == id, stage == .running, case .files(_, _, let requested)? = current else { return nil }
        if now >= expires { cancel(now: now); return .cancel }
        if pausedAfter { return pause("Paused. Resume to approve a fresh search.", at: now) }
        guard let result, !result.partial, !result.paths.isEmpty else {
            return pause("No complete set of matches. Check folder access or edit the search. Later steps are on hold.", at: now)
        }
        rows = result.rows
        selection = result.selection(now: now)
        resultDeadline = now + 90
        if let requested {
            guard let selection else { return pause("No eligible file. Edit the search.", at: now) }
            let count = selection.buttons.filter { !$0.isEmpty }.count
            guard count > 0 else { return pause("No eligible file. Edit the search.", at: now) }
            if requested > 0 { return choose(requested, at: now) }
            if rows.count == 1 { return choose(1, at: now) }
        }
        move(.results, wantsFile ? "Choose one result. Finder may show a preview." : "Check the results before continuing.", now)
        return .render
    }

    private func choose(_ number: Int, at now: TimeInterval) -> Effect {
        guard let selection,
              let updated = LocalSearch.Review(.reveal, number: number, selection: selection, now: now) else {
            review = nil
            picked = nil
            move(.results, "That result is unavailable. Choose another file.", now)
            return .render
        }
        picked = updated.number
        review = updated
        move(.results, "Review result \(updated.number). Finder may show a preview.", now)
        return .render
    }

    /// An uncertain side effect cannot be retried or skipped in this run.
    func ended(_ token: String, verified: Bool, message: String, now: TimeInterval) -> Effect? {
        guard token == id, (stage == .running || stage == .checking), current != nil else { return nil }
        guard verified else {
            outcomes[index] = message
            move(.uncertain, "Check this step before trying again.", now)
            return .finish
        }
        if now >= expires { cancel(now: now); return .cancel }
        return complete(message, now)
    }

    private func complete(_ message: String, _ now: TimeInterval) -> Effect {
        outcomes[index] = message
        completed += 1
        index += 1
        return advance(now)
    }
}
