import Foundation

/// What people say all day to a helper, understood on the spot so that it needs no round trip to Claude:
/// "ab ek kaam karo, Chrome kholo", "naya tab", "peeche jao", "YouTube par … chalao". Recognized dictation
/// takes a separate route so the person can review the exact text before typing.
extension Speech {
    /// A request without its politeness: "ab ek kaam karo, Chrome kholo na" is "Chrome kholo".
    static func bare(_ s: String) -> String {
        let lead: String = "^(?:(?:kairo|now|ab|abhi|achh?a|accha|ok|okay|haan|han|na|bhai|yaar|suno|sun|arr?e|arey|oye|zara|jara|jaldi(?: se)?|ek baar|toh?|and|aur|so|um+|uh+|hmm+|hey|hello|well|actually|mere liye)[\\s,]+)+"
        let task: String = "^(?:(?:ek|ye|yeh|yah|is|iss|mera|meri|mera ek|ek chh?ota sa)\\s+)?ka+m\\s+kar(?:o|do|iye|na| do| dijiye| dena)?(?:\\s+na)?[\\s,]+"
        let you: String = "^(?:(?:can|could|will|would)\\s+you\\s+(?:please\\s+|just\\s+)?|i\\s+want\\s+(?:you\\s+)?to\\s+|(?:go ahead and|just)\\s+|(?:kya\\s+)?(?:tum|aap|tu)\\s+)"
        // Standalone "now" is optional. Keep "right now" intact so it cannot leave a stray "right".
        let tail: String = "(?:[\\s,]+(?:please|plz|(?<!\\bright\\s{1,8})now|na|yaar|bhai|for me|ab|abhi|jaldi(?: se)?|zara|ok|okay|kya|kairo|mere liye))+$"
        var t = CommandInput.withoutWake(s).swap("[.!?।…]+$", ""), was = ""
        repeat { was = t; t = CommandInput.stripCourtesy(t).swap(lead, "", [.caseInsensitive]).swap(task, "", [.caseInsensitive]).swap(you, "", [.caseInsensitive]).swap(tail, "", [.caseInsensitive]).trimmed.swap("[.!?।…,]+$", "") } while t != was
        // "khol sakte ho", "khol doge": the same wish as "khol do"
        return t.swap("\\b(khol|kar|chala|laga|baja|suna|bata|dikha|likh|bhej)\\s+(?:sakte|sakta|sakti|paoge|doge|dogi)(?:\\s+(?:ho|hai|hain))?$", "$1 do", [.caseInsensitive]).trimmed
    }
    /// The same, in small letters and without punctuation, as the patterns expect it.
    static func plain(_ s: String) -> String {
        bare(s).lowercased().swap("[^\\p{L}\\p{N}' ]+", " ").swap("\\s+", " ").trimmed
            .swap("\\bscroll(?:s|ed|ing)\\b", "scroll").swap("\\ba+[wv]+a+[sz]\\b", "awaaz").swap("\\byou tube\\b", "youtube").swap("\\bwhat'?s app\\b", "whatsapp") // as the recogniser likes to write them
    }

    // MARK: Keys

    struct Shortcut { let keys, en, hi: String }
    static let shortcuts: [String: Shortcut] = [
        "newtab": Shortcut(keys: "cmd+t", en: "New tab.", hi: "नया tab खोल दिया।"), "closetab": Shortcut(keys: "cmd+w", en: "Closed it.", hi: "बंद कर दिया।"),
        "nexttab": Shortcut(keys: "ctrl+tab", en: "Next tab.", hi: "अगला tab।"), "prevtab": Shortcut(keys: "ctrl+shift+tab", en: "Previous tab.", hi: "पिछला tab।"),
        "reopentab": Shortcut(keys: "cmd+shift+t", en: "It is back.", hi: "वापस खोल दिया।"), "back": Shortcut(keys: "cmd+[", en: "Went back.", hi: "पीछे कर दिया।"),
        "forward": Shortcut(keys: "cmd+]", en: "Went forward.", hi: "आगे कर दिया।"), "reload": Shortcut(keys: "cmd+r", en: "Reloaded.", hi: "Refresh कर दिया।"),
        "newwindow": Shortcut(keys: "cmd+n", en: "New window.", hi: "नई window खोल दी।"), "minimize": Shortcut(keys: "cmd+m", en: "Minimised.", hi: "Window नीचे कर दी।"),
        "fullscreen": Shortcut(keys: "ctrl+cmd+f", en: "Full screen.", hi: "Full screen कर दिया।"), "zoomin": Shortcut(keys: "cmd+=", en: "Bigger.", hi: "बड़ा कर दिया।"),
        "zoomout": Shortcut(keys: "cmd+-", en: "Smaller.", hi: "छोटा कर दिया।"), "copy": Shortcut(keys: "cmd+c", en: "Copied.", hi: "Copy कर लिया।"),
        "paste": Shortcut(keys: "cmd+v", en: "Pasted.", hi: "Paste कर दिया।"), "cut": Shortcut(keys: "cmd+x", en: "Cut.", hi: "Cut कर दिया।"),
        "selectall": Shortcut(keys: "cmd+a", en: "Selected everything.", hi: "सब select कर लिया।"), "undo": Shortcut(keys: "cmd+z", en: "Undone.", hi: "Undo कर दिया।"),
        "redo": Shortcut(keys: "cmd+shift+z", en: "Redone.", hi: "Redo कर दिया।"), "save": Shortcut(keys: "cmd+s", en: "Saved.", hi: "Save कर दिया।"),
        "enter": Shortcut(keys: "return", en: "Pressed Return.", hi: "Enter दबा दिया।"), "escape": Shortcut(keys: "escape", en: "Pressed Escape.", hi: "Escape दबा दिया।")
    ]
    private static let keyed: [(String, String)] = {
        let kar: String = "(?:\\s+(?:karo|kar ?do|kar|kijiye|karna|kar dena|do|de|dijiye|lo|kar lo))?"
        let khol: String = "(?:\\s+(?:kholo|khol ?do|khol|open(?: karo| kar ?do)?|banao|bana ?do|chahiye))?"
        let band: String = "(?:band|bandh|bund|close|closed|hata)"
        let this: String = "(?:(?:ye|yeh|is|iss|this|the|current|isko|ise|yah)\\s+)?"
        let go: String = "(?:\\s+(?:par|pe|mein|me))?(?:\\s+(?:jao|chalo|kholo|dikhao|karo|chale jao|le chalo))?"
        let dabao: String = "(?:\\s+(?:dabao|daba ?do|press(?: karo)?|maro|mar ?do|karo|kar ?do|key|button))*"
        let parts: [String: String] = ["kar": kar, "khol": khol, "band": band, "this": this, "go": go, "dabao": dabao]
        var all: [(String, String)] = []
        func add(_ id: String, _ p: String) { var t = p; for (k, v) in parts { t = t.replacingOccurrences(of: "<\(k)>", with: v) }; all.append((id, t)) }
        add("newtab", "(?:ek\\s+)?(?:naya|nayi|naye|new)\\s+tab(?:\\s+(?:kholna|khol (?:dena|dijiye))|<khol>)|open\\s+(?:a\\s+)?(?:new|fresh)\\s+tab|new\\s+tab\\s+open<kar>")
        add("reopentab", "<band>\\s+(?:kiya hua\\s+|hua\\s+)?tab\\s+(?:wapas|vapas|dobara|phir se)(?:\\s+(?:kholo|khol ?do|lao|le aao))?|reopen\\s+(?:the\\s+)?(?:closed\\s+|last\\s+)?tab|tab\\s+wapas\\s+(?:kholo|lao)")
        add("closetab", "<this>(?:tab|window)(?:\\s+ko)?\\s+<band><kar>|close\\s+<this>(?:tab|window)|<this>(?:tab|window)\\s+hata(?:o| ?do)")
        add("nexttab", "(?:agl[aei]|next|dusr[aei]|doosr[aei])\\s+tab<go>|go to (?:the )?next tab|switch tabs?|tab\\s+(?:change|badlo|badal ?do|switch)<kar>")
        add("prevtab", "(?:pichh?l[aei]|previous|pehle wal[aei])\\s+tab<go>|go to (?:the )?previous tab")
        add("back", "(?:peeche|piche|pichhe|peechhe|back|wapas|vapas)\\s+(?:jao|chalo|karo|kar ?do|le chalo|chale jao|ja)|go\\s+back|back|pichh?l[aei]\\s+page<go>|previous\\s+page")
        add("forward", "(?:aage|forward)\\s+(?:jao|chalo|karo|kar ?do|badho)|go\\s+forward|forward|agl[aei]\\s+page<go>|next\\s+page")
        add("reload", "(?:<this>page\\s+(?:ko\\s+)?)?(?:refresh|reload)<kar>|(?:refresh|reload)\\s+<this>page")
        add("newwindow", "(?:ek\\s+)?(?:naya|nayi|naye|new)\\s+window<khol>|open\\s+(?:a\\s+)?new\\s+window")
        add("minimize", "(?:<this>window\\s+(?:ko\\s+)?)?minimi[sz]e<kar>|<this>window\\s+(?:ko\\s+)?(?:chh?ot[ai]|neeche)<kar>")
        add("fullscreen", "(?:<this>(?:window|video|screen)\\s+(?:ko\\s+)?)?full\\s*screen(?:\\s+(?:mein|me|par|pe))?<kar>|<this>window\\s+(?:ko\\s+)?(?:bad[ai]|maximi[sz]e)<kar>|full\\s*screen\\s+(?:se\\s+)?(?:bahar|hatao|exit|band)<kar>|exit\\s+full\\s*screen")
        add("zoomin", "zoom\\s+in<kar>|zoom<kar>|(?:<this>(?:page|text|font)\\s+(?:ko\\s+)?)?(?:thoda\\s+)?bad[ai]<kar>")
        add("zoomout", "zoom\\s+out<kar>|(?:<this>(?:page|text|font)\\s+(?:ko\\s+)?)?(?:thoda\\s+)?chh?ot[ai]<kar>")
        add("copy", "<this>copy<kar>|copy\\s+(?:this|it|that)")
        add("paste", "(?:(?:yahan|yaha|here|isko|ise)\\s+)?paste<kar>|paste\\s+(?:it|here|this)")
        add("cut", "<this>cut<kar>|cut\\s+(?:this|it|that)")
        add("selectall", "select\\s+(?:all|everything)<kar>|sab(?:\\s+kuch)?\\s+select<kar>|(?:sara|saara|pura|poora)(?:\\s+text)?\\s+select<kar>")
        add("undo", "undo<kar>|<this>wapas\\s+(?:lo|le lo)")
        add("redo", "redo<kar>")
        add("save", "<this>(?:file\\s+|document\\s+)?save<kar>|save\\s+(?:this|it|the file)")
        add("enter", "(?:enter|return)<dabao>|press\\s+(?:the\\s+)?(?:enter|return)(?:\\s+key)?")
        add("escape", "(?:escape|esc)<dabao>|press\\s+(?:the\\s+)?escape(?:\\s+key)?")
        return all
    }()

    // MARK: Searching and playing

    private static let hunts: [(String, String)] = {
        let on: String = "(?:par|pe|per|mein|me|on|in)"
        let play: String = "(?:chala(?:o| ?do| dijiye)|play(?:\\s+(?:karo|kar ?do|kar))?|laga(?:o| ?do)|baja(?:o| ?do)|suna(?:o| ?do)|dikha(?:o| ?do)|dekhn[ai] hai|sunn[ai] hai|chalu(?:\\s+(?:karo|kar ?do)))"
        let seek: String = "(?:(?:search|sarch|serch)(?:\\s+(?:karo|kar ?do|kar|kijiye|maro))?|dhoo?ndh?(?:o| ?do)|khoj(?:o| ?do))"
        let parts: [String: String] = ["on": on, "play": play, "seek": seek]
        var all: [(String, String)] = []
        func add(_ kind: String, _ p: String) { var t = p; for (k, v) in parts { t = t.replacingOccurrences(of: "<\(k)>", with: v) }; all.append((kind, t)) }
        add("youtubePlay", "youtube\\s+<on>\\s+(.+?)\\s+<play>"); add("youtubePlay", "(.+?)\\s+youtube\\s+<on>\\s+<play>"); add("youtubePlay", "play\\s+(.+?)\\s+on\\s+youtube")
        add("youtube", "youtube\\s+<on>\\s+(.+?)\\s+<seek>"); add("youtube", "(.+?)\\s+youtube\\s+<on>\\s+<seek>"); add("youtube", "search\\s+(?:for\\s+)?(.+?)\\s+on\\s+youtube"); add("youtube", "(?:open\\s+)?youtube\\s+(?:and\\s+|aur\\s+)?search\\s+(?:for\\s+)?(.+)")
        add("youtube", #"search youtube for (.+)"#)
        add("google", "google\\s+<on>\\s+(.+?)\\s+<seek>")
        add("google", "(.+?)\\s+google\\s+<on>\\s+<seek>")
        add("google", #"search google for (.+)"#)
        add("google", #"search (?:for )?(.+?) on google"#)
        add("google", #"google (?:for |karo )?(.+)"#)
        add("google", #"(.+?) google (?:karo|kar ?do|kar|kijiye|maro)"#)
        return all
    }()
    static func hunt(_ t: String) -> Quick? {
        for (kind, p) in hunts {
            guard let r = try? NSRegularExpression(pattern: "^(?:\(p))$"), let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let g = Range(m.range(at: 1), in: t) else { continue }
            let q = String(t[g]).swap("^(?:the|a|an|ek|koi|mujhe|for)\\s+", "").trimmed, n = q.split(separator: " ").count
            guard q.count > 1, q.count <= 80, n <= 12 else { return nil }
            if q.has("^(?:it|this|that|ye|yeh|isko|ise|usko|woh|video|the video|song|gaana|music|kuch|something|anything|koi|next|previous|agla|pichla|pause|stop|again|youtube|google|whatsapp|chrome)$|^(?:it|this|that|the same|ye|yeh|isko)\\s|\\sko$") { return nil } // "isko search karo", "Rahul ko search karo": not for the web
            if kind != "youtubePlay", q.has("\\b(?:box|bar|field)\\b|(?:^|\\s)(?:likho|likh ?do|type karo|kholo|dabao|karo|kar ?do)$") { return nil } // a place to type in, or only a verb: not a search
            if kind == "google", q.has("\\b(?:files?|folders?|photos?|documents?|mails?|emails?|messages?|chats?|contacts?|settings?|notes?|reminders?|calendar)\\b") { return nil } // those are on the Mac, not on the web
            if kind == "youtubePlay", q.has("\\b(?:alarm|timer|reminder|presentation|slideshow|code|program|script|game|test|app)\\b") { return nil }
            return .find(kind, q)
        }
        return nil
    }

    // MARK: Closing an app

    private static func closes(_ b: String) -> String? {
        for p in ["^(.{2,30}?)(?:\\s+(?:ko|app))?\\s+(?:band|bandh|bund|quit|exit)\\s*(?:karo|kar ?do|kar|kijiye|kar dena)$", "^(?:quit|exit|close)\\s+(?:the\\s+)?(.{2,30}?)(?:\\s+app(?:lication)?)?$"] {
            guard let r = try? NSRegularExpression(pattern: p, options: .caseInsensitive), let m = r.firstMatch(in: b, range: NSRange(b.startIndex..., in: b)), let g = Range(m.range(at: 1), in: b) else { continue }
            let n = String(b[g]).trimmed
            return n.has("\\b(?:and|aur|then|phir|sab|all|everything|music|gaan[aeo]|song|volume|awaaz|sound|video|light|screen|mic|microphone|wifi|bluetooth|kairo|it|this|that|ye|yeh|isko|ise|usko|usse|use|tab|window|page|file|chat)\\b") ? nil : n
        }
        return nil
    }

    // MARK: Small talk that needs no answer, and the clock

    private static let acks: String = "(?:(?:ok|okay|okey|k|theek|thik|theek hai|thik hai|achh?a|accha|hmm+|hm|ji|haan|han|yes|yeah|right|sahi|sahi hai|great|nice|good|very good|badhiya|bahut badhiya|bahut accha|shabash|perfect|wow|wah|cool|thanks|thank you|thank you so much|thanks a lot|shukriya|dhanyavaa?d|dhanyawad|no|nahi|nahin|kuch nahi|nothing|done|ho gaya|bas itna hi|that's all|that's it|good job|well done)(?:\\s+(?:kairo|bhai|yaar|ji|hai))*)"
    private static let clock = [
        // Apple Speech may return "samay" in Latin script or "समय", normalized to "time".
        #"(?:abhi\s+)?(?:time|samay|waqt|taim|tame)\s+(?:batao|batana|bata (?:dena|dijiye)|bata ?do|(?:kya|kitna)\s+(?:hua|ho raha|ho gaya|hai)(?:\s+hai)?)"#,
        #"(?:abhi\s+)?kitne\s+baj(?:e|ey)\s+(?:hain|hai|hue|ho gaye)(?:\s+hain)?"#,
        // plain() turns the curly apostrophe in “what’s” into a space.
        #"what(?:[' ]?s| is) (?:the (?:current )?time|current time)(?: right now)?"#,
        #"what(?:[' ]?s| is) time right now"#,
        #"what time is it(?: right now)?"#,
        #"tell me the time(?: right now)?"#,
        #"tell me (?:what time it is|the current time)(?: right now)?"#,
        // Word order varies between "kya time ho raha hai" and "time kya ho rha h".
        // Keep speech spellings and chat abbreviations inside the clock grammar.
        #"(?:abhi )?(?:kya (?:time|samay|waqt|taim)|(?:time|samay|waqt|taim) (?:kya|kitna)) (?:(?:hua|ho ?(?:raha|rha|ra)) )?(?:hai|hain|he|h)"#,
        #"(?:abhi )?kitne baj rahe (?:hai|hain)"#
    ].joined(separator: "|")
    private static let day = [
        #"(?:what|which) (?:date|day) is it(?: today)?"#,
        #"tell me (?:what|which) (?:date|day) it is"#,
        // Accept "of today" as a complete date question. Never strip a
        // trailing time zone, event or second instruction to manufacture one.
        #"(?:what(?:[' ]?s| is)|tell me) (?:the )?(?:current )?(?:date|day)(?: (?:of |for )?to ?day)?(?: right now)?"#,
        #"(?:what(?:[' ]?s| is)|tell me) (?:the )?today(?:[' ]?s)? (?:date|day)(?: today)?"#,
        #"what the date (?:of |for )?today"#,
        #"(?:what|which) (?:date|day) is today"#,
        #"aaj (?:ka )?day kya hai"#,
        #"(?:aaj ki )?(?:date|tareekh|tarikh|taareekh) (?:batao|batana|bata ?do|bata dijiye|bata dena)"#,
        #"aaj (?:ki )?(?:kya )?(?:date|tareekh|tarikh|taareekh)(?: kya)?(?: hai)?"#,
        #"aaj (?:kaun ?sa|konsa|kya) din hai"#,
        #"aaj (?:kaun ?si|konsi) (?:date|tareekh|tarikh|taareekh) hai(?: batao| bata do)?"#
    ].joined(separator: "|")

    /// Check the original sentence before wake-word or politeness removal.
    /// Explanations and negations must never become commands by dropping their prefix.
    static func blocksActions(_ raw: String) -> Bool {
        let s = raw.lowercased().swap("['’‘]", "").swap("[^\\p{L}\\p{M}\\p{N}]+", " ").trimmed
        if s.has(#"\b(?:dont|don t|not|no|never|didnt|didn t|wont|wouldnt|shouldnt|cannot|cant|mustnt|mat|nahi+n?|nhi|nai|nahin|na karo|na khol\w*|na bhej\w*|नहीं|नही|मत|ना|रुको|ruko|rehne do|rahne do|hold on|wait|maybe|perhaps|shayad|शायद)\b"#) { return true }
        if s.has(#"\b(?:क्या|kya) .*\b(?:खोलो|खोलिए|खोल|करो|दबाओ|भेजो|safe|सुरक्षित|ठीक|सही|चाहिए|चाहिये|chahiye)\b"#) { return true }
        // In Hinglish the safety question often comes after the action.
        if s.has(#"\b(?:safe|sahi|theek|thik|सुरक्षित|सही|ठीक) (?:hai|hoga|rahega|है|होगा|रहेगा) (?:kya|क्या)\b"#) { return true }
        // Only the full clock question is exempt from the "is it right" safety question rule.
        if s.contains("what time is it right now"), plain(raw) == "what time is it right now" { return false }
        if s.has(#"\b(?:how (?:do|can|would|should|to|could)|should i|can i|could i|is it (?:safe|ok|okay|possible|right)|what if|what happens|did i|did you|i said|i asked|kaise|कैसे|क्या होगा|kya hoga|suppose|for example)\b"#) { return true }
        return raw.contains("?") && s.has(#"\b(?:open|close|quit|launch|start|send|click|press|delete|paste|type|submit|khol\w*|bhej\w*|खोलो|खोलिए|खोल|करो|दबाओ|भेजो)\b"#) && !s.has(#"^(?:kairo )?(?:can|could|would|will) you "#)
    }

    /// Normalize command vocabulary only. Never translate consent, a message
    /// body or a search query, or delete an unfamiliar word to get a match.
    private static let hindiCommands: [String: String] = [
        "मेरे":"mere", "लिए":"liye", "मुझे":"mujhe", "दिखाओ":"dikhao", "खोलना":"kholna",
        "ज़रा":"zara", "जरा":"zara", "सफ़ारी":"Safari", "इस":"is", "में":"mein",
        "थोड़ी":"thodi", "धीमी":"dheemi", "एकदम":"ekdum", "सुना":"suna",
        "अभी":"abhi", "अब":"ab", "कृपया":"please", "एक":"ek", "को":"ko", "यह":"yeh",
        "खोलो":"kholo", "खोल":"khol", "खोलिए":"kholiye", "दो":"do", "करो":"karo",
        "कर":"kar", "करिए":"kijiye", "कीजिए":"kijiye", "दबाओ":"dabao", "जाओ":"jao",
        "नोट्स":"Notes", "सफारी":"Safari", "क्रोम":"Chrome", "कैलकुलेटर":"Calculator",
        "कैलेंडर":"Calendar", "फाइंडर":"Finder", "फ़ाइंडर":"Finder", "ऐप्पल":"Apple",
        "मेल":"Mail", "मैप्स":"Maps", "फ़ोटोज़":"Photos", "फोटोज":"Photos",
        "म्यूज़िक":"Music", "म्यूजिक":"Music", "यूट्यूब":"YouTube", "व्हाट्सऐप":"WhatsApp",
        "व्हाट्सएप":"WhatsApp", "वॉट्सऐप":"WhatsApp", "स्पॉटिफाई":"Spotify",
        "का":"ka", "सी":"si", "बताना":"batana", "देना":"dena", "बता":"bata", "दीजिए":"dijiye", "समय":"time", "टाइम":"time", "बताओ":"batao", "कितने":"kitne", "बजे":"baje",
        "आज":"aaj", "कौन":"kaun", "सा":"sa", "दिन":"din", "की":"ki", "तारीख":"tarikh",
        "तारीख़":"tarikh", "क्या":"kya", "है":"hai", "हैं":"hain", "हुआ":"hua",
        "नीचे":"neeche", "ऊपर":"upar", "थोड़ा":"thoda", "सबसे":"sabse", "स्क्रॉल":"scroll",
        "आवाज़":"awaaz", "आवाज":"awaaz", "वॉल्यूम":"volume", "बढ़ाओ":"badhao", "तेज़":"tez",
        "तेज":"tez", "कम":"kam", "घटाओ":"ghatao", "बंद":"band", "चालू":"chalu", "म्यूट":"mute",
        "गाना":"gaana", "लगा":"laga", "चलाओ":"chalao", "रोको":"roko", "बजाओ":"bajao",
        "अगला":"agla", "पिछला":"pichla", "नया":"naya", "नई":"nayi", "टैब":"tab",
        "विंडो":"window", "पीछे":"peeche", "आगे":"aage", "पेज":"page", "रिफ्रेश":"refresh",
        "फुल":"full", "स्क्रीन":"screen", "ज़ूम":"zoom", "जूम":"zoom", "इन":"in", "आउट":"out",
        "कॉपी":"copy", "यहाँ":"yahan", "यहां":"yahan", "पेस्ट":"paste", "सब":"sab", "चुनो":"select",
        "वापस":"wapas", "लो":"lo", "सेव":"save", "एस्केप":"escape", "एंटर":"enter"
    ]

    private static func commandWords(_ text: String) -> String? {
        if !text.has(#"\p{Devanagari}"#) { return text }
        let input = bare(text)
        var result = [String]()
        var clockOnly = false
        for token in input.split(whereSeparator: \.isWhitespace) {
            let word = String(token)
            if let known = hindiCommands[word] { result.append(known) }
            else if word == "ऐप" || word == "एप" {
                // Bare "app" has a legacy WhatsApp shortcut. Never introduce it
                // from an unnamed Hindi app or an unrelated noun.
                guard let target = result.last, target.has("^\(namedApp)$") else { return nil }
                result.append("app")
            }
            else if word == "हो" || word == "रहा" {
                clockOnly = true
                result.append(word == "हो" ? "ho" : "raha")
            }
            else if !word.has(#"\p{Devanagari}"#) { result.append(word) }
            else { return nil }
        }
        let command = result.joined(separator: " ")
        // The new verb forms cannot become part of an app or action target.
        if clockOnly && !plain(command).has("^(?:\(clock))$") { return nil }
        return command
    }

    /// Small commands that are done on the spot. nil: this needs thinking.
    static func quick(_ s: String) -> Quick? {
        guard DictationIntent.parse(s) == nil else { return nil }
        if let search = SearchIntent.parse(s) { return search.instant }
        return deviceQuick(s)
    }

    /// Never performs a search. Media routing uses this to distinguish a
    /// complete transport command from a request to play a named item.
    static func deviceQuick(_ s: String) -> Quick? {
        guard !blocksActions(s) else { return nil }
        // Keep the page noun and possessive out of the generic launch grammar.
        if s.contains("के") || s.contains("पन्ने") || s.contains("पेज") || s.localizedCaseInsensitiveContains("panne") {
            let page = bare(s)
            let prefix = #"^(?:(?:इस|is) )?(?:पन्ने|पेज|panne|page) (?:के|ke) (?:एकदम|सबसे|बिल्कुल|ekdum|sabse|bilkul) "#
            if page.has(prefix + #"(?:नीचे|neeche|niche) (?:जाओ|jao)$"#) { return .scroll("bottom") }
            if page.has(prefix + #"(?:ऊपर|upar) (?:जाओ|jao)$"#) { return .scroll("top") }
        }
        guard let command = commandWords(s) else { return nil }
        let b = bare(command), t = plain(command); guard !t.isEmpty, t.count <= 140 else { return nil }
        if t.has("^\(acks)$") { return .nothing }
        if t.count < 60 {
            if let q = quicks.first(where: { t.has("^(?:\($0.0))$") })?.1 { return q }
            if let k = keyed.first(where: { t.has("^(?:\($0.1))$") })?.0 { return .keys(k) }
            // bare() removes the filler "abhi". In "abhi ka samay" it is
            // part of the clock phrase. Keep the extra "ka" scoped to it.
            let clockText = t.hasPrefix("ka ") && command.has(#"\babhi\s+ka\s+(?:time|samay|waqt)\b"#)
                ? String(t.dropFirst(3)) : t
            if clockText.has("^(?:\(clock))$") { return .tell("time") }
            if t.has("^(?:\(day))$") { return .tell("date") }
        }
        if let n = opens(b) { return .open(n) }
        if let n = closes(b) { return .close(n) }
        return nil
    }
    /// Compatibility for parser clients. Never interpret just the tail of a sentence.
    static func openTail(_ s: String) -> [String] {
        if case .open(let name)? = quick(s) { return [name] }
        return []
    }
    /// The sentence is a whole command already, so there is no need to wait and see whether more is coming.
    static func complete(_ s: String) -> Bool {
        switch quick(afterWake(s) ?? s) { case .none, .find: return false; default: return true }
    }
    /// Keep the wake-free filter and Automatic AI routing in agreement.
    static func isContinuation(_ words: String) -> Bool {
        words.has(#"^(?:continue|the other one|the (?:first|second|third) one|do it|try again|make it shorter|next one|go ahead|dusra wala|pehla wala|aage badho|दूसरा वाला|पहला वाला|आगे बढ़ो)$"#)
    }

    /// Could this be meant for Kairo at all? Used for what the microphone picks up after an answer, when nobody said its name.
    static func addressed(_ s: String) -> Bool {
        if isNamed(s) || s.has(#"\b(?:खोलो|खोलिए|दिखाओ|लिखो|बताओ|चलाओ|करो|भेजो|स्क्रॉल|क्लिक|अगला|पिछला|नीचे|ऊपर|कैसे|क्या)\b"#) { return true }
        let t = plain(s), n = t.split(separator: " ").count; guard n >= 1, n <= 30 else { return false }
        let hindi: String = "khol\\w*|kar(?:o|do|na|iye|ke|dena|en)?|kijiye|band|bandh|chal(?:a|o|ao|u|na)\\w*|laga\\w*|baja\\w*|suna\\w*|sunn\\w*|dikha\\w*|dekh\\w*|bata\\w*|likh\\w*|bhej\\w*|padh\\w*|hata\\w*|mita\\w*|daba\\w*|rok\\w*|ruk\\w*|jao|jana|aao|lelo|dedo|dena|dijiye|bana\\w*|dhoo?ndh?\\w*|khoj\\w*|badha\\w*|ghata\\w*|badl\\w*|jod\\w*|nikal\\w*|bula\\w*|chahiye|upar|neeche|niche|peeche|aage|wapas|agl[aei]|pichh?l[aei]"
        let english: String = "open|close|type|write|send|search|find|play|pause|stop|click|press|scroll|go|show|tell|read|select|copy|paste|save|delete|remove|make|create|set|turn|call|message|text|reply|remind|start|launch|quit|switch|check|look|give|add|change|move|mute|unmute|zoom|refresh|reload|translate|summari[sz]e|explain|calculate|convert|remember|forget|cancel|schedule|download|share|take|next|previous|back"
        let asks: String = "what|what's|why|how|when|where|who|which|whose|kya|kaise|kaisa|kaisi|kyun|kyon|kyu|kaun|kab|kahan|kitn[aei]|konsa|kaunsa"
        let things: String = "tab|window|volume|awaaz|brightness|video|gaan[aeo]|song|music|page|screenshot|timer|alarm|reminder|note|mail|email|weather|mausam|time|date|battery|wifi|bluetooth|whatsapp|chrome|youtube|google|spotify"
        return t.has("\\b(?:\(hindi)|\(english)|\(asks)|\(things))\\b") || t.has("^(?:is|are|can|could|do|does|did|will|would|should)\\b")
    }

    // MARK: The time, in words a Hindi voice can say

    static let hindiNumbers: [String] = ["शून्य", "एक", "दो", "तीन", "चार", "पाँच", "छह", "सात", "आठ", "नौ", "दस", "ग्यारह", "बारह", "तेरह", "चौदह", "पंद्रह", "सोलह", "सत्रह", "अठारह", "उन्नीस", "बीस", "इक्कीस", "बाईस", "तेईस", "चौबीस", "पच्चीस", "छब्बीस", "सत्ताईस", "अट्ठाईस", "उनतीस", "तीस", "इकतीस", "बत्तीस", "तैंतीस", "चौंतीस", "पैंतीस", "छत्तीस", "सैंतीस", "अड़तीस", "उनतालीस", "चालीस", "इकतालीस", "बयालीस", "तैंतालीस", "चवालीस", "पैंतालीस", "छियालीस", "सैंतालीस", "अड़तालीस", "उनचास", "पचास", "इक्यावन", "बावन", "तिरेपन", "चौवन", "पचपन", "छप्पन", "सत्तावन", "अट्ठावन", "उनसठ"]
    /// (English, Hindi for the voice, Hindi for the caption)
    enum ClockExample: String, CaseIterable {
        case en, hi, mix
        func answer(at date: Date = Date()) -> String {
            let time = Speech.told("time", at: date)
            switch self {
            case .en: return time.en
            case .hi: return time.hi
            case .mix: return time.show
            }
        }
    }

    static func told(_ what: String, at d: Date = Date(), timeZone: TimeZone = .current) -> (en: String, hi: String, show: String) {
        // Use one instant and time zone for speech and display, even at midnight.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute, .weekday, .day], from: d)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_IN")
        f.calendar = calendar
        f.timeZone = timeZone
        if what == "time" {
            let h = c.hour ?? 0, m = c.minute ?? 0, h12 = h % 12 == 0 ? 12 : h % 12, part = h < 5 ? "रात के" : h < 12 ? "सुबह के" : h < 16 ? "दोपहर के" : h < 20 ? "शाम के" : "रात के"
            f.dateFormat = "h:mm a"; let en = f.string(from: d)
            let hi = m == 0 ? "अभी \(part) \(hindiNumbers[h12]) बजे हैं।" : "अभी \(part) \(hindiNumbers[h12]) बजकर \(hindiNumbers[m]) minute हुए हैं।"
            return ("It is \(en).", hi, "Abhi \(en) hue hain.")
        }
        let days = ["रविवार", "सोमवार", "मंगलवार", "बुधवार", "गुरुवार", "शुक्रवार", "शनिवार"], w = days[((c.weekday ?? 1) - 1) % 7]
        f.dateFormat = "EEEE, d MMMM yyyy"
        let en = f.string(from: d)
        f.dateFormat = "MMMM yyyy"
        let monthAndYear = f.string(from: d)
        f.dateFormat = "EEEE"
        return ("Today is \(en).", "आज \(w) है, \(hindiNumbers[min(59, c.day ?? 1)]) \(monthAndYear)।", "Aaj \(f.string(from: d)) hai, \(c.day ?? 1) \(monthAndYear).")
    }
}

/// A successful voice turn starts one bounded wait for the next command.
/// Ignored speech can use the remaining time, but never refreshes the deadline.
struct FollowUpWindow {
    static let durations = [8, 20, 30]
    static let standard = 20
    let deadline: TimeInterval

    init?(spoken: Bool, completed: Bool, enabled: Bool, seconds: Int, now: TimeInterval) {
        guard spoken, completed, enabled else { return nil }
        deadline = now + Double(Self.durations.contains(seconds) ? seconds : Self.standard)
    }

    static func hasReply(said: String, shown: String, toolSucceeded: Bool) -> Bool {
        toolSucceeded || !said.trimmed.isEmpty || !shown.trimmed.isEmpty
    }

    enum Next: Equatable { case submit, stop, resume(TimeInterval) }
    func next(_ text: String, now: TimeInterval, answeringQuestion: Bool, explicit: Bool) -> Next {
        let s = text.trimmed
        if s.isEmpty || Speech.isHush(s) { return .stop }
        let words = Speech.plain(s)
        let ending = s.lowercased().swap("['’]", "").swap("[^\\p{L}\\p{M}\\p{N}]+", " ").trimmed
        if ending.has(#"^(?:(?:thanks |thank you )?(?:that is|thats) all i (?:needed|wanted)|bas itna hi (?:tha|chahiye tha)|बस इतना ही(?: था| चाहिए था)?)$"#) { return .stop }
        if s.has(#"^(?:धन्यवाद|शुक्रिया|हो गया)[।.!]?$"#) || words.has(#"^(?:thanks|thank you(?: so much)?|shukriya|done|ho gaya|bas itna hi|that's (?:it|all)|kuch nahi|nothing)$"#) { return .stop }
        let quick = Speech.quick(s)
        if quick != .nothing && (explicit || answeringQuestion || quick != nil || SearchIntent.resultRequest(s) != nil ||
            Speech.addressed(s) || Speech.isContinuation(Speech.bare(s)) || ReferenceIntent.parse(s) != nil) { return .submit }
        let left = deadline - now
        return left >= 0.5 ? .resume(left) : .stop
    }
}

// A recognized command with a missing local prerequisite should stay on the Mac.
// Explicit AI requests and attachments do not enter this path.
extension Speech.Quick {
    enum Missing: Equatable { case accessibility, outputVolume, namedApp }
    var missingRequirement: Missing? {
        switch self {
        case .scroll, .keys: return .accessibility
        case .volume: return .outputVolume
        case .open(let name) where name.has("^\(Speech.namedApp)$"): return .namedApp
        default: return nil
        }
    }
}

/// Match the entire utterance. Never substitute a reference into an app name,
/// quoted message, recipient, search query, permission answer or compound task.
enum ReferenceIntent: Equatable {
    case closeApp, repeatAnswer, rephrase, continueExplanation, anotherExample

    static func parse(_ raw: String) -> Self? {
        guard raw.utf8.count <= 240, !Speech.blocksActions(raw) else { return nil }
        let words = (Speech.afterWake(raw, first: true) ?? raw).lowercased().trimmed
            .swap(#"[.!।…]+$"#, "").swap(#"\s+"#, " ")
            .swap(#"^(?:(?:ab|now|please|अब|कृपया)[, ]+){1,2}"#, "")
            .swap(#"[,]? please$"#, "")
        if words.has(#"^(?:close|quit) (?:it|that|this|that app|this app|the app you opened)$"#)
            || words.has(#"^(?:usko|us ko|isko|is ko|ise|usse|use|us app ko|is app ko) (?:close|quit|bandh?) (?:karo|kar ?do|kijiye)$"#)
            || words.has(#"^(?:इसे|उसे|इसको|उसको|उस ऐप को|इस ऐप को) (?:बंद|बन्द|क्लोज) (?:करो|कर दो|कीजिए)$"#) {
            return .closeApp
        }
        if words.has(#"^(?:repeat (?:that|it|your (?:last )?answer)|say (?:that|it) again)$"#)
            || words.has(#"^(?:phir se|fir se|dobara|dubara|ek baar aur) (?:bolo|batao|bol do)$"#)
            || words.has(#"^(?:फिर से|दोबारा|एक बार और) (?:बोलो|बताओ)$"#) {
            return .repeatAnswer
        }
        if words.has(#"^(?:continue (?:with )?(?:the |your )?explanation|keep explaining|go on explaining|explain further)$"#)
            || words.has(#"^(?:aage (?:samjha(?:te raho|o)|explain (?:karo|karte raho))|आगे (?:समझाते रहो|समझाओ|समझाइए))$"#) {
            return .continueExplanation
        }
        // A question mark is allowed here only. Never strip it from an action or approval.
        let question = words.swap(#"[?？]$"#, "").trimmed
        if question.has(#"^(?:(?:can|could|would) you )?(?:give|show) (?:me )?(?:another|one more) example$"#)
            || question.has(#"^(?:ek aur|एक और) (?:example|उदाहरण|udaharan) (?:do|de do|de sakte (?:ho|hain)|दो|दे दो|दे सकते (?:हो|हैं))$"#) {
            return .anotherExample
        }
        return rewrites.contains(where: { words.has($0) }) ? .rephrase : nil
    }

    private static let rewrites = [
        #"^(?:make (?:it|that) (?:shorter|simpler)|simplify (?:it|that)|give me an example)$"#,
        #"^explain (?:it|that) (?:simply|in simple words|with an example)$"#,
        #"^(?:(?:explain|say|repeat|translate) (?:it|that) )?in (?:hindi|english|hinglish)$"#,
        #"^(?:(?:isko|ise|ye|yeh) )?(?:hindi|english|hinglish|short|detail|simple words|aasaan shabdon|aasan shabdon) (?:me|mei|mein|main)(?: (?:batao|bolo|samjhao|samjha do|bata do))?$"#,
        #"^(?:ek )?example (?:do|de do)$"#,
        #"^(?:इसे |इसको )?(?:हिंदी|हिन्दी|अंग्रेजी|अंग्रेज़ी|हिंग्लिश|आसान शब्दों|संक्षेप) में(?: (?:बताओ|समझाओ|बोलो))?$"#,
        #"^(?:एक )?उदाहरण दो$"#
    ]
}
