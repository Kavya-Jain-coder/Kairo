import Foundation

/// A filename predicate, never a prompt. Only complete, known types accept
/// modifiers. A literal like "PDF guide" must not become "all PDFs".
struct FileQuery: Equatable, Sendable {
    enum Order: String, Sendable { case newest, oldest }
    enum Day: String, Sendable { case today, yesterday }
    static let maximum = 12

    let type: String?
    let name: String?
    let day: Day?
    let order: Order?
    let limit: Int

    init(newestContaining text: String) {
        type = nil
        name = text
        day = nil
        order = .newest
        limit = 3
    }

    init(name: String) {
        self.name = name
        type = nil
        day = nil
        order = nil
        limit = Self.maximum
    }

    init(type: String, containing name: String? = nil, day: Day? = nil,
         order: Order? = nil, limit: Int = maximum) {
        self.type = type
        self.name = name
        self.day = day
        self.order = order
        self.limit = min(max(limit, 1), Self.maximum)
    }

    var usesDates: Bool { day != nil || order != nil }

    var summary: String {
        var labels: [String] = []
        if let type { labels.append("." + type) }
        if let name { labels.append(type == nil ? name : "Name contains “\(name)”") }
        if let day { labels.append("Modified " + day.rawValue) }
        if let order { labels.append("Up to \(limit) · \(order.rawValue) first") }
        return labels.joined(separator: " · ")
    }

    private static let counts = [
        "one":1, "two":2, "three":3, "four":4, "five":5, "six":6, "seven":7, "eight":8,
        "nine":9, "ten":10, "eleven":11, "twelve":12,
        "ek":1, "do":2, "teen":3, "char":4, "chaar":4, "paanch":5, "panch":5, "das":10,
        "एक":1, "दो":2, "तीन":3, "चार":4, "पाँच":5, "पांच":5, "दस":10
    ]

    private static func number(_ token: String) -> Int? {
        if let count = counts[token] { return count }
        guard (1...2).contains(token.count), token.allSatisfy({ $0.isWholeNumber }) else { return nil }
        return token.compactMap(\.wholeNumberValue).reduce(0) { $0 * 10 + $1 }
    }

    // Consume whole tokens at the boundaries only. Keep the original case and
    // punctuation in the optional name, and never discard an unknown modifier.
    private struct Tokens {
        let original: [String]
        var words: ArraySlice<String>
        init(_ text: String) {
            original = text.split(whereSeparator: \.isWhitespace).map(String.init)
            words = original.map { $0.lowercased() }[...]
        }
        mutating func take(_ phrases: String...) -> Bool {
            for phrase in phrases {
                let parts = phrase.components(separatedBy: " ")
                if words.starts(with: parts) {
                    words = words.dropFirst(parts.count)
                    return true
                }
            }
            return false
        }
        mutating func takeDay() -> Day? {
            if take("today's", "today’s", "today", "aaj ki", "aaj ke", "आज की", "आज के") { return .today }
            if take("yesterday's", "yesterday’s", "yesterday", "kal ki", "kal ke", "कल की", "कल के") { return .yesterday }
            return nil
        }
        mutating func takeOrder() -> Order? {
            if take("newest", "latest", "most recent", "last", "sabse nayi", "sabse nai", "sabse naye",
                    "सबसे नई", "सबसे नयी", "सबसे नए", "लेटेस्ट") { return .newest }
            if take("oldest", "sabse purani", "sabse purane", "सबसे पुरानी", "सबसे पुराने") { return .oldest }
            return nil
        }
        mutating func takeType() -> (ext: String, plural: Bool)? {
            // Speech can spell an acronym or insert an apostrophe. Never
            // apply these substitutions inside a filename or a name filter.
            if take("p d fs", "p d f s", "pdf's", "pdf’s") { return ("pdf", true) }
            if take("p d f", "पी डी एफ", "पी डी एफ़") { return ("pdf", false) }
            guard let token = words.first, let ext = SearchIntent.fileExtension(token) else { return nil }
            words = words.dropFirst()
            return (ext, token.hasSuffix("s"))
        }

        mutating func takeCount() -> Int? {
            guard let first = words.first, let n = FileQuery.number(first) else { return nil }
            words = words.dropFirst()
            return n
        }
    }

    static func parse(_ term: String) -> Self? {
        var input = Tokens(term)
        if input.take("named", "called") {
            let text = input.original[input.words.startIndex...].joined(separator: " ")
            return text.count >= 2 ? Self(name: text) : nil
        }
        let possessive = input.take("all my", "my")
        if !possessive { _ = input.take("all the", "all", "the", "saari", "sabhi", "सभी", "सारी") }
        let nameStart = input.words.startIndex
        var day = input.takeDay()
        let leading = input.takeCount()
        let order = input.takeOrder()
        let count = leading ?? (order == nil ? nil : input.takeCount())
        if day == nil { day = input.takeDay() }

        guard let kind = input.takeType() else {
            // Never silently drop a requested order, date or invalid count.
            if day != nil || order != nil { return nil }
            if possessive && leading == nil {
                let text = input.original[nameStart...].joined(separator: " ")
                guard text.count >= 2 else { return nil }
                // The approval shows this exact substring. Keep literal names
                // intact for "named …", extensions and multi-word queries.
                let nouns = ["invoices", "receipts", "reports", "assignments", "screenshots"]
                return Self(name: nouns.contains(text.lowercased()) ? String(text.dropLast()) : text)
            }
            return Self(name: term)
        }
        let plural = kind.plural || ["files", "फ़ाइलें", "फाइलें"].contains(input.words.first ?? "")
        _ = input.take("file", "files", "फ़ाइल", "फाइल", "फ़ाइलें", "फाइलें")
        if day == nil {
            if input.take("modified today", "from today", "today") { day = .today }
            else if input.take("modified yesterday", "from yesterday", "yesterday") { day = .yesterday }
        }
        var name: String?
        if input.take("named", "called", "with name") {
            let text = input.original[input.words.startIndex...].joined(separator: " ")
            guard text.count >= 2, !text.has(#"\b(?:and|then|or|instead|aur|phir|और|फिर)\b"#) else { return nil }
            name = text
        } else if !input.words.isEmpty {
            if day != nil || order != nil || count != nil { return nil }
            return Self(name: term)
        }
        guard count == nil || order != nil else { return nil }
        let limit = count ?? (order != nil && !plural ? 1 : maximum)
        guard (1...maximum).contains(limit) else { return nil }
        return Self(type: kind.ext, containing: name, day: day, order: order, limit: limit)
    }
}
