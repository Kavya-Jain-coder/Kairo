import Foundation

/// A voice reply can decide one visible operation. It cannot issue a command,
/// extend a grant, or switch an on-screen review to voice approval.
enum PermissionReply: Equatable {
    case allowOnce, deny, pending, stop

    static func evaluate(_ transcript: String, manual: Bool, prompts: [String] = []) -> Self {
        if Speech.isHush(transcript) { return .stop }
        guard let decision = Speech.consent(transcript) else { return .pending }
        if decision == .no { return .deny }
        guard !manual, !prompts.contains(where: { Speech.echoes(transcript, $0) }) else { return .pending }
        return .allowOnce
    }
}

extension Speech {
    enum Consent { case yes, no }

    // Only complete answers qualify. Keep question marks, corrections,
    // internal sentence breaks and quotes significant, even before a wake.
    private static func replyWords(_ transcript: String) -> String? {
        guard transcript.utf8.count <= 256, !transcript.has(#"[\p{Cc}\p{Cf}\p{Zl}\p{Zp}?？]"#) else { return nil }
        let answer = transcript.lowercased().trimmed
            .replacingOccurrences(of: "’", with: "'")
            .swap(#"[.!।]$"#, "")
            .swap(#"[,，]?\s+"#, " ")
        // The command parser removes conversational fillers. Here a prefix
        // such as “no, Kairo” or “maybe” must stay part of the answer.
        return answer.swap(#"^(?:(?:hey|hi|suno|सुनो) )?\#(wakeName) "#, "")
    }

    /// Never derive approval words from the question, contact or draft.
    static func consent(_ s: String, to question: String = "") -> Consent? {
        guard let answer = replyWords(s) else { return nil }
        switch answer {
        case "yes", "yes please", "yes send it", "yes send", "allow once", "confirm",
             "yes go ahead", "yes please go ahead", "yes go ahead please",
             "haan", "han", "haan ji", "haan bhej do", "haan bhejdo", "haan kar do",
             "haan ji kar do", "haan ji kar dijiye", "haan kar dijiye",
             "हाँ", "हां", "हाँ भेज दो", "हां भेज दो", "हाँ कर दो", "हां कर दो",
             "हाँ कर दीजिए", "हां कर दीजिए", "हाँ जी कर दो", "हां जी कर दो",
             "हाँ जी कर दीजिए", "हां जी कर दीजिए":
            return !question.isEmpty && echoes(s, question) ? nil : .yes
        case "no", "no thanks", "no please", "no leave it alone", "leave it alone", "no thank you", "nope", "deny", "cancel", "not now",
             "don't", "don't send", "don't send it", "do not send it", "don't do it", "do not do it",
             "nahi", "nahin", "nhi", "na", "abhi nahi", "abhi nahin", "नहीं", "नही", "ना", "अभी नहीं",
             "करो मत", "मत करो", "करना मत", "मत करना", "karo mat", "mat karo", "karna mat", "mat karna":
            return .no
        default: break
        }
        // Refusal forms vary by script, object and word order. No affirmative
        // is inferred from the remaining words of an unrecognized reply.
        if answer.has(#"^no (?:please )?keep (?:the|this|that|my) (?:draft|message)$"#)
            || answer.has(#"^(?:no )?(?:please )?leave (?:that|this|the|my) (?:draft|message) alone$"#)
            || answer.has(#"^(?:no )?(?:please )?(?:don't|do not) send (?:it|this|that|(?:this|that|the) (?:message|draft))$"#)
            || answer.has(#"^(?:nahi|nahin|nhi|नहीं|नही)(?: (?:abhi|अभी|yaar|यार|इसे|ise|isko))? (?:rehne do|rahne do|रहने दो)$"#)
            || answer.has(#"^(?:(?:nahi|nahin|nhi|नहीं|नही) )?(?:(?:abhi|अभी) )?(?:(?:message|msg|मैसेज|मेसेज|संदेश) )?(?:(?:abhi|अभी) )?(?:(?:mat|मत) (?:bhejo|bhejna|भेजो|भेजना)|(?:bhejo|bhejna|भेजो|भेजना) (?:mat|मत))$"#) {
            return .no
        }
        return nil
    }

    static func echoes(_ s: String, _ question: String) -> Bool {
        func words(_ text: String) -> [Substring] {
            // Compare equivalent spellings only for echo suppression, never to grant access.
            text.lowercased().replacingOccurrences(of: "हां", with: "हाँ")
                .swap(#"[^\p{L}\p{M}\p{N}]+"#, " ")
                .replacingOccurrences(of: "हाँ जी कर दीजिए", with: "haan ji kar dijiye")
                .split(separator: " ")
        }
        let heard = words(replyWords(s) ?? s)
        let prompt = words(question)
        return !heard.isEmpty && prompt.suffix(heard.count).elementsEqual(heard)
    }
}
