import AppKit
import AVFoundation
import ServiceManagement
import UserNotifications

/// The conductor: decides whose turn it is and tells the HUD what happened. Main thread only.
@MainActor final class Kairo {
    var ui: ([String: Any]) -> Void = { _ in }
    var present: () -> Void = {}, onScreen: () -> Bool = { true }
    let store = Store.shared, voice = Voice(), ears = Ears(), tools = MacTools()
    private(set) var brain: Thinking = Brain() // replaced at once by whichever service the person chose
    private var scope = ActionScope()
    private var localJob: Task<Void, Never>?
    func scopeForClaude(_ id: Int) -> ActionScope? {
        busy && id == turn && brain is Brain && !locked && !scope.stopped ? scope : nil
    }
    private func cancelWork() {
        scope.stop()
        localJob?.cancel()
        localJob = nil
        tools.shot = nil; tools.shotWindow = nil
        tools.hands.resetDraft()
    }
    private var localChat = LocalChat()
    private var lastCloudReply: Date?
    private var mcp: URL?
    private lazy var door = MCPServer(tools)

    struct Exchange { let q: String; var say = "", show = "", ms = 0, stopped = false }
    /// A question only the person can answer. `en` and `hi` are how it is asked out loud.
    struct Ask {
        let key, title, detail: String
        var always = true, lasts = false, en = "", hi = ""
        var manual: Bool { key == "external" || detail.count > 140 || detail.contains("\n") || title.count > 80 }
    }
    private struct Card { let id = UUID().uuidString, ask: Ask, done: CheckedContinuation<MacTools.Verdict, Never> }

    private var listening = false, busy = false, spoken = false, clean = true, turn = 0, started = Date(), phase = ""
    private var history: [Exchange] = [], cards: [Card] = [], cardClock: DispatchWorkItem?
    private var hindi = false, half = ""
    private var lastToolSucceeded = false
    private var followUp: FollowUpWindow?
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var attachedKeys: [URL: String] = [:]
    private var recent: [(String, Date)] = [], locked = false, facing = "", did: [String] = [], watch: Timer?
    private var files: [URL] = [], told = "", later: String?, clocks: [String: DispatchSourceTimer] = [:]
    private var link: (Bool, String) = (true, "Connecting"), names: [String: Label] = [:]
    var greetAloud = false

    init() {
        tools.host = self
        brain = thinker(); brain.on = { [weak self] e, t in self?.heard(e, t) }
        voice.onChunk = { [weak self] s, d in self?.ears.speaking(s); self?.ui(["t": "spoken", "text": s, "dur": d]); self?.refresh() }
        voice.onQuiet = { [weak self] in self?.ears.speaking(nil); self?.settle() }
        voice.onLevel = { [weak self] l, b in if self?.listening == false { self?.level(l, b) } }
        ears.onLevel = { [weak self] l, b in if self?.listening == true { self?.level(l, b) } }
        ears.onPartial = { [weak self] s in if self?.listening == true, !s.isEmpty { self?.ui(["t": "partial", "text": s]) } }
        ears.onFinal = { [weak self] s in self?.finished(s) }
        ears.onWake = { [weak self] alone in self?.woken(alone) }
        ears.onTrouble = { [weak self] s in self?.listening = false; self?.complain(s); self?.rest() }
        applyVoice(); brain.think(deep: store.settings.deep)
        for a in store.alarms { a.at.timeIntervalSinceNow > -43200 ? arm(a) : cancelAlarm(a.id) }
    }
    func start() {
        locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
        for (n, on) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] { DistributedNotificationCenter.default().addObserver(forName: .init(n), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.lock(on) } } }
        dropPasted(); door.start { [weak self] u in onMain { self?.mcp = u; self?.brain.connect(u) } }; ears.warm(); Hands.follow()
        Task { // macOS asks for each of these once; the answers are the person's
            if store.settings.wake { if await Ears.allowed() { if !busy, !listening { rest() } } }
            #if !PROBE
            if store.settings.widget, !Hands.allowed, !askedHands { wantHands() } else { firstLook() }
            #endif
            pushSettings()
        }
    }
    func quit() { cancelWork(); dismissCards(); ears.stop(); voice.stop(); brain.quit(); dropPasted() }

    // MARK: Conversation

    func ask(_ raw: String, spoken s: Bool = false, loose: Bool = false) {
        let text = raw.trimmed; guard !locked, !text.isEmpty else { return }
        if Speech.isHush(text) { return stop() }
        if files.isEmpty, s, Speech.quick(text) == .nothing { Trace.note("ask", "only an acknowledgement"); spoken = false; refresh(); return rest() } // "okay", "thank you": heard, and there is nothing to do
        let route = store.settings.automatic ? AutoRoute(text, attached: !files.isEmpty, deep: store.settings.deep,
            continuingTask: (lastCloudReply?.timeIntervalSinceNow ?? -100) > -60) : nil
        let informational = Speech.blocksActions(text)
        let routine = informational || route?.explicit == true ? nil : Routine.invocation(text)
        let quick = files.isEmpty && routine == nil && route?.tryInstant != false ? tools.instant(text) : nil
        Trace.note("ask", "\(s ? loose ? "heard-after" : "spoken" : "typed") words=\(text.split(separator: " ").count) -> \(quick.map { "instant " + $0.now } ?? (routine == nil ? "model" : "routine"))")
        stopListening(); voice.stop(); interruptWork(); later = nil; scope = ActionScope(informational: informational, targetPID: Hands.target?.processIdentifier)
        turn += 1; busy = true; spoken = s; clean = true; started = Date(); names = [:]; lastToolSucceeded = false; half = ""
        hindi = Speech.isHindi(text) || hindi && text.split(separator: " ").count < 3; voice.hindi = hindi
        // Only a request that can use tools can authorize a later action in another app.
        if !informational && (route == nil || route?.destination == .groq || quick != nil || routine != nil) {
            recent = recent.filter { $0.1.timeIntervalSinceNow > -600 }.suffix(3) + [(text, Date())]
        }
        facing = Hands.target?.bundleIdentifier ?? ""
        history.append(Exchange(q: text)); if history.count > 40 { history.removeFirst() }
        ui(["t": "ask", "text": text]); refresh(); if awaits { ears.standby(hints: hints) }
        ActionScope.$current.withValue(scope) {
            if route != nil {
                lastCloudReply = nil
                if routine != nil || quick != nil { showRoute("On Mac · Command") }
            }
            if let routine {
                startRoutine(routine)
            } else if let quick {
                act(quick, text)
            } else if let route {
                switch route.destination {
                case .blocked:
                    finishLocal(route.text.isEmpty ? "Add a question after the model name." : "Local chat cannot read attachments. Remove them to chat locally.", failed: true)
                case .local:
                    showRoute("On Mac · Ollama")
                    chat(route.text, loose)
                case .groq:
                    showRoute("Cloud · Groq")
                    think(route.text, loose)
                }
            } else { think(text, loose) }
        }
    }
    #if PROBE // a request that no one is thinking about, so that single tools can be tried
    func pretendLock(_ on: Bool) { lock(on) }
    func pretend(_ text: String, spoken s: Bool) { scope = ActionScope(); turn += 1; busy = true; spoken = s; clean = true; hindi = Speech.isHindi(text); voice.hindi = hindi; recent = [(text, Date())]; facing = ""; history.append(Exchange(q: text)); ui(["t": "ask", "text": text]); refresh(); if awaits { ears.standby(hints: hints) } }
    func pretendOver() { busy = false; ui(["t": "end", "ms": 0, "stopped": false]); settle() }
    #endif
    private func showRoute(_ label: String) {
        heard(.link(good: true, text: label), turn)
    }
    private func chat(_ text: String, _ loose: Bool) {
        let id = turn
        if store.settings.voiceOn { voice.begin() }
        localJob = Task {
            do {
                let answer = try await localChat.reply(text, loose: loose)
                guard id == turn, busy, !ActionScope.stopped else { return }
                localChat.remember(text, answer)
                var split = Splitter()
                let parts = split.feed(answer) + split.finish()
                for part in parts {
                    switch part {
                    case .say(let words): heard(.say(words), id)
                    case .show(let words): heard(.show(words), id)
                    }
                }
                heard(.done(stopped: false, trouble: nil), id)
            } catch {
                guard id == turn, busy, !ActionScope.stopped else { return }
                let help = (error as? LocalChat.Issue)?.message ?? "Open Ollama on this Mac and try again."
                heard(.done(stopped: false, trouble: .other(help + " Nothing was sent to Groq.")), id)
            }
        }
    }
    private func think(_ text: String, _ loose: Bool) {
        if store.settings.voiceOn { voice.begin() }
        let auto = store.settings.automatic
        let about = auto ? "" : Prompt.about(name: store.settings.name, memory: store.memory)
        let news = about == told ? nil : about
        told = about
        for file in files { if let key = attachedKeys[file] { scope.grant(key) } }
        attachedKeys.removeAll()
        let request = scope.informational ? "Explain only. No actions or private reads are authorized.\n" + text : text
        brain.ask(Prompt.message(request, spoken: spoken, loose: loose, files: files, about: news, front: Hands.name(Hands.target), did: auto ? [] : did), turn: turn)
        did = []
        files = []; showFiles()
    }
    /// Opening an app or turning the volume down needs no thinking, so it happens at once and Claude hears about it next time.
    private func act(_ job: MacTools.Instant, _ text: String) {
        let t = turn, i = history.count - 1; ui(["t": "tool", "id": "now", "label": job.now, "detail": job.what])
        localJob = Task {
            guard t == turn, !ActionScope.stopped else { return }
            let r = await job.run(); guard t == turn, busy, !ActionScope.stopped else { return }
            guard r.ok else {
                ui(["t": "tool", "id": "now", "done": true, "text": "\(job.now) \(job.what) did not work", "error": true])
                return finishLocal("I couldn't verify that command. Check the app before trying again. I didn't retry it.", failed: true)
            }
            let s = hindi ? Roman.from(r.hi) : r.en
            scope.stop()
            busy = false
            if !store.settings.automatic { did.append("“\(text)”: \(r.en)") }
            history[i].say = s; history[i].ms = Int(Date().timeIntervalSince(started) * 1000)
            Trace.note("done", "instant \(history[i].ms)ms")
            ui(["t": "tool", "id": "now", "done": true, "text": s, "error": false]); ui(["t": "say", "d": s]); ui(["t": "end", "ms": history[i].ms, "stopped": false])
            if job.aloud, store.settings.voiceOn { voice.say(hindi ? r.hi : r.en) } else { voice.chime(.done) } // an answer is said, a deed only chimes
            settle()
        }
    }
    /// Hindi arrives in Devanagari for the voice and is shown in Roman letters, a whole word at a time.
    private func caption(_ d: String, last: Bool = false) {
        half += d; let cut = last ? half.endIndex : half.lastIndex { $0.isWhitespace }.map { half.index(after: $0) } ?? half.startIndex, s = String(half[..<cut]); half = String(half[cut...])
        guard !s.isEmpty, let i = history.indices.last else { return }; let own = history[i].q.has("\\p{Devanagari}", []), t = own ? s : Roman.from(s, opening: history[i].say.isEmpty || history[i].say.has("[.!?…][\"”’)]*\\s*$")); history[i].say += t; ui(["t": "say", "d": t])
    }

    private func heard(_ e: Brain.Event, _ t: Int) {
        if case .link(let good, let label) = e {
            if store.settings.automatic && t == 0 && busy { return }
            let text = store.settings.automatic && t == 0 ? "Automatic AI" : label
            link = (good, text)
            ui(["t": "link", "s": good ? "online" : "bad", "text": text])
            return
        }
        guard t == turn, busy, !history.isEmpty else { return }; let i = history.count - 1
        switch e {
        case .say(let d): caption(d); if store.settings.voiceOn { voice.feed(d) }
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
            if store.settings.automatic && localJob == nil && !stopped && trouble == nil { lastCloudReply = Date() }
            scope.stop(); tools.shot = nil; tools.shotWindow = nil; tools.hands.resetDraft(); caption("", last: true); tools.hands.rest()
            // A completed action can be the entire reply. Silence without an action
            // can indicate background talk, which must not start another window.
            clean = FollowUpWindow.hasReply(said: history[i].say, shown: history[i].show, toolSucceeded: lastToolSucceeded)
            busy = false; dismissCards(); history[i].ms = Int(Date().timeIntervalSince(started) * 1000); history[i].stopped = stopped; if stopped || trouble != nil { clean = false }
            Trace.note("done", "model \(history[i].ms)ms\(stopped ? " stopped" : "")\(trouble != nil ? " trouble" : "")")
            if stopped { voice.stop() } else { voice.flush() }
            ui(["t": "end", "ms": history[i].ms, "stopped": stopped]); if let trouble { explain(trouble) }
            if !voice.active { settle() } else { refresh() }
        default: break
        }
    }

    private func explain(_ t: Brain.Trouble) {
        var bad = true
        switch t {
        case .missing: complain("I need Claude Code to think, and it is not on this Mac. Install it from claude.com/claude-code and sign in, or choose another AI service in my settings.")
        case .signedOut: complain("I am signed out of Claude. Open Terminal, type claude, then type /login. After that, ask me again.")
        case .offline: complain("I cannot reach the AI service. Check the internet connection and ask again.")
        case .limit(let s): complain("Your Claude plan has reached its limit for now. \(s.clipped(160))")
        case .declined: bad = false; complain("The AI service declined to answer that one.")
        case .other(let s): complain("That did not work. \(s)")
        }
        if bad { link = (false, "Not connected"); ui(["t": "link", "s": "bad", "text": "Not connected"]) }
    }
    private func complain(_ s: String) { ui(["t": "notice", "text": s, "bad": true, "caption": true]); if store.settings.sayErrors(spoken) { voice.say(s) } else { voice.chime(.fail) }; refresh() }

    /// Everything has gone quiet: announce what was waiting, keep the conversation open, or rest.
    private func settle() {
        guard !voice.active, !listening else { return refresh() }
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
    private func rest() { followUp = nil; if awaits { ears.standby(hints: hints) } else { ears.stop() } }

    private func interruptWork() {
        cancelWork()
        if busy {
            brain.interrupt()
            busy = false
            turn += 1
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            if let i = history.indices.last { history[i].stopped = true; history[i].ms = ms }
            ui(["t": "end", "ms": ms, "stopped": true])
        }
        dismissCards()
        spoken = false
    }
    func stop() { stopListening(); voice.stop(); interruptWork(); ui(["t": "quiet"]); refresh(); rest() }
    func hush() { stopListening(); voice.stop(); spoken = false; ui(["t": "quiet"]); refresh(); rest() }
    func fresh() { stop(); attachedKeys.removeAll(); turn += 1; busy = false; history = []; told = ""; did = []; recent = []; files = []; showFiles(); dropPasted(); localChat = LocalChat(); lastCloudReply = nil; brain.reset(); ui(["t": "cleared"]); phase = ""; refresh() }

    private func level(_ l: Float, _ b: [Float]) { ui(["t": "level", "l": Double(l), "b": b.map { (Double($0) * 100).rounded() / 100 }]) }
    private func refresh() {
        let s = listening ? "listening" : voice.sounding ? "speaking" : busy || voice.active ? "thinking" : "idle", now = "\(s)\(busy)"
        if now != phase {
            phase = now
            ui(["t": "state", "s": s, "busy": busy, "follow": listening && followUp != nil])
        }
    }

    // MARK: Listening

    private var hints: [String] {
        let routes = store.settings.automatic ? ["Ask locally", "Ask Groq"] : []
        return ["Kairo", "काइरो", store.settings.name].filter { !$0.isEmpty } + routes + store.settings.routines.prefix(20).map(\.name)
    }
    func talk() {
        if listening { return ears.finishNow() }
        Task {
            guard await Ears.allowed() else { complain("I cannot hear you yet. Turn on Kairo under Microphone in System Settings, Privacy and Security."); return pane("Microphone") }
            if !cards.isEmpty { spoken = true; voice.stop(); return hearAnswer() }
            cutIn(); followUp = nil; tools.hands.prepare(); listen(patience: 8, chime: true)
        }
    }
    private func cutIn() { voice.stop(); ears.speaking(nil); interruptWork(); later = nil }
    private func listen(patience: Double, chime: Bool) {
        if locked { return rest() }
        listening = true; refresh(); if chime { voice.chime(.listen) }
        ears.listen(patience: patience, hints: hints, loose: followUp != nil); if store.settings.voiceOn { voice.preload() }; brain.warm()
    }
    /// A permission card can be answered out loud: "yes", "haan bhej do", "nahi", or what should be different.
    private func hearAnswer() { if locked || cards.isEmpty { return }; listening = true; ears.speaking(nil); refresh(); voice.chime(.listen); ears.listen(patience: 12, hints: hints, deaf: 0.2) }
    /// Waiting for its name. Never behind a locked screen: whoever is in the room then may not be the person.
    private var awaits: Bool { store.settings.wake && !locked }
    private func lock(_ on: Bool) { locked = on; if on { stop(); ears.stop() } else if !busy, !listening { rest() } }
    private func stopListening() { followUp = nil; if listening { listening = false; ears.stop() } }
    private func finished(_ s: String) {
        guard listening else { return }; listening = false
        if let c = cards.first {
            refresh(); if awaits { ears.standby(hints: hints) }
            guard !s.isEmpty else { return } // the card stays up for a click
            if Speech.isHush(s) { return stop() }
            let q = [c.ask.en, Roman.from(c.ask.hi)]
            if q.contains(where: { Speech.echoes(s, $0) }) { return hearAnswer() }
            let decision = Speech.consent(s)
            if decision == .no { return answer(c.id, "deny") }
            if decision == .yes && !c.ask.manual {
                voice.chime(.heard)
                return answer(c.id, "once")
            }
            ui(["t": "notice", "text": c.ask.manual ? "Review the full request on screen." : "Still waiting. Say yes or no, or say stop to change the request."])
            if !c.ask.manual { hearAnswer() }
            return
        }
        if s.isEmpty { spoken = false; refresh(); return rest() }
        let loose = followUp != nil
        if let window = followUp {
            let model = store.settings.automatic && s.has(#"^ask (?:locally|groq)\b"#)
            let question = history.last?.say.trimmed.hasSuffix("?") == true
            switch window.next(s, now: uptime, answeringQuestion: question,
                               explicit: model || Routine.invocation(s) != nil) {
            case .stop: return stop()
            case .resume(let remaining):
                Trace.note("follow", "ignored, \(Int(remaining))s left")
                phase = ""
                return listen(patience: remaining, chime: false)
            case .submit: break
            }
        }
        voice.chime(.heard); ask(s, spoken: true, loose: loose)
    }
    private func woken(_ alone: Bool) {
        guard !locked else { ears.stop(); return }
        tools.hands.prepare(); if alone { voice.chime(.listen); return }
        if cards.isEmpty { cutIn(); followUp = nil; if !onScreen() { present() } } else { voice.stop(); ears.speaking(nil) }
        listening = true; refresh(); if store.settings.voiceOn { voice.preload() }; brain.warm()
    }

    // MARK: Permission cards

    private func granted(_ a: Ask) -> Bool { a.always && store.settings.allowed[a.key] != nil || a.lasts && scope.granted(a.key) }
    func approval(_ a: Ask) async -> MacTools.Verdict {
        guard !locked, busy, !ActionScope.stopped else { return .no }
        #if !PROBE
        guard ActionScope.current === scope else { return .no }
        #endif
        if granted(a) { return .yes }
        return await withCheckedContinuation { k in cards.append(Card(ask: a, done: k)); if cards.count == 1 { showCard() } }
    }
    private func render(_ c: Card) {
        ui(["t": "approve", "id": c.id, "title": c.ask.title, "detail": c.ask.detail,
            "always": c.ask.always, "task": c.ask.lasts, "manual": c.ask.manual])
    }
    private func showCard() {
        guard let c = cards.first else { return }
        if granted(c.ask) { return answer(c.id, "once") } // allowed a moment ago, on the card before it
        if !onScreen() { present() }
        render(c)
        if c.ask.manual || !spoken { voice.chime(.listen) } else if store.settings.voiceOn { voice.say(hindi ? c.ask.hi : c.ask.en) } else { hearAnswer() } // asked out loud when the request was
        let w = DispatchWorkItem { [weak self] in self?.answer(c.id, "silence") }; cardClock = w; DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: w)
    }
    func answer(_ id: String, _ d: String) {
        guard let c = cards.first, c.id == id else { return }; cards.removeFirst(); cardClock?.cancel(); ui(["t": "approveGone", "id": id])
        if listening { listening = false; ears.stop(); if awaits { ears.standby(hints: hints) } }; voice.stop(); if store.settings.voiceOn, busy { voice.begin() }
        let permit = !locked && busy && scope.allows(d, task: c.ask.lasts, always: c.ask.always)
        if permit && d == "always" { store.settings.allowed[c.ask.key] = Self.permission(c.ask); pushSettings() }
        if permit && d == "task" { scope.grant(c.ask.key) }
        if !permit { scope.blockActions() }
        refresh()
        c.done.resume(returning: permit ? .yes : d == "silence" ? .silence : .no)
        showCard()
    }
    /// Did the person choose this app themselves, by having it in front when they asked or by naming it?
    func chose(_ id: String, _ name: String) -> Bool { id == facing || recent.contains { Speech.mentions($0.0, name) } }
    private func dismissCards() { let all = cards; cards = []; cardClock?.cancel(); for c in all { ui(["t": "approveGone", "id": c.id]); c.done.resume(returning: .no) } }
    private static func permission(_ a: Ask) -> String {
        ["screen": "look at the screen", "clipboard": "read the clipboard", "files.find": "search files by name and contents", "files.read": "read files", "hands": "click, type and read in the app in front"][a.key] ?? (a.key.hasPrefix("app:") ? a.title.swap("^Use (.*) for this\\?$", "use $1 even when it was not mentioned") : "run the shortcut “\(a.key.replacingOccurrences(of: "shortcut:", with: ""))”")
    }

    // MARK: Switches that only the person can turn on, in System Settings

    private func pane(_ p: String) { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(p)") { NSWorkspace.shared.open(u) } }
    func permit(_ k: String) { if k == "hands" { wantHands() } else if k == "screen" { wantScreen() } else { Task { if await Ears.allowed() { pushSettings(); if store.settings.wake, !busy, !listening { rest() } } else { pane("Microphone") } } } }
    /// Asked up front, one after the other, so that no request stops in the middle later to send the person to System Settings.
    private func firstLook() { if store.settings.widget, Hands.allowed, !CGPreflightScreenCaptureAccess(), UserDefaults.standard.string(forKey: "askedScreen") != Self.build { wantScreen() } }
    /// macOS ties its permission to the exact build, so each new build asks once.
    private static let build = (try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { "\(Int($0.timeIntervalSince1970))" } ?? "?"
    private var askedHands: Bool { UserDefaults.standard.string(forKey: "askedHands") == Self.build }
    /// Seeing the screen is the way into apps that cannot be read. macOS asks once; after that its settings are shown.
    func wantScreen() {
        #if !PROBE
        if UserDefaults.standard.string(forKey: "askedScreen") == Self.build { pane("ScreenCapture") } else { UserDefaults.standard.set(Self.build, forKey: "askedScreen"); CGRequestScreenCaptureAccess() }
        #endif
    }
    /// Show where typing and clicking are switched on, and notice when they are.
    func wantHands() {
        #if PROBE
        return
        #else
        if askedHands { pane("Accessibility") } else { UserDefaults.standard.set(Self.build, forKey: "askedHands"); Hands.request() }
        watch?.invalidate(); let end = Date().addingTimeInterval(600)
        watch = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] t in MainActor.assumeIsolated {
            guard let self else { return t.invalidate() }; if Hands.allowed { t.invalidate(); self.pushSettings(); self.voice.chime(.done); self.ui(["t": "notice", "text": self.hindi ? "Typing aur clicking chalu hai." : "Typing and clicking are on."]); self.firstLook() } else if Date() > end { t.invalidate() }
        } }
        #endif
    }

    // MARK: Files dropped on the window

    func attach(_ urls: [URL]) {
        let all = urls.map { $0.resolvingSymlinksInPath().standardizedFileURL }
        for u in all where !files.contains(u) && files.count < 6 { files.append(u); attachedKeys[u] = try? FileAccess.key(u) }
        showFiles(); ui(["t": "view", "v": "focus"]); if !all.allSatisfy(files.contains) { ui(["t": "notice", "text": "Six files at a time is the most I can take.", "bad": true]) }
    }
    func attach(image b64: String) {
        guard let d = Data(base64Encoded: b64), let i = NSImage(data: d)?.cgImage(forProposedRect: nil, context: nil, hints: nil), let j = MacTools.jpeg(i) else { return }
        try? FileManager.default.createDirectory(at: Self.pasted, withIntermediateDirectories: true)
        let u = Self.pasted.appendingPathComponent("Pasted image \(Int(Date().timeIntervalSince1970) % 100000).jpg"); if (try? j.write(to: u)) != nil { attach([u]) }
    }
    /// Pasted pictures last as long as the conversation they were pasted into.
    private static let pasted = FileManager.default.temporaryDirectory.appendingPathComponent("Kairo")
    private func dropPasted() { try? FileManager.default.removeItem(at: Self.pasted) }
    func detach(_ i: Int) { if files.indices.contains(i) { attachedKeys[files.remove(at: i)] = nil; showFiles() } }
    private func showFiles() { ui(["t": "files", "list": files.map(\.lastPathComponent)]) }

    // MARK: Personal routines

    private func routineError(_ message: String) { ui(["t": "routineResult", "error": message]) }

    func saveRoutine(_ old: String, _ name: String, _ steps: String) {
        let r = Routine(name: name.trimmed, lines: steps.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty })
        var list = store.settings.routines
        if list.contains(where: { $0.name != old && Routine.normalize($0.name) == Routine.normalize(r.name) }) {
            return routineError("This name is already in use.")
        }
        do { _ = try prepare(r) }
        catch { return routineError((error as? Routine.Issue)?.message ?? "Check your steps.") }
        if let i = list.firstIndex(where: { $0.name == old }) { list[i] = r } else { list.append(r) }
        store.settings.routines = list
        pushSettings()
        ui(["t": "routineResult", "saved": r.name])
    }

    func removeRoutine(_ name: String) {
        store.settings.routines.removeAll { $0.name == name }
        pushSettings()
    }

    func runRoutine(_ name: String) {
        guard store.settings.routines.contains(where: { $0.name == name }) else { return }
        ask("Run routine " + name)
    }

    /// Resolve every app before the first action so a missing app has no side effects.
    private func prepare(_ routine: Routine) throws -> [(String, MacTools.Args)] {
        try routine.plan().map { step -> (String, MacTools.Args) in
            switch step {
            case .open(let name):
                guard let (url, score) = MacTools.match(name), score == 200,
                      let id = Bundle(url: url)?.bundleIdentifier, !Hands.isClosed(id) else {
                    throw Routine.Issue("Choose an installed app by its full name. I cannot open “\(name)” in a routine.")
                }
                return ("open_app", ["name": name])
            case .volume(let level): return ("volume", ["level": level])
            case .mute(let mute): return ("volume", ["mute": mute])
            case .timer(let minutes): return ("timer", ["action": "set", "seconds": minutes * 60, "label": routine.name])
            }
        }
    }

    private func startRoutine(_ key: String) {
        guard files.isEmpty else { return finishLocal("Remove attachments before running a routine.", failed: true) }
        guard let routine = store.settings.routines.first(where: { Routine.normalize($0.name) == key }) else {
            return finishLocal("I could not find this routine. Check its name in Settings.", failed: true)
        }
        let plan: [(String, MacTools.Args)]
        do { plan = try prepare(routine) }
        catch { return finishLocal((error as? Routine.Issue)?.message ?? "Check this routine in Settings.", failed: true) }
        let id = turn
        localJob = Task {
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

    private func finishLocal(_ message: String, failed: Bool) {
        guard let i = history.indices.last else { return }
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        busy = false
        clean = !failed
        scope.stop()
        history[i].ms = ms
        caption(message, last: true)
        ui(["t": "end", "ms": ms, "stopped": failed])
        if store.settings.voiceOn { voice.say(message) } else { voice.chime(failed ? .fail : .done) }
        settle()
    }

    // MARK: Timers

    func addAlarm(_ seconds: Double, _ label: String) -> Alarm {
        let a = Alarm(id: "t" + UUID().uuidString.lowercased(), label: label, at: Date().addingTimeInterval(seconds)); store.alarms.append(a); store.alarms.sort { $0.at < $1.at }; arm(a); showTimers()
        #if !PROBE
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
        #endif
        return a
    }
    func cancelAlarm(_ id: String) { clocks.removeValue(forKey: id)?.cancel(); store.alarms.removeAll { $0.id == id }; showTimers() }
    private func arm(_ a: Alarm) { // wall-clock time, so a timer still ends on time after the Mac sleeps
        let t = DispatchSource.makeTimerSource(queue: .main); t.schedule(wallDeadline: .now() + max(0.5, a.at.timeIntervalSinceNow)); t.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.ring(a) } }; clocks[a.id] = t; t.resume()
    }
    private func ring(_ a: Alarm) {
        cancelAlarm(a.id); let late = -a.at.timeIntervalSinceNow > 90, what = a.label.isEmpty ? "timer" : a.label.has("(timer|alarm)$") ? a.label : "\(a.label) timer"
        let text = late ? "Your \(what) ended at \(a.at.formatted(date: .omitted, time: .shortened)), while I was off." : "Your \(what) is done."
        voice.chime(.alarm); ui(["t": "notice", "text": text])
        if !onScreen() { let c = UNMutableNotificationContent(); c.title = "Kairo"; c.body = text; UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: a.id, content: c, trigger: nil)) }
        if busy || voice.active || listening { later = text } else { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in MainActor.assumeIsolated { guard let self else { return }; if self.busy || self.voice.active || self.listening { self.later = text } else { self.announce(text) } } } }
    }
    private func announce(_ s: String) { spoken = false; ui(["t": "line", "text": s, "speaking": store.settings.voiceOn, "alert": true]); if store.settings.voiceOn { voice.say(s) } }
    private func showTimers() { ui(["t": "timers", "list": store.alarms.map { ["id": $0.id, "label": $0.label, "at": $0.at.timeIntervalSince1970 * 1000] as [String: Any] }]) }

    // MARK: Memory and settings

    func addMemory(_ t: String) -> String { let id = "m" + UUID().uuidString.lowercased(); store.memory.append(Memory(id: id, text: t, at: Date())); pushSettings(); return id }
    func dropMemory(_ id: String) -> Bool { let n = store.memory.count; store.memory.removeAll { $0.id == id }; pushSettings(); return store.memory.count < n }
    func revoke(_ key: String) { scope.revoke(key); store.settings.allowed[key] = nil; pushSettings() }

    // MARK: Who does the thinking

    private func thinker() -> Thinking {
        var s = store.settings.service
        #if PROBE
        if let j = ProcessInfo.processInfo.environment["KAIRO_SERVICE"], let t = try? JSONDecoder().decode(Service.self, from: Data(j.utf8)) { s = t }
        #endif
        if s.wire == "cli" {
            let cli = Brain()
            cli.onSend = door.bind
            return cli
        }
        return Remote(s, key: Keys.get(s), tools: tools)
    }
    /// The person picks a service and, for most, pastes a key. The conversation starts afresh, because another model knows nothing of the old one.
    func chooseBrain() {
        guard let (s, key) = BrainPanel.ask(current: store.settings.service) else { return }
        if let key, !Keys.set(s, key) {
            let alert = NSAlert()
            alert.messageText = "Could not save the key"
            alert.informativeText = "Check access to your login Keychain. Your AI service has not changed."
            alert.runModal()
            return
        }
        stop(); brain.quit()
        localChat = LocalChat()
        lastCloudReply = nil
        var settings = store.settings
        settings.service = s
        if !settings.canSwitch { settings.automatic = false }
        store.settings = settings
        brain = thinker(); brain.on = { [weak self] e, t in self?.heard(e, t) }; brain.think(deep: store.settings.deep)
        if let mcp { brain.connect(mcp) }
        turn += 1; busy = false; told = ""; did = []; recent = []; pushSettings()
        ui(["t": "notice", "text": "Now thinking with \(s.label), \(s.source)."]); Trace.note("service", s.id)
    }

    func change(_ k: String, _ v: Any, preview: Bool, first: Bool = false) {
        let s = (v as? String ?? "").trimmed.replacingOccurrences(of: "\n", with: " ").clipped(60), on = v as? Bool ?? false, n = (v as? NSNumber)?.doubleValue ?? 1
        switch k {
        case "name": store.settings.name = s.clipped(40); applyVoice(); if first { announceFirst() }
        case "sound": store.settings.sound = s; applyVoice(); if preview, !s.isEmpty, !store.settings.name.isEmpty { sample("Hello, \(store.settings.name).") }
        case "voice": if Voice.all.contains(where: { $0.id == s }) { store.settings.voice = s; applyVoice(); if preview { sample("This is how I will sound from now on.") } }
        case "speed": store.settings.speed = min(1.3, max(0.8, n)); applyVoice(); if preview { sample("I will speak at this pace.") }
        case "voiceOn": store.settings.voiceOn = on; if !on { voice.stop(); ui(["t": "quiet"]); refresh() }
        case "deep": store.settings.deep = on; brain.think(deep: on)
        case "automatic":
            guard store.settings.canSwitch, store.settings.automatic != on else { break }
            store.settings.automatic = on
            fresh()
            showRoute(on ? "Automatic AI" : store.settings.service.label)
        case "follow":
            store.settings.follow = on
            if !on, followUp != nil { stopListening(); refresh(); rest() }
        case "followSeconds":
            if let seconds = Int(exactly: n), FollowUpWindow.durations.contains(seconds) {
                store.settings.followSeconds = seconds
            }
        case "widget": store.settings.widget = on
        case "wake":
            if on { Task { if await Ears.allowed() { store.settings.wake = true; if !listening { ears.standby(hints: hints) } } else { complain("Wake on Kairo needs the microphone. Turn on Kairo under Microphone in System Settings, Privacy and Security.") }; pushSettings() } }
            else { store.settings.wake = false; if !listening { ears.stop() } }
        case "login": do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { ui(["t": "notice", "text": "Open at login could not be changed: \(error.localizedDescription)", "bad": true]) }
        default: break
        }
        pushSettings()
    }
    private func applyVoice() { let s = store.settings; voice.persona = s.voice; voice.speed = s.speed; voice.name = s.name; voice.sound = s.sound }
    private func sample(_ s: String) { if store.settings.voiceOn, !busy { voice.say(s) } }
    private func announceFirst() { let t = "Good to meet you, \(store.settings.name). Ask me anything, or say Kairo and just talk."; ui(["t": "line", "text": t, "speaking": store.settings.voiceOn]); if store.settings.voiceOn { voice.say(t) } }

    private func pushSettings() { ui(["t": "settings", "settings": payload()]) }
    private func payload() -> [String: Any] {
        let s = store.settings
        return ["routines": s.routines.map { ["name": $0.name, "steps": $0.lines.joined(separator: "\n")] },
                "name": s.name, "sound": s.sound, "voiceOn": s.voiceOn, "deep": s.deep, "speed": s.speed, "wake": s.wake, "follow": s.follow, "followSeconds": s.followSeconds, "widget": s.widget, "hands": Hands.allowed, "screen": CGPreflightScreenCaptureAccess(), "mic": AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, "login": SMAppService.mainApp.status == .enabled, "voice": s.voice,
                "voices": Voice.all.map { ["id": $0.id, "name": $0.name, "note": $0.note] }, "memory": store.memory.map { ["id": $0.id, "text": $0.text] }, "allowed": s.allowed.sorted { $0.value < $1.value }.map { ["id": $0.key, "title": $0.value] },
                "canSwitch": s.canSwitch, "automatic": s.automatic,
                "brain": "\(s.service.label), \(s.service.source)",
                "about": s.automatic ? "Automatic AI uses separate conversations for Ollama and Groq. Weather data by Open-Meteo.com." : "Answers come from \(s.service.label), \(s.service.source). Listening and speaking happen on this Mac. Weather data by Open-Meteo.com."]
    }

    // MARK: The HUD has (re)loaded

    func ready() {
        let h = Calendar.current.component(.hour, from: Date()), name = store.settings.name, hi = h < 5 ? "Still up" : h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening"
        let greet = name.isEmpty ? "\(h < 5 ? "Hello" : hi). I am Kairo. What should I call you?" : "\(hi), \(name). What are we working on?".swap("^Still up, (.*?)\\. What", "Still up, $1? What"), aloud = greetAloud && store.settings.voiceOn && history.isEmpty
        greetAloud = false; phase = ""; ui(["t": "init", "greet": history.isEmpty ? greet : "", "speaking": aloud, "settings": payload()])
        ui(["t": "link", "s": link.1 == "Connecting" ? "" : link.0 ? "online" : "bad", "text": link.1]); showTimers(); showFiles()
        for (i, e) in history.enumerated() where i < history.count - 1 || !busy { ui(["t": "ask", "text": e.q]); ui(["t": "say", "d": e.say]); ui(["t": "show", "d": e.show]); ui(["t": "end", "ms": e.ms, "stopped": e.stopped]); ui(["t": "quiet"]) }
        if let c = cards.first { render(c) }
        refresh(); if aloud { voice.say(greet) }
    }
}

extension Settings { func sayErrors(_ spoken: Bool) -> Bool { spoken && voiceOn } }

/// How a tool call reads in the activity feed.
struct Label {
    let now, what, done, failed: String
    init(_ tool: String, _ i: [String: Any]) {
        func s(_ k: String) -> String { (i[k] as? String ?? "").trimmed.replacingOccurrences(of: "\n", with: " ").clipped(90) }
        func file(_ k: String) -> String { (s(k) as NSString).lastPathComponent }
        func l(_ a: String, _ b: String, _ c: String, _ d: String? = nil) -> (String, String, String, String) { (a, b, c, d ?? "Could not finish: \(a.lowercased())\(b.isEmpty ? "" : " " + b)") }
        let host = URL(string: s("url"))?.host?.swap("^www\\.", "") ?? s("url"), t: (String, String, String, String)
        switch tool.replacingOccurrences(of: "mcp__mac__", with: "") {
        case "web_search": t = l("Searching the web", s("query"), "Searched the web: \(s("query"))", "The search gave nothing")
        case "read_page": t = l("Reading", host, "Read \(host)", "Could not read \(host)")
        case "WebSearch": t = l("Searching the web", s("query"), "Searched the web: \(s("query"))")
        case "WebFetch": t = l("Reading", host, "Read \(host)", "Could not read \(host)")
        case "open_app": t = l("Opening", s("name"), "Opened \(s("name"))", "Could not open \(s("name"))")
        case "quit_app": t = l("Quitting", s("name"), "Asked \(s("name")) to quit", "Could not quit \(s("name"))")
        case "open_url": t = l("Opening", host, "Sent \(host) to the browser", "Could not open \(host)")
        case "weather": t = l("Checking the weather", s("place"), "Checked the weather in \(s("place"))", "No weather for \(s("place"))")
        case "calculate": t = l("Calculating", "", "Calculated", "The calculation failed")
        case "system_status": t = l("Checking this Mac", "", "Checked this Mac")
        case "volume": t = l("Adjusting", "volume", i.isEmpty ? "Checked the volume" : "Set the volume")
        case "display": t = l("Adjusting", "display", i.isEmpty ? "Checked the display" : "Changed the display")
        case "music": t = l("Music", s("action").replacingOccurrences(of: "_", with: " "), "Music: \(s("action").replacingOccurrences(of: "_", with: " "))", "Music did not respond")
        case "timer": t = l("Timer", s("label"), s("action") == "set" ? "Set a timer\(s("label").isEmpty ? "" : ": " + s("label"))" : s("action") == "cancel" ? "Cancelled a timer" : "Checked the timers")
        case "look_at_screen": t = l("Looking at your screen", "", "Looked at your screen", "Did not look at your screen")
        case "read_clipboard": t = l("Reading the clipboard", "", "Read the clipboard", "Did not read the clipboard")
        case "copy_to_clipboard": t = l("Copying", "", "Copied to the clipboard")
        case "find_files": let q = s("name").isEmpty ? s("contains") : s("name"); t = l("Searching your files", q, "Searched your files\(q.isEmpty ? "" : ": " + q)", "Did not search your files")
        case "read_file": t = l("Reading", file("path"), "Read \(file("path"))", "Did not read \(file("path"))")
        case "open_file": t = l("Opening", file("path"), "Opened \(file("path"))", "Could not open \(file("path"))")
        case "calendar": t = l("Checking your calendar", "", "Checked your calendar", "Could not check your calendar")
        case "add_event": t = l("Adding to your calendar", s("title"), "Added to your calendar: \(s("title"))", "Could not add \(s("title"))")
        case "reminders": t = l("Checking your reminders", "", "Checked your reminders", "Could not check your reminders")
        case "add_reminder": t = l("Adding a reminder", s("title"), "Added a reminder: \(s("title"))", "Could not add the reminder")
        case "create_note": t = l("Writing a note", s("title"), "Wrote a note: \(s("title"))", "Could not write the note")
        case "draft_email": t = l("Drafting an email", s("subject"), "Drafted an email: \(s("subject"))", "Could not open a draft")
        case "list_shortcuts": t = l("Checking your shortcuts", "", "Checked your shortcuts")
        case "read_window": t = l("Reading the window", "", "Read the window", "Could not read the window")
        case "click": t = l("Clicking", s("name"), "Click requested", "Click unverified")
        case "message": t = l("Messaging", s("to"), "Send attempted", "Send incomplete")
        case "type_text": t = l("Typing", s("text"), "Typed: \(s("text"))", "Typing unverified")
        case "press_keys": t = l("Pressing", s("keys"), "Sent \(s("keys"))", "Key press unverified")
        case "scroll": t = l("Scrolling", s("direction"), "Scroll requested", "Scroll unverified")
        case "send": t = l("Sending", s("to"), "Send attempted", "Send incomplete")
        case "run_shortcut": t = l("Running", s("name"), "Ran \(s("name"))", "Did not run \(s("name"))")
        case "remember": t = l("Remembering", "", "Remembered: \(s("text"))", "Could not store that")
        case "forget": t = l("Forgetting", "", "Forgot a memory", "Could not forget that")
        case "kairo_settings": t = l("Changing my settings", "", "Changed my settings", "Could not change my settings")
        case let other: t = l("Using \(other)", "", "Used \(other)")
        }
        (now, what, done, failed) = t
    }
}
