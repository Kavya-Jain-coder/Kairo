import Foundation

@MainActor enum WorkflowTests {
    typealias Step = WorkflowPlan.Step

    static func make(_ steps: [Step]) -> WorkflowRun {
        WorkflowRun(steps, now: 0) { $0.detail }
    }

    static func parsed(_ raw: String, spoken: Bool = true, automatic: Bool = true,
                       attached: Bool = false) -> WorkflowPlan? {
        let text = spoken ? Speech.spokenInput(raw) : raw
        let command = CommandPlan(text, spoken: spoken, automatic: automatic,
            attached: attached, deep: true, continuingTask: true, personalKeys: [],
            selectedRoutine: nil, consent: Speech.consent(text), resolveDevice: { _ in nil })
        guard let command, case .workflow(let request) = command.operation else { return nil }
        precondition(!command.canReferenceTarget && command.resetCloudContext && command.display == "Local task plan")
        return request
    }

    static func checkPlans() {
        let cases: [(String, [Step])] = [
            ("Kairo, Coding workspace kholo, Downloads mein latest brief Finder mein dikhao aur uske baad 45 minute ka timer lagao.",
             [.workspace("Coding"), .files(.downloads, FileQuery(newestContaining: "brief"), finder: 0), .timer(45)]),
            ("Resume my Study workspace, find all PDFs in Downloads, show result 2 in Finder, then start a 25-minute timer",
             [.workspace("Study"), .files(.downloads, FileQuery(type:"pdf"), finder:2), .timer(25)]),
            ("Coding workspace kholo Downloads mein latest brief Finder mein dikhao aur uske baad 45 minute ka timer lagao",
             [.workspace("Coding"), .files(.downloads, FileQuery(newestContaining:"brief"), finder:0), .timer(45)]),
            ("Resume my Study workspace, show the latest syllabus in Downloads in Finder, then timer 25 min",
             [.workspace("Study"), .files(.downloads, FileQuery(newestContaining:"syllabus"),finder:0), .timer(25)]),
            ("Resume my Client workspace, show the latest brief in Downloads in Finder, then timer 45 min",
             [.workspace("Client"), .files(.downloads, FileQuery(newestContaining:"brief"),finder:0), .timer(45)]),
            ("Open Calculator, then timer 15 min", [.app("Calculator"),.timer(15)]),
            ("Show the latest deck in Downloads in Finder, then mute", [.files(.downloads, FileQuery(newestContaining:"deck"),finder:0),.mute(true)]),
            ("Open Notes, then volume 25, then timer 15 min", [.app("Notes"),.volume(25),.timer(15)]),
            ("Notes kholo aur 10 minute ka timer lagao", [.app("Notes"),.timer(10)]),
            ("नोट्स खोलो फिर वॉल्यूम 25 करो और 15 मिनट का टाइमर लगाओ", [.app("नोट्स"),.volume(25),.timer(15)]),
            ("कोडिंग वर्कस्पेस खोलो, डाउनलोड में सबसे नई पीडीएफ फाइंडर में दिखाओ और २० मिनट का टाइमर लगाओ",
             [.workspace("कोडिंग"), .files(.downloads, FileQuery(type:"pdf",order:.newest,limit:3),finder:0), .timer(20)]),
            ("Plan: Open Calculator; mute; timer 3 min", [.app("Calculator"),.mute(true),.timer(3)])
        ]
        for (phrase, expected) in cases {
            for spoken in [true,false] {
                for auto in [true,false] {
                    let request = parsed(phrase, spoken:spoken, automatic:auto)
                    precondition(request == .steps(expected), "Unexpected plan for \(phrase): \(String(describing: request))")
                    guard case .refused? = parsed(phrase, spoken:spoken, automatic:auto, attached:true) else {
                        fatalError("Attachment did not fail closed")
                    }
                }
            }
            precondition(PracticePreview.read(phrase).label.hasPrefix("Review task"))
        }
        for phrase in ["Open Notes, then send a message", "Open Notes then delete files", "Notes kholo aur timer mat lagao",
                       "Open Notes then don't mute", "Open Notes then maybe mute", "Open Notes then Volume 101",
                       "Open Notes then timer 181 min", "Open Notes then timer 3 min and timer 4 min",
                       "Open Notes then mute then unmute then mute then unmute then mute then unmute",
                       "Plan: Send a message then delete files", "Kairo, Plan: say hello",
                       "Plan: Open Notes then ask Groq, explain this", "Open Notes and then open https://example.org",
                       "Open Notes then mute?", "Open Notes then m\u{200B}ute", "Open Notes then press Enter"] {
            guard case .refused? = parsed(phrase) else { fatalError("Expected local refusal for \(phrase)") }
        }
        guard case .refused? = WorkflowPlan.read("Open Notes then mute\u{200B}", attached:false) else { fatalError() }
        for phrase in ["What's the date of today?", "Open Notes", "Kairo, open Notes", "Open Notes, please", "Kairo, timer 15 min",
                       "Type the words open Notes then mute", "Remember that my project is Notes and Calendar",
                       "WhatsApp Sam saying open Notes then mute", "Explain how to open Notes and mute"] {
            precondition(parsed(phrase) == nil, "Stole literal or single request \(phrase)")
        }
    }

    static func checkFiles() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = home.appendingPathComponent("Downloads")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }
        for name in ["1.pdf","2.pdf","3.pdf","receipt.txt"] {
            try Data(name.utf8).write(to: folder.appendingPathComponent(name))
        }
        let steps: [Step] = [.workspace("Study"), .files(.downloads, FileQuery(type:"pdf"),finder:2), .timer(25)]
        let run = make(steps)
        let initial = run.id
        precondition(run.accept(initial, action:"confirm", now:0.1) == nil)
        guard case .execute(.workspace("Study"))? = run.accept(initial, action:"confirm", now:1) else { fatalError() }
        let desk = run.id
        precondition(run.accept(initial, action:"confirm", now:2) == nil)
        _ = run.ended(desk, verified:true, message:"Restored", now:3)
        precondition(run.stage == .folder && run.completed == 1)
        precondition(run.ended(desk, verified:true, message:"Duplicate", now:4) == nil)
        guard case .search(let request)? = run.accept(run.id, action:"confirm", now:5) else { fatalError() }
        let token = run.id
        guard let matches = LocalSearch.scan(request, home:home), matches.paths.count == 3 else { fatalError() }
        _ = run.searched(token, result:matches, now:6)
        precondition(run.picked == 2 && run.stage == .results)
        precondition(run.searched(token, result:matches, now:7) == nil)
        let old = run.id, cutoff = run.expires
        _ = run.control(old, words:"Nahi, teesri wali", now:8)
        precondition(run.picked == 3 && run.expires == cutoff && run.id != old)
        precondition(run.control(run.id, words:"yes", now:9) == nil)
        precondition(run.accept(old, action:"confirm", now:10) == nil)
        guard case .reveal(let url)? = run.accept(run.id, action:"confirm", now:11) else { fatalError() }
        precondition(url.path.hasSuffix("/" + matches.paths[2]) && run.stage == .checking && run.completed == 1)
        let checked = run.id
        _ = run.control(checked, words:"pause", now:12)
        _ = run.accept(checked, action:"confirm", now:13)
        precondition(run.stage == .paused && run.completed == 2)
        guard case .execute(.timer(25))? = run.accept(run.id, action:"confirm", now:14) else { fatalError() }
        let timer = run.id
        precondition(run.accept(checked, action:"confirm", now:15) == nil)
        guard case .finish? = run.ended(timer, verified:true, message:"Timer started", now:16) else { fatalError() }
        precondition(run.stage == .complete && run.completed == 3)
        precondition(run.ended(timer, verified:true, message:"Duplicate", now:17) == nil)
        precondition(!run.summary.contains(url.path))

        let deck = make([steps[1], .mute(true)])
        _ = deck.accept(deck.id, action:"confirm", now:1)
        _ = deck.accept(deck.id, action:"confirm", now:2)
        _ = deck.searched(deck.id, result:matches, now:3)
        let previous = deck.id
        _ = deck.control(previous, words:"Nahi, teesri wali", now:4)
        precondition(deck.accept(previous, action:"confirm", now:5) == nil)
        guard case .reveal(let selected)? = deck.accept(deck.id, action:"confirm", now:6) else { fatalError() }
        precondition(selected.path.hasSuffix("/" + matches.paths[2]))
        guard case .execute(.mute(true))? = deck.accept(deck.id, action:"confirm", now:7) else { fatalError() }
        _ = deck.ended(deck.id, verified:true, message:"Muted", now:8)
        precondition(deck.stage == .complete && deck.completed == 2)

        let skip = make(Array(steps.dropFirst()))
        _ = skip.accept(skip.id, action:"confirm", now:1)
        _ = skip.accept(skip.id, action:"confirm", now:2)
        _ = skip.searched(skip.id, result:matches, now:3)
        _ = skip.accept(skip.id, action:"confirm", now:4)
        let check = skip.id
        _ = skip.control(check, words:"timer hata do", now:5)
        precondition(skip.stage == .checking && skip.id != check)
        precondition(skip.accept(check, action:"confirm", now:6) == nil)
        guard case .finish? = skip.accept(skip.id, action:"confirm", now:7) else { fatalError() }
        precondition(skip.completed == 1 && skip.summary.contains("Skipped"))

        let stale = make(Array(steps.dropFirst()))
        _ = stale.accept(stale.id, action:"confirm", now:1)
        _ = stale.accept(stale.id, action:"confirm", now:2)
        _ = stale.searched(stale.id, result:matches, now:3)
        try Data("replacement".utf8).write(to:home.appendingPathComponent(matches.paths[1]), options:.atomic)
        guard case .render? = stale.accept(stale.id, action:"confirm", now:4) else { fatalError() }
        precondition(stale.stage == .paused && stale.completed == 0)
        _ = stale.accept(stale.id, action:"confirm", now:5)
        precondition(stale.stage == .folder)
        _ = stale.accept(stale.id, action:"confirm", now:6)
        _ = stale.searched(stale.id, result:nil, now:7)
        precondition(stale.stage == .paused && stale.index == 0)
    }

    static func checkMissingBrief() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = home.appendingPathComponent("Downloads")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }
        let run = make([.workspace("Client"), .files(.downloads, FileQuery(newestContaining:"brief"),finder:0), .timer(45)])
        guard case .execute(.workspace("Client"))? = run.accept(run.id, action:"confirm", now:1) else { fatalError() }
        let old = run.id
        _ = run.ended(old, verified:true, message:"Restored", now:2)
        guard case .search(let first)? = run.accept(run.id, action:"confirm", now:3) else { fatalError() }
        let search = run.id
        _ = run.searched(search, result:LocalSearch.scan(first, home:home), now:4)
        precondition(run.stage == .paused && run.completed == 1 && run.index == 1)
        precondition(run.summary.contains("Restored") && !run.summary.contains("Timer started"))
        try Data("sample".utf8).write(to:folder.appendingPathComponent("client-brief.txt"))
        guard case .render? = run.accept(run.id, action:"confirm", now:5), run.stage == .folder else { fatalError() }
        guard case .search(let fresh)? = run.accept(run.id, action:"confirm", now:6) else { fatalError() }
        let matches = LocalSearch.scan(fresh, home:home)
        precondition(run.searched(search, result:matches, now:7) == nil)
        _ = run.searched(run.id, result:matches, now:8)
        precondition(run.picked == 1 && run.stage == .results && run.completed == 1)
        guard case .reveal(let selected)? = run.accept(run.id, action:"confirm", now:9) else { fatalError() }
        precondition(selected.lastPathComponent == "client-brief.txt")
        try Data("replaced".utf8).write(to:selected, options:.atomic)
        guard case .finish? = run.accept(run.id, action:"confirm", now:10) else { fatalError() }
        precondition(run.completed == 1 && run.stage == .uncertain)
        precondition(run.accept(run.id, action:"confirm", now:11) == nil)
    }

    static func checkRevisions() {
        var path = "Original"
        let run = WorkflowRun([.app("Notes"), .timer(10)], now:0) { step in
            if case .app = step { return path }
            return step.detail
        }
        let old = run.id
        path = "Changed"
        guard case .render? = run.accept(old, action:"confirm", now:1) else { fatalError() }
        precondition(run.stage == .paused && run.matchesTarget("Changed") && run.completed == 0)
        precondition(run.accept(old, action:"confirm", now:2) == nil)
        guard case .cancel? = run.control(run.id, words:"timer hata do", now:182) else { fatalError() }
        precondition(!run.isLive)
    }

    static func checkRecovery() {
        let plan: [Step] = [.app("Notes"), .volume(25), .timer(15)]
        let run = make(plan)
        _ = run.control(run.id, words:"timer hata do", now:1)
        _ = run.accept(run.id, action:"edit", number:2, text:"Volume 40", now:2)
        precondition(run.steps[1] == .volume(40))
        _ = run.accept(run.id, action:"confirm", now:3)
        let first = run.id
        _ = run.accept(first, action:"pause", now:4)
        _ = run.ended(first, verified:true, message:"App opened", now:5)
        precondition(run.stage == .paused && run.completed == 1)
        precondition(run.accept(run.id, action:"edit", number:1, text:"Open Mail", now:6) == nil)
        guard case .execute(.volume(40))? = run.accept(run.id, action:"confirm", now:7) else { fatalError() }
        _ = run.ended(run.id, verified:true, message:"Verified", now:8)
        precondition(run.stage == .complete && run.completed == 2 && run.summary.contains("Skipped"))

        for index in plan.indices {
            for outcome in ["before","late","unverified","expiry"] {
                let run = make(plan)
                _ = run.accept(run.id, action:"confirm", now:1)
                for _ in 0..<index { _ = run.ended(run.id, verified:true, message:"Done", now:2) }
                let token = run.id
                if outcome == "unverified" {
                    _ = run.ended(token, verified:false, message:"Uncertain", now:3)
                } else if outcome == "expiry" {
                    _ = run.ended(token, verified:true, message:"Expired", now:700)
                } else if outcome == "late" { run.cancel(now:4) }
                else { _ = run.accept(token, action:"cancel", now:3) }
                precondition(!run.isLive && run.completed == index)
                precondition(run.ended(token, verified:true, message:"Late", now:5) == nil)
                precondition(run.accept(run.id, action:"confirm", now:6) == nil)
            }
        }
    }

    static func check() throws {
        checkPlans()
        try checkFiles()
        try checkMissingBrief()
        checkRevisions()
        checkRecovery()
        print("Passed local task plans, private routing, revised approvals, interruption, partial failures and timer safety.")
    }
}
