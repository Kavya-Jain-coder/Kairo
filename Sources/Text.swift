import Foundation
import Synchronization

/* Pure text logic: no AppKit, no audio, so it can be tested on its own. */

/// The command families share a boundary. Remove only leading courtesy words
/// and their separators. Never normalize the trailing message, filename or label.
/// Consent, refusal and safety checks still inspect the original utterance.
enum CommandInput {
    private static let courtesy = #"^(?:(?:please|pls|kindly|just|zara|jara|ज़रा|जरा|कृपया|(?:can|could|would|will)\p{Zs}+you)[\p{Zs},，،]+){1,6}"#

    static func withoutWake(_ raw: String) -> String {
        (Speech.afterWake(raw, first: true) ?? raw).trimmed
    }

    /// Questions about an action can be chat. An embedded payload, private
    /// target or second instruction still requires the normal safety checks.
    static func generalQuestion(_ words: String) -> Bool {
        words.has(#"^(?:what (?:is|are)|explain|describe|how (?:to|do i|can i)|why does)\b"#)
            && !words.has(#"\b(?:my|our|me|saying|reading|that|then|actually|instead|exactly|remember|recall|forget|mera|meri|mere)\b|[:;\r\n]"#)
    }

    static func body(_ raw: String) -> String {
        stripCourtesy(withoutWake(raw))
    }

    static func stripCourtesy(_ command: String) -> String {
        command.swap(courtesy, "", [.caseInsensitive])
    }
}

/// Patterns are compiled once: a spoken sentence is tried against a few hundred of them.
private enum Patterns {
    private static let patterns = Mutex<[String: NSRegularExpression]>([:])

    static func get(_ p: String, _ o: NSRegularExpression.Options) -> NSRegularExpression? {
        let key = "\(o.rawValue)\u{1}\(p)"
        return patterns.withLock { cache in
            if let cached = cache[key] { return cached }
            guard let regex = try? NSRegularExpression(pattern: p, options: o) else { return nil }
            if cache.count > 3000 { cache.removeAll() }
            cache[key] = regex
            return regex
        }
    }
}
extension String {
    func swap(_ pattern: String, _ with: String, _ options: NSRegularExpression.Options = []) -> String {
        guard let re = Patterns.get(pattern, options) else { return self }
        return re.stringByReplacingMatches(in: self, range: NSRange(startIndex..., in: self), withTemplate: with)
    }
    func has(_ pattern: String, _ options: NSRegularExpression.Options = [.caseInsensitive]) -> Bool {
        Patterns.get(pattern, options)?.firstMatch(in: self, range: NSRange(startIndex..., in: self)) != nil
    }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func clipped(_ n: Int) -> String { count <= n ? self : String(prefix(n - 1)) + "…" }
}

/// Splits a streaming reply into what is spoken (`<say>…</say>`) and what is shown.
/// Tags may arrive cut in half; a reply without tags still gets its first paragraph spoken.
struct Splitter {
    enum Part: Equatable { case say(String), show(String) }
    private enum Mode { case start, say, show, plain }
    private var mode = Mode.start, buf = "", said = false, shown = false, fresh = true

    mutating func block() { // a new text block, for example after a tool call
        if mode != .show || buf.isEmpty { mode = .start; buf = "" }
    }

    /// Untagged words right before a tool call are a remark about the work, not the answer: nobody needs to hear them.
    mutating func tool() { if mode == .plain || mode == .start { mode = .start; buf = "" } }

    mutating func feed(_ delta: String) -> [Part] {
        buf += delta; var out: [Part] = []
        while step(&out) {}
        return out
    }

    mutating func finish() -> [Part] {
        var out: [Part] = []
        if !buf.isEmpty {
            switch mode {
            case .start: if !"<say>".hasPrefix(buf.trimmed) { emit(buf, spoken: true, &out) }
            case .say, .plain: emit(buf, spoken: true, &out)
            case .show: emit(buf, spoken: false, &out)
            }
        }
        self = Splitter(); return out
    }

    private mutating func emit(_ text: String, spoken: Bool, _ out: inout [Part]) {
        if spoken {
            var t = text.replacingOccurrences(of: "\n", with: " ").swap("[*`#]", "")
            if !said { t = String(t.drop { $0.isWhitespace }) }
            if t.isEmpty { return }
            said = true; out.append(.say(t))
        } else {
            var t = text
            if fresh { t = String(t.drop { $0.isNewline || $0 == " " }); if t.isEmpty { return }; if shown { t = "\n\n" + t }; fresh = false }
            if t.isEmpty { return }
            shown = true; out.append(.show(t))
        }
    }

    private mutating func step(_ out: inout [Part]) -> Bool {
        switch mode {
        case .start:
            let t = String(buf.drop { $0.isWhitespace })
            if t.hasPrefix("<say>") { buf = (said ? " " : "") + t.dropFirst(5); mode = .say; return true }
            if t.isEmpty || "<say>".hasPrefix(t) { return false }
            if said || t.has("^(#|\\||```|- |\\* |\\d+\\. |>|\\$\\$)", []) { mode = .show; fresh = true; buf = t } else { mode = .plain; buf = t }
            return true
        case .say:
            if let r = buf.range(of: "</say>") {
                emit(String(buf[..<r.lowerBound]), spoken: true, &out); buf = String(buf[r.upperBound...]); mode = .show; fresh = true; return !buf.isEmpty
            }
            let keep = Self.tail(buf, of: "</say>"); emit(String(buf.dropLast(keep)), spoken: true, &out); buf = String(buf.suffix(keep)); return false
        case .show:
            if let r = buf.range(of: "<say>") {
                emit(String(buf[..<r.lowerBound]), spoken: false, &out); buf = (said ? " " : "") + buf[r.upperBound...]; mode = .say; return true
            }
            let keep = Self.tail(buf, of: "<say>"); emit(String(buf.dropLast(keep)), spoken: false, &out); buf = String(buf.suffix(keep)); return false
        case .plain:
            if let r = buf.range(of: "\n") { emit(String(buf[..<r.lowerBound]), spoken: true, &out); buf = String(buf[r.lowerBound...]); mode = .show; fresh = true; return true }
            if buf.count > 240 { emit(buf, spoken: true, &out); buf = "" }; return false // held back until it is clear that no tool call follows
        }
    }

    /// How many trailing characters could still turn into `tag`.
    private static func tail(_ s: String, of tag: String) -> Int {
        for n in stride(from: min(s.count, tag.count - 1), to: 0, by: -1) where tag.hasPrefix(s.suffix(n)) { return n }
        return 0
    }
}

/// Cuts streaming speech into pieces worth synthesising. Pieces always end on whitespace, so
/// their words add up to exactly the caption's words. The first piece may end at a comma to start sooner,
/// and so may a later one when the listener is about to run out of sound (`hurry`).
struct Chunker {
    var hurry = false
    private var buf = "", first = true
    private static let abbr: Set<String> = ["mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "vs", "e.g", "i.e", "etc", "fig", "approx", "inc", "ltd", "a.m", "p.m", "u.s", "u.k"]

    mutating func feed(_ s: String) -> [String] {
        buf += s; var out: [String] = []
        while let i = cut() { let piece = String(buf[..<i]).trimmed; buf = String(buf[i...].drop { $0.isWhitespace }); if !piece.isEmpty { out.append(piece); first = false; hurry = false } }
        return out
    }
    mutating func flush() -> [String] { let out = buf.count > 80 ? feed("") : [], t = buf.trimmed; self = Chunker(); return t.isEmpty ? out : out + [t] }

    // Where a long sentence without commas can be divided and still sound natural: before one of these.
    private static let joins: Set<String> = ["and", "but", "or", "because", "so", "which", "who", "that", "when", "where", "while", "if", "until", "after", "before", "although", "than", "as"], links: Set<String> = ["with", "from", "for", "to", "in", "on", "at", "by", "of", "into", "over", "through", "between", "without"]

    private func cut() -> String.Index? {
        var n = 0, comma: String.Index?, join: String.Index?, link: String.Index?, space: String.Index?, word = buf.startIndex, i = buf.startIndex
        while i < buf.endIndex {
            let next = buf.index(after: i); n += 1
            if buf[i].isWhitespace, i > buf.startIndex {
                var j = buf.index(before: i); while j > buf.startIndex, "\"'”’)]".contains(buf[j]) { j = buf.index(before: j) }
                let c = buf[j]
                if ".!?…।".contains(c), n > (first || hurry ? 3 : 10), !(c == "." && short(before: j)) { return next }
                if ",;:—–".contains(c) { if first || hurry, n > 34 { return next }; comma = next }
                if n > 45 { let w = buf[word..<i].lowercased(); if Self.joins.contains(w) { join = word } else if Self.links.contains(w) { link = word } }
                space = next; word = next
            }
            if n > 130 { return comma ?? join ?? link ?? space } // shorter pieces also keep the voice's memory down
            i = next
        }
        return nil
    }
    private func short(before dot: String.Index) -> Bool {
        let w = buf[..<dot].split(whereSeparator: { $0.isWhitespace || $0 == "(" }).last.map { $0.lowercased() } ?? ""
        return w.count == 1 && w.first!.isLetter || Self.abbr.contains(w)
    }
}

enum Speech {
    static let units: [(String, String, String)] = [
        ("km/h|kmph|kph", "kilometre per hour", "kilometres per hour"), ("mph", "mile per hour", "miles per hour"), ("m/s", "metre per second", "metres per second"),
        ("TB/s", "terabyte per second", "terabytes per second"), ("GB/s", "gigabyte per second", "gigabytes per second"), ("MB/s", "megabyte per second", "megabytes per second"), ("KB/s|kB/s", "kilobyte per second", "kilobytes per second"),
        ("Gbps", "gigabit per second", "gigabits per second"), ("Mbps", "megabit per second", "megabits per second"),
        ("TB", "terabyte", "terabytes"), ("GB", "gigabyte", "gigabytes"), ("MB", "megabyte", "megabytes"), ("KB|kB", "kilobyte", "kilobytes"),
        ("GHz", "gigahertz", "gigahertz"), ("MHz", "megahertz", "megahertz"), ("kHz", "kilohertz", "kilohertz"), ("Hz", "hertz", "hertz"),
        ("kWh", "kilowatt hour", "kilowatt hours"), ("kW", "kilowatt", "kilowatts"), ("MW", "megawatt", "megawatts"), ("GW", "gigawatt", "gigawatts"),
        ("km", "kilometre", "kilometres"), ("cm", "centimetre", "centimetres"), ("mm", "millimetre", "millimetres"), ("nm", "nanometre", "nanometres"), ("kg", "kilogram", "kilograms"), ("mg", "milligram", "milligrams"), ("ml|mL", "millilitre", "millilitres"), ("ft", "foot", "feet"), ("lbs?", "pound", "pounds"),
        ("ms", "millisecond", "milliseconds"), ("hrs?|h", "hour", "hours"), ("mins?", "minute", "minutes"), ("secs?", "second", "seconds")
    ]

    /// Written text to something a voice reads naturally. Only affects sound; captions keep the original.
    static func speakable(_ s: String, name: String = "", sound: String = "") -> String {
        var t = s.swap("\\[([^\\]]+)\\]\\([^)]*\\)", "$1").swap("https?://(?:www\\.)?([^\\s/]+)\\S*", "$1")
        if !name.isEmpty, !sound.isEmpty { t = t.swap("(?<!\\w)" + NSRegularExpression.escapedPattern(for: name) + "(?!\\w)", NSRegularExpression.escapedTemplate(for: sound), [.caseInsensitive]) }
        t = t.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'").replacingOccurrences(of: "।", with: ".")
        t = t.swap("(?<=\\d),(?=\\d{2,3}(?!\\d)|\\d{2},)", "")                                   // 1,00,000 and 12,345
        t = t.swap("(\\d)\\s?[–—-]\\s?(?=[$₹€£]?\\d)", "$1 to ")                                    // 10–15
        let money: [(String, String, String)] = [("\\$", "dollar", "dollars"), ("₹", "rupee", "rupees"), ("€", "euro", "euros"), ("£", "pound", "pounds")]
        for (sign, one, many) in money {
            t = t.swap("\(sign)\\s?1(?![\\d.])(?!\\s?(?:thousand|lakh|crore|million|billion|trillion|[kKMB]\\b))", "1 \(one)")
            t = t.swap("\(sign)\\s?([\\d.]*\\d)\\s?[kK]\\b", "$1 thousand \(many)").swap("\(sign)\\s?([\\d.]*\\d)\\s?M\\b", "$1 million \(many)").swap("\(sign)\\s?([\\d.]*\\d)\\s?B\\b", "$1 billion \(many)")
            t = t.swap("\(sign)\\s?([\\d.]*\\d)(\\s(?:thousand|lakh|crore|million|billion|trillion))?", "$1$2 \(many)")
        }
        t = t.swap("(?<![\\w)])[−-](?=\\d)", "minus ").swap("\\s?°\\s?C\\b", " degrees Celsius").swap("\\s?°\\s?F\\b", " degrees Fahrenheit").swap("\\s?°", " degrees")
        for (u, one, many) in units { t = t.swap("(?<![\\d.])1\\s?(?:\(u))\\b(?!/)", "1 \(one)").swap("(\\d)\\s?(?:\(u))\\b(?!/)", "$1 \(many)") }
        t = t.swap("\\b([01]?\\d|2[0-3]):00\\s?([ap])\\.?m\\b\\.?", "$1 $2 m", [.caseInsensitive]).swap("\\b([01]?\\d|2[0-3]):0(\\d)\\b", "$1 oh $2").swap("\\b([01]?\\d|2[0-3]):([0-5]\\d)\\b", "$1 $2").swap("(\\d)\\s?([ap])\\.?m\\b\\.?", "$1 $2 m", [.caseInsensitive])
        for (a, b) in [("Dr", "Doctor"), ("Mr", "Mister"), ("Mrs", "Missus"), ("Ms", "Miz"), ("Prof", "Professor"), ("Jr", "Junior"), ("Sr", "Senior"), ("Ltd", "Limited"), ("Inc", "Incorporated"), ("[Aa]pprox", "approximately")] { t = t.swap("\\b\(a)\\.", b) }
        t = t.swap("\\bSt\\.(?=\\s\\p{Lu})", "Saint").swap("(?<=\\w )St\\.", "Street").swap("\\bNo\\.(?=\\s?\\d)", "number") // a full stop here would be read as a pause
        t = t.swap("\\be\\.g\\.,?", "for example").swap("\\bi\\.e\\.,?", "that is").swap("\\bvs\\.?(?=\\s)", "versus").swap("\\betc\\.", "et cetera")
        for (a, b) in [("%", " percent"), ("&", " and "), ("≈", " about "), ("~(?=\\d)", " about "), ("×", " times "), ("÷", " divided by "), ("=", " equals "), ("\\+", " plus "), ("→", " to "), ("²", " squared"), ("³", " cubed"), ("√", " the square root of "), ("π", " pi "), ("@", " at ")] { t = t.swap(a, b) }
        t = t.swap("(?<![\\d/])(\\d)/(\\d{1,2})(?![\\d/])", "$1 over $2").swap("(\\w)/(?=\\w)", "$1 ").swap("\\s?[—–]\\s?", ", ").swap("[*_`#|<>\\\\\\[\\]{}^]", " ")
        t = String(String.UnicodeScalarView(t.unicodeScalars.filter { !($0.properties.isEmojiPresentation || $0.value == 0xFE0F || $0.value == 0x200D) }))
        return t.swap("\\s+", " ").swap("\\s+([,.!?;:])", "$1").trimmed
    }

    // "Kairo" counts only when it opens a sentence, so talking *about* Kairo does not wake it.
    // Speech recognition can split Kai-ro or transcribe it in Devanagari.
    static let wakeName = #"(?:kai[\s-]?ro|kyro|काइरो|काईरो|कैरो)"#
    private static let names = wakeName + #"(?:['’]s)?\b[\s,.!?:;।-]*"#
    private static let call = try! NSRegularExpression(pattern: "(?:^|[.!?…।]\\s+)\\s*(?:(?:hey|he|hay|ey|ay|eh|hi|hello|r|re|ar|oh|yes|yeah|no|nahin?|thanks|thank you|ok|okay|yo|so|and|um|uh|please|good\\s+(?:morning|afternoon|evening|night)|are|arre|arey|oye|sun|suno|सुनो|achh?a|accha|haan|bhai|aur|toh?|namaste|नमस्ते)[\\s,]+)*" + names, options: [.caseInsensitive])
    private static let anywhere = try! NSRegularExpression(pattern: "\\b" + names, options: [.caseInsensitive])

    /// Everything said after the wake word, or nil if it was not called. `first`: only if the call opens the whole text.
    static func afterWake(_ s: String, first: Bool = false) -> String? {
        let all = call.matches(in: s, range: NSRange(s.startIndex..., in: s))
        guard let m = first ? all.first(where: { $0.range.location == 0 }) : all.last, let r = Range(m.range, in: s) else { return nil }
        var rest = String(s[r.upperBound...])
        while let again = call.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)), again.range.location == 0, again.range.length > 0, let rr = Range(again.range, in: rest) { rest = String(rest[rr.upperBound...]) }
        return tidy(rest)
    }
    static func refusalBeforeWake(_ text: String) -> Bool {
        var rest = text
        while let match = call.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
              match.range.location == 0, match.range.length > 0, let prefix = Range(match.range, in: rest) {
            if String(rest[prefix]).has(#"\b(?:no|nahin?|nhi|नहीं|मत)\b"#) { return true }
            rest = String(rest[prefix.upperBound...])
        }
        return false
    }

    static func spokenInput(_ transcript: String) -> String {
        // A wake word cannot erase a refusal or turn a later quote into an answer.
        guard let rest = afterWake(transcript, first: true) else { return tidy(transcript) }
        if refusalBeforeWake(transcript) || (blocksActions(transcript) && !blocksActions(rest)) { return tidy(transcript) }
        return rest
    }
    static func isNamed(_ s: String) -> Bool { anywhere.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    static func tidy(_ s: String) -> String {
        let t = s.trimmed.swap("^[\\s,.!?:;-]+", ""); return t.prefix(1).uppercased() + t.dropFirst()
    }
    // Apply the same whole-utterance rule before routing, whether the user
    // typed, pressed Talk, said the wake word or answered during a follow-up.
    private static let farewellAck = #"(?:ok(?:ay)?|th?(?:i|ee)k (?:h|hai)|ठीक है|ओके|chalo|चलो)"#
    private static let farewellLater = #"(?:baad ?(?:me|mei|mein|main)|बाद में)"#
    private static let farewellTalk = #"(?:baat|बात) (?:karte|करते)(?: (?:h|hai|hain|hein|हैं|है))?"#
    private static let farewell = #"^(?:\#(farewellAck) ){0,2}\#(farewellLater) \#(farewellTalk)(?: \#(farewellAck)){0,2}$"#

    private static func isFarewell(_ command: String) -> Bool {
        guard !command.contains("?"), !command.contains("？") else { return false }
        let words = command.lowercased().swap(#"[^\p{L}\p{M}\p{N}]+"#, " ").trimmed
        return words.has(farewell)
            || words.has(#"^(?:let s talk later|lets talk later|talk to you later|that s all i needed|that is all i needed)(?: bye| thanks| thank you)?$"#)
            || words.has(#"^(?:bas (?:(?:ab|mujhe) )?itna hi|बस (?:(?:अब|मुझे) )?इतना ही) (?:chahiye tha|चाहिए था)$"#)
    }

    /// Handled here, with no round trip: "stop", "be quiet", "never mind".
    static func isHush(_ s: String, includeFarewell: Bool = true) -> Bool {
        let command = afterWake(s, first: true) ?? s
        return (includeFarewell && isFarewell(command)) || command.has("^\\W*(?:(?:hey|ok|okay|arr?e|achh?a)\\W+)?(?:kairo\\W+)?(?:please\\W+)?(?:stop(?: it| talking| listening| that)?|रुको|बस करो|बस|चुप|quiet|be quiet|silence|shut up|cancel(?: that| karo| kar do)?|never ?mind|enough|that's enough|forget it|bas(?: karo| kar| ho gaya)?|chup(?: ho ?jao| raho| karo)?|ruko|ruk ja(?:o)?|band karo|re?hne do|chh?od(?:o| do))(?:\\W+(?:please|now|kairo|thanks|thank you|yaar|bhai|abhi|ab))*\\W*$")
    }
    /// The speaker probably has not finished: wait a little longer before answering.
    static func trailsOff(_ s: String) -> Bool {
        // Leave a beat for the workspace name after a natural pause.
        s.has(#"\b(?:save|capture) (?:my |this |the )?(?:current )?work[ ‐‑-]?space(?: (?:as|called|named))?[,.:]?$"#) ||
        s.has(#"\b(?:saying|type the words|भेजो कि|लिखो कि)[,:]?$"#) ||
        s.has("(?:,|\\b(?:and|or|but|the|a|an|to|of|in|on|at|for|with|from|by|is|are|was|if|so|because|that|which|my|your|then|than|like|about|between|into|um|uh|aur|ya|lekin|magar|ki|ke|ka|ko|se|mein|par|pe|phir|agar|jab|kyunki|taaki|mera|meri|mere|uska|uski|iska|iski|ek))\\s*$|\\b(?:and|or|then|aur|ya|phir|ki|that)\\s+\\S+\\s*$")
    }

    // MARK: Hindi and Hinglish

    /// Is this Hindi, in either script? One word that only Hindi uses is enough; "to", "do" and "band" are not.
    static func isHindi(_ s: String) -> Bool {
        s.has("\\p{Devanagari}", []) || s.has("\\b(?:khol(?:o|na|iye|do)?|kar(?:o|do|na|ke|iye|dena)|kijiye|hai|hain|hoon|hun|tha|thi|nahin?|mujhe|mera|meri|mere|tum|tumhara|aap|aapka|kya|kaise|kaisa|kaisi|kab|kahan|kyun?|kyon|kaun|kitn[aei]|aur|lekin|bhej(?:o|do|na)?|likh(?:o|na|do)?|bata(?:o|na)?|dikha(?:o|na)?|suna(?:o|na)?|chala(?:o|na)?|thod[aie]|zyada|jyada|abhi|aaj|wal[aei]|rah[aei]|gay[aei]|yeh|woh|haan|achh?a|accha|thee?k|bas|ruko|neeche|upar|isko|usko|isme|usme|gaana|gaane|mein|dijiye|chahiye|jaldi|wapas)\\b")
    }

    /// "Open WhatsApp", "WhatsApp kholo": the name, when the whole request is to open one thing.
    static let namedApp = #"(Notes|Calculator|Safari|Calendar|Finder|Chrome|Maps|Mail|Reminders|Music|Photos|Preview|Settings|Terminal|TextEdit)"#
    static func opens(_ s: String) -> String? {
        guard !blocksActions(s) else { return nil }
        let t = bare(s)
        // Indirect forms require a named built-in app. Never infer a target from "it" alone.
        let app = namedApp
        for pattern in [#"^(?:bring|pull) up (?:the )?\#(app)(?: app)?$"#,
                        #"^i (?:need|want) (?:the )?\#(app)(?: app)?[,]? (?:please )?(?:open|launch) it$"#,
                        #"^\#(app) (?:please )?(?:start|chalu) (?:karo|kar do|kar dena|kar dijiye)$"#,
                        #"^(?:mujhe )?\#(app) (?:dikhao|dikha do)$"#] {
            if t.has(pattern) { return t.swap(pattern, "$1", [.caseInsensitive]) }
        }
        for p in ["^(?:open(?:s|ed)?|launch)\\s+(?:up\\s+)?(?:the\\s+|my\\s+|mera\\s+)?(.{2,32}?)(?:\\s+app(?:lication)?)?$", "^(?:mera\\s+|meri\\s+)?(.{2,32}?)(?:\\s+app(?:lication)?)?(?:\\s+ko)?(?:\\s+ek baar)?\\s+(?:k(?:h)?ol(?:o|na|iye|do)?(?:\\s+(?:do|de|dena|dijiye|na))?|open\\s+(?:karo|kar\\s?do|kardo|kar|karna|kijiye|kar\\s+dena|kar\\s+dijiye))$"] {
            if let r = try? NSRegularExpression(pattern: p, options: .caseInsensitive), let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let g = Range(m.range(at: 1), in: t) {
                let n = String(t[g]).trimmed; if n.lowercased() == "app" { return "WhatsApp" } // "Kairo, WhatsApp" said fast is heard as "Kairo app"
                return n.has("\\b(?:and|aur|then|phir|with|in|mein|me|pe|par)\\b|^(?:(?:the|a|an|new|naya|nayi|koi|ek|this|that|ye|yeh|wo|woh|my|mera|meri)\\s+)*(?:apps?|application|it|this|that|ye|yeh|wo|woh|isko|ise|usko|use|window|tab|file|folder|page|link|menu|chat|door|darwaza|email|mail|message|document|account|up)$") ? nil : n
            }
        }
        return nil
    }

    /// Small commands that are done on the spot.
    enum Quick: Equatable { case open(String), scroll(String), volume(String), music(String), keys(String), find(String, String), close(String), tell(String), nothing }
    static let quicks: [(String, Quick)] = {
        let bit: String = "(?:(?:thod[aie](?: sa)?|sa|ekdum|zara|aur|a bit|a little|some|more|ek baar|phir se)\\s+)*"
        let kar: String = "(?:\\s+(?:karo|kar ?do|kar|kijiye|karna|kar dena|kar dijiye|jao|chalo|lo|ho ?jao))?"
        let down: String = "(?:neeche|niche|nichey|neechey|down)"
        let up: String = "(?:upar|uper|oopar|upper|up)"
        let vol: String = "(?:the\\s+)?(?:volume|awaa?z|aavaa?z|sound)(?:\\s+ko)?"
        let song: String = "(?:the\\s+)?(?:music|gaan[aeo]|song|songs|track|spotify)"
        let parts: [String: String] = ["bit": bit, "kar": kar, "down": down, "up": up, "vol": vol, "song": song]
        var all: [(String, Quick)] = []
        func add(_ p: String, _ q: Quick) { var t = p; for (k, v) in parts { t = t.replacingOccurrences(of: "<\(k)>", with: v) }; all.append((t, q)) }
        add(#"(?:take me|go|scroll) (?:back )?to (?:the )?top of (?:this |the )?page|(?:(?:is )?page (?:ke|mein) )?(?:(?:sabse|ekdum|bilkul) <up>|top)(?: pe| par)? (?:le )?jao"#, .scroll("top"))
        add(#"(?:take me|go|scroll) (?:back )?to (?:the )?bottom of (?:this |the )?page|(?:(?:is )?page (?:ke|mein) )?(?:(?:sabse|ekdum|bilkul) <down>|bottom)(?: pe| par)? (?:le )?jao"#, .scroll("bottom"))
        add(#"(?:turn (?:the )?(?:volume|sound) down|lower (?:the )?(?:volume|sound)) (?:a little|a bit)"#, .volume("down"))
        add(#"(?:turn (?:the )?(?:volume|sound) up|raise (?:the )?(?:volume|sound)) (?:a little|a bit)"#, .volume("up"))
        // A volume noun plus a direction and verb, distinct from page navigation.
        add(#"<vol> <bit><down> (?:karo|kar do|kar dena|kar dijiye)"#, .volume("down"))
        add(#"<vol> <bit><up> (?:karo|kar do|kar dena|kar dijiye)"#, .volume("up"))
        add(#"mute (?:my |the )?speakers|<vol> ekdum band<kar>"#, .volume("mute"))
        // Match playback navigation before the generic media search.
        add(#"(?:agla|next|dusra|doosra) <song> play<kar>"#, .music("next"))
        add(#"(?:pichh?la|pehle wala|previous) <song> play<kar>"#, .music("previous"))
        add(#"skip (?:ahead )?to (?:the )?next <song>"#, .music("next"))
        add("(?:sabse|ekdum|bilkul)\\s+<down>(?:\\s+scroll)?<kar>|(?:scroll|go)\\s+to\\s+(?:the\\s+)?(?:bottom|end)|(?:page|scroll)\\s+(?:all the way|to the)\\s+(?:down|bottom)", .scroll("bottom"))
        add("(?:sabse|ekdum|bilkul)\\s+<up>(?:\\s+scroll)?<kar>|(?:scroll|go)\\s+(?:back\\s+)?to\\s+(?:the\\s+)?(?:top|start)", .scroll("top"))
        add("(?:page\\s+(?:ko\\s+)?)?<bit>(?:<down>\\s+scroll|scroll\\s+<bit><down>|<down>)(?:\\s+(?:more|a bit|(?:just )?a little|further))?<kar>|scroll<kar>|page\\s+down", .scroll("down"))
        add("(?:page\\s+(?:ko\\s+)?)?<bit>(?:<up>\\s+scroll|scroll\\s+<bit><up>|<up>)(?:\\s+(?:more|a bit|(?:just )?a little|further))?<kar>|page\\s+up", .scroll("up"))
        add("<vol>\\s+<bit>(?:up|badha(?:o| ?do| dijiye)|bada(?:o| ?do)|zyada<kar>|jyada<kar>|tez<kar>|increase<kar>|high<kar>)|turn\\s+(?:up\\s+<vol>|<vol>\\s+up|it up)|increase\\s+<vol>|(?:a bit\\s+)?louder|raise\\s+<vol>", .volume("up"))
        add("<vol>\\s+<bit>(?:down|kam<kar>|dheer[ae]<kar>|dheemi?<kar>|ghata(?:o| ?do| dijiye)|decrease<kar>|low<kar>|lower)|turn\\s+(?:down\\s+<vol>|<vol>\\s+down|it down)|(?:decrease|lower|reduce)\\s+<vol>|(?:a bit\\s+)?quieter", .volume("down"))
        add("(?:un ?mute<kar>|unmute\\s+<vol>|<vol>\\s+(?:on|chalu|chaalu|unmute)<kar>)", .volume("unmute"))
        add("(?:mute<kar>|mute\\s+<vol>|<vol>\\s+(?:off|band|mute)<kar>)", .volume("mute"))
        add("(?:pause<kar>|pause\\s+<song>|(?:stop|band karo)\\s+<song>|<song>\\s+(?:ko\\s+)?(?:pause<kar>|rok(?:o| ?do)|roko|stop<kar>|band<kar>|bandh<kar>))", .music("pause"))
        add("(?:resume<kar>|(?:resume|continue)\\s+<song>|play\\s+(?:some\\s+)?<song>|play(?:\\s+karo)?|(?:(?:koi|ek|kuch)\\s+(?:achh?a\\s+|accha\\s+)?)?<song>\\s+(?:ko\\s+)?(?:play<kar>|resume<kar>|chala(?:o| ?do)|baja(?:o| ?do)|laga(?:o| ?do)|suna(?:o| ?do)|chalu<kar>))", .music("play"))
        add("(?:play\\s+)?(?:the\\s+)?next(?:\\s+<song>)?<kar>|skip(?:\\s+(?:this|<song>))?<kar>|(?:agla|dusra|doosra|next wala)\\s+<song>(?:\\s+(?:chala|laga|baja|suna)(?:o| ?do))?|(?:<song>\\s+)(?:change<kar>|badl(?:o| ?do)|badal(?:o| ?do))", .music("next"))
        add("(?:play\\s+)?(?:the\\s+)?previous(?:\\s+<song>)?<kar>|(?:pichh?la|pehle wala)\\s+<song>(?:\\s+(?:chala|laga|baja|suna)(?:o| ?do))?", .music("previous"))
        return all
    }()
    /// Did the person name this app, even if the recogniser bent the name a little ("whaspp", "what's app")?
    static func mentions(_ s: String, _ app: String) -> Bool {
        func bare(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let said = bare(s); var heard = said // single words, and two or three run together: "what's app" is one name
        for n in [2, 3] where said.count >= n { for i in 0...(said.count - n) { heard.append(said[i..<(i + n)].joined()) } }
        let plain: Set<String> = ["google", "microsoft", "apple", "adobe", "app", "the", "for", "desktop", "beta", "studio", "code", "pro"]
        var names = bare(app); names.append(names.joined()); names = names.filter { !plain.contains($0) && $0.count > 2 }
        for n in names { for h in heard {
            if h == n { return true }; guard n.count > 4, h.count > 3, abs(h.count - n.count) < 3 else { continue }
            if far(h, n) <= (n.count > 6 ? 2 : 1) { return true }
        } }
        return false
    }
    static func far(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b); var d = Array(0...b.count)
        for i in 1...max(1, a.count) { var p = d[0]; d[0] = i; for j in 1...max(1, b.count) { let t = d[j]; d[j] = min(d[j] + 1, d[j - 1] + 1, p + (a[i - 1] == b[j - 1] ? 0 : 1)); p = t } }
        return d[b.count]
    }

}

/// Hindi reaches the voice in Devanagari, because that is what it pronounces properly, and reaches the screen
/// the way people type it: "खोल दिया" becomes "khol diya". One word in, one word out.
enum Roman {
    private static let known = ["में": "mein", "नहीं": "nahi", "यह": "yeh", "वह": "woh", "वो": "woh", "क्यों": "kyun", "मम्मी": "mummy", "गाँव": "gaon", "काइरो": "Kairo", "काईरो": "Kairo", "कैरो": "Kairo", "ऑफिस": "office", "ऑफ़िस": "office", "फोन": "phone", "फ़ोन": "phone", "मैसेज": "message", "मीटिंग": "meeting", "वीडियो": "video", "विंडो": "window", "स्क्रीन": "screen", "ऐप": "app", "टाइमर": "timer", "मिनट": "minute", "सेकंड": "second", "बैटरी": "battery", "वॉल्यूम": "volume", "म्यूज़िक": "music", "म्यूजिक": "music", "कंप्यूटर": "computer", "डॉक्टर": "doctor", "परसेंट": "percent", "डिग्री": "degree", "सर": "sir", "ओके": "okay", "फ़ाइल": "file", "फाइल": "file", "ईमेल": "email", "नोट": "note", "व्हाट्सएप": "WhatsApp", "व्हाट्सऐप": "WhatsApp"]
    private static let sounds = ["c": "ch", "ch": "chh", "ś": "sh", "ṣ": "sh", "ṭ": "t", "ṭh": "th", "ḍ": "d", "ḍh": "dh", "ṛ": "d", "ṛh": "dh", "ṇ": "n", "ñ": "n", "ṅ": "n", "ṁ": "n", "ṃ": "n", "m\u{310}": "n", "ḵẖ": "kh", "ġ": "g", "ḥ": "h", "ḷ": "l"]
    private static let vowels: Set<String> = ["a", "ā", "i", "ī", "u", "ū", "e", "ē", "ĕ", "o", "ō", "ŏ", "ai", "au", "r\u{325}"]

    /// Hindi has no capitals, so with `opening` given sentences get theirs here; true when the text itself starts one.
    static func from(_ s: String, opening: Bool? = nil) -> String {
        guard s.has("\\p{Devanagari}", []) else { return s }
        var out = "", word = "", first = opening ?? false
        func ended() { first = opening != nil }
        func flush() { if !word.isEmpty { let w = known[word] ?? spell(word); out += first ? w.prefix(1).uppercased() + w.dropFirst() : w; word = ""; first = false } }
        for c in s {
            if c == "।" || c == "॥" { flush(); out += "."; ended() } else if c.unicodeScalars.contains(where: { (0x900...0x97F).contains($0.value) }) { word.append(c) } else { flush(); out.append(c); if ".!?…".contains(c) { ended() } else if c.isLetter || c.isNumber { first = false } }
        }
        flush(); return out
    }

    private static func spell(_ w: String) -> String {
        let raw = (w.applyingTransform(StringTransform("Devanagari-Latin"), reverse: false) ?? w).lowercased().map(String.init); var u: [String] = [], i = 0
        while i < raw.count {
            let c = raw[i], n = i + 1 < raw.count ? raw[i + 1] : ""
            if c == "'" { if let l = u.last, vowels.contains(l) { u.append("'") }; i += 1; continue }
            if "kgcjṭḍtdpbṛ".contains(c) && n == "h" || c == "ḵ" && n == "ẖ" || c == "a" && (n == "i" || n == "u") { u.append(c + n); i += 2 } else { u.append(c); i += 1 }
        }
        func vowel(_ k: Int) -> Bool { u.indices.contains(k) && vowels.contains(u[k]) }
        func solid(_ k: Int) -> Bool { u.indices.contains(k) && !vowels.contains(u[k]) && u[k] != "'" }
        // a written "a" that nobody says: at the end of a word, and between two spoken syllables
        if u.last == "a", u.filter({ vowels.contains($0) }).count > 1, solid(u.count - 2), !(solid(u.count - 3) && ["r", "y", "v"].contains(u[u.count - 2])) { u.removeLast() }
        for k in stride(from: u.count - 3, to: 1, by: -1) where k < u.count && u[k] == "a" && solid(k - 1) && vowel(k - 2) && solid(k + 1) && u[k + 1] != "h" && vowel(k + 2) { u.remove(at: k) }
        let one = u.filter { vowels.contains($0) }.count == 1; var o = ""
        for (k, x) in u.enumerated() {
            switch x {
            case "'": if k > 0, u.indices.contains(k + 1), ["ē", "e"].contains(u[k + 1]), ["i", "a", "ā"].contains(u[k - 1]) { o += "y" }
            case "ā": o += k == 0 || one && solid(k + 1) ? "aa" : "a"
            case "ī": o += solid(k + 1) ? "ee" : "i"
            case "ū": o += solid(k + 1) ? "oo" : "u"
            case "ē", "ĕ": o += "e"
            case "ō", "ŏ": o += "o"
            case "r\u{325}": o += "ri"
            case "v": o += k == 0 && ["a", "ā"].contains(u.indices.contains(1) ? u[1] : "") ? "w" : "v"
            case "j" where u.indices.contains(k + 1) && u[k + 1] == "ñ": o += "g"
            case "ñ" where k > 0 && u[k - 1] == "j": o += "y"
            default: o += sounds[x] ?? x
            }
        }
        return o.folding(options: .diacriticInsensitive, locale: nil)
    }
}
