import AppKit

extension Kairo {
    /// Resolve only the immediately preceding turn. No inferred target or
    /// replayed text becomes an authorization or a new model message.
    func follow(_ intent: ReferenceIntent, text: String, loose: Bool, app: OpenedApp?, answer: LastAnswer?) {
        guard files.isEmpty else {
            return finishLocal("Remove attachments first. No files were sent.", failed: true)
        }
        if intent == .closeApp {
            if store.settings.automatic { showRoute("On Mac · Command") }
            guard let app, app.valid(at: uptime) else {
                return finishLocal(hindi ? "कौन सा ऐप बंद करूँ? नाम के साथ दोबारा बोलो।" : "Which app should I quit? Say “close” followed by the app name.", failed: false)
            }
            return confirmQuit(app)
        }
        switch answer?.response(to: intent, now: uptime) ?? .unavailable {
        case .unavailable:
            if store.settings.automatic { showRoute("On Mac · Follow-up") }
            finishLocal(hindi ? "कृपया पूरा सवाल फिर से पूछो।" : "Please ask the full question again.", failed: false)
        case .replay(let words):
            if store.settings.automatic { showRoute("On Mac · Replay") }
            lastAnswer = answer
            voice.hindi = Speech.isHindi(words)
            finishLocal(words, failed: false)
        case .followUp(let source):
            scope.blockActions()
            if let requested = ReferenceIntent.language(in: text) {
                hindi = requested != .english
                voice.hindi = hindi
            }
            let task: String
            switch intent {
            case .anotherExample: task = "Give one new, different example of the topic of your last answer."
            case .continueExplanation: task = "Continue explaining the topic of your last answer."
            case .rephrase: task = "Rephrase only your last answer as requested below."
            case .repeatAnswer, .closeApp: return finishLocal("Please ask the full question again.", failed: false)
            }
            let request = task + " Do not use tools or repeat any action.\n" + text
            if source == .local {
                showRoute("On Mac · Ollama")
                chat(request, loose)
            } else {
                if store.settings.automatic { showRoute("Cloud · Groq") }
                think(request, loose)
            }
        }
    }

    private func confirmQuit(_ app: OpenedApp) {
        let id = turn
        localJob = Task {
            guard id == turn, busy, !ActionScope.stopped else { return }
            let question = Ask(key: "confirm", title: "Quit \(app.name)?", detail: "This closes the whole app. You may be asked to save your work.",
                               always: false, en: "Should I quit \(app.name)?", hi: "\(app.name) बंद कर दूँ?")
            let decision = await approval(question)
            guard id == turn, busy, !ActionScope.stopped else { return }
            guard decision == .yes else {
                return finishLocal(hindi ? "मैंने ऐप बंद नहीं किया।" : "I didn't quit the app.", failed: true)
            }
            let closed = await app.quit()
            guard id == turn, busy, !ActionScope.stopped else { return }
            if closed {
                finishLocal(hindi ? "\(app.name) बंद कर दिया।" : "Closed \(app.name).", failed: false)
            } else {
                finishLocal("I couldn't verify that \(app.name) quit. Check the app and any save dialog.", failed: true)
            }
        }
    }

    func chat(_ text: String, _ loose: Bool) {
        replySource = .local
        let id = turn
        awaitingFirstPart = true
        if store.settings.voiceOn { voice.begin() }
        localJob = Task {
            do {
                let answer = try await localChat.reply(text, loose: loose, guidance: store.settings.replyGuidance) { parts in
                    guard id == self.turn, self.busy, !ActionScope.stopped else { return }
                    for part in parts {
                        switch part {
                        case .say(let words): self.heard(.say(words), id)
                        case .show(let words):
                            // Speak the short answer while the longer details are still arriving.
                            if self.history.last?.show.isEmpty == true {
                                self.caption("", last: true)
                                if self.store.settings.voiceOn { self.voice.finishSentence() }
                            }
                            self.heard(.show(words), id)
                        }
                    }
                }
                guard id == turn, busy, !ActionScope.stopped else { return }
                localChat.remember(text, answer)
                heard(.done(stopped: false, trouble: nil), id)
            } catch {
                guard id == turn, busy, !ActionScope.stopped else { return }
                let help = LocalChat.failureMessage(error)
                heard(.done(stopped: false, trouble: .other(help + " Nothing was sent to Groq.")), id)
            }
        }
    }
    func think(_ text: String, _ loose: Bool) {
        replySource = .selected
        awaitingFirstPart = true
        if store.settings.voiceOn { voice.begin() }
        let auto = store.settings.automatic
        let about = auto ? "" : Prompt.about(name: store.settings.name, memory: store.memory)
        let news = about == told ? nil : about
        told = about
        for file in files { if let key = attachedKeys[file] { scope.grant(key) } }
        attachedKeys.removeAll()
        let request = scope.informational ? "Explain only. No actions or private reads are authorized.\n" + text : text
        brain.ask(Prompt.message(request, spoken: spoken, loose: loose, files: files, about: news, front: Hands.name(Hands.target), did: auto ? [] : did, guidance: store.settings.replyGuidance), turn: turn)
        did = []
        files = []; showFiles()
    }
    /// Opening an app or turning the volume down needs no thinking, so it happens at once and Claude hears about it next time.
    func act(_ job: MacTools.Instant, _ text: String, remember: Bool = true) {
        let t = turn, i = history.count - 1; ui(["t": "tool", "id": "now", "label": job.now, "detail": job.what])
        localJob = Task {
            await turns.perform(job, for: t, active: { self.busy }) { [self] r in
                guard r.ok else {
                    ui(["t": "tool", "id": "now", "done": true, "text": "\(job.now) \(job.what) did not work", "error": true])
                    return finishLocal("I couldn't verify that command. Check the app before trying again. I didn't retry it.", failed: true)
                }
                if let url = job.exactApp, let pid = scope.verifiedLaunch {
                    lastApp = OpenedApp(pid: pid, url: url, now: uptime)
                }
                if job.aloud { lastAnswer = LastAnswer(.instant, at: uptime, spoken: hindi ? r.hi : r.en) }
                let s = hindi ? Roman.from(r.hi) : r.en
                scope.stop()
                busy = false
                if remember && !store.settings.automatic { did.append("“\(text)”: \(r.en)") }
                history[i].say = s; history[i].ms = Int(Date().timeIntervalSince(started) * 1000)
                Trace.note("done", "instant \(history[i].ms)ms")
                ui(["t": "tool", "id": "now", "done": true, "text": s, "error": false]); ui(["t": "say", "d": s]); ui(["t": "end", "ms": history[i].ms, "stopped": false])
                if job.aloud, store.settings.voiceOn { voice.say(hindi ? r.hi : r.en) } else { voice.chime(.done) } // an answer is said, a deed only chimes
                settle()
            }
        }
    }
    /// Hindi arrives in Devanagari for the voice and is shown in Roman letters, a whole word at a time.
    func caption(_ d: String, last: Bool = false) {
        half += d; let cut = last ? half.endIndex : half.lastIndex { $0.isWhitespace }.map { half.index(after: $0) } ?? half.startIndex, s = String(half[..<cut]); half = String(half[cut...])
        guard !s.isEmpty, let i = history.indices.last else { return }; let own = history[i].q.has("\\p{Devanagari}", []), t = own ? s : Roman.from(s, opening: history[i].say.isEmpty || history[i].say.has("[.!?…][\"”’)]*\\s*$")); history[i].say += t; ui(["t": "say", "d": t])
    }

    func heard(_ e: Brain.Event, _ t: Int) {
        if case .link(let good, let label) = e {
            if store.settings.automatic && t == 0 && busy { return }
            let text = store.settings.automatic && t == 0 ? "Automatic AI" : label
            link = (good, text)
            ui(["t": "link", "s": good ? "online" : "bad", "text": text])
            return
        }
        guard t == turn, busy, !history.isEmpty else { return }; let i = history.count - 1
        if awaitingFirstPart {
            switch e {
            case .say, .show:
                awaitingFirstPart = false
                Trace.note("first", (localJob == nil ? "remote " : "local ") + Trace.ms(started))
            default: break
            }
        }
        switch e {
        case .say(let d):
            if let size = speechBuffer?.utf8.count {
                if size + d.utf8.count <= LastAnswer.replayLimit { speechBuffer?.append(d) }
                else { speechBuffer = nil }
            }
            caption(d); if store.settings.voiceOn { voice.feed(d) }
        case .show(let d): history[i].show += d; ui(["t": "show", "d": d])
        case .tool(let id, let name, let input):
            if ["WebSearch", "WebFetch"].contains(name) { scope.observeExternal() }
            let l = Label(name, input); names[id] = l; ui(["t": "tool", "id": id, "label": l.now, "detail": l.what])
        case .toolDone(let id, let failed):
            if let l = names[id] {
                lastToolSucceeded = !failed
                ui(["t": "tool", "id": id, "done": true, "text": failed ? l.failed : l.done, "error": failed])
            }
        case .done(let stopped, let trouble):
            scope.stop(); tools.shot = nil; tools.shotWindow = nil; tools.hands.resetDraft(); caption("", last: true); tools.hands.rest()
            // A completed action can be the entire reply. Silence without an action
            // can indicate background talk, which must not start another window.
            let end = LiveCheck.End.model(stopped: stopped, failed: trouble != nil,
                hasReply: FollowUpWindow.hasReply(said: history[i].say, shown: history[i].show, toolSucceeded: lastToolSucceeded))
            clean = end == .ended
            if store.settings.automatic && localJob == nil && clean { lastCloudReply = Date() }
            busy = false; dismissCards(); history[i].ms = Int(Date().timeIntervalSince(started) * 1000); history[i].stopped = stopped
            if clean, let replySource, !history[i].say.trimmed.isEmpty || !history[i].show.trimmed.isEmpty {
                lastAnswer = LastAnswer(replySource, at: uptime, spoken: speechBuffer ?? "")
            }
            let localFailure = replySource == .local
            replySource = nil
            speechBuffer = ""
            Trace.note("done", "model \(history[i].ms)ms\(stopped ? " stopped" : "")\(trouble != nil ? " trouble" : "")")
            if stopped { voice.stop() } else { voice.flush() }
            ui(["t": "end", "ms": history[i].ms, "stopped": stopped])
            if let trouble {
                explain(trouble, local: localFailure)
            } else if end == .issue {
                // No answer and no verified result. Repeating a command could duplicate an action.
                complain(hindi ? "जवाब नहीं मिला। कमांड दोहराने से पहले ऐप चेक करो।"
                               : "I didn’t get a reply. Check the app before repeating an action.")
            }
            liveCheck.finish(t, end)
            if !voice.active { settle() } else { refresh() }
        default: break
        }
    }

    private func explain(_ t: Brain.Trouble, local: Bool) {
        if local, case .other(let message) = t {
            return complain(message, recovery: "ai")
        }
        var bad = true
        switch t {
        case .missing: complain("I need Claude Code to think, and it is not on this Mac. Install it from claude.com/claude-code and sign in, or choose another AI service in my settings.", recovery: "ai")
        case .signedOut: complain("I am signed out of Claude. Open Terminal, type claude, then type /login. After that, ask me again.")
        case .offline: complain("I cannot reach the AI service. Check the internet connection and ask again.")
        case .limit(let s): complain("Your Claude plan has reached its limit for now. \(s.clipped(160))")
        case .declined: bad = false; complain("The AI service declined to answer that one.")
        case .other(let s): complain("That did not work. \(s)")
        }
        if bad { link = (false, "Not connected"); ui(["t": "link", "s": "bad", "text": "Not connected"]) }
    }
    func complain(_ s: String, recovery: String = "") { ui(["t": "notice", "text": s, "bad": true, "caption": true, "recovery": recovery]); if store.settings.sayErrors(spoken) { voice.say(s) } else { voice.chime(.fail) }; refresh() }

    /// Everything has gone quiet: announce what was waiting, keep the conversation open, or rest.
    func settle() {
        if study?.notes != nil { return refresh() }
        guard !practice.active, !voice.active, !listening else { return refresh() }
        if spoken, !cards.isEmpty { return hearAnswer() }
        guard !busy else { return refresh() }
        ui(["t": "quiet"]); refresh()
        if let l = later { later = nil; return announce(l) }
        let settings = store.settings
        let now = uptime
        followUp = FollowUpWindow(spoken: spoken, completed: clean, enabled: settings.follow,
                                  seconds: settings.followSeconds, now: now)
        spoken = false
        if let followUp { listen(patience: followUp.deadline - now, chime: false) }
        else { rest() }
    }
    func rest() { followUp = nil; if awaits { ears.standby(hints: hints) } else { ears.stop() } }

    func interruptWork() {
        if busy, let workflow, let i = history.indices.last {
            workflow.cancel(now: uptime)
            history[i].show = workflow.summary
            if !locked { ui(history[i].display) }
        }
        cancelWork()
        if busy {
            turns.invalidate()
            brain.interrupt()
            busy = false
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            if let i = history.indices.last { history[i].stopped = true; history[i].ms = ms }
            ui(["t": "end", "ms": ms, "stopped": true])
        }
        dismissCards()
        spoken = false
    }
    func clearReferences() {
        recentPreference = nil
        lastApp = nil
        lastAnswer = nil
        replySource = nil
        speechBuffer = ""
    }
    func stop() { expireFiles(); practice.close(); clearReferences(); lastCloudReply = nil; hindi = false; stopListening(); voice.stop(); interruptWork(); ui(["t": "quiet"]); refresh(); rest() }
    func hush() { if study != nil || workflow != nil { return stop() }; practice.close(); clearReferences(); lastCloudReply = nil; stopListening(); voice.stop(); spoken = false; ui(["t": "quiet"]); refresh(); rest() }
    func fresh() { liveCheck.clear(); stop(); attachedKeys.removeAll(); turns.invalidate(); busy = false; history = []; told = ""; did = []; recent = []; files = []; showFiles(); dropPasted(); localChat = LocalChat(); lastCloudReply = nil; brain.reset(); ui(["t": "cleared"]); phase = ""; refresh() }

    func level(_ l: Float, _ b: [Float]) { ui(["t": "level", "l": Double(l), "b": b.map { (Double($0) * 100).rounded() / 100 }]) }
    func refresh() {
        let s = listening ? "listening" : voice.sounding ? "speaking" : busy || voice.active ? "thinking" : "idle", now = "\(s)\(busy)"
        if now != phase {
            phase = now
            ui(["t": "state", "s": s, "busy": busy, "follow": listening && followUp != nil])
        }
    }
}
