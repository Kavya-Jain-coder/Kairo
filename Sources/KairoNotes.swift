import AppKit

extension Kairo {
    func beginNotes(_ session: StudySession) {
        guard study === session, session.beginNotes(now:uptime) else { return }
        spoken = false
        later = nil
        voice.stop()
        ui(["t":"notesOpen", "id":session.id, "docs":session.documents.map(\.payload)])
        refresh()
    }

    func noteEvent(_ session: StudySession, _ fields: [String:Any]) {
        guard study === session, !locked, session.notes != nil else { return }
        var event = fields
        event["t"] = "notesEvent"
        event["id"] = session.id
        ui(event)
    }

    func noteAction(_ session: StudySession, _ notes: NoteSession, _ action: String, _ message: [String:Any]) {
        if action == "cancelNote" {
            notes.cancel()
            talkGeneration &+= 1
            stopListening()
            voice.stop()
            refresh()
            return
        }
        if action == "listen" { return talk() }
        guard !listening else { return }
        let body = message["body"] as? String ?? ""
        if action == "readDraft", NoteSession.valid(body) {
            notes.cancel()
            voice.say(body)
            return refresh()
        }
        #if PROBE
        if MacTools.dry { return }
        #endif
        if action == "insertNote" {
            guard let token = message["ticket"] as? String,
                  let perform = notes.take(token, now:uptime) else {
                notes.cancel()
                return noteEvent(session, ["error":"Review expired. Check the destination again."])
            }
            return runNoteTask(session, notes) {
                try await perform()
                return ["done":"Inserted once. Check the draft in the app. Nothing was sent."]
            }
        }
        guard action == "reviewNote" || action == "selection" else { return }
        notes.cancel()
        voice.stop()
        guard Hands.allowed, let app = Hands.target, !app.isTerminated else {
            return noteEvent(session, ["error":"Check Accessibility access and select a supported app first. You can also paste notes manually."])
        }
        if action == "selection" {
            let revision = Hands.focusRevision
            return runNoteTask(session, notes) { [weak self] in
                guard let self else { throw CancellationError() }
                let text = try await self.tools.hands.noteSelection(app)
                guard revision == Hands.focusRevision else { throw CancellationError() }
                return ["selection":text]
            }
        }
        let name = (message["recipient"] as? String ?? "").trimmed
        guard NoteSession.valid(body), !notes.attempted, name.count <= 160 else {
            return noteEvent(session, ["error":"Use one short plain-text draft per session. Check the app before starting another."])
        }
        let request = notes.generation
        runNoteTask(session, notes) { [weak self, weak notes] in
            guard let self, let notes else { throw CancellationError() }
            let (target, perform) = try await self.tools.hands.noteDestination(app, name:name, body:body)
            guard let token = notes.offer(request, now:self.uptime, perform:perform) else { throw CancellationError() }
            return ["ticket":token,"destination":target,"body":body]
        }
    }

    private func runNoteTask(_ session: StudySession, _ notes: NoteSession,
                             _ operation: @escaping @MainActor () async throws -> [String:Any]) {
        let id = notes.generation, fence = notes.scope
        ActionScope.$current.withValue(fence) {
            notes.job = Task { [weak self, weak session, weak notes] in
                guard let self, let session, let notes, self.study === session, notes.generation == id,
                      session.fresh(self.uptime), !self.locked, !fence.stopped else { return }
                let result: [String:Any]
                do { result = try await operation() }
                catch {
                    result = ["error":notes.attempted ? "Stopped. Check the destination before retrying. No send was requested." :
                                "Could not verify the selection, empty field or exact contact. Check the app and try again."]
                }
                guard self.study === session, notes.generation == id, !self.locked, !fence.stopped else { return }
                guard session.fresh(self.uptime) else { return self.closeStudy() }
                notes.job = nil
                self.revealDesk()
                self.noteEvent(session,result)
            }
        }
    }
}
