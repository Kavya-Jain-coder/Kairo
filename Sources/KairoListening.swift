import AppKit

extension Kairo {
    // MARK: Listening

    var hints: [String] {
        let routes = store.settings.automatic ? ["Ask locally", "Ask Groq"] : []
        var words = ["Kairo", "काइरो", store.settings.name].filter { !$0.isEmpty }
        words += routes
        words += WorkspaceIntent.speechHints
        words += store.settings.routines.prefix(20).map(\.name)
        return words
    }
    func talk() {
        guard !locked, !practice.active else { return }
        if let session = study, let notes = session.notes {
            notes.cancel()
            voice.stop()
            noteEvent(session,["interrupted":true])
        }
        let generation = talkGeneration
        if listening { return ears.finishNow() }
        Task {
            let allowed = await Ears.allowed()
            guard !locked, !practice.active, generation == talkGeneration else { return }
            pushSettings()
            guard allowed else {
                if let session = study, session.notes != nil {
                    return noteEvent(session, ["error":"Enable microphone and speech access in Settings or use the keyboard."])
                }
                return micHelp()
            }
            if let study {
                guard study.state == .ready else { return }
                voice.stop()
                voiceSource = nil
                listening = true
                ears.speaking(nil)
                voice.chime(.listen)
                ears.listen(patience:10, hints:hints, deaf:0.2)
                return refresh()
            }
            if let workflow, desk == nil { return listenForWorkflow(workflow) }
            if !cards.isEmpty { spoken = true; voice.stop(); return hearAnswer() }
            cutIn(); followUp = nil; tools.hands.prepare(); listen(patience: 8, chime: true)
        }
    }
    private func cutIn() { voice.stop(); interruptWork(); later = nil }
    func listen(patience: Double, chime: Bool) {
        if locked { return rest() }
        voiceSource = followUp == nil ? .talk : .follow
        listening = true; refresh(); if chime { voice.chime(.listen) }
        ears.listen(patience: patience, hints: hints, loose: followUp != nil); if store.settings.voiceOn { voice.preload() }; brain.warm()
    }
    func hearAnswer() {
        guard !locked, let card = cards.first else { return }
        voiceSource = nil
        answeringCardID = card.id
        listening = true; ears.speaking(nil); refresh(); voice.chime(.listen)
        ears.listen(patience: 12, hints: hints, deaf: 0.2)
    }
    /// Waiting for its name. Never behind a locked screen: whoever is in the room then may not be the person.
    var awaits: Bool { study == nil && !practice.active && store.settings.wake && !locked && Ears.authorized }
    func lock(_ on: Bool) { locked = on; if on { liveCheck.clear(); stop(); ears.stop() } else if !busy, !listening { rest() } }
    func unsubmittedVoice() {
        if listening, cards.isEmpty, let voiceSource { liveCheck.empty(voiceSource) }
        voiceSource = nil
    }
    func stopListening() { workflowVoiceID = nil; unsubmittedVoice(); answeringCardID = nil; followUp = nil; if listening { listening = false; ears.stop() } }
    func finished(_ transcript: String) {
        guard listening, !practice.active else { return }
        let source = voiceSource
        voiceSource = nil
        listening = false
        if study != nil {
            refresh()
            return studyWords(study?.notes == nil ? Speech.spokenInput(transcript) : transcript.trimmed)
        }
        if let token = workflowVoiceID {
            workflowVoiceID = nil
            refresh()
            if awaits { ears.standby(hints: hints) }
            return workflowWords(token, transcript)
        }
        let expected = answeringCardID
        answeringCardID = nil
        if let c = cards.first {
            refresh(); if awaits { ears.standby(hints: hints) }
            guard expected == c.id, !transcript.trimmed.isEmpty else { return }
            if c.review != nil { return fileReply(c.id, text: transcript) }
            let prompts = [c.ask.en, c.ask.hi, Roman.from(c.ask.hi)]
            switch PermissionReply.evaluate(transcript, manual: c.ask.manual, prompts: prompts) {
            case .stop: return stop()
            case .deny: return answer(c.id, "deny")
            case .allowOnce:
                voice.chime(.heard)
                return answer(c.id, "once")
            case .pending:
                ui(["t": "notice", "text": c.ask.manual ? "Review the full request on screen." : "Still waiting. Say yes or no, or say stop to change the request."])
                if !c.ask.manual { hearAnswer() }
                return
            }
        }
        guard expected == nil else { return rest() }
        let s = Speech.spokenInput(transcript)
        if transcript.has(#"[\p{Cf}\p{Zl}\p{Zp}]"#), WorkflowPlan.read(s, attached: false) != nil {
            refresh()
            return rest()
        }
        if s.isEmpty {
            if let source { liveCheck.empty(source) }
            spoken = false; refresh(); return rest()
        }
        let loose = followUp != nil
        if let window = followUp {
            let model = store.settings.automatic && s.has(#"^ask (?:locally|groq)\b"#)
            let question = history.last?.say.trimmed.hasSuffix("?") == true
            switch window.next(s, now: uptime, answeringQuestion: question,
                               explicit: model || NoteIntent.matches(s) || StudyIntent.matches(s) || WorkflowPlan.read(s, attached: false) != nil || Routine.invocation(s) != nil || WorkspaceIntent.parse(s) != nil ||
                                PersonalIntent.parse(s, saved: Set(personal.snapshot.entries.map(\.label))) != nil) {
            case .stop: return stop()
            case .resume(let remaining):
                Trace.note("follow", "ignored, \(Int(remaining))s left")
                phase = ""
                return listen(patience: remaining, chime: false)
            case .submit: break
            }
        }
        voice.chime(.heard); ask(s, spoken: true, loose: loose, via: source)
    }
    func woken(_ alone: Bool) {
        guard !locked, !practice.active else { ears.stop(); return }
        guard study == nil else { return }
        if alone { voice.chime(.listen); return }
        guard awaits else { ears.stop(); return }
        if let workflow, desk == nil {
            workflowVoiceID = workflow.id
            voiceSource = nil
            voice.stop()
            listening = true
            return refresh()
        }
        voiceSource = cards.isEmpty ? .wake : nil
        answeringCardID = cards.first?.id
        tools.hands.prepare()
        if cards.isEmpty { cutIn(); followUp = nil; if !onScreen() { present() } } else { voice.stop() }
        listening = true; refresh(); if store.settings.voiceOn { voice.preload() }; brain.warm()
    }
}
