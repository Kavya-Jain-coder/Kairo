import AppKit

extension Kairo {
    // MARK: Permission cards

    private func granted(_ a: Ask) -> Bool { a.always && store.settings.allowed[a.key] != nil || a.lasts && scope.granted(a.key) }
    func approval(_ a: Ask) async -> MacTools.Verdict {
        let reply = await requestApproval(a, review: nil)
        return reply.decision
    }
    func requestApproval(_ a: Ask, review: LocalSearch.Review?) async -> CardReply {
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
    func render(_ c: Card) {
        var event: [String: Any] = ["t": "approve", "id": c.id, "title": c.ask.title, "detail": c.ask.detail,
            "always": c.ask.always, "task": c.ask.lasts, "manual": c.ask.manual]
        if let review = c.review {
            event["resultNumber"] = review.number
            event["choices"] = review.choices
            event["changed"] = review.changed
        }
        ui(event)
    }
    func showCard() {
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
    func dismissCards() { let all = cards; cards = []; cardClock?.cancel(); for c in all { ui(["t": "approveGone", "id": c.id]); c.done.resume(returning: CardReply(decision: .no)) } }
    private static func permission(_ a: Ask) -> String {
        ["screen": "look at the screen", "clipboard": "read the clipboard", "files.find": "search files by name and contents", "files.read": "read files", "hands": "click, type and read in the app in front"][a.key] ?? (a.key.hasPrefix("app:") ? a.title.swap("^Use (.*) for this\\?$", "use $1 even when it was not mentioned") : "run the shortcut “\(a.key.replacingOccurrences(of: "shortcut:", with: ""))”")
    }
}
