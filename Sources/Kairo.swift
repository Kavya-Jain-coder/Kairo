import AppKit
import AVFoundation
import ServiceManagement
import UserNotifications

/// The conductor: decides whose turn it is and tells the HUD what happened. Main thread only.
@MainActor final class Kairo {
    var ui: ([String: Any]) -> Void = { _ in }
    var present: () -> Void = {}, onScreen: () -> Bool = { true }
    let store = Store.shared, voice = Voice(), ears = Ears(), tools = MacTools()
    let practice = PracticeSession()
    var study: StudySession?
    var workflow: WorkflowRun?
    var workflowExpiry: DispatchWorkItem?
    var workflowVoiceID: String?
    let turns = CommandTurns()
    var liveCheck: LiveCheck { turns.live }
    var turn: Int { turns.id }
    var voiceSource: LiveCheck.Source?
    var talkGeneration = 0
    let desks = DeskLibrary(url: Store.dir.appendingPathComponent("workspaces.json"))
    var revealDesk: () -> Void = {}
    var desk: DeskReview?
    var deskTimer: DispatchWorkItem?
    var deskPresentationTimer: DispatchWorkItem?
    var deskPresentedID: String?
    var deskPrompted = false
    let personal = PersonalLibrary(url: Store.dir.appendingPathComponent("personal.json"))
    private(set) var brain: Thinking = Brain() // replaced at once by whichever service the person chose
    var scope = ActionScope()
    var localJob: Task<Void, Never>?
    func scopeForClaude(_ id: Int) -> ActionScope? {
        busy && id == turn && replySource == .selected && brain is Brain && !locked && !scope.stopped ? scope : nil
    }
    func cancelWork() {
        closeStudy()
        clearWorkflow()
        closeDesk()
        scope.stop()
        localJob?.cancel()
        localJob = nil
        tools.shot = nil; tools.shotWindow = nil
        tools.hands.resetDraft()
    }
    var localChat = LocalChat()
    var lastCloudReply: Date?
    var recentPreference: RecentPreference?
    var fileSelection: LocalSearch.Selection?
    var fileGeneration = UUID()
    var lastApp: OpenedApp?
    var lastAnswer: LastAnswer?
    var replySource: LastAnswer.Source?
    var speechBuffer: String? = ""
    private var mcp: URL?
    private lazy var door = MCPServer(tools)

    struct Exchange {
        let q: String
        var say = "", show = "", ms = 0, stopped = false
        var fileRows: [[String: String]] = []
        var display: [String: Any] {
            if fileRows.isEmpty { return ["t": "show", "d": show] }
            return ["t": "fileMatches", "rows": fileRows]
        }
    }
    /// A question only the person can answer. `en` and `hi` are how it is asked out loud.
    struct Ask {
        let key, title, detail: String
        var always = true, lasts = false, en = "", hi = ""
        var manual: Bool { key == "workspace" || key == "routine" || key == "dictation" || key == "web.search" || key == "local.search" || key == "file.reveal" || key == "file.copyPath" || key == "memory" || key == "recipient" || key == "external" || detail.count > 140 || detail.contains("\n") || title.count > 80 }
    }
    struct CardReply {
        let decision: MacTools.Verdict
        var review: LocalSearch.Review? = nil
    }
    struct Card {
        let id = UUID().uuidString
        let ask: Ask
        let review: LocalSearch.Review?
        let done: CheckedContinuation<CardReply, Never>
        var allowAfter: TimeInterval = 0
    }

    var listening = false, busy = false, spoken = false, clean = true, started = Date(), phase = ""
    var answeringCardID: String?
    var history: [Exchange] = [], cards: [Card] = [], cardClock: DispatchWorkItem?
    var hindi = false, half = ""
    var lastToolSucceeded = false
    var awaitingFirstPart = false
    var followUp: FollowUpWindow?
    var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var attachedKeys: [URL: String] = [:]
    var recent: [(String, Date)] = [], locked = false, facing = "", did: [String] = [], watch: Timer?
    var files: [URL] = [], told = "", later: String?, clocks: [String: DispatchSourceTimer] = [:]
    var link: (Bool, String) = (true, "Connecting"), names: [String: Label] = [:]
    var greetAloud = false

    init() {
        tools.host = self
        brain = thinker(); brain.on = { [weak self] e, t in self?.heard(e, t) }
        voice.onChunk = { [weak self] text, duration in
            guard let self else { return }
            ears.speaking(text)
            if let session = study, session.notes != nil { noteEvent(session, ["caption":text]) }
            else { ui(["t":"spoken", "text":text, "dur":duration]) }
            refresh()
        }
        voice.onOutputFailure = { [weak self] in
            if let self, let session = self.study, session.notes != nil {
                return self.noteEvent(session, ["error":"Could not play the draft. Check Sound output."])
            }
            self?.ui(["t": "notice", "bad": true, "text": "Could not play the reply. Check Sound → Output or run Kairo --check-voice."])
        }
        voice.onStop = { [weak ears = self.ears] in ears?.speaking(nil) }
        voice.onQuiet = { [weak self] in self?.ears.speaking(nil); self?.settle() }
        voice.onLevel = { [weak self] l, b in if self?.listening == false { self?.level(l, b) } }
        ears.onLevel = { [weak self] l, b in if self?.listening == true { self?.level(l, b) } }
        ears.onPartial = { [weak self] s in if self?.listening == true, self?.study == nil, !s.isEmpty { self?.ui(["t": "partial", "text": s]) } }
        ears.onFinal = { [weak self] s in self?.finished(s) }
        ears.onWake = { [weak self] alone in self?.woken(alone) }
        ears.onTrouble = { [weak self] message in
            guard let self else { return }
            unsubmittedVoice()
            listening = false
            if let session = study, session.notes != nil {
                noteEvent(session, ["error":"Speech was interrupted. Try again or use the keyboard."])
                refresh()
            } else { complain(message) }
            rest()
        }
        applyVoice(); brain.think(deep: store.settings.deep)
        for a in store.alarms { a.at.timeIntervalSinceNow > -43200 ? arm(a) : cancelAlarm(a.id) }
    }
    func start() {
        locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
        for (n, on) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] { DistributedNotificationCenter.default().addObserver(forName: .init(n), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.lock(on) } } }
        if greetAloud, store.settings.voiceOn, !locked { voice.prepareForLaunch() }
        dropPasted(); door.start { [weak self] u in onMain { self?.mcp = u; self?.brain.connect(u) } }; Hands.follow()
        // Inspect existing grants only. A first launch must never request access.
        refreshAccess()
    }
    func refreshAccess() {
        if awaits, !busy, !listening {
            ears.warm()
            ears.standby(hints: hints)
        } else if !Ears.authorized, !listening { ears.stop() }
        pushSettings()
    }
    func handleLiveCheck(_ request: [String: Any], foreground: Bool) {
        guard foreground, !locked else { return }
        let idle = !busy && !listening && !practice.active && cards.isEmpty && desk == nil
        liveCheck.request(request, canStart: idle && !voice.active && files.isEmpty && Ears.authorized,
                          canLogWake: idle && awaits)
    }

    func handlePractice(_ request: [String: Any], foreground: Bool) {
        guard let id = request["id"] as? String, let action = request["action"] as? String else { return }
        if action == "close" {
            if practice.id == id { closePractice() }
            return
        }
        guard foreground, !locked else {
            closePractice()
            return practice.send(["t": "practice", "id": id, "step": "busy"])
        }
        if action != "open" { return practice.request(request) }
        guard !id.isEmpty, id.utf8.count <= 64, !practice.active else { return }
        guard !busy, !listening, !voice.active, cards.isEmpty, files.isEmpty, desk == nil else {
            return practice.send(["t": "practice", "id": id, "step": "busy"])
        }
        talkGeneration &+= 1
        ears.stop()
        expireFiles()
        practice.open(id)
    }

    func closePractice() {
        guard practice.active else { return }
        practice.close()
        if !locked, !busy, !listening { rest() }
    }

    func tryClock(_ language: String) {
        guard !practice.active else { return }
        // Only a predefined example can reach the clock. No text, tools or AI dispatch.
        guard let example = Speech.ClockExample(rawValue: language),
              !locked, !busy, !listening, cards.isEmpty, files.isEmpty else { return }
        spoken = false
        voice.stop()
        expireFiles()
        voice.hindi = example != .en
        announce(example.answer())
    }
    func quit() { expireFiles(); liveCheck.clear(); practice.close(); cancelWork(); dismissCards(); ears.stop(); voice.stop(); brain.quit(); dropPasted() }

    // MARK: Conversation

    func ask(_ raw: String, spoken s: Bool = false, loose: Bool = false, selectedRoutine: Routine? = nil, via source: LiveCheck.Source? = nil) {
        let text = raw.trimmed; guard !locked, !practice.active, !text.isEmpty else { return }
        if raw.has(#"[\p{Cf}\p{Zl}\p{Zp}]"#), WorkflowPlan.read(text, attached: false) != nil {
            return ui(["t":"notice", "bad":true, "text":"Remove hidden characters from the plan. Nothing ran."])
        }
        if let workflow {
            if desk == nil { workflowWords(workflow.id, text) }
            else if Speech.isHush(text) || Speech.consent(text) == .no { stop() }
            return
        }
        if Speech.isHush(text) { return stop() }
        if study != nil { return studyWords(text) }
        if selectedRoutine == nil, NoteIntent.matches(text) { return startStudy(picker:true,writing:true) }
        if selectedRoutine == nil, StudyIntent.matches(text) { return startStudy(guided:StudyIntent.guided(text)) }
        let reply = Speech.consent(text)
        // A text entry cannot substitute for clicking a specific card. Do
        // not turn a reply to that card into a fresh model request either.
        if let card = cards.first, let reply {
            if reply == .no { return answer(card.id, "deny") }
            return ui(["t": "notice", "text": "Review the request and use the on-screen buttons."])
        }
        guard let plan = CommandPlan(text, spoken: s, automatic: store.settings.automatic,
            attached: !files.isEmpty, deep: store.settings.deep,
            continuingTask: (lastCloudReply?.timeIntervalSinceNow ?? -100) > -60,
            personalKeys: Set(personal.snapshot.entries.map(\.label)), selectedRoutine: selectedRoutine,
            consent: reply, resolveDevice: { tools.instant($0) }) else {
            Trace.note("ask", "only an acknowledgement")
            spoken = false; refresh(); return rest()
        }
        let app = lastApp, answer = lastAnswer, preference = recentPreference
        let selection = fileSelection
        expireFiles()
        clearReferences()
        Trace.note("ask", "\(s ? loose ? "heard-after" : "spoken" : "typed") words=\(text.split(separator: " ").count) -> \(plan.trace)")
        stopListening(); voice.stop(); interruptWork(); later = nil; scope = ActionScope(informational: plan.informational, targetPID: Hands.target?.processIdentifier)
        turns.begin(spoken: s, source: source)
        busy = true; spoken = s; clean = true; started = Date(); names = [:]; lastToolSucceeded = false; half = ""
        hindi = store.settings.replyLanguage.usesHindi(text, previous: hindi); voice.hindi = hindi
        if plan.canReferenceTarget {
            recent = recent.filter { $0.1.timeIntervalSinceNow > -600 }.suffix(3) + [(text, Date())]
        }
        facing = Hands.target?.bundleIdentifier ?? ""
        let display = plan.display
        history.append(Exchange(q: display)); if history.count > 40 { history.removeFirst() }
        ui(["t": "ask", "text": display]); refresh(); if awaits { ears.standby(hints: hints) }
        ActionScope.$current.withValue(scope) {
            if plan.resetCloudContext { lastCloudReply = nil }
            if let label = plan.routeLabel { showRoute(label) }
            switch plan.operation {
            case .workflow(let task):
                beginWorkflow(task)
            case .follow(let reference):
                follow(reference, text: text, loose: loose, app: app, answer: answer)
            case .instant(let job, let remember):
                act(job, text, remember: remember)
            case .missing(let missing):
                explainMissing(missing)
            case .selectedProvider:
                think(text, loose)
            case .routed(let route):
                switch route.destination {
                case .workspace(let request):
                    showRoute("On Mac · Workspace")
                    beginDesk(request)
                case .personal(let request):
                    showRoute("On Mac · Personal memory")
                    handlePersonal(request, previous: preference)
                case .routine(let request):
                    showRoute("On Mac · Routine")
                    startRoutine(request)
                case .messageReminder:
                    showRoute("On Mac · Reminder")
                    finishLocal(hindi ? "कोई रिमाइंडर नहीं बना और कोई मैसेज नहीं भेजा। नाम और समय Reminders में डालें।" : "I didn’t set a reminder or send a message. To keep the contact private, add the name and time in Reminders.", failed: true)
                case .dictation(let request):
                    showRoute("On Mac · Dictation")
                    handleDictation(request)
                case .search(let request):
                    handleSearch(request, selection: selection)
                case .clarify:
                    showRoute("On Mac · Clarify")
                    if route.exactLaunch {
                        return finishLocal(hindi ? "इस नाम का ऐप नहीं मिला। कोई वेबसाइट नहीं खोली।" : "I couldn't find that exact app on this Mac. I didn't open a website.", failed: false)
                    }
                    finishLocal(hindi ? "मैं यह कमांड पक्की नहीं कर पाया। ऐप या काम का नाम साफ़ बोलो।" : "I couldn't confirm that command. Try one action with a specific target, like “open Notes” or “scroll down”.", failed: false)
                case .blocked:
                    finishLocal(route.text.isEmpty ? "Add a question after the model name." : "Local chat cannot read attachments. Remove them to chat locally.", failed: true)
                case .local:
                    showRoute("On Mac · Ollama")
                    chat(route.text, loose)
                case .groq:
                    showRoute("Cloud · Groq")
                    think(route.text, loose)
                }
            }
        }
    }
    #if PROBE // a request that no one is thinking about, so that single tools can be tried
    func pretendLock(_ on: Bool) { lock(on) }
    func pretend(_ text: String, spoken s: Bool) { scope = ActionScope(); turns.invalidate(); busy = true; spoken = s; clean = true; hindi = Speech.isHindi(text); voice.hindi = hindi; recent = [(text, Date())]; facing = ""; history.append(Exchange(q: text)); ui(["t": "ask", "text": text]); refresh(); if awaits { ears.standby(hints: hints) } }
    func pretendOver() { busy = false; ui(["t": "end", "ms": 0, "stopped": false]); settle() }
    #endif
    func showRoute(_ label: String) {
        heard(.link(good: true, text: label), turn)
    }
    private func explainMissing(_ missing: Speech.Quick.Missing) {
        let message: String
        switch missing {
        case .accessibility:
            message = hindi ? "स्क्रॉल और कीबोर्ड के लिए Kairo की Settings में Mac खोलकर Accessibility चालू करो।"
                : "For scrolling and keyboard shortcuts, open Kairo Settings → Mac → Typing and clicking in other apps."
        case .outputVolume:
            message = hindi ? "इस डिवाइस का वॉल्यूम बदल नहीं पाया। Mac की Sound settings में Output देखो।"
                : "I can't change this device’s volume. Check Sound → Output in System Settings."
        case .namedApp:
            message = hindi ? "ऐप की पहचान नहीं हुई। Applications में उसका नाम देखो।"
                : "I couldn't identify that app. Check its name in Applications."
        }
        finishLocal(message, failed: true)
    }

    private func handleDictation(_ request: DictationIntent) {
        switch request {
        case .attachment:
            return finishLocal("Remove attachments before dictating. Nothing was sent.", failed: true)
        case .cancelled:
            return finishLocal(hindi ? "मैंने कुछ टाइप या सेंड नहीं किया।" : "I didn't type or send anything.", failed: false)
        case .clarify:
            return finishLocal(hindi ? "पूरा निर्देश फिर से बोलो, जैसे रिया को मैसेज भेजो कि मैं देर से आऊँगा।" : "Try “Type the words” followed by your text, or “Message Sam saying” followed by the message.", failed: false)
        case .type, .message: break
        }
        let id = turn
        localJob = Task {
            guard id == turn, busy, !ActionScope.stopped else { return }
            #if PROBE
            if MacTools.dry { return finishLocal("Skipped dictation in dry run.", failed: false) }
            #endif
            do {
                try await tools.dictate(request)
                guard id == turn, busy, !ActionScope.stopped else { return }
                if case .type = request {
                    return finishLocal(hindi ? "टेक्स्ट टाइप कर दिया।" : "I typed the text.", failed: false)
                }
            } catch {
                guard id == turn, busy, !ActionScope.stopped else { return }
                if case .type = request {
                    return finishLocal(hindi ? "मैं रुक गया। चुनी हुई फ़ील्ड देख लो।" : "I stopped. Check the selected field and its contents before trying again.", failed: true)
                }
            }
            if scope.sendStarted {
                finishLocal(hindi ? "भेजने की कोशिश की। चैट में देख लो।" : "I attempted to send it. Check the chat for delivery.", failed: false)
            } else {
                finishLocal(hindi ? "मैंने नहीं भेजा। सही चैट और ड्राफ़्ट देख लो।" : "I didn't send anything. Check the app, the exact contact name and whether the message field is empty.", failed: true)
            }
        }
    }

    // MARK: Switches that only the person can turn on, in System Settings

    private func pane(_ p: String) { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(p)") { NSWorkspace.shared.open(u) } }
    func micHelp() {
        complain("Microphone is off. You can keep typing or turn on Kairo in System Settings → Privacy & Security → Microphone.", recovery: "mic")
    }
    func permit(_ k: String) {
        guard !locked else { return }
        switch k {
        case "hands": wantHands()
        case "screen": wantScreen()
        case "mic":
            Task {
                let allowed = await Ears.allowed()
                guard !locked else { return }
                if allowed { refreshAccess() } else { pane("Microphone") }
            }
        default: return
        }
    }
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
            guard let self else { return t.invalidate() }; if Hands.allowed { t.invalidate(); self.pushSettings(); self.voice.chime(.done); self.ui(["t": "notice", "text": self.hindi ? "Typing aur clicking chalu hai." : "Typing and clicking are on."]) } else if Date() > end { t.invalidate() }
        } }
        #endif
    }

    // MARK: Files dropped on the window

    func attach(_ urls: [URL]) {
        invalidateFileReview()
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
    func dropPasted() { try? FileManager.default.removeItem(at: Self.pasted) }
    func detach(_ i: Int) { if files.indices.contains(i) { attachedKeys[files.remove(at: i)] = nil; showFiles() } }
    func showFiles() { ui(["t": "files", "list": files.map(\.lastPathComponent)]) }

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
        practice.cancelTake()
        cancelAlarm(a.id); let late = -a.at.timeIntervalSinceNow > 90, what = a.label.isEmpty ? "timer" : a.label.has("(timer|alarm)$") ? a.label : "\(a.label) timer"
        let text = late ? "Your \(what) ended at \(a.at.formatted(date: .omitted, time: .shortened)), while I was off." : "Your \(what) is done."
        voice.chime(.alarm); ui(["t": "notice", "text": text])
        if !onScreen() { let c = UNMutableNotificationContent(); c.title = "Kairo"; c.body = text; UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: a.id, content: c, trigger: nil)) }
        if busy || voice.active || listening { later = text } else { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in MainActor.assumeIsolated { guard let self else { return }; if self.busy || self.voice.active || self.listening { self.later = text } else { self.announce(text) } } } }
    }
    func announce(_ s: String) { spoken = false; ui(["t": "line", "text": s, "speaking": store.settings.voiceOn, "alert": true]); if store.settings.voiceOn { voice.say(s) } }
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
        turns.invalidate(); busy = false; told = ""; did = []; recent = []; pushSettings()
        ui(["t": "notice", "text": "Now thinking with \(s.label), \(s.source)."]); Trace.note("service", s.id)
    }

    func change(_ k: String, _ v: Any, preview: Bool) {
        let s = (v as? String ?? "").trimmed.replacingOccurrences(of: "\n", with: " ").clipped(60), on = v as? Bool ?? false, n = (v as? NSNumber)?.doubleValue ?? 1
        switch k {
        case "welcomePending": if v as? Bool == false { store.settings.welcomePending = false }
        case "name": store.settings.name = s.clipped(40); applyVoice()
        case "sound": store.settings.sound = s; applyVoice(); if preview, !s.isEmpty, !store.settings.name.isEmpty { sample("Hello, \(store.settings.name).") }
        case "voice": if Voice.all.contains(where: { $0.id == s }) { store.settings.voice = s; applyVoice(); if preview { sample("This is how I will sound from now on.") } }
        case "replyLanguage":
            if let value = ReplyLanguage(rawValue: s) { store.settings.replyLanguage = value }
        case "briefReplies": store.settings.briefReplies = on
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
        case "showWindowOnLaunch": store.settings.showWindowOnLaunch = on
        case "wake":
            if on, !locked {
                Task {
                    let allowed = await Ears.allowed()
                    guard !locked else { return }
                    store.settings.wake = allowed
                    if !allowed { micHelp() }
                    refreshAccess()
                }
            } else { store.settings.wake = false; if !listening { ears.stop() } }
        case "login": do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { ui(["t": "notice", "text": "Open at login could not be changed: \(error.localizedDescription)", "bad": true]) }
        default: break
        }
        pushSettings()
    }
    private func applyVoice() { let s = store.settings; voice.persona = s.voice; voice.speed = s.speed; voice.name = s.name; voice.sound = s.sound }
    private func sample(_ s: String) { if store.settings.voiceOn, !busy { voice.say(s) } }

    // MARK: The HUD has (re)loaded

    func ready() {
        invalidateFileReview()
        liveCheck.clear()
        closePractice()
        let h = Calendar.current.component(.hour, from: Date()), name = store.settings.name, hi = h < 5 ? "Still up" : h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening"
        let greet = name.isEmpty ? "\(h < 5 ? "Hello" : hi). What would you like to do?" : "\(hi), \(name). What are we working on?".swap("^Still up, (.*?)\\. What", "Still up, $1? What"), aloud = greetAloud && store.settings.voiceOn && history.isEmpty && !busy && !listening && !voice.active && !locked
        greetAloud = false; phase = ""; ui(["t": "init", "greet": history.isEmpty && !shouldWelcome ? greet : "", "speaking": aloud, "settings": payload()])
        ui(["t": "link", "s": link.1 == "Connecting" ? "" : link.0 ? "online" : "bad", "text": link.1]); showTimers(); showFiles()
        for (i, e) in history.enumerated() where i < history.count - 1 || !busy { ui(["t": "ask", "text": e.q]); ui(["t": "say", "d": e.say]); ui(e.display); ui(["t": "end", "ms": e.ms, "stopped": e.stopped]); ui(["t": "quiet"]) }
        if let c = cards.first { render(c) }
        if let desk { ui(desk.payload) }
        refresh(); if aloud { voice.say(greet) }
    }
}

extension Settings { func sayErrors(_ spoken: Bool) -> Bool { spoken && voiceOn } }
