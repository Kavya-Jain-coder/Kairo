import AppKit

/// Device adapter for a reviewed plan. Only this layer can start an actual
/// effect. The UI supplies a revision, row and action, never a path or PID.
extension Kairo {
    func beginWorkflow(_ request: WorkflowPlan) {
        guard case .steps(let steps) = request, files.isEmpty, !scope.informational else {
            if case .refused(let reason) = request { return finishLocal(reason, failed: true) }
            return finishLocal(WorkflowPlan.help, failed: true)
        }
        let run = WorkflowRun(steps, now: uptime) { [weak self] step in
            switch step {
            case .app(let name):
                guard let (url, id) = MacTools.plannedApp(name) else { return nil }
                return url.path + " · " + id
            case .workspace(let name):
                guard let self, !self.desks.unavailable, self.desks.book.entry(name) != nil else { return nil }
                return step.detail
            default: return step.detail
            }
        }
        workflow = run
        drive(run, .render)
        if spoken && store.settings.voiceOn {
            voice.say(hindi ? "स्क्रीन पर प्लान चेक करो।" : "Check the plan on screen before running it.")
        }
    }

    func clearWorkflow() {
        guard let run = workflow else { return }
        run.cancel(now: uptime)
        workflowExpiry?.cancel()
        workflowExpiry = nil
        workflowVoiceID = nil
        workflow = nil
        ui(["t":"taskGone"])
    }

    func workflowAction(_ message: [String: Any], foreground: Bool) {
        guard foreground, !locked, busy, !scope.stopped, desk == nil, files.isEmpty,
              let run = workflow, let token = message["id"] as? String, token == run.id,
              let action = message["action"] as? String else { return }
        if action == "listen" { return talk() }
        if action == "words" { return workflowWords(token, message["text"] as? String ?? "") }
        guard !listening || action == "cancel" else { return }
        let effect = run.accept(token, action: action, number: message["number"] as? Int ?? 0,
                                text: message["text"] as? String ?? "", now: uptime)
        if effect == nil { ui(run.payload) }
        drive(run, effect)
    }

    func listenForWorkflow(_ run: WorkflowRun) {
        workflowVoiceID = run.id
        voice.stop()
        voiceSource = nil
        listening = true
        ears.speaking(nil)
        voice.chime(.listen)
        ears.listen(patience: 10, hints: hints, deaf: 0.2)
        refresh()
    }

    func workflowWords(_ token: String, _ words: String) {
        guard let run = workflow, run.id == token, !locked, desk == nil else { return }
        if Speech.isHush(words) { return stop() }
        let result = run.control(token, words: words, now: uptime)
        if result == nil {
            ui(run.payload)
            return
        }
        drive(run, result)
    }

    private func checkWorkflow(_ run: WorkflowRun, _ token: String) -> Bool {
        guard workflow === run, run.id == token, busy, !locked, !scope.stopped,
              !ActionScope.stopped, files.isEmpty else { return false }
        guard uptime < run.expires else { stop(); return false }
        return true
    }

    private func renderWorkflow(_ run: WorkflowRun) {
        let token = run.id
        workflowExpiry?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.workflow?.id == token else { return }
            self.stop()
        }
        workflowExpiry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, run.expires - uptime), execute: work)
        if run.stage != .running && run.stage != .checking { revealDesk() }
        ui(run.payload)
    }

    func drive(_ run: WorkflowRun, _ effect: WorkflowRun.Effect?) {
        guard let effect, workflow === run, busy, !locked, !scope.stopped else { return }
        let token = run.id
        if workflowVoiceID != nil && workflowVoiceID != token {
            stopListening()
            if awaits { ears.standby(hints: hints) }
        }
        switch effect {
        case .cancel: stop()
        case .finish:
            let failed = run.stage != .complete
            let message = failed ? "I stopped because I couldn’t verify a step. Check the results before repeating it."
                : (hindi ? "\(run.completed) स्टेप पूरे हुए।" : "Completed \(run.completed) of \(run.steps.count) steps.")
            finishLocal(message, failed: failed, details: run.summary)
        case .render: renderWorkflow(run)
        case .execute(.workspace(let name)):
            renderWorkflow(run)
            ui(["t":"taskGone"])
            beginDesk(.resume(name))
        case .reveal(let url):
            #if PROBE
            if MacTools.dry { return stop() }
            #endif
            // This API offers no selection callback. Ask the user to check
            // Finder before any dependent action, including a timer.
            NSWorkspace.shared.activateFileViewerSelecting([url])
            drive(run, run.sentToFinder(token, now: uptime))
        case .execute, .search:
            renderWorkflow(run)
            let requestScope = scope
            localJob = Task {
                await ActionScope.$current.withValue(requestScope) {
                    guard checkWorkflow(run, token) else { return }
                    #if PROBE
                    if MacTools.dry { return stop() }
                    #endif
                    switch effect {
                    case .search(let request):
                        let result = await LocalSearch.run(request)
                        guard checkWorkflow(run, token) else { return }
                        drive(run, run.searched(token, result: result, now: uptime))
                    case .execute(let step):
                        let worked = await performStep(step, run: run)
                        guard checkWorkflow(run, token) else { return }
                        drive(run, run.ended(token, verified: worked,
                            message: worked ? step.receipt : "Unverified · check the app", now: uptime))
                    default: break
                    }
                }
            }
        }
    }

    private func performStep(_ step: WorkflowPlan.Step, run: WorkflowRun) async -> Bool {
        do {
            try ActionScope.check()
            switch step {
            case .timer(let minutes):
                let alarm = addAlarm(Double(minutes * 60), "Kairo task")
                return store.alarms.contains { $0.id == alarm.id }
            case .volume(let n): _ = try await tools.volume(["level": n])
            case .mute(let on): _ = try await tools.volume(["mute": on])
            case .app(let name):
                guard let (url, id) = MacTools.plannedApp(name),
                      run.matchesTarget(url.path + " · " + id) else { return false }
                _ = try await tools.launch(url, expected: id)
            case .workspace, .files: return false
            }
            return true
        } catch { return false }
    }
}

private extension WorkflowPlan.Step {
    var receipt: String {
        switch self {
        case .timer: return "Timer started"
        case .app: return "App opened"
        case .volume, .mute: return "Audio updated"
        default: return "Done"
        }
    }
}
