import Foundation

/// Recognize a complete personal request before normal app matching or AI routing.
/// Never expand text from a saved entry into an instruction.
enum PersonalIntent: Equatable {
    case save(String, String), correct(String, String), note(String)
    case recall(String), forget(String), open(String), instead(String)
    case blocked, attachment, clarify

    private static let roles = #"(browser|editor|code editor|notes app|ब्राउज़र|ब्राउजर|एडिटर|नोट्स ऐप)"#
    private static let owner = #"(?:mera|meri|mere|मेरा|मेरी|मेरे)"#

    static func parse(_ input: String, saved: Set<String> = []) -> Self? {
        let body = (Speech.afterWake(input, first: true) ?? input).trimmed
        let personal = body.has(#"^(?:please )?(?:remember|recall|forget|yaad rakho|याद रखो|actually[,]? my |(?:actually[,]? )?(?:set|use|change) .{1,80} (?:as |to )?my (?:browser|editor|code editor|notes app))\b"#)
        let mentionsRole = body.has(#"\b(?:my|mera|meri|mere|मेरा|मेरी|मेरे)\s+\#(roles)\b"#)
        guard personal || mentionsRole || body.has(#"^(?:what(?: is|['’]s) my |mera |meri |mere |मेरा |मेरी |मेरे |actually|use |set |change )"#) else { return nil }
        guard body.utf8.count <= 1024, !body.has(#"[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]"#) else {
            return personal || mentionsRole ? .blocked : nil
        }
        let line = body.swap(#"^please "#, "", [.caseInsensitive]).swap(#"[.!।]$"#, "").trimmed
        let question = line.swap(#"[?？]$"#, "").trimmed
        let unsafe = Speech.blocksActions(input) || Speech.refusalBeforeWake(input)
        let blocked = unsafe || line.contains("?") || line.contains("？")
        func parts(_ pattern: String, in text: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            return (1..<match.numberOfRanges).map { (text as NSString).substring(with: match.range(at: $0)).trimmed }
        }
        if let pair = parts(#"^(?:remember (?:that )?my|actually,? my) (.{1,32}?) (?:as|is) (.+)$"#, in: line)
            ?? parts(#"^(?:yaad rakho|याद रखो)[, ]+\#(owner) (.{1,32}?) (.+) (?:hai|है)$"#, in: line) {
            if blocked { return .blocked }
            return line.has("^actually") ? .correct(pair[0], pair[1]) : .save(pair[0], pair[1])
        }
        if let name = parts(#"^actually,? use (.+) instead$"#, in: question)?.first {
            return blocked ? .blocked : .instead(name)
        }
        if let pair = parts(#"^(?:actually,? )?(?:use|set) (.+) as my \#(roles)$"#, in: line) {
            return blocked ? .blocked : .save(pair[1], pair[0])
        }
        if let pair = parts(#"^(?:actually,? )?change my \#(roles) to (.+)$"#, in: line) {
            return blocked ? .blocked : .correct(pair[0], pair[1])
        }
        if let key = parts(#"^forget my (.+)$"#, in: line)?.first {
            return blocked ? .blocked : .forget(PersonalEntry.key(key))
        }
        if let label = parts(#"^(?:recall my |what(?: is|['’]s) my (?:saved )?)(.+)$"#, in: question)?.first
            ?? parts(#"^\#(owner) (.+) (?:kya hai|क्या है|yaad hai|याद है)$"#, in: question)?.first {
            let key = PersonalEntry.key(label)
            if saved.contains(key) || PreferredApp.isRole(key) || question.has(#"^(?:recall|what(?: is|['’]s) my saved )"#)
                || question.has(#" (?:yaad hai|याद है)$"#) {
                return unsafe ? .blocked : .recall(key)
            }
        }
        if let role = parts(#"^(?:open|launch) my \#(roles)$"#, in: line)?.first
            ?? parts(#"^\#(owner) \#(roles) (?:kholo|khol do|खोलो|खोल दो)$"#, in: line)?.first {
            return blocked ? .blocked : .open(PersonalEntry.key(role))
        }
        if let note = parts(#"^remember that (.+)$"#, in: line)?.first {
            return blocked ? .blocked : .note(note)
        }
        if personal || (mentionsRole && line.has(#"\b(?:open|launch|kholo|खोलो|use|set|change|actually)\b"#)) {
            return blocked ? .blocked : .clarify
        }
        return nil
    }

    func proposal(in book: PersonalBook) throws -> PersonalBook.Change {
        switch self {
        case .save(let label, let value), .correct(let label, let value):
            let item = try PersonalEntry.validated(label, value)
            let previous = book.entry(item.label)
            if case .correct = self, previous == nil { throw MemoryIssue.missing }
            return try book.change(previous?.label, to: item)
        case .note(let value):
            if book.entries.contains(where: { $0.value == value }) { throw MemoryIssue.unchanged }
            guard let index = (1...PersonalBook.limit).first(where: { book.entry("note \($0)") == nil }) else { throw MemoryIssue.full }
            return try book.change(nil, to: PersonalEntry.validated("note \(index)", value))
        case .forget(let key):
            return try book.change(key, to: nil)
        default: throw MemoryIssue.invalid
        }
    }
}

/// A single follow-up may correct the app role the user just saved. The
/// previous value is only shown for comparison and never grants permission.
struct RecentPreference {
    let role: String
    let revision: String
    let at: TimeInterval

    init?(_ item: PersonalEntry, in book: PersonalBook, at: TimeInterval) {
        guard PreferredApp.isRole(item.label), book.entry(item.label) == item else { return nil }
        role = item.label
        revision = book.revision
        self.at = at
    }

    func correction(_ name: String, in book: PersonalBook, now: TimeInterval) -> PersonalIntent? {
        guard (0...60).contains(now - at), book.revision == revision,
              PreferredApp.find(role, name) != nil else { return nil }
        return .correct(role, name)
    }
}
