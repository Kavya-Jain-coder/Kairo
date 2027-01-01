import Foundation

/// A literal is data for exactly one reviewed operation. It is never passed
/// through the command parser, a model, saved memory or the shortcut handler.
enum DictationIntent: Equatable, Sendable {
    case type(String)
    case message(to: String, body: String, app: String?)
    case cancelled, clarify, attachment

    var requiresReview: Bool {
        switch self {
        case .message, .type: return true
        default: return false
        }
    }

    // Capture a bounded addressee before an explicit body separator. The rest
    // of the sentence retains its original spelling, punctuation and language.
    private static let recipient = #"([\p{L}\p{M}\p{N}.'’+ -]{1,80}?)"#
    private static let separator = #"(?:(?:\s*,)?\s+(?:saying that|saying|that|reading)\b[,:]?\s+|\s*:\s*)"#
    private static let whatsapp = #"(?:whats[\p{Zs}]*app|व्हाट्सऐप|व्हाट्सएप)"#
    private static let directWhatsApp = try! NSRegularExpression(
        pattern: #"^\#(whatsapp)\s+\#(recipient)\#(separator)(.+)$"#, options: .caseInsensitive)
    private static let channel = #"(whatsapp|messages|telegram|slack|व्हाट्सऐप|व्हाट्सएप)"#
    private static let patterns: [NSRegularExpression] = [
        #"^send\s+\#(recipient)\s+(?:a\s+)?(\#(whatsapp))\#(separator)(.+)$"#,
        #"^\#(recipient)\s+(?:ko|को)\s+(\#(whatsapp))\s+(?:pe|par|पर)\s+(?:bhejo|bhej do|भेजो|भेज दो)\s+(?:ki|कि)\b[,:]?\s+(.+)$"#,
        #"^(?:message|text)\s+\#(recipient)(?:\s+on\s+\#(channel))?\#(separator)(.+)$"#,
        #"^send\s+(?:a\s+)?(?:message|text)\s+to\s+\#(recipient)(?:\s+on\s+\#(channel))?\#(separator)(.+)$"#,
        #"^send\s+\#(recipient)\s+(?:a\s+)?(?:message|text)(?:\s+on\s+\#(channel))?\#(separator)(.+)$"#,
        #"^\#(recipient)\s+(?:ko|को)\s+(?:\#(channel)\s+(?:pe|par|पर)\s+)?(?:message|msg|text|मैसेज|संदेश)\s+(?:bhejo|bhej do|kar do|karo|भेजो|भेज दो|कर दो|करो)\s+(?:ki|कि)\b[,:]?\s+(.+)$"#
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    private static let typing = try! NSRegularExpression(
        pattern: #"^(?:(?:type karo|type kar do|likho|likh do|टाइप करो|टाइप कर दो|लिखो|लिख दो)(?:\s+(?:ki|कि))?|type(?: the (?:exact )?(?:words?|text|phrase|sentence)| exactly)?|dictate)(?:\s*:\s*|\s+)(.+)$"#,
        options: .caseInsensitive)

    private static func validTarget(_ name: String) -> Bool {
        guard !Speech.blocksActions(name), name.has(#"^[\p{L}\p{N}+][\p{L}\p{M}\p{N}.'’+ -]*$"#),
              name.split(separator: " ").count <= 5 else { return false }
        return !name.has(#"\b(?:and|or|then|aur|ya|phir|fir|और|या|फिर|on|via|using|to|ko|को|me|him|her|them|everyone|all|this|that|it|send|message|text|saying|type|cancel|stop|instead|actually|how|if|maybe|wait|please|kya|क्या|kaise|कैसे|kairo|bhejo|भेजो|न|ना|na)\b"#)
    }

    private static func content(_ raw: String) -> String? {
        var body = raw.trimmed
        // An outer pair is a delimiter. An unfinished quote or an instruction
        // after the closing quote must never silently widen the operation.
        let pairs: [Character: Character] = ["\"": "\"", "“": "”", "‘": "’"]
        if let first = body.first, let closing = pairs[first] {
            if body.last == "." || body.last == "।" { body.removeLast() }
            guard body.count >= 2, body.last == closing else { return nil }
            body = String(body.dropFirst().dropLast()).trimmed
            if body.contains(closing) && closing != "’" { return nil }
        } else {
            // Normalize only for the safety checks. Insert the original body.
            let words = body.swap(#"[\s,;:!?।.]+"#, " ").trimmed
            if words.has(#"\b(?:actually|instead|nevermind|never mind|cancel|scratch that|rehne do|rahne do|रहने दो|रद्द करो|रुको)\b"#)
                || words.has(#"\b(?:do not|don['’]?t|never|not) (?:send|type|text|message|post|share|press)\b|\b(?:mat|na|nahi+n?|nhi|नहीं|मत|ना) (?:bhej\w*|likh\w*|भेज\w*|लिख\w*|करो)\b"#)
                || words.has(#"\b(?:then|and|aur|phir|fir|और|फिर) (?:please )?(?:send|delete|post|press|click|type|open|run|search|share|bhej\w*|kholo|भेज\w*|खोलो)\b"#)
                || words.has(#"\b(?:stop|hold on|wait|nothing|रुको|mat karo|nahi+n? karo|nhi karo|मत करो|नहीं करो|don['’]?t|do not)$"#)
                || Speech.isHush(body, includeFarewell: false) { return nil }
        }
        guard !body.isEmpty, body.count <= 4_000, !body.has(#"[\p{Cc}\p{Zl}\p{Zp}\u202A-\u202E\u2066-\u2069]"#) else { return nil }
        return body
    }

    // Only withhold ambiguous channel requests. Never use normalized text
    // as the recipient or message. Plain app launches and help still work.
    static func privateChannel(_ input: String) -> Bool {
        let command = input.precomposedStringWithCompatibilityMapping
            .swap(#"[\p{Cf}]"#, "").swap(#"\s+"#, " ")
        guard command.has(#"\b\#(whatsapp)\b"#) else { return false }
        let bare = Speech.bare(command)
        if bare.has(#"^(?:(?:open|launch|quit|close) (?:the )?\#(whatsapp)(?: app)?|\#(whatsapp)(?: ko)? (?:kholo|khol do|band karo|open karo|खोलो|बंद करो))$"#) { return false }
        if bare.has(#"^(?:how (?:do i|can i|to)|explain how to) (?:send (?:a |an )?(?:message|text|photo|video)|make (?:a )?call) (?:on|using|with) \#(whatsapp)$"#) { return false }
        if command.has(#"\b(?:say|saying|that|reading|send|bhej\w*|भेज\w*|ki|कि|ko|को|message|text|to|on|via)\b|[:;\r\n]"#) { return true }
        return !CommandInput.generalQuestion(command)
    }

    static func parse(_ input: String) -> Self? {
        let hasChannel = input.has(#"\b\#(whatsapp)\b"#)
        guard hasChannel || input.has(#"\b(?:type|dictate|message|msg|text|likho|likh do|मैसेज|संदेश|टाइप|लिखो|लिख दो)\b"#) else { return nil }
        let request = CommandInput.body(input)
        let starts = request.has(#"^(?:type|dictate|message|text|likho|likh do|टाइप|लिखो|लिख दो)\b"#)
        let named = request.has(#"^send\b.{0,100}\b(?:message|text)\b.{0,110}(?:\b(?:saying|that|reading)\b|:)|^.{1,100} (?:ko|को) .{0,42}(?:message|msg|text|मैसेज|संदेश) .{1,30} (?:ki|कि)\b"#)
        let refusal = #"\b(?:don['’]?t|do not|never|not|no|mat|na|nahi+n?|nhi|ना|मत|नहीं)\b"#
        let direct = hasChannel && request.has(#"^(?:\#(whatsapp)\s+.{1,96}(?:\b(?:saying|reading|that)\b|:)|send\b.{0,100}\b\#(whatsapp)\b|.{1,80}\s+(?:ko|को)\s+\#(whatsapp)\s+(?:pe|par|पर)\s+(?:bhej\w*|भेज\w*)\b)"#)
        guard starts || named || direct else {
            if request.has(#"^(?:please |kairo )?\#(refusal)|\b(?:message|msg|text|मैसेज|संदेश)[ ,]+\#(refusal)"#) { return .cancelled }
            // A named message with no body is still private. Never guess its
            // text or send the recipient to a model to fill in the blanks.
            if request.has(#"^send\s+(?:(?:a\s+)?(?:message|text)\s+to\b|(?!(?:a|the)\s+(?:message|text)\b)\#(recipient)\s+(?:a\s+)?(?:message|text)\b)"#)
                || request.has(#"^\#(recipient)\s+(?:ko|को)\s+(?:\#(channel)\s+(?:pe|par|पर)\s+)?(?:message|msg|text|मैसेज|संदेश)\s+(?:bhej\w*|kar\w*|भेज\w*|कर\w*)\b"#) {
                return .clarify
            }
            return nil
        }
        guard input.utf8.count <= 16_384, !input.has(#"[\p{Cc}\p{Zl}\p{Zp}\u202A-\u202E\u2066-\u2069]"#),
              !Speech.refusalBeforeWake(input) else { return .cancelled }
        let range = NSRange(request.startIndex..., in: request)
        if let match = typing.firstMatch(in: request, range: range),
           let r = Range(match.range(at: 1), in: request) {
            let literal = String(request[r])
            guard !literal.has(#"^(?:into|in|and|then|the words?|the text|exactly|karo|kar do|mat karo|मत करो)(?:[.!?:।]*$| (?:notes|safari|chrome)\b)"#),
                  let body = content(literal) else { return .clarify }
            return .type(body)
        }
        if direct, let match = directWhatsApp.firstMatch(in: request, range: range),
           let name = Range(match.range(at: 1), in: request),
           let text = Range(match.range(at: 2), in: request) {
            let to = String(request[name]).trimmed
            guard validTarget(to), let body = content(String(request[text])) else { return .clarify }
            return .message(to: to, body: body, app: "whatsapp")
        }
        for pattern in patterns {
            guard let match = pattern.firstMatch(in: request, range: range),
                  let name = Range(match.range(at: 1), in: request),
                  let text = Range(match.range(at: 3), in: request) else { continue }
            let to = String(request[name]).trimmed
            guard validTarget(to), let body = content(String(request[text])) else { return .clarify }
            let app = Range(match.range(at: 2), in: request).map { String(request[$0]).lowercased() }
            let service = app?.has(#"^\#(whatsapp)$"#) == true ? "whatsapp" : app
            return .message(to: to, body: body, app: service)
        }
        return request.has(refusal) ? .cancelled : .clarify
    }

    /// A named service is a constraint, never a hint to search another app.
    static func matchesApp(_ app: String?, id: String) -> Bool {
        switch app {
        case nil: return true
        case "whatsapp", "व्हाट्सऐप", "व्हाट्सएप": return id.has(#"^(?:net\.whatsapp\.|desktop\.WhatsApp$)"#)
        case "messages": return id == "com.apple.MobileSMS" || id == "com.apple.iChat"
        case "telegram": return id.has(#"^(?:ru\.keepcoder\.Telegram|org\.telegram\.|com\.tdesktop\.)"#)
        case "slack": return id.has(#"^com\.tinyspeck\."#)
        default: return false
        }
    }
}
