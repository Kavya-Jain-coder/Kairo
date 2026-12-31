import Foundation

func testFileQueries() throws {
    let latest = FileQuery(type: "pdf", order: .newest, limit: 3)
    func expect(_ words: String, _ folder: SearchIntent.Folder, _ filter: FileQuery) {
        let route = plan(words, deep: true, follow: true)
        check(route.destination == .search(.files(folder, filter)), "file filters \(words) got \(route.destination)")
        check(route.text.isEmpty && !route.tryInstant && Speech.quick(words) == nil, "no prompt or instant \(words)")
        check(plan(words, files: true).destination == .search(.attachment), "attachment protection \(words)")
        check(plan("Ask Groq, " + words).destination == .search(.clarify), "no provider override \(words)")
        let preview = PracticePreview.read(words)
        check(preview.comparable && preview.label == "Find in \(folder.rawValue) · \(filter.summary)", "practice \(words) got \(preview.label)")
    }
    let library = try String(contentsOfFile: "Tests/file-search.tsv", encoding: .utf8).split(separator: "\n").dropFirst()
    check(library.count == 6, "two file search tasks in three languages")
    for row in library {
        let cols = row.split(separator: "\t").map(String.init)
        check(cols.count == 5 && cols[2] == "search", "file example columns")
        switch cols[3] {
        case "recent": expect(cols[4], .downloads, latest)
        case "today": expect(cols[4], .documents, FileQuery(type: "pdf", day: .today))
        default: check(false, "unrecognized example")
        }
    }
    for words in ["Kairo, show the 3 newest PDFs in my Downloads folder.", "Just find the latest three PDFs in Downloads",
                  "Please, list the three most recent PDF files from Downloads", "Mere Downloads mein sabse nayi teen PDF dikhao",
                  "डाउनलोड में सबसे नई ३ पीडीएफ ढूँढो", "Search Downloads for latest 3 PDFs",
                  "Get me the three most recent P D Fs in Downloads", "Downloads mein last 3 PDF's dikha do",
                  "डाउनलोड्स में सबसे नई तीन पी डी एफ दिखाओ"] {
        expect(words, .downloads, latest)
    }
    expect("Show my latest PDF in Finder", .finder, FileQuery(type: "pdf", order: .newest, limit: 1))
    expect("Find named latest plan.pdf in Documents", .documents, FileQuery(name: "latest plan.pdf"))
    expect("Find the oldest 2 CSVs on my Desktop", .desktop, FileQuery(type: "csv", order: .oldest, limit: 2))
    expect("Downloads mein kal ki ZIP files dikhao", .downloads, FileQuery(type: "zip", day: .yesterday))
    expect("Show yesterday’s PDFs in Documents", .documents, FileQuery(type: "pdf", day: .yesterday))
    expect("Find the latest 3 PDFs named Project A in Downloads", .downloads,
           FileQuery(type: "pdf", containing: "Project A", order: .newest, limit: 3))
    expect("Find PDFs from yesterday in Downloads", .downloads, FileQuery(type: "pdf", day: .yesterday))
    expect("List today's 2 latest PDFs in Finder", .finder, FileQuery(type: "pdf", day: .today, order: .newest, limit: 2))
    expect("Search Downloads for 2025 plan.pdf", .downloads, FileQuery(name: "2025 plan.pdf"))
    for literal in ["project PDFs", "PDF guide", "all files", "PDF backup", "pdf.txt", "report.pdf"] {
        check(FileQuery.parse(literal) == FileQuery(name: literal), "preserve literal \(literal)")
    }
    for bad in ["latest 0 PDFs", "latest 13 PDFs", "oldest -1 PDFs", "oldest 2 newest PDFs", "latest PDF or TXT",
                "3 PDFs", "latest 2 files", "latest 4 PDFs named", "latest PDFs from last week"] {
        check(plan("Find \(bad) in Downloads").destination == .search(.filters), "invalid filters \(bad)")
    }
    for text in ["Show me the latest PDFs", "List my newest PDFs on OneDrive", "Downloads mein PDF mat dikhao",
                 "Don't show the newest PDF in Downloads", "Search Google for my newest PDF in Downloads",
                 "Show the latest PDFs in Downloads and open Safari", "Show me the oldest PDFs in ~/Downloads",
                 "Show today's PDFs in Desktop and Documents", "Show PDFs in Downloads\nthen send",
                 "डाउनलोड में सबसे नई पीडीएफ मत दिखाओ", "Downloads mein latest PDF na dikhao"] {
        let route = plan(text)
        if case .search(.files) = route.destination { check(false, "unexpected scan \(text)") }
        check(route.isSearch && route.text.isEmpty && Speech.quick(text) == nil && !route.tryInstant, "stay local \(text)")
    }

    // A synthetic home with a DST change. Every timestamp is fixed, including
    // both midnight boundaries. No dependency on file enumeration order.
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: home) }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let start = calendar.date(from: DateComponents(year: 2025, month: 3, day: 9))!
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: start)!
    let now = start.addingTimeInterval(300)
    func fixture(_ name: String, _ stamp: Date) throws {
        let file = home.appendingPathComponent(name)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("Never return this body".utf8).write(to: file)
        try fm.setAttributes([.modificationDate: stamp], ofItemAtPath: file.path)
    }
    for n in 0..<18 { try fixture("Downloads/sub/old-\(n).pdf", start.addingTimeInterval(Double(n - 80))) }
    try fixture("Documents/Alpha.PDF", start)
    try fixture("Desktop/Bravo.pdf", tomorrow.addingTimeInterval(-1))
    try fixture("Desktop/Béta.Pdf", tomorrow.addingTimeInterval(-1))
    try fixture("Desktop/new.pdf", tomorrow)
    for hidden in ["Desktop/.private.pdf", "Desktop/.dir/hidden.pdf", "Desktop/credentials.pdf", "Desktop/other.pdf.txt",
                   "Desktop/Hidden.app/secret.pdf", "Other/outside.pdf"] {
        try fixture(hidden, tomorrow.addingTimeInterval(3600))
    }
    try fm.createSymbolicLink(at: home.appendingPathComponent("Desktop/link.pdf"), withDestinationURL: home.appendingPathComponent("Other/outside.pdf"))
    func request(_ query: FileQuery) -> LocalSearch.Request {
        LocalSearch.Request(.finder, filter: query, now: now, calendar: calendar)
    }
    let top = request(latest)
    let result = LocalSearch.scan(top, home: home)
    check(result?.paths == ["Desktop/new.pdf", "Desktop/Bravo.pdf", "Desktop/Béta.Pdf"], "top three across all roots")
    check(result?.partial == false && result?.rows.allSatisfy { $0["modified"]?.isEmpty == false && $0["path"]?.contains("Never return") == false } == true, "ranking reads metadata only")
    check(top.review.contains("Downloads, Documents, Desktop") && top.review.contains(".pdf") &&
          top.review.contains("newest first") && top.review.contains("up to 3"), "review actual scope and sort")
    let first = request(FileQuery(type: "pdf", order: .oldest, limit: 1))
    check(LocalSearch.scan(first, home: home)?.paths == ["Downloads/sub/old-0.pdf"], "oldest across folders")
    let today = request(FileQuery(type: "pdf", day: .today, order: .oldest, limit: 12))
    check(today.dates == start..<tomorrow && tomorrow.timeIntervalSince(start) == 23 * 3600, "spring-forward midnight")
    check(LocalSearch.scan(today, home: home)?.paths == ["Documents/Alpha.PDF", "Desktop/Bravo.pdf", "Desktop/Béta.Pdf"], "half-open local day")
    let previous = request(FileQuery(type: "pdf", day: .yesterday, order: .newest, limit: 1))
    check(LocalSearch.scan(previous, home: home)?.paths == ["Downloads/sub/old-17.pdf"], "yesterday only")
    let name = request(FileQuery(type: "pdf", containing: "beta", day: .today, order: .newest, limit: 2))
    check(LocalSearch.scan(name, home: home)?.paths == ["Desktop/Béta.Pdf"], "apply all filters together")
    check(name.review.contains("“beta”") && name.review.contains("Modified on"), "review name and date")
    check(LocalSearch.scan(top, home: home, entryLimit: 4)?.partial == true, "limited ranking marked incomplete")
    check(LocalSearch.scan(top, home: home, seconds: 0)?.partial == true, "time limit on ranking")
    let stop = ActionScope()
    stop.stop()
    check(ActionScope.$current.withValue(stop) { LocalSearch.scan(top, home: home) } == nil, "cancel ranking")

    expect("Search Downloads for file 2", .downloads, FileQuery(name: "file 2"))
    expect("Search Finder for second file", .finder, FileQuery(name: "second file"))
    let window = FollowUpWindow(spoken: true, completed: true, enabled: true, seconds: 20, now: 0)!
    let phrases = [("Show me the first file in Finder", 1), ("Show the second one in Finder.", 2),
                   ("Reveal match #3 in Finder", 3), ("Show result number twelve in Finder", 12),
                   ("Doosri file Finder mein dikhao", 2), ("Finder mein teesri file dikha do", 3),
                   ("Finder me result do dikhao", 2), ("Finder mein file teen dikhao", 3), ("दूसरी फ़ाइल फाइंडर में दिखाओ।", 2),
                   ("फाइंडर में नतीजा ३ दिखाओ", 3)] + (1...12).map { ("Show result \($0) in Finder", $0) }
    for (phrase, number) in phrases {
        let route = plan(phrase, deep: true, follow: true)
        check(route.destination == .search(.reveal(number)), "Finder number \(phrase) got \(route.destination)")
        check(route.handledOnDevice && route.text.isEmpty && !route.tryInstant && Speech.quick(phrase) == nil, "local only \(phrase)")
        check(plan(phrase, files: true).destination == .search(.attachment), "no attachment \(phrase)")
        check(plan("Ask Groq, " + phrase).destination == .search(.clarify), "no provider \(phrase)")
        check(PracticePreview.read(phrase).label == "Review result \(number) in Finder", "practice Finder \(phrase)")
        check(window.next(phrase, now: 1, answeringQuestion: false, explicit: false) == .submit, "spoken follow-up \(phrase)")
    }
    for phrase in ["Don't show result 2 in Finder", "Doosri file Finder mein mat dikhao",
                   "दूसरी फ़ाइल फाइंडर में मत दिखाओ", "Show result 2 in Finder and delete it",
                   "Show result 0 in Finder", "Show result -1 in Finder", "Show result 13 in Finder",
                   "Show result 2 or 3 in Finder", "Show result 2.5 in Finder", "Show result 02 in Finder",
                   "Open result 2", "Show result 1\nin Finder", "Show it in Finder", "Show result ~/file in Finder"] {
        let route = plan(phrase)
        check(route.destination == .search(.blocked) || route.destination == .search(.resultHelp),
              "no ambiguous selection \(phrase) got \(route.destination)")
        check(route.handledOnDevice && route.text.isEmpty && !route.tryInstant && Speech.quick(phrase) == nil, "no action \(phrase)")
    }

    guard let group = result?.selection(now: 10), group.buttons.count == 3,
          let newest = group.target(1, now: 11), let second = group.target(2, now: 11) else {
        return check(false, "create numbered results")
    }
    check(newest.relative == "Desktop/new.pdf" && second.relative == "Desktop/Bravo.pdf", "positions match displayed order")
    check(second.verifiedURL()?.lastPathComponent == "Bravo.pdf", "same file eligible after approval")
    check(result?.rows.allSatisfy { Set($0.keys) == ["path", "modified"] } == true, "no selection IDs in history")
    check(group.position(for: group.buttons[1], now: 129.9) == 2, "opaque button identifies second file")
    check(group.position(for: group.buttons[1], now: 130) == nil, "expire after two minutes")
    for token in ["", second.relative, "2", UUID().uuidString] {
        check(group.position(for: token, now: 20) == nil, "reject invalid selection ID")
    }
    check(result?.selection(now: 20)?.position(for: group.buttons[1], now: 21) == nil, "old button never carries over")
    for n in [0, 4, -1, Int.max, Int.min] { check(group.target(n, now: 11) == nil, "bounds \(n)") }
    check(group.target(1, now: 9) == nil && group.target(1, now: 130) == nil, "time check on voice and after review")
    check(ActionScope.$current.withValue(stop) { second.verifiedURL() } == nil, "stopped before Finder")
    let bravo = home.appendingPathComponent(second.relative)
    try fm.moveItem(at: bravo, to: home.appendingPathComponent("Desktop/moved.pdf"))
    check(second.verifiedURL() == nil, "moved target")
    try fixture(second.relative, tomorrow.addingTimeInterval(-1))
    check(second.verifiedURL() == nil, "replacement with identical size and date")
    try fm.removeItem(at: bravo)
    try fm.createSymbolicLink(at: bravo, withDestinationURL: home.appendingPathComponent("Other/outside.pdf"))
    check(second.verifiedURL() == nil, "symlink substitution")
    try Data("changed".utf8).write(to: home.appendingPathComponent(newest.relative))
    try fm.setAttributes([.modificationDate: tomorrow], ofItemAtPath: home.appendingPathComponent(newest.relative).path)
    check(newest.verifiedURL() == nil, "modified during review")
    try fixture("Desktop/line\nbreak.pdf", tomorrow.addingTimeInterval(20))
    let unusual = LocalSearch.scan(top, home: home)
    check(unusual?.selection(now: 1)?.buttons.first == "", "ambiguous names have no action")
    check(unusual?.selection(now: 1)?.target(1, now: 2) == nil, "no voice action for ambiguous name")
}
