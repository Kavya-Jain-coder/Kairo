import AppKit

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

    func handlePersonal(_ request: PersonalIntent, previous: RecentPreference?) {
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
