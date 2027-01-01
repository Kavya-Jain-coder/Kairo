import Foundation

/// A closed vocabulary for a single local task. The plan cannot contain
/// arbitrary tool names, prompts, URLs or executable code.
enum WorkflowPlan: Equatable {
    case steps([Step])
    case refused(String)

    enum Step: Equatable {
        case workspace(String), app(String), volume(Int), mute(Bool), timer(Int)
        // nil = list only, zero = select on screen, positive = requested row.
        case files(SearchIntent.Folder, FileQuery, finder: Int?)

        var title: String {
            switch self {
            case .workspace(let name): return "Resume “\(name)”"
            case .app(let name): return "Open \(name)"
            case .volume(let n): return "Volume \(n)%"
            case .mute(let on): return on ? "Mute audio" : "Unmute audio"
            case .timer(let n): return "Start a \(n)-minute timer"
            case .files(let folder, _, let pick):
                let location = folder.roots.joined(separator: ", ")
                if let pick { return "Search \(location) → Finder" + (pick > 0 ? " · result \(pick)" : "") }
                return "Search \(location)"
            }
        }

        var detail: String {
            switch self {
            case .workspace: return "Choose the items in a separate review."
            case .app: return "Exact installed app only."
            case .files(_, let query, let reveal):
                return query.summary + (reveal == nil ? " · Review matches" : " · Choose a file before revealing it")
            case .volume(let n): return n > 0 ? "Changes the current output and unmutes it." : "Changes the current output."
            case .mute: return "Changes the current audio output."
            case .timer: return "Runs once, after the preceding steps."
            }
        }
    }

    static let help = "I couldn’t verify every step. Nothing ran. Try “Open Notes, then volume 25, then timer 15 min”."
    private static let join = #"(?:\s*[,;，]+\s*(?:(?:and then|then|and|aur phir|aur|phir|fir|और फिर|और|फिर)\s+)?|\s+(?:and then|then|and|aur uske baad|uske baad|aur phir|aur|phir|fir|और उसके बाद|उसके बाद|और फिर|और|फिर)\s+)"#
    private static let hint = #"\b(?:open|launch|kholo|खोलो|workspace|वर्कस्पेस|downloads|documents|desktop|finder|डाउनलोड|डेस्कटॉप|डॉक्यूमेंट्स|timer|टाइमर|volume|वॉल्यूम|mute|unmute|म्यूट)\b"#
    private static let unsafe = #"\b(?:or|instead|actually|cancel|stop|except|unless|if|without|skip|delete|send|type|paste|message|click|remove|replace|forget|approve|permission|maybe|या|बिना|रद्द|भेजो|हटाओ|bhejo|hatao|ya|bina)\b"#

    /// Only claim compound local requests. A literal draft or memory is a
    /// single payload even when words inside it look like separate steps.
    static func read(_ raw: String, attached: Bool) -> Self? {
        let explicit = #"^(?:plan|योजना)\s*:"#
        guard raw.has(hint) || raw.has(#"(?:plan|योजना)\s*:"#) else { return nil }
        let body = CommandInput.body(raw).swap(#"[.!।]$"#, "").swap(#"\p{Zs}+"#, " ")
        let marked = body.has(explicit)
        // Recognition can omit the pause between these two complete clauses.
        // Only insert a boundary for a known workspace verb and folder prefix.
        let boundary = #"(workspace kholo|वर्कस्पेस खोलो) (?=(?:downloads|documents|desktop|डाउनलोड|डेस्कटॉप|डॉक्यूमेंट्स) (?:mein|me|में) )"#
        let line = body.swap(explicit + #"\s*"#, "", [.caseInsensitive])
            .swap(boundary, "$1, ", [.caseInsensitive])
        if !marked {
            guard !line.has(#"^(?:type|write|dictate|remember|save|message|text|send|whats ?app|remind|explain|why|what|how|tell me|run routine|लिखो|याद रखो)\b"#),
                  !line.has(#"^(?:open|launch) [^,;]+, (?:please|pls)$"#), line.has(join) else { return nil }
        }
        guard raw.utf8.count <= 1200 else { return .refused(help) }
        let parts = line.swap(join, "\n", [.caseInsensitive]).components(separatedBy: "\n")
        if !marked {
            guard parts.count >= 2, let first = parts.first, first.has(hint),
                  parts.dropFirst().contains(where: { $0.has(hint) }) || first.has(#"^(?:open|launch|resume|restore|volume|mute|unmute|timer)\b"#)
            else { return nil }
        }
        guard !attached else { return .refused("Remove attachments before planning a task. Nothing was sent.") }
        guard !raw.has(#"[\p{C}\p{Zl}\p{Zp}?？]"#),
              !Speech.refusalBeforeWake(raw), !Speech.blocksActions(raw), !line.has(unsafe),
              (2...8).contains(parts.count) else { return .refused(help) }
        var steps: [Step] = []
        for part in parts {
            if let previous = steps.last, case .files(let folder, let query, nil) = previous,
               let number = referencedFile(part) {
                steps[steps.count - 1] = .files(folder, query, finder: number)
            } else if let next = step(part) {
                steps.append(next)
            } else { return .refused(help) }
        }
        guard valid(steps) else { return .refused(help) }
        return .steps(steps)
    }

    static func valid(_ steps: [Step]) -> Bool {
        var timers = 0
        for step in steps {
            if case .timer = step { timers += 1 }
        }
        return (1...6).contains(steps.count) && timers <= 1
    }

    private static func referencedFile(_ part: String) -> Int? {
        if part.has(#"^(?:show (?:it|the file) in finder|finder mein dikhao|फाइंडर में दिखाओ)$"#) { return 0 }
        if case .reveal(let n)? = SearchIntent.parse(part) { return n }
        return nil
    }

    static func step(_ text: String) -> Step? {
        let s = CommandInput.stripCourtesy(text.trimmed).swap(#"[.!।]$"#, "").swap(#"\p{Zs}+"#, " ")
        guard !s.isEmpty, text.utf8.count <= 360, !text.has(#"[\p{C}?？]"#),
              !s.has(join), !s.has(unsafe), !Speech.blocksActions(s) else { return nil }
        if let workspace = WorkspaceIntent.parse(s) {
            if case .resume(let name) = workspace { return .workspace(name) }
            return nil
        }
        if let command = device(s) { return command }
        if let search = finder(s) { return search }
        if case .files(let folder, let query)? = SearchIntent.parse(s) {
            return .files(folder, query, finder: nil)
        }
        return nil
    }

    private static func device(_ s: String) -> Step? {
        let lower = s.lowercased().map { c -> String in
            if c.isWholeNumber, let n = c.wholeNumberValue, n < 10 { return String(n) }
            return String(c)
        }.joined()
        if lower.has(#"^(?:mute(?: audio| sound)?|mute karo|म्यूट करो)$"#) { return .mute(true) }
        if lower.has(#"^(?:unmute(?: audio| sound)?|unmute karo|अनम्यूट करो)$"#) { return .mute(false) }
        if let part = lower.split(whereSeparator: { !$0.isNumber }).first, let n = Int(part) {
            if lower.has(#"^(?:set (?:the )?)?(?:volume|वॉल्यूम) (?:to )?[0-9]{1,3}(?:%| percent)?(?: karo| कर दो| करो)?$"#), n <= 100 { return .volume(n) }
            if (1...180).contains(n), lower.has(#"^(?:(?:start|set) (?:a |the )?)?(?:(?:timer (?:for )?)?[0-9]{1,3}[- ](?:min|minutes?|मिनट)(?: (?:ka |का )?(?:timer|टाइमर)(?: lagao| लगाओ| लगा दो| shuru karo)?)?)$"#),
               lower.has(#"\b(?:timer|टाइमर)\b"#) { return .timer(n) }
        }
        let app = s.has(#"^(?:open|launch) "#)
            ? s.swap(#"^(?:open|launch) "#, "", [.caseInsensitive])
            : s.swap(#" (?:kholo|खोलो)$"#, "", [.caseInsensitive])
        guard app != s, app.has(#"^[\p{L}\p{N}][\p{L}\p{M}\p{N} .+'-]{0,59}$"#),
              !app.has(#"\b(?:workspace|timer|volume|http|https|www)\b"#) else { return nil }
        return .app(app)
    }

    // “Latest brief” means a filename containing brief, ordered by actual
    // modification time. Keep alternatives visible for a spoken correction.
    private static func finder(_ text: String) -> Step? {
        let pattern = #"^(?:show|reveal) (?:me )?(?:the )?(?:latest|newest) (.+) (?:in|from) (downloads|documents|desktop) in finder$"#
        let mixed = #"^(downloads|documents|desktop|डाउनलोड|डेस्कटॉप|डॉक्यूमेंट्स) (?:mein|me|में) (?:latest|newest|sabse nayi|सबसे नई|सबसे नया) (.+) (?:finder mein|finder me|फाइंडर में|फ़ाइंडर में) (?:dikhao|दिखाओ)$"#
        let pair: [String]
        if text.has(pattern) {
            pair = text.swap(pattern, "$2\n$1", [.caseInsensitive]).components(separatedBy: "\n")
        } else if text.has(mixed) {
            pair = text.swap(mixed, "$1\n$2", [.caseInsensitive]).components(separatedBy: "\n")
        } else { return nil }
        guard pair.count == 2, pair[1].has(#"^[\p{L}\p{N}][\p{L}\p{M}\p{N} ._-]{0,59}$"#) else { return nil }
        let folder: SearchIntent.Folder
        switch pair[0].lowercased() {
        case "downloads", "डाउनलोड": folder = .downloads
        case "documents", "डॉक्यूमेंट्स": folder = .documents
        case "desktop", "डेस्कटॉप": folder = .desktop
        default: return nil
        }
        let query: FileQuery
        if let ext = SearchIntent.fileExtension(pair[1].lowercased()) {
            query = FileQuery(type: ext, order: .newest, limit: 3)
        } else { query = FileQuery(newestContaining: pair[1]) }
        return .files(folder, query, finder: 0)
    }
}
