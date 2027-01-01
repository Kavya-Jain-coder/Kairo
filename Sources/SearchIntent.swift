import Foundation

/// Resolve the destination before an instant action, routine or model can see a
/// search. An unparseable private request must not become a web query.
enum SearchIntent: Equatable {
    enum Folder: String, Sendable {
        case downloads = "Downloads", documents = "Documents", desktop = "Desktop", finder = "Finder"

        var roots: [String] {
            self == .finder ? [Folder.downloads.rawValue, Folder.documents.rawValue, Folder.desktop.rawValue] : [rawValue]
        }

        fileprivate static func named(_ token: String) -> Folder? {
            switch token.lowercased() {
            case "downloads", "डाउनलोड", "डाउनलोड्स": return .downloads
            case "desktop", "डेस्कटॉप": return .desktop
            case "documents", "डॉक्यूमेंट्स", "डॉक्युमेंट्स": return .documents
            case "finder", "फाइंडर", "फ़ाइंडर": return .finder
            default: return nil
            }
        }
    }

    case files(Folder, FileQuery)
    case reveal(Int), copyPath(Int?), resultHelp
    case web(String, String)
    case reviewGoogle(String)
    case clarify, unsupported, filters, blocked, attachment
    case playback, externalPlayer

    // Whole product names can contain a search verb. Only an exact launch
    // request is exempt. "Find my photos" still goes through search policy.
    static func exactApp(_ name: String) -> Bool {
        ["find my", "google photos", "google translate"].contains(name.lowercased())
    }
    static func namedLaunch(_ words: String) -> Bool {
        guard words.has(#"\b(?:find my|google (?:photos|translate))\b"#),
              let app = Speech.opens(words) else { return false }
        return exactApp(app)
    }

    /// A local filename may itself contain words such as “type” or “routine”.
    /// Only routes that could send a query need the additional privacy check.
    var keepsQueryLocal: Bool {
        switch self {
        case .reviewGoogle, .web: return false
        case .files, .reveal, .copyPath, .resultHelp, .attachment, .unsupported, .filters, .blocked, .clarify, .playback, .externalPlayer: return true
        }
    }

    var instant: Speech.Quick? {
        if case let .web(site, query) = self { return .find(site, query) }
        return nil
    }

    private static let seeking = #"\b(?:search(?:ing)?|sarch|serch|find|locate|hunt for|look\s+(?:up|for|in|through)|google|d(?:hu+|ho+)ndh?\w*|khoj\w*|ढ[ूु][ँं]ढ\w*|खोज\w*|सर्च|गूगल)\b"#
    private static let personal = #"\b(?:downloads?|desktop|documents?|finder|trash|screenshots?|recent files|spotlight|folders?|files?|pdfs?|photos?|pictures?|icloud|macbook|dropbox|onedrive|(?:my|this|on) mac|local(?:ly)?|inbox|mails?|mailbox|e-?mails?|calendar|contacts?|messages?|whatsapp|chats?|notes?|reminders?|clipboard|passwords?|keychain|private|confidential|gmail|history|drive|मेरे|मेरी|मेरा|डाउनलोड(?:्स)?|डेस्कटॉप|डॉक्युमेंट्स|डॉक्यूमेंट्स|फ़?ाइंडर|फ़?ाइल\w*|फ़?ोल्डर|मेल|ईमेल|इनबॉक्स|नोट्स|कैलेंडर|संदेश|फोटो|पासवर्ड)\b|(?:~|/Users|/Volumes|/private)/"#
    private static let webSite = #"\b(?:google|youtube|you tube|गूगल|यूट्यूब|bing|online|internet|web)\b"#
    private static let compound = #"\b(?:then|and|phir|fir|aur|फिर|और)\s+(?:open|close|copy|read|delete|type|send|click|play|search|find|show|upload|share|run|kholo|bhej\w*|खोलो|भेजो)\b|[;\r\n]"#

    private static let mediaRequest = #"\b(?:play|baja(?:o| ?do)|chala(?:o| ?do| dijiye)|suna(?:o| ?do)|videos? dikhao|चलाओ|बजाओ|बजा दो|चला दो|सुनाओ)\b|\b(?:songs?|videos?|recordings?|gaana|gana|playlist|music|voice memos?|youtube|you tube) .{0,90}\b(?:lagao|laga do|sunn[ai] hai|dekhn[ai] hai|chalu karo|dikhao)\b"#
    private static let otherPlayer = #"\b(?:spotify|apple music|amazon music|deezer|tidal|soundcloud|youtube music|netflix|gaana app|jiosaavn|wynk|vlc|स्पॉटिफाई)\b"#
    private static let privateMedia = #"\b(?:my|mine|our|mera|meri|mere|apna|apni|apne|recordings?|voice memos?|voice notes?|meetings?|voicemails?|रिकॉर्डिंग)\b|\.(?:m4a|mp3|mov|wav|mp4|aac|flac)\b"#

    private static func playback(_ raw: String, words: String) -> Self? {
        if CommandInput.generalQuestion(words), !raw.has(privateMedia), !raw.has(personal) { return nil }
        if Speech.blocksActions(raw) || Speech.refusalBeforeWake(raw) || raw.has(#"\bna (?:play|chala\w*|baja\w*)\b"#) { return .blocked }
        if raw.has(otherPlayer) { return .externalPlayer }
        if raw.has(personal) || raw.has(privateMedia) { return .playback }
        if case .music? = Speech.deviceQuick(raw) { return nil }
        guard raw.utf8.count <= 768, !raw.has(compound), words.count <= 140,
              !raw.has(#"[\p{Cc}\p{Cf}/\\]"#),
              case let .find("youtubePlay", query)? = Speech.hunt(Speech.plain(words)),
              !query.has(webSite), !query.has(#"\b(?:on|par|pe|from|via|using) \w+$"#) else { return .playback }
        return .web("youtubePlay", query)
    }

    static func parse(_ input: String) -> Self? {
        if let request = resultRequest(input) { return request }
        let raw = input.precomposedStringWithCompatibilityMapping.swap(#"[\u200B\uFEFF]"#, "")
        let hasSearch = raw.has(seeking)
        let media = raw.has(mediaRequest)
        let location = raw.has(#"\b(?:where(?: is| are|’s|'s) my|show me my|कहाँ|kahan)\b|^(?:in|on) (?:my )?(?:downloads|documents|desktop|finder)\b"#)
        // A request to list files may omit an explicit search verb. Hold it on
        // device even if the folder, format or requested limits are unclear.
        let listing = raw.has(#"\b(?:show|list|get me|dikhao|dikha do|दिखाओ|दिखा दो|दिखाइए|latest|newest|oldest|most recent|सबसे|sabse)\b"#)
            && raw.has(#"\b(?:downloads?|documents?|desktop|finder|files?|folders?|pdfs?|p d f|csvs?|zips?|txts?|docxs?|xlsxs?|pptxs?|पीडीएफ़?|पी डी एफ़?|फ़?ाइल\w*|डाउनलोड(?:्स)?|डेस्कटॉप|डॉक्यूमेंट्स|डॉक्युमेंट्स|फ़?ाइंडर)\b"#)
        guard hasSearch || media || location || listing else { return nil }
        let sensitive = listing || raw.has(personal)
        let words = Speech.bare(raw).swap(#"\s+"#, " ")
        if media && !hasSearch { return playback(raw, words: words) }
        if media && (raw.has(privateMedia) || raw.has(otherPlayer)) { return .clarify }
        guard hasSearch || sensitive else { return nil }
        if namedLaunch(words) { return nil }
        // Keep app names, educational questions and arithmetic out of search.
        let product = #"google(?: chrome| maps| drive| meet| docs| sheets| calendar)?"#
        if words.has(#"^(?:(?:open|launch|close|quit) \#(product)|\#(product) (?:kholo|khol do|band karo|open karo))$"#) { return nil }
        if !sensitive {
            if words.has(#"^(?:what|why|how|explain|tell me about|describe)\b"#) { return nil }
            if words.has(#"^(?:write|implement|debug|explain) (?:a |an )?(?:function|algorithm|program|code)\b"#) { return nil }
            if words.has(#"^find (?:the )?(?:derivative|integral|sum|product|roots|value|area|limit|mean|median)\b"#) { return nil }
        }
        if let query = troubleshootingQuery(raw) { return .reviewGoogle(query) }
        guard !Speech.blocksActions(raw), !raw.has(#"\bna (?:search|dhund|khoj|dikha\w*)\b"#) else { return .blocked }
        guard raw.utf8.count <= 768, !raw.has(compound), !raw.has(#"[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]"#) else { return .clarify }
        if sensitive {
            guard !raw.has(webSite), let result = fileRequest(words) else { return .unsupported }
            return result
        }
        guard raw.has(webSite), !raw.has(#"\b(?:my|our|mera|meri|mere|apna|apni|apne)\b"#),
              !raw.has(#"\p{Devanagari}"#), words.count <= 140,
              case let .find(site, query)? = Speech.hunt(Speech.plain(words)),
              site != "youtubePlay", !query.has(webSite) else { return .clarify }
        return .web(site, query)
    }

    // A negative inside a named troubleshooting query is not permission
    // to run an action. Show the exact public query for one-time review.
    private static func troubleshootingQuery(_ raw: String) -> String? {
        guard raw.utf8.count <= 380, !Speech.refusalBeforeWake(raw), !raw.has(compound) else { return nil }
        let line = CommandInput.body(raw)
        let prefix = #"^search google for "#
        guard line.has(prefix) else { return nil }
        let query = line.swap(prefix, "", [.caseInsensitive])
        guard query.has(#"^(?:why|how come) [\p{L}\p{M} ’'-]{3,120}[.?!]?$"#),
              query.has(#"\b(?:not|isn['’]?t|doesn['’]?t|won['’]?t|can['’]?t|cannot)\b"#),
              !query.has(webSite),
              !query.has(#"\b(?:don['’]?t|do not|never|cancel|stop|instead|actually|search|send|share|delete|type|press|click|run|open|upload|mat|nahi|na|मत|नहीं)\b"#) else { return nil }
        // Only the device name is exempt from the private-location filter.
        let subject = query.swap(#"\bmy mac(?:book)?\b"#, "computer", [.caseInsensitive])
        guard !subject.has(personal), !subject.has(#"\b(?:my|our|mine|me|mera|meri|mere)\b"#) else { return nil }
        return query
    }

    private static let forms: [(NSRegularExpression, Int, Int)] = [
        (#"^(?:search|look in|look through|search in) (?:my |the )?(\S+)(?: folder)? for (.+)$"#, 1, 2),
        (#"^(?:find|search for|locate|look for|show(?: me)?|list|get me) (.+?) (?:in|on|under|from) (?:my |the )?(\S+)(?: folder)?$"#, 2, 1),
        (#"^(?:(?:mere|meri|merey|mujhe|मुझे|मेरे|मेरी) )?(\S+) (?:mein|me|mei|में|pe|par|पर|se|से) (.+?) (?:dikhao|dikha do|दिखाओ|दिखा दो|दिखाइए|search (?:karo|kar do|karna)|d(?:hu+|ho+)ndh?(?:o| do)|khojo|खोजो|ढ[ूु][ँं]ढो|सर्च करो)$"#, 1, 2)
    ].map { (try! NSRegularExpression(pattern: $0.0, options: .caseInsensitive), $0.1, $0.2) }

    /// Match a whole type request only. Keep filenames and free text intact.
    /// Both the approval card and the scan use the same interpretation.
    static func fileExtension(_ term: String) -> String? {
        var parts = term.lowercased().split(whereSeparator: \.isWhitespace)[...]
        if parts.first == "all" { parts = parts.dropFirst() }
        if parts.first == "the" { parts = parts.dropFirst() }
        if parts.last == "file" || parts.last == "files" { parts = parts.dropLast() }
        guard parts.count == 1, var token = parts.first else { return nil }
        if token.first == "." { token = token.dropFirst() }
        if token.last == "s" { token = token.dropLast() }
        switch token {
        case "पीडीएफ", "पीडीएफ़": return "pdf"
        case "pdf", "csv", "zip", "txt", "docx", "xlsx", "pptx": return String(token)
        default: return nil
        }
    }

    private static func fileRequest(_ words: String) -> Self? {
        for (regex, location, query) in forms {
            guard let match = regex.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)),
                  let at = Range(match.range(at: location), in: words), let name = Range(match.range(at: query), in: words),
                  let folder = Folder.named(String(words[at])) else { continue }
            let term = String(words[name]).trimmed
            guard (2...80).contains(term.count), term.has(#"[\p{L}\p{N}]"#),
                  !term.has(#"[/\\\p{C}]|\b(?:downloads|desktop|documents|finder|inbox|calendar|खोजो|search|open|send|delete|upload|share|kholo|bhejo|डेस्कटॉप|डाउनलोड(?:्स)?|डॉक्यूमेंट्स|डॉक्युमेंट्स|फ़?ाइंडर|खोलो|भेजो)\b"#) else { return nil }
            guard let query = FileQuery.parse(term) else { return .filters }
            return .files(folder, query)
        }
        return nil
    }
}
