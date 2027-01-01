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
    private let turns = CommandTurns()
    var liveCheck: LiveCheck { turns.live }
    private var turn: Int { turns.id }
    private var voiceSource: LiveCheck.Source?
    private var talkGeneration = 0
    let desks = DeskLibrary(url: Store.dir.appendingPathComponent("workspaces.json"))
    var revealDesk: () -> Void = {}
    private var desk: DeskReview?
    private var deskTimer: DispatchWorkItem?
    private var deskPresentationTimer: DispatchWorkItem?
    private var deskPresentedID: String?
    private var deskPrompted = false
    let personal = PersonalLibrary(url: Store.dir.appendingPathComponent("personal.json"))
    private(set) var brain: Thinking = Brain() // replaced at once by whichever service the person chose
    private var scope = ActionScope()
    private var localJob: Task<Void, Never>?
    func scopeForClaude(_ id: Int) -> ActionScope? {
        busy && id == turn && replySource == .selected && brain is Brain && !locked && !scope.stopped ? scope : nil
    }
    private func cancelWork() {
        closeDesk()
        scope.stop()
        localJob?.cancel()
        localJob = nil
        tools.shot = nil; tools.shotWindow = nil
        tools.hands.resetDraft()
    }
    private var localChat = LocalChat()
    private var lastCloudReply: Date?
    private var recentPreference: RecentPreference?
    private var fileSelection: LocalSearch.Selection?
    private var fileGeneration = UUID()
    private var lastApp: OpenedApp?
    private var lastAnswer: LastAnswer?
    private var replySource: LastAnswer.Source?
    private var speechBuffer: String? = ""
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
    private struct CardReply {
        let decision: MacTools.Verdict
        var review: LocalSearch.Review? = nil
    }
    private struct Card {
        let id = UUID().uuidString
        let ask: Ask
        let review: LocalSearch.Review?
        let done: CheckedContinuation<CardReply, Never>
        var allowAfter: TimeInterval = 0
    }

    private var listening = false, busy = false, spoken = false, clean = true, started = Date(), phase = ""
    private var answeringCardID: String?
    private var history: [Exchange] = [], cards: [Card] = [], cardClock: DispatchWorkItem?
    private var hindi = false, half = ""
    private var lastToolSucceeded = false
    private var awaitingFirstPart = false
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
        voice.onOutputFailure = { [weak self] in
            self?.ui(["t": "notice", "bad": true, "text": "Could not play the reply. Check Sound → Output or run Kairo --check-voice."])
        }
        voice.onStop = { [weak ears = self.ears] in ears?.speaking(nil) }
        voice.onQuiet = { [weak self] in self?.ears.speaking(nil); self?.settle() }
        voice.onLevel = { [weak self] l, b in if self?.listening == false { self?.level(l, b) } }
        ears.onLevel = { [weak self] l, b in if self?.listening == true { self?.level(l, b) } }
        ears.onPartial = { [weak self] s in if self?.listening == true, !s.isEmpty { self?.ui(["t": "partial", "text": s]) } }
        ears.onFinal = { [weak self] s in self?.finished(s) }
        ears.onWake = { [weak self] alone in self?.woken(alone) }
        ears.onTrouble = { [weak self] s in self?.unsubmittedVoice(); self?.listening = false; self?.complain(s); self?.rest() }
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
        if Speech.isHush(text) { return stop() }
        let reply = Speech.consent(text)
        // A text entry cannot substitute for clicking a specific card. Do
        // not turn a reply to that card into a fresh model request either.
        if let card = cards.first, let reply {
            if reply == .no { return answer(card.id, "deny") }
            return ui(["t": "notice", "text": "Review the request and use the on-screen buttons."])
        }
        let plan = selectedRoutine.map { AutoRoute(routine: $0) } ?? AutoRoute(text, attached: !files.isEmpty, deep: store.settings.deep,
            continuingTask: (lastCloudReply?.timeIntervalSinceNow ?? -100) > -60,
            personalKeys: Set(personal.snapshot.entries.map(\.label)))
        let protectedLaunch = plan.exactLaunch
        let route = store.settings.automatic || plan.handledOnDevice || protectedLaunch ? plan : nil
        let spokenCommand = !plan.handledOnDevice && files.isEmpty && s ? Speech.quick(text) : nil
        if spokenCommand == .nothing { Trace.note("ask", "only an acknowledgement"); spoken = false; refresh(); return rest() }
        let reference = plan.handledOnDevice || route?.explicit == true ? nil : ReferenceIntent.parse(text)
        let informational: Bool
        if case .routine(let request) = plan.destination {
            informational = request == .blocked
        } else {
            informational = reply != nil || !plan.reviewedLiteral && (Speech.blocksActions(text) || (reference != nil && reference != .closeApp))
        }
        let quick: MacTools.Instant?
        let missing: Speech.Quick.Missing?
        if plan.handledOnDevice && !plan.isSearch {
            quick = nil
            missing = nil
        } else if case let .search(search) = plan.destination {
            quick = search.instant.flatMap { tools.instant($0) }
            missing = nil
        } else {
            let candidate = files.isEmpty && reference == nil && route?.tryInstant != false
                ? (s ? spokenCommand : Speech.quick(text)) : nil
            quick = tools.instant(candidate)
            missing = quick == nil ? candidate?.missingRequirement : nil
        }
        let app = lastApp, answer = lastAnswer, preference = recentPreference
        let selection = fileSelection
        expireFiles()
        clearReferences()
        let kind = plan.handledOnDevice || missing != nil ? "built-in" : reference != nil ? "follow-up" : quick.map { "instant " + $0.now } ?? "model"
        Trace.note("ask", "\(s ? loose ? "heard-after" : "spoken" : "typed") words=\(text.split(separator: " ").count) -> \(kind)")
        stopListening(); voice.stop(); interruptWork(); later = nil; scope = ActionScope(informational: informational, targetPID: Hands.target?.processIdentifier)
        turns.begin(spoken: s, source: source)
        busy = true; spoken = s; clean = true; started = Date(); names = [:]; lastToolSucceeded = false; half = ""
        hindi = store.settings.replyLanguage.usesHindi(text, previous: hindi); voice.hindi = hindi
        // Only a request that can use tools can authorize a later action in another app.
        if !plan.handledOnDevice && reference == nil && missing == nil && !informational && (route == nil || route?.destination == .groq || quick != nil) {
            recent = recent.filter { $0.1.timeIntervalSinceNow > -600 }.suffix(3) + [(text, Date())]
        }
        facing = Hands.target?.bundleIdentifier ?? ""
        // Keep the proposed value on the review card, out of the conversation log.
        let display: String
        switch plan.destination {
        case .personal: display = "Personal memory"
        case .workspace: display = "Workspace"
        default: display = text
        }
        history.append(Exchange(q: display)); if history.count > 40 { history.removeFirst() }
        ui(["t": "ask", "text": display]); refresh(); if awaits { ears.standby(hints: hints) }
        ActionScope.$current.withValue(scope) {
            if route != nil {
                lastCloudReply = nil
                if plan.isSearch { showRoute(quick == nil ? "On Mac · Search" : "Web · Search") }
                else if quick != nil || missing != nil { showRoute("On Mac · Command") }
            }
            if let reference {
                follow(reference, text: text, loose: loose, app: app, answer: answer)
            } else if let quick {
                act(quick, text, remember: !plan.handledOnDevice)
            } else if let missing {
                explainMissing(missing)
            } else if let route {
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
                    if protectedLaunch {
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
            } else { think(text, loose) }
        }
    }
    #if PROBE // a request that no one is thinking about, so that single tools can be tried
    func pretendLock(_ on: Bool) { lock(on) }
    func pretend(_ text: String, spoken s: Bool) { scope = ActionScope(); turns.invalidate(); busy = true; spoken = s; clean = true; hindi = Speech.isHindi(text); voice.hindi = hindi; recent = [(text, Date())]; facing = ""; history.append(Exchange(q: text)); ui(["t": "ask", "text": text]); refresh(); if awaits { ears.standby(hints: hints) } }
    func pretendOver() { busy = false; ui(["t": "end", "ms": 0, "stopped": false]); settle() }
    #endif
    private func showRoute(_ label: String) {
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

    private func reviewGoogle(_ query: String) {
        let id = turn
        localJob = Task {
            guard id == turn, busy, !ActionScope.stopped else { return }
            let prompt = Ask(key: "web.search", title: "Send this search to Google?", detail: query, always: false)
            let choice = await approval(prompt)
            guard id == turn, busy, !ActionScope.stopped else { return }
            guard choice == .yes, let job = tools.instant(.find("google", query)) else {
                return finishLocal("I didn't search Google.", failed: true)
            }
            #if PROBE
            if MacTools.dry { return finishLocal("Skipped web search in dry run.", failed: false) }
            #endif
            showRoute("Web · Search")
            let result = await job.run()
            guard id == turn, busy, !ActionScope.stopped else { return }
            finishLocal(result.ok ? (hindi ? result.hi : result.en) : "I couldn't verify the search.", failed: !result.ok)
        }
    }

    private func handleSearch(_ request: SearchIntent, selection: LocalSearch.Selection?) {
        switch request {
        case .reveal(let number):
            reviewResult(.reveal, number: number, selection: selection)
        case .copyPath(let number):
            reviewResult(.copyPath, number: number, selection: selection)
        case .resultHelp:
            finishLocal(hindi ? "एक नतीजा चुनो। जैसे, दूसरी फ़ाइल का पाथ कॉपी करो।" : "After a file search, try “Show result 2 in Finder” or “Copy path for result 2”. Choose one result at a time.", failed: false)
        case .playback:
            finishLocal(hindi ? "कहाँ चलाना है? निजी रिकॉर्डिंग उसके ऐप में खोलो। मैंने ऑनलाइन कुछ नहीं खोजा।" : "Where should I play it? Open private recordings in their own app. For a public video, say “Play rain sounds on YouTube”. Nothing was searched.", failed: false)
        case .externalPlayer:
            finishLocal(hindi ? "वही ऐप खोलकर उसमें चलाओ। मैंने कहीं और नहीं खोजा।" : "Play that item in the app you named. I didn't search another service.", failed: false)
        case .reviewGoogle(let query):
            reviewGoogle(query)
        case .files(let folder, let filter):
            confirmSearch(LocalSearch.Request(folder, filter: filter))
        case .filters:
            finishLocal(hindi ? "फ़ाइल का प्रकार और फ़ोल्डर बताओ। जैसे Downloads mein latest 3 PDFs dikhao। एक बार में 1 से 12 फ़ाइलें चुनो।" : "Try “Show the latest 3 PDFs in Downloads”. Choose 1 to 12 results and a file type.", failed: false)
        case .clarify:
            finishLocal(hindi ? "कहाँ ढूँढूँ? पूरा सवाल फिर से बोलो, जैसे Downloads mein budget search karo या Google pe budget search karo।" : "Where should I search? Repeat the full request, like “Search Downloads for budget” or “Search Google for budget”.", failed: false)
        case .unsupported:
            finishLocal(hindi ? "मैं सिर्फ़ Downloads, Desktop और Documents में फ़ाइल के नाम ढूँढ सकता हूँ। मैंने कुछ नहीं भेजा।" : "I can search filenames in Downloads, Desktop or Documents. Try “Search Downloads for budget”. Nothing was sent.", failed: false)
        case .attachment:
            finishLocal("Remove the attachment before searching. Nothing was sent.", failed: true)
        case .blocked, .web:
            finishLocal(hindi ? "मैंने खोज नहीं की।" : "I didn't run a search.", failed: false)
        }
    }

    private func expireFiles() {
        guard fileSelection != nil else { return }
        fileSelection = nil
        ui(["t": "filesExpired"])
    }

    func invalidateFileReview() {
        expireFiles()
        fileGeneration = UUID()
        if let card = cards.first, ["file.reveal", "file.copyPath"].contains(card.ask.key) {
            answer(card.id, "deny")
        }
    }

    private func holdFiles(_ result: LocalSearch) {
        if let selection = result.selection(now: uptime) { rememberFiles(selection) }
    }

    private func rememberFiles(_ selection: LocalSearch.Selection) {
        fileSelection = selection
        let id = selection.id
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, selection.expiresAt - uptime)) { [weak self] in
            if self?.fileSelection?.id == id { self?.expireFiles() }
        }
    }

    // A row click and a spoken number use the same routing and approval.
    // Only the native session knows which file a row represents.
    func chooseResult(_ token: String, action: LocalSearch.ResultAction, foreground: Bool) {
        guard foreground, !locked, !busy, !practice.active, cards.isEmpty, desk == nil, files.isEmpty else { return }
        guard let number = fileSelection?.position(for: token, now: uptime) else {
            return ui(["t": "notice", "text": "That result is unavailable. Search again."])
        }
        switch action {
        case .reveal: ask("Show result \(number) in Finder")
        case .copyPath: ask("Copy path for result \(number)")
        }
    }

    private func fileQuestion(_ review: LocalSearch.Review) -> Ask {
        switch review.action {
        case .reveal:
            return Ask(key: "file.reveal", title: "Show result \(review.number) in Finder?",
                       detail: "Path from your home folder\n\(review.file.relative)\n\nSelect only. Finder may show a preview.",
                       always: false)
        case .copyPath:
            return Ask(key: "file.copyPath", title: "Copy full path for result \(review.number)?",
                       detail: "\(review.file.absolute)\n\nReplace the clipboard on this Mac with this text. Other apps may read it.",
                       always: false)
        }
    }

    // Retire the old ID synchronously. Only the new card can resume the
    // single waiting task, with the exact review that was finally approved.
    func changeResult(_ id: String, number: Int, foreground: Bool) {
        guard foreground, !locked, busy, files.isEmpty, !scope.stopped,
              let card = cards.first, card.id == id, let original = card.review else { return }
        guard let next = LocalSearch.Review(replacing: original, with: number, now: uptime) else {
            return answer(id, "deny")
        }
        cardClock?.cancel()
        stopListening()
        if awaits { ears.standby(hints: hints) }
        cards[0] = Card(ask: fileQuestion(next), review: next, done: card.done, allowAfter: uptime + 0.45)
        ui(["t": "approveGone", "id": id])
        showCard()
        refresh()
    }

    func fileReply(_ id: String, text: String) {
        guard !locked, busy, let card = cards.first, card.id == id, card.review != nil else { return }
        if Speech.isHush(text) { return stop() }
        switch ResultCorrection.parse(text) {
        case .choose(let number):
            changeResult(id, number: number, foreground: true)
        case .cancel:
            answer(id, "deny")
        case .unrelated:
            if Speech.consent(text) == .no { return answer(id, "deny") }
            ui(["t": "notice", "text": "Check the path and approve on screen, or choose Not now."])
        }
    }

    private func reviewResult(_ action: LocalSearch.ResultAction, number requested: Int?, selection: LocalSearch.Selection?) {
        let id = turn, generation = fileGeneration
        localJob = Task {
            guard id == turn, busy, !ActionScope.stopped else { return }
            let unavailable = hindi ? "यह नतीजा उपलब्ध नहीं है। फिर से खोजो।" : "That result is unavailable or has changed. Search again."
            guard generation == fileGeneration, files.isEmpty, let selection,
                  let original = LocalSearch.Review(action, number: requested, selection: selection, now: uptime) else {
                let specific = hindi ? "फिर से खोजो और एक नतीजे का नंबर बताओ।" : "Search again, then name one result, like “Copy path for result 2”."
                return finishLocal(requested == nil ? specific : unavailable, failed: true)
            }
            // A correction never refreshes the clipboard snapshot or the original timeout.
            let revision = action == .copyPath ? NSPasteboard.general.changeCount : nil
            let reply = await requestApproval(fileQuestion(original), review: original)
            guard id == turn, busy, !ActionScope.stopped else { return }
            guard reply.decision == .yes, let approved = reply.review,
                  approved.selection.id == selection.id, approved.action == action,
                  generation == fileGeneration, !locked, files.isEmpty else {
                if action == .copyPath {
                    return finishLocal(hindi ? "पाथ कॉपी नहीं किया।" : "I didn't copy the path.", failed: false)
                }
                return finishLocal(hindi ? "मैंने फ़ाइल नहीं दिखाई।" : "I didn't show the file.", failed: false)
            }
            #if PROBE
            if MacTools.dry { return finishLocal("Skipped file action in dry run.", failed: false) }
            #endif
            guard approved.active(at: uptime) else { return finishLocal(unavailable, failed: true) }
            let number = approved.number, target = approved.file
            switch action {
            case .reveal:
                guard let url = target.verifiedURL() else { return finishLocal(unavailable, failed: true) }
                NSWorkspace.shared.activateFileViewerSelecting([url])
                if let shown = selection.afterReveal(number, now: uptime) { rememberFiles(shown) }
                finishLocal(hindi ? "फ़ाइंडर से नतीजा \(number) दिखाने को कहा।" : "I asked Finder to select result \(number).", failed: false)
            case .copyPath:
                let board = NSPasteboard.general
                let result = target.copyReviewedPath(revision: revision, currentRevision: { board.changeCount }) { path in
                    _ = board.prepareForNewContents(with: .currentHostOnly)
                    return board.setString(path, forType: .string)
                }
                switch result {
                case .copied:
                    finishLocal(hindi ? "नतीजा \(number) का पाथ कॉपी कर दिया।" : "Copied the full path for result \(number).", failed: false)
                case .clipboardChanged:
                    finishLocal(hindi ? "क्लिपबोर्ड बदल गया। पाथ कॉपी नहीं किया।" : "The clipboard changed. I left it alone.", failed: true)
                case .unavailable:
                    finishLocal(unavailable, failed: true)
                case .failed:
                    finishLocal(hindi ? "पाथ कॉपी नहीं हुआ।" : "I couldn't copy the path. Check your clipboard.", failed: true)
                }
            }
        }
    }

    private func confirmSearch(_ request: LocalSearch.Request) {
        let id = turn, generation = fileGeneration
        localJob = Task {
            guard id == turn, busy, !ActionScope.stopped else { return }
            let question = Ask(key: "local.search", title: "Search filenames on this Mac?",
                               detail: request.review, always: false)
            let decision = await approval(question)
            guard id == turn, busy, !ActionScope.stopped else { return }
            guard decision == .yes else {
                return finishLocal(hindi ? "मैंने खोज नहीं की।" : "I didn't search your files.", failed: true)
            }
            #if PROBE
            if MacTools.dry { return finishLocal("Skipped file search in dry run.", failed: false) }
            #endif
            guard let result = await LocalSearch.run(request),
                  id == turn, busy, !ActionScope.stopped else { return }
            let count = result.paths.count
            var answer: String
            if hindi {
                answer = count == 1 ? "एक फ़ाइल मिली।" : "\(count) फ़ाइलें मिलीं।"
            } else {
                answer = count == 1 ? "I found one file." : "I found \(count) files."
            }
            if request.filter.order != nil && count > 0 {
                answer = hindi ? "\(count) नतीजे दिखा रहा हूँ।" : "Showing \(count) " + (count == 1 ? "match." : "matches.")
            }
            if result.partial {
                answer = count == 0 ? "" : answer + " "
                answer += hindi ? "खोज पूरी नहीं हो सकी।" : "The search was incomplete. Check folder access or try a narrower search."
            }
            if generation == fileGeneration, files.isEmpty { holdFiles(result) }
            finishLocal(answer, failed: result.partial && count == 0, fileRows: result.rows)
        }
    }

    /// Resolve only the immediately preceding turn. No inferred target or
    /// replayed text becomes an authorization or a new model message.
    private func follow(_ intent: ReferenceIntent, text: String, loose: Bool, app: OpenedApp?, answer: LastAnswer?) {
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

    private func chat(_ text: String, _ loose: Bool) {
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
    private func think(_ text: String, _ loose: Bool) {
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
    private func act(_ job: MacTools.Instant, _ text: String, remember: Bool = true) {
        let t = turn, i = history.count - 1; ui(["t": "tool", "id": "now", "label": job.now, "detail": job.what])
        localJob = Task {
            guard t == turn, !ActionScope.stopped else { return }
            let r = await job.run(); guard t == turn, busy, !ActionScope.stopped else { return }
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
            liveCheck.finish(t, .ended)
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
            if store.settings.automatic && localJob == nil && !stopped && trouble == nil { lastCloudReply = Date() }
            scope.stop(); tools.shot = nil; tools.shotWindow = nil; tools.hands.resetDraft(); caption("", last: true); tools.hands.rest()
            // A completed action can be the entire reply. Silence without an action
            // can indicate background talk, which must not start another window.
            clean = FollowUpWindow.hasReply(said: history[i].say, shown: history[i].show, toolSucceeded: lastToolSucceeded)
            busy = false; dismissCards(); history[i].ms = Int(Date().timeIntervalSince(started) * 1000); history[i].stopped = stopped; if stopped || trouble != nil { clean = false }
            if clean, let replySource, !history[i].say.trimmed.isEmpty || !history[i].show.trimmed.isEmpty {
                lastAnswer = LastAnswer(replySource, at: uptime, spoken: speechBuffer ?? "")
            }
            let localFailure = replySource == .local
            replySource = nil
            speechBuffer = ""
            Trace.note("done", "model \(history[i].ms)ms\(stopped ? " stopped" : "")\(trouble != nil ? " trouble" : "")")
            if stopped { voice.stop() } else { voice.flush() }
            ui(["t": "end", "ms": history[i].ms, "stopped": stopped]); if let trouble { explain(trouble, local: localFailure) }
            liveCheck.finish(t, stopped ? .interrupted : trouble == nil ? .ended : .issue)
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
    private func complain(_ s: String, recovery: String = "") { ui(["t": "notice", "text": s, "bad": true, "caption": true, "recovery": recovery]); if store.settings.sayErrors(spoken) { voice.say(s) } else { voice.chime(.fail) }; refresh() }

    /// Everything has gone quiet: announce what was waiting, keep the conversation open, or rest.
    private func settle() {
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
    private func rest() { followUp = nil; if awaits { ears.standby(hints: hints) } else { ears.stop() } }

    private func interruptWork() {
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
    private func clearReferences() {
        recentPreference = nil
        lastApp = nil
        lastAnswer = nil
        replySource = nil
        speechBuffer = ""
    }
    func stop() { expireFiles(); practice.close(); clearReferences(); lastCloudReply = nil; hindi = false; stopListening(); voice.stop(); interruptWork(); ui(["t": "quiet"]); refresh(); rest() }
    func hush() { practice.close(); clearReferences(); lastCloudReply = nil; stopListening(); voice.stop(); spoken = false; ui(["t": "quiet"]); refresh(); rest() }
    func fresh() { liveCheck.clear(); stop(); attachedKeys.removeAll(); turns.invalidate(); busy = false; history = []; told = ""; did = []; recent = []; files = []; showFiles(); dropPasted(); localChat = LocalChat(); lastCloudReply = nil; brain.reset(); ui(["t": "cleared"]); phase = ""; refresh() }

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
        var words = ["Kairo", "काइरो", store.settings.name].filter { !$0.isEmpty }
        words += routes
        words += WorkspaceIntent.speechHints
        words += store.settings.routines.prefix(20).map(\.name)
        return words
    }
    func talk() {
        guard !locked, !practice.active else { return }
        let generation = talkGeneration
        if listening { return ears.finishNow() }
        Task {
            let allowed = await Ears.allowed()
            guard !locked, !practice.active, generation == talkGeneration else { return }
            pushSettings()
            guard allowed else { return micHelp() }
            if !cards.isEmpty { spoken = true; voice.stop(); return hearAnswer() }
            cutIn(); followUp = nil; tools.hands.prepare(); listen(patience: 8, chime: true)
        }
    }
    private func cutIn() { voice.stop(); interruptWork(); later = nil }
    private func listen(patience: Double, chime: Bool) {
        if locked { return rest() }
        voiceSource = followUp == nil ? .talk : .follow
        listening = true; refresh(); if chime { voice.chime(.listen) }
        ears.listen(patience: patience, hints: hints, loose: followUp != nil); if store.settings.voiceOn { voice.preload() }; brain.warm()
    }
    private func hearAnswer() {
        guard !locked, let card = cards.first else { return }
        voiceSource = nil
        answeringCardID = card.id
        listening = true; ears.speaking(nil); refresh(); voice.chime(.listen)
        ears.listen(patience: 12, hints: hints, deaf: 0.2)
    }
    /// Waiting for its name. Never behind a locked screen: whoever is in the room then may not be the person.
    private var awaits: Bool { !practice.active && store.settings.wake && !locked && Ears.authorized }
    private func lock(_ on: Bool) { locked = on; if on { liveCheck.clear(); stop(); ears.stop() } else if !busy, !listening { rest() } }
    private func unsubmittedVoice() {
        if listening, cards.isEmpty, let voiceSource { liveCheck.empty(voiceSource) }
        voiceSource = nil
    }
    private func stopListening() { unsubmittedVoice(); answeringCardID = nil; followUp = nil; if listening { listening = false; ears.stop() } }
    private func finished(_ transcript: String) {
        guard listening, !practice.active else { return }
        let source = voiceSource
        voiceSource = nil
        listening = false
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
        if s.isEmpty {
            if let source { liveCheck.empty(source) }
            spoken = false; refresh(); return rest()
        }
        let loose = followUp != nil
        if let window = followUp {
            let model = store.settings.automatic && s.has(#"^ask (?:locally|groq)\b"#)
            let question = history.last?.say.trimmed.hasSuffix("?") == true
            switch window.next(s, now: uptime, answeringQuestion: question,
                               explicit: model || Routine.invocation(s) != nil || WorkspaceIntent.parse(s) != nil ||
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
    private func woken(_ alone: Bool) {
        guard !locked, !practice.active else { ears.stop(); return }
        if alone { voice.chime(.listen); return }
        guard awaits else { ears.stop(); return }
        voiceSource = cards.isEmpty ? .wake : nil
        answeringCardID = cards.first?.id
        tools.hands.prepare()
        if cards.isEmpty { cutIn(); followUp = nil; if !onScreen() { present() } } else { voice.stop() }
        listening = true; refresh(); if store.settings.voiceOn { voice.preload() }; brain.warm()
    }

    // MARK: Permission cards

    private func granted(_ a: Ask) -> Bool { a.always && store.settings.allowed[a.key] != nil || a.lasts && scope.granted(a.key) }
    func approval(_ a: Ask) async -> MacTools.Verdict {
        let reply = await requestApproval(a, review: nil)
        return reply.decision
    }
    private func requestApproval(_ a: Ask, review: LocalSearch.Review?) async -> CardReply {
        guard !locked, busy, !ActionScope.stopped else { return CardReply(decision: .no) }
        #if !PROBE
        guard ActionScope.current === scope else { return CardReply(decision: .no) }
        #endif
        if review == nil, granted(a) { return CardReply(decision: .yes) }
        return await withCheckedContinuation { k in
            cards.append(Card(ask: a, review: review, done: k))
            if cards.count == 1 { showCard() }
        }
    }
    private func render(_ c: Card) {
        var event: [String: Any] = ["t": "approve", "id": c.id, "title": c.ask.title, "detail": c.ask.detail,
            "always": c.ask.always, "task": c.ask.lasts, "manual": c.ask.manual]
        if let review = c.review {
            event["resultNumber"] = review.number
            event["choices"] = review.choices
            event["changed"] = review.changed
        }
        ui(event)
    }
    private func showCard() {
        guard let c = cards.first else { return }
        if c.review == nil, granted(c.ask) { return answer(c.id, "once") } // allowed a moment ago, on the card before it
        if !onScreen() { present() }
        render(c)
        if c.ask.manual || !spoken { voice.chime(.listen) } else if store.settings.voiceOn { voice.say(hindi ? c.ask.hi : c.ask.en) } else { hearAnswer() } // asked out loud when the request was
        let id = c.id
        let timeout = c.review.map { max(0, $0.deadline - uptime) } ?? 90
        let w = DispatchWorkItem { [weak self] in self?.answer(id, "silence") }
        cardClock = w
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: w)
    }
    func answer(_ id: String, _ d: String) {
        guard let c = cards.first, c.id == id else { return }
        if d == "once", uptime < c.allowAfter { return }
        cards.removeFirst(); cardClock?.cancel(); ui(["t": "approveGone", "id": id])
        answeringCardID = nil
        if listening { listening = false; ears.stop(); if awaits { ears.standby(hints: hints) } }; voice.stop(); if store.settings.voiceOn, busy { voice.begin() }
        let permit = !locked && busy && scope.allows(d, task: c.ask.lasts, always: c.ask.always)
        if permit && d == "always" { store.settings.allowed[c.ask.key] = Self.permission(c.ask); pushSettings() }
        if permit && d == "task" { scope.grant(c.ask.key) }
        if !permit { scope.blockActions() }
        refresh()
        let decision: MacTools.Verdict = permit ? .yes : d == "silence" ? .silence : .no
        c.done.resume(returning: CardReply(decision: decision, review: permit ? c.review : nil))
        showCard()
    }
    /// Did the person choose this app themselves, by having it in front when they asked or by naming it?
    func chose(_ id: String, _ name: String) -> Bool { id == facing || recent.contains { Speech.mentions($0.0, name) } }
    private func dismissCards() { let all = cards; cards = []; cardClock?.cancel(); for c in all { ui(["t": "approveGone", "id": c.id]); c.done.resume(returning: CardReply(decision: .no)) } }
    private static func permission(_ a: Ask) -> String {
        ["screen": "look at the screen", "clipboard": "read the clipboard", "files.find": "search files by name and contents", "files.read": "read files", "hands": "click, type and read in the app in front"][a.key] ?? (a.key.hasPrefix("app:") ? a.title.swap("^Use (.*) for this\\?$", "use $1 even when it was not mentioned") : "run the shortcut “\(a.key.replacingOccurrences(of: "shortcut:", with: ""))”")
    }

    // MARK: Switches that only the person can turn on, in System Settings

    private func pane(_ p: String) { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(p)") { NSWorkspace.shared.open(u) } }
    private func micHelp() {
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
    private func dropPasted() { try? FileManager.default.removeItem(at: Self.pasted) }
    func detach(_ i: Int) { if files.indices.contains(i) { attachedKeys[files.remove(at: i)] = nil; showFiles() } }
    private func showFiles() { ui(["t": "files", "list": files.map(\.lastPathComponent)]) }

    private func startRoutine(_ request: Routine.Request) {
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

    private func finishLocal(_ message: String, failed: Bool, details: String = "", fileRows: [[String: String]] = []) {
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

// MARK: Personal memory

extension Kairo {
    /// The Settings editor is already on screen. Keep edits bound to the
    /// snapshot the user saw, even if a new request arrived while typing.
    func editPersonal(_ message: [String: Any]) {
        do {
            guard !locked, !busy, cards.isEmpty else { throw MemoryIssue.stale }
            let change = try personal.snapshot.editorChange(message)
            try personal.commit(change)
            pushSettings()
            ui(["t": "personalResult", "message": change.after == nil ? "Forgotten." : "Saved on this Mac."])
        } catch {
            pushSettings()
            ui(["t": "personalResult", "error": ((error as? MemoryIssue) ?? .write).rawValue])
        }
    }

    private func handlePersonal(_ request: PersonalIntent, previous: RecentPreference?) {
        guard !personal.unavailable else { return finishLocal(MemoryIssue.unreadable.rawValue, failed: true) }
        let book = personal.snapshot
        switch request {
        case .blocked:
            finishLocal("I left your memory unchanged. Ask directly without a model prefix.", failed: true)
        case .attachment:
            finishLocal("Remove attachments before using personal memory. No files were sent.", failed: true)
        case .clarify:
            finishLocal("Try “Remember my project as Kairo” or open Settings → Personal memory.", failed: false)
        case .recall(let label):
            guard let entry = book.entry(label) else { return finishLocal(MemoryIssue.missing.rawValue, failed: false) }
            // Only a direct recall reads the value. Use the plain caption path,
            // never Markdown, tool arguments, AI context or the replay buffer.
            finishLocal(hindi ? "आपका \(entry.label) — \(entry.value)।" : "Your \(entry.label) is \(entry.value).", failed: false)
        case .open(let role):
            guard let entry = book.entry(role), let app = PreferredApp.find(role, entry.value) else {
                return finishLocal("Choose your \(role) in Settings → Personal memory first.", failed: false)
            }
            guard let job = tools.preferred(app) else {
                return finishLocal("I couldn't find \(app.name). Check Applications or update Personal memory.", failed: true)
            }
            act(job, "Personal memory", remember: false)
        case .instead(let name):
            guard let correction = previous?.correction(name, in: book, now: uptime) else {
                return finishLocal("Name the app and role together, like “Use Safari as my browser”.", failed: false)
            }
            handlePersonal(correction, previous: nil)
        case .save, .correct, .forget, .note:
            do {
                let proposal = try request.proposal(in: book)
                let card = Ask(key: "memory", title: proposal.title, detail: proposal.detail, always: false)
                let id = turn
                localJob = Task {
                    guard id == turn, busy, !ActionScope.stopped else { return }
                    let decision = await approval(card)
                    guard id == turn, busy, !locked, !ActionScope.stopped else { return }
                    guard decision == .yes else {
                        return finishLocal(hindi ? "कुछ नहीं बदला।" : "Nothing changed.", failed: true)
                    }
                    do {
                        try personal.commit(proposal)
                        pushSettings()
                        if let item = proposal.after {
                            recentPreference = RecentPreference(item, in: personal.snapshot, at: uptime)
                            finishLocal(hindi ? "इस मैक पर सेव कर लिया।" : "Saved on this Mac. Ask “Recall my \(item.label)”.", failed: false)
                        } else {
                            finishLocal(hindi ? "हटा दिया।" : "Forgotten.", failed: false)
                        }
                    } catch {
                        pushSettings()
                        finishLocal(((error as? MemoryIssue) ?? .write).rawValue, failed: true)
                    }
                }
            } catch {
                finishLocal(((error as? MemoryIssue) ?? .invalid).rawValue, failed: true)
            }
        }
    }
}

// MARK: Workspace review

extension Kairo {
    func deskStart(_ message: [String: Any]) {
        guard !locked, !busy, !listening, cards.isEmpty, files.isEmpty else {
            return ui(["t": "deskError", "text": "Finish the current turn and remove attachments first."])
        }
        guard let name = message["name"] as? String, WorkspaceIntent.valid(name) else {
            return ui(["t": "deskError", "text": DeskIssue.invalid.rawValue])
        }
        let words: String
        switch message["action"] as? String {
        case "capture": words = "Save my workspace as " + name
        case "resume": words = "Resume workspace " + name
        case "remove": words = "Forget workspace " + name
        default: return
        }
        ask(words)
    }

    private func beginDesk(_ request: WorkspaceIntent) {
        do {
            try desks.verify()
            let preview: DeskReview
            switch request {
            case .attachment:
                return finishLocal("Remove attachments to work with a workspace. No files were sent.", failed: true)
            case .clarify, .blocked:
                return finishLocal("Nothing changed. Try “Save my current workspace as Coding” or “Resume my Coding workspace”.", failed: false)
            case .capture(let name):
                let apps = DeskMac.candidates()
                guard !apps.isEmpty else { return finishLocal("Open a supported app such as TextEdit first.", failed: false) }
                let old = desks.book.entry(name)
                if old == nil && desks.book.entries.count >= 12 { throw DeskIssue.full }
                preview = DeskReview(mode: .capture, snapshot: DeskSnapshot(name: name, apps: apps), original: old)
            case .resume(let name), .remove(let name):
                guard let saved = desks.book.entry(name) else { throw DeskIssue.unknown }
                preview = DeskReview(mode: request == .remove(name) ? .remove : .resume, snapshot: saved, original: saved)
            }
            Trace.note("workspace", "review requested")
            revealDesk()
            showDesk(preview)
        } catch { deskFailure(error) }
    }

    private func showDesk(_ draft: DeskReview) {
        desk = draft
        deskTimer?.cancel()
        let token = draft.id
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.desk?.id == token else { return }
            self.stop()
        }
        deskTimer = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 180, execute: timeout)
        deskPresentedID = nil
        deskPresentationTimer?.cancel()
        let missing = DispatchWorkItem { [weak self] in
            guard let self, self.desk?.id == token, self.deskPresentedID == nil else { return }
            Trace.note("workspace", "review unavailable")
            self.closeDesk()
            self.finishLocal("I couldn’t display the workspace review. Nothing changed. Try Settings → Workspaces.", failed: true)
        }
        deskPresentationTimer = missing
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: missing)
        ui(draft.payload)
    }

    // A rendered preview is not approval. Wait for the separate one-time
    // click and measure the click delay from presentation, not dispatch.
    func deskPresented(_ id: String) {
        guard !locked, busy, !scope.stopped, deskPresentedID == nil,
              var draft = desk, draft.id == id else { return }
        deskPresentationTimer?.cancel()
        deskPresentationTimer = nil
        deskPresentedID = id
        draft.shownAt = uptime
        desk = draft
        Trace.note("workspace", "review displayed")
        guard !deskPrompted, !draft.loading else { return }
        deskPrompted = true
        if spoken && store.settings.voiceOn {
            voice.say(draft.prompt(hindi: hindi))
        } else {
            voice.chime(.listen)
        }
    }

    private func closeDesk() {
        guard desk != nil else { return }
        deskTimer?.cancel()
        deskTimer = nil
        deskPresentationTimer?.cancel()
        deskPresentationTimer = nil
        deskPresentedID = nil
        deskPrompted = false
        voice.stop()
        desk = nil
        ui(["t": "deskGone"])
    }

    private func deskFailure(_ error: Error) {
        closeDesk()
        pushSettings()
        finishLocal(((error as? DeskIssue) ?? .write).rawValue, failed: true)
    }

    // Review actions only accept identifiers from the last published draft.
    // Dismissing, interrupting or replacing that draft invalidates every button.
    func deskAction(_ message: [String: Any]) {
        guard !locked, busy, cards.isEmpty, !scope.stopped, var draft = desk,
              let id = message["id"] as? String, id == draft.id,
              let action = message["action"] as? String else { return }
        if action == "cancel" { stop(); return }
        guard deskPresentedID == id, draft.matches(id, now: uptime), let choices = message["selected"] as? [String] else { return }
        do {
            try desks.verify()
            if draft.mode == .remove {
                if action == "confirm" { commitDesk(draft, chosen: nil) }
                return
            }
            let selected = try draft.snapshot.chosen(choices)
            if action == "confirm" {
                commitDesk(draft, chosen: selected)
                return
            }
            guard draft.mode == .capture else { return }
            draft.selected = choices
            if action == "link" {
                guard let target = message["target"] as? String, let url = message["url"] as? String,
                      let index = draft.snapshot.apps.indices.first(where: { "a\($0)" == target }),
                      choices.contains(target), draft.snapshot.apps[index].browser,
                      DeskPolicy.link(url), draft.snapshot.apps[index].links.count < 12,
                      !draft.snapshot.apps[index].links.contains(url) else {
                    draft.renew("Choose a browser and a new HTTPS link without a query or fragment. Limit 12 per browser.")
                    return showDesk(draft)
                }
                draft.selected.append("t\(index)-\(draft.snapshot.apps[index].links.count)")
                draft.snapshot.apps[index].links.append(url)
                draft.renew("Added to the preview. Check the full address.")
                showDesk(draft)
            } else if action == "windows" || action == "chrome" {
                inspectDesk(draft, chrome: action == "chrome")
            }
        } catch DeskIssue.selection {
            draft.renew(DeskIssue.selection.rawValue)
            showDesk(draft)
        } catch { deskFailure(error) }
    }

    private func inspectDesk(_ draft: DeskReview, chrome: Bool) {
        var pending = draft
        pending.renew(chrome ? "Checking the front Chrome window…" : "Checking selected windows…", loading: true)
        showDesk(pending)
        let job = pending
        ActionScope.$current.withValue(scope) {
            localJob = Task {
                var result = job
                let message: String
                if chrome {
                    message = await importTabs(&result)
                } else {
                    message = await importWindows(&result)
                }
                guard !Task.isCancelled, !ActionScope.stopped, busy, !locked, desk?.id == job.id else { return }
                result.renew(message)
                showDesk(result)
            }
        }
    }

    private func importTabs(_ draft: inout DeskReview) async -> String {
        guard let index = draft.snapshot.apps.indices.first(where: {
            draft.snapshot.apps[$0].id == DeskPolicy.chrome && draft.selected.contains("a\($0)")
        }) else { return "Select Google Chrome first." }
        guard let links = await DeskMac.chromeLinks(draft.snapshot.apps[index]) else {
            return "Could not read Chrome tabs. Check Automation access or add a link manually."
        }
        let old = draft.snapshot.apps[index].links
        let added = links.filter { !old.contains($0) }.prefix(12 - old.count)
        draft.snapshot.apps[index].links.append(contentsOf: added)
        return added.isEmpty ? "No new eligible links in the front regular Chrome window." :
            "Found \(added.count) new links. Select only the ones you want to keep."
    }

    private func importWindows(_ draft: inout DeskReview) async -> String {
        guard Hands.allowed else { return "For window positions and document paths, enable Accessibility in Settings → Mac. Apps can still be saved." }
        let screens = DeskScreen.current()
        var found = 0
        for i in draft.snapshot.apps.indices where draft.selected.contains("a\(i)") {
            guard !Task.isCancelled, !ActionScope.stopped else { break }
            let item = draft.snapshot.apps[i]
            guard let pid = DeskMac.running(item)?.processIdentifier else { continue }
            var base = item
            base.layout = nil
            base.document = nil
            let target = base
            let updated = await Task.detached { DeskWindows.capture(target, pid: pid, screens: screens) }.value
            guard DeskMac.running(item)?.processIdentifier == pid else { continue }
            draft.snapshot.apps[i] = updated
            draft.selected.removeAll { $0 == "w\(i)" || $0 == "d\(i)" }
            if updated.layout != nil { draft.selected.append("w\(i)"); found += 1 }
            if updated.document != nil { found += 1 }
        }
        return found == 0 ? "No eligible windows. Try one standard window per app." :
            "Review the positions. Select any documents you want to reopen."
    }

    private func commitDesk(_ draft: DeskReview, chosen: DeskSnapshot?) {
        closeDesk()
        let current = turn
        ActionScope.$current.withValue(scope) {
            localJob = Task {
                guard current == turn, busy, !locked, !ActionScope.stopped else { return }
                let name = draft.snapshot.name
                if draft.mode == .resume, let chosen {
                    ui(["t": "tool", "id": "workspace", "label": "Restoring workspace", "detail": "\(chosen.apps.count) apps"])
                    let outcome = await DeskMac.restore(chosen, scope: scope)
                    guard current == turn, busy, !ActionScope.stopped else { return }
                    let partial = !outcome.skipped.isEmpty
                    ui(["t": "tool", "id": "workspace", "done": true, "text": "Workspace review complete", "error": partial])
                    return finishLocal(partial ? "Some items could not be verified. Check the results." : "Workspace ready. Check the results.",
                                       failed: partial, details: outcome.summary)
                }
                if let previous = draft.original {
                    let question = Ask(key: "workspace", title: chosen == nil ? "Forget this saved workspace?" : "Replace this saved workspace?",
                        detail: "\(name) · \(previous.count) saved items\nOnly the saved list will change. Your files and open windows stay as they are.", always: false)
                    let decision = await approval(question)
                    guard current == turn, busy, !locked, !ActionScope.stopped else { return }
                    guard decision == .yes else { return finishLocal("Nothing changed.", failed: true) }
                }
                do {
                    let next = try desks.book.editing(name, replacing: draft.original, with: chosen)
                    try desks.commit(next)
                    pushSettings()
                    finishLocal(chosen == nil ? "Workspace forgotten." : "Workspace saved. Say “Resume my \(name) workspace”.", failed: false)
                } catch { deskFailure(error) }
            }
        }
    }
}
