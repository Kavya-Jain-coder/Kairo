import AppKit

extension Kairo {
    func startRoutine(_ request: Routine.Request) {
        guard files.isEmpty else { return finishLocal("Remove attachments before running a routine.", failed: true) }
        guard let key = request.key else {
            return finishLocal("I didn't run a routine. Use its Run button in Settings if needed.", failed: false)
        }
        guard let routine = Routine.unique(key, in: store.settings.routines) else {
            return finishLocal("I couldn't match exactly one saved routine. Check its name in Settings.", failed: true)
        }
        let plan: [(String, MacTools.Args)]
        do { plan = try prepare(routine) }
        catch { return finishLocal((error as? Routine.Issue)?.message ?? "Check this routine in Settings.", failed: true) }
        let id = turn
        localJob = Task {
            guard id == turn, busy, !ActionScope.stopped else { return }
            if case .review = request {
                let prompt = Ask(key: "routine", title: "Run “\(routine.name)” once?",
                                 detail: routine.lines.joined(separator: "\n"), always: false)
                let choice = await approval(prompt)
                guard id == turn, busy, !ActionScope.stopped else { return }
                guard choice == .yes else { return finishLocal("I didn't run the routine.", failed: false) }
            }
            guard Routine.unique(key, in: store.settings.routines) == routine else {
                return finishLocal("The routine changed. Check its steps in Settings.", failed: true)
            }
            for (i, step) in plan.enumerated() {
                guard id == turn, busy, !ActionScope.stopped else { return }
                let text = routine.lines[i], stepID = "routine-\(i)"
                ui(["t": "tool", "id": stepID, "label": "Step \(i + 1) of \(plan.count)", "detail": text])
                let (_, failed) = await tools.call(step.0, step.1)
                guard id == turn, busy, !ActionScope.stopped else { return }
                ui(["t": "tool", "id": stepID, "done": true, "text": text, "error": failed])
                if failed {
                    return finishLocal("Stopped at step \(i + 1) of \(plan.count). I could not complete “\(text)”.", failed: true)
                }
            }
            finishLocal(hindi ? "\(routine.name) पूरा हो गया।" : "\(routine.name) complete.", failed: false)
        }
    }

    func finishLocal(_ message: String, failed: Bool, details: String = "", fileRows: [[String: String]] = []) {
        if workflow != nil { clearWorkflow() }
        guard let i = history.indices.last else { return }
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        busy = false
        clean = !failed
        scope.stop()
        history[i].ms = ms
        caption(message, last: true)
        if !details.isEmpty || !fileRows.isEmpty {
            history[i].show = details
            history[i].fileRows = fileRows
            var event = history[i].display
            if !fileRows.isEmpty, let selection = fileSelection { event["buttons"] = selection.buttons }
            ui(event)
        }
        ui(["t": "end", "ms": ms, "stopped": failed])
        liveCheck.finish(turn, failed ? .issue : .ended)
        if store.settings.voiceOn { voice.say(message) } else { voice.chime(failed ? .fail : .done) }
        settle()
    }
}
