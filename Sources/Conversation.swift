import Foundation

/// Only these fixed preferences can travel with a new request. Neither the user's
/// chat history nor saved notes are copied between services.
enum ReplyLanguage: String, Codable, CaseIterable {
    case auto, english, hindi, hinglish

    func usesHindi(_ text: String, previous: Bool) -> Bool {
        switch self {
        case .english: return false
        case .hindi, .hinglish: return true
        case .auto:
            if Speech.isHindi(text) { return true }
            return previous && Speech.bare(text).lowercased().has(#"^(?:continue|more|next|again|and then)$"#)
        }
    }

    func guidance(brief: Bool) -> String {
        var lines: [String] = []
        if self != .auto {
            let name = self == .english ? "English" : self == .hindi ? "Hindi" : "conversational Hinglish"
            lines.append("Default reply language is \(name) unless the user requests another language. In <say>, write Hindi words in Devanagari and English words in Latin script. Preserve dictated text and names.")
        }
        if brief { lines.append("Keep the answer to one or two sentences unless more detail is requested or needed for safety.") }
        return lines.joined(separator: "\n")
    }
}

extension ReferenceIntent {
    /// Used only after matching a whole language-change request.
    static func language(in text: String) -> ReplyLanguage? {
        if text.has(#"\b(?:english|अंग्रेजी|अंग्रेज़ी)\b"#) { return .english }
        if text.has(#"\b(?:hinglish|हिंग्लिश)\b"#) { return .hinglish }
        if text.has(#"\b(?:hindi|हिंदी|हिन्दी)\b"#) { return .hindi }
        return nil
    }
}

/// One completed answer. Replay never re-executes the original request, reads
/// screen-only content, extends the deadline or copies text to a provider.
struct LastAnswer {
    enum Source { case instant, local, selected }
    static let replayLimit = 4096
    let source: Source
    let at: TimeInterval
    private let speech: String?

    init(_ source: Source, at: TimeInterval, spoken: String) {
        self.source = source
        self.at = at
        let text = spoken.trimmed
        speech = text.isEmpty || text.utf8.count > Self.replayLimit ? nil : text
    }

    enum Response: Equatable {
        case replay(String), followUp(Source), unavailable
    }

    func response(to intent: ReferenceIntent, now: TimeInterval) -> Response {
        guard (0...120).contains(now - at) else { return .unavailable }
        switch intent {
        case .repeatAnswer: return speech.map(Response.replay) ?? .unavailable
        case .rephrase, .continueExplanation, .anotherExample: return source == .instant ? .unavailable : .followUp(source)
        case .closeApp: return .unavailable
        }
    }
}

/// Any switch to another app invalidates the reference, even if the user
/// switches back while an approval card is visible.
struct AppReference {
    let pid: Int32
    let bundle: String
    let revision: UInt64
    let opened: TimeInterval

    func matches(pid: Int32, bundle: String?, revision: UInt64, now: TimeInterval) -> Bool {
        self.pid > 0 && self.pid == pid && !self.bundle.isEmpty && self.bundle == bundle &&
            self.bundle != "com.apple.finder" && self.revision == revision && (0...60).contains(now - opened)
    }
}
