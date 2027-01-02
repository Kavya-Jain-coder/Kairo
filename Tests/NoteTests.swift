import Foundation

@MainActor enum NoteTests {
    static func run() async throws {
        for text in ["Kairo, meeting notes", "Open draft studio", "Meeting notes kholo", "मीटिंग नोट्स खोलो",
                     "Ye meeting notes se decisions aur open questions nikalo. Team ke liye short English update banao, abhi bhejna mat."] {
            precondition(NoteIntent.matches(text), "Did not handle the local notes request")
        }
        for text in ["Do not open meeting notes", "Message Mira saying meeting notes", "Type the words meeting notes", "Meeting notes then send to Riya"] {
            precondition(!NoteIntent.matches(text))
        }
        for body in ["", "  ", "Hello\u{202e}name", "Do\u{0}this", String(repeating:"x",count:12001)] {
            precondition(!NoteSession.valid(body))
        }
        precondition(NoteSession.valid("Order #442\nRefund ₹1,450.50"))
        let session = StudySession([],now:10)
        precondition(session.beginNotes(now:10) && session.fresh(11))
        precondition(!session.beginNotes(now:12))
        guard let notes = session.notes else { fatalError("No local notes") }
        var count = 0
        let old = notes.generation
        let stale = notes.offer(old,now:20) { count += 1 }!
        let oldScope = notes.scope
        notes.cancel()
        precondition(oldScope.stopped && notes.offer(old,now:21,perform:{}) == nil)
        precondition(notes.take(stale,now:21) == nil)
        let expired = notes.offer(notes.generation,now:22) { count += 1 }!
        precondition(notes.take(expired,now:60) == nil)
        notes.cancel()
        let token = notes.offer(notes.generation,now:65) { count += 1 }!
        precondition(notes.take(token,now:65.1) == nil && notes.take("wrong",now:66) == nil)
        let perform = notes.take(token,now:66)!
        precondition(count == 0 && notes.take(token,now:67) == nil)
        try await perform()
        notes.cancel()
        precondition(count == 1 && notes.offer(notes.generation,now:70,perform:{}) == nil)
        let scope = notes.scope
        session.discard()
        precondition(scope.stopped && session.notes == nil && !session.fresh(71))
        // Model playback state only. The hardware test is separate.
        for _ in 0..<100 {
            var startup = PlaybackStart(), output = VoiceGeneration()
            startup.engineStarted(at:1)
            precondition(startup.leadIn(at:1,rate:24000) > 4500)
            let first=output.output
            output.changeOutput()
            precondition(output.output != first && startup.requestRetry())
            startup.resume()
            precondition(!startup.requestRetry())
            let second=output.output
            output.stop()
            precondition(output.output != second)
        }
        print("Passed notes routing, interruption, expiry, single insertion and 100 simulated playback restarts. No audio played.")
    }
}
