import AppKit

extension Kairo {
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

    func handleSearch(_ request: SearchIntent, selection: LocalSearch.Selection?) {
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

    func expireFiles() {
        guard fileSelection != nil else { return }
        fileSelection = nil
        ui(["t": "filesExpired"])
    }

    func invalidateFileReview() {
        if workflow != nil || study != nil { stop() }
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
}
