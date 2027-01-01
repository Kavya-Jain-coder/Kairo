import AppKit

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

    func beginDesk(_ request: WorkspaceIntent) {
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

    func closeDesk() {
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
                    let planID = workflow?.id
                    ui(["t": "tool", "id": "workspace", "label": "Restoring workspace", "detail": "\(chosen.apps.count) apps"])
                    let outcome = await DeskMac.restore(chosen, scope: scope)
                    guard current == turn, busy, !ActionScope.stopped else { return }
                    let partial = !outcome.skipped.isEmpty
                    ui(["t": "tool", "id": "workspace", "done": true, "text": "Workspace review complete", "error": partial])
                    if let planID, let workflow {
                        let status = partial ? "Workspace partly restored · check open items" : "Workspace restored"
                        drive(workflow, workflow.ended(planID, verified: !partial, message: status + "\n" + outcome.summary, now: uptime))
                        return
                    }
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
