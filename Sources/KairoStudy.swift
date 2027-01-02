import AppKit
import UniformTypeIdentifiers

// Study is a modal, tool-free session, independent of chat and its providers.
extension Kairo {
    func closeStudy(_ reason: String = "") {
        guard let current = study else { return }
        if current.notes != nil { voice.stop() }
        study = nil
        current.discard()
        talkGeneration &+= 1
        stopListening()
        ui(["t":"studyGone"])
        if !reason.isEmpty && !locked { ui(["t":"notice", "text":reason, "bad":true]) }
        refresh()
        if !locked { rest() }
    }

    func startStudy(result: String? = nil, picker: Bool = false, guided: Bool = false, writing: Bool = false) {
        guard !locked, !busy, cards.isEmpty, !practice.active, study == nil, desk == nil, !listening else { return }
        guard files.isEmpty else {
            return ui(["t":"notice","text":"Remove attachments first. Study uses a separate local file review.","bad":true])
        }
        #if PROBE
        if MacTools.dry { return }
        #endif
        let now = uptime
        var candidates: [StudySession.Target] = []
        var expiry: TimeInterval?
        if !picker, let selection = fileSelection, !selection.buttons.isEmpty {
            if let result, selection.position(for:result, now:now) == nil { return }
            candidates = selection.buttons.indices.compactMap { selection.target($0+1, now:now) }.filter(\.studyEligible)
            expiry = selection.expiresAt
        } else if result != nil { return }
        talkGeneration &+= 1
        voice.stop()
        stopListening()
        ears.stop()
        expireFiles()
        clearReferences()
        lastCloudReply = nil
        revealDesk()
        if writing {
            let session = StudySession([],now:uptime)
            study = session
            beginNotes(session)
            return armStudy(session)
        }
        if candidates.isEmpty && result == nil {
            let panel = NSOpenPanel()
            panel.title = "Choose up to four study files"
            panel.prompt = "Review"
            panel.canChooseDirectories = false
            panel.resolvesAliases = false
            panel.allowsMultipleSelection = true
            panel.allowedContentTypes = ["pdf","txt","md","pptx"].compactMap { UTType(filenameExtension:$0) }
            let generation = talkGeneration
            guard panel.runModal() == .OK, !locked, !busy, !listening, files.isEmpty, study == nil,
                  generation == talkGeneration else { return rest() }
            if (1...4).contains(panel.urls.count) {
                candidates = panel.urls.compactMap { StudySession.Target.studyFile($0) }
                if candidates.count != panel.urls.count { candidates = [] }
            }
            expiry = nil
        }
        guard !candidates.isEmpty else {
            ui(["t":"notice","bad":true,"text":"Choose up to four regular PDF, PPTX, TXT or MD files, each at most 20 MiB."])
            return rest()
        }
        let session = StudySession(candidates, now:uptime, expiry:expiry)
        session.guided = guided
        study = session
        armStudy(session)
        ui(["t":"studyReview","id":session.id,"names":candidates.map(\.relative)])
        refresh()
    }

    private func armStudy(_ session: StudySession) {
        session.timer?.cancel()
        let work = DispatchWorkItem { [weak self, weak session] in
            guard let self, let session, self.study === session, !self.checkStudy(session) else { return }
            self.armStudy(session)
        }
        session.timer = work
        DispatchQueue.main.asyncAfter(deadline:.now() + min(4, max(0.1,session.expires-uptime)), execute:work)
    }

    // True means the session was retired. No previous session can retire a new one.
    private func checkStudy(_ session: StudySession) -> Bool {
        guard study === session, !locked else { return true }
        guard session.fresh(uptime) else {
            closeStudy("Study expired or a file changed. Select the sources again.")
            return true
        }
        return false
    }

    func studyWords(_ text: String) {
        guard let session = study, !checkStudy(session) else { return }
        if let notes = session.notes {
            notes.cancel()
            return noteEvent(session, ["words":String(text.prefix(4000))])
        }
        if Speech.isHush(text) || Speech.consent(text) == .no { return closeStudy() }
        guard session.state == .ready else { return }
        ui(["t":"studyQuestion","id":session.id,"text":String(text.prefix(400))])
    }

    func studyAction(_ message: [String:Any], foreground: Bool) {
        guard let action = message["action"] as? String else { return }
        if action == "write" && foreground { return startStudy(picker:true,writing:true) }
        if action == "open" && foreground {
            guard let token = message["result"] as? String, !token.isEmpty else { return }
            return startStudy(result:token)
        }
        if action == "pick" && foreground { return startStudy(picker:true) }
        guard let session = study, let token = message["id"] as? String, token == session.id else { return }
        if action == "close" { return closeStudy() }
        guard foreground, !checkStudy(session), files.isEmpty else { return }
        if let notes = session.notes { return noteAction(session,notes,action,message) }
        if action == "notes", !listening, session.state == .ready { return beginNotes(session) }
        if action == "listen", session.state == .ready { return talk() }
        if action == "back", session.state == .preview || session.state == .sending {
            session.back()
            return ui(["t":"studyAnswer","id":session.id])
        }
        guard !listening else { return }
        switch action {
        case "read":
            guard let indexes = message["indexes"] as? [Int], let ocr = message["ocr"] as? Bool,
                  session.approve(token, indexes:indexes, now:uptime) else {
                return closeStudy("The selection is unavailable. Choose the sources again.")
            }
            readStudy(session, ocr:ocr)
        case "preview" where session.state == .ready:
            let service = store.settings.service
            guard let cloud = message["cloud"] as? Bool,
                  !cloud || (service.id == "groq" && service.base == StudyPacket.groqBase),
                  let question = message["question"] as? String, let rows = message["rows"] as? [[Int]],
                  let language = message["language"] as? String,
                  let packet = StudyPacket(documents:session.documents, question:question, rows:rows, language:language,
                                           cloud:cloud, model:cloud ? service.model : LocalChat.model),
                  session.preview(token,packet,now:uptime) else {
                return ui(["t":"studyWarning","text":"Check the question and destination. Cloud use requires the standard Groq preset."])
            }
            ui(["t":"studyPacket","id":session.id,"cloud":cloud,"url":packet.destination,
                "body":String(decoding:packet.body, as:UTF8.self)])
        case "send":
            guard let packet = session.take(token,now:uptime) else { return }
            sendStudy(session, packet)
        default: break
        }
    }

    private func readStudy(_ session: StudySession, ocr: Bool) {
        let token = session.id
        let targets = session.sources
        ui(["t":"studyWait","id":token,"text":"Reading on this Mac…"])
        let worker = Task.detached(priority:.userInitiated) { try StudyReader.readSet(targets, ocr:ocr) }
        session.job = Task { [weak self, weak session] in
            let docs = try? await withTaskCancellationHandler(operation:{ try await worker.value }, onCancel:{ worker.cancel() })
            guard let self, let session, self.study === session, token == session.id, !self.locked else { return }
            guard let docs, session.loaded(token, docs, now:self.uptime) else {
                return self.closeStudy("A file changed or could not be read. Choose the sources again.")
            }
            let service = self.store.settings.service
            self.ui(["t":"studyReady","id":session.id,"guided":session.guided,"docs":docs.map(\.payload),
                     "cloud":service.id == "groq" && service.base == StudyPacket.groqBase])
        }
    }

    private func sendStudy(_ session: StudySession, _ packet: StudyPacket) {
        let token = session.id
        let service = store.settings.service
        let cloudAllowed = service.id == "groq" && service.base == StudyPacket.groqBase && service.model == packet.model
        let key = packet.cloud && cloudAllowed ? Keys.get(service) : ""
        guard !checkStudy(session) else { return }
        guard let request = packet.request(key) else {
            session.back()
            return ui(["t":"studyAnswer","id":session.id,"error":"Check your Groq settings. No request was made."])
        }
        ui(["t":"studyWait","id":token,"text":packet.cloud ? "Waiting for Groq…" : "Waiting for Ollama…","sending":true])
        session.job = Task { [weak self, weak session] in
            guard let self, let session, token == session.id, !self.checkStudy(session), !Task.isCancelled else { return }
            let client = URLSession(configuration:.ephemeral, delegate:NoRedirects.shared, delegateQueue:nil)
            defer { client.invalidateAndCancel() }
            var response: [[String:Any]]?
            do {
                let (data, reply) = try await client.data(for:request)
                if (reply as? HTTPURLResponse)?.statusCode == 200 { response = packet.answer(data) }
            } catch {}
            guard !Task.isCancelled, token == session.id, !self.checkStudy(session) else { return }
            session.back()
            self.ui(["t":"studyAnswer","id":session.id,"lines":response ?? [],
                     "error":response != nil ? "" : "No usable cited answer. Check the service or use the local matches. No fallback was used."])
        }
    }
}
