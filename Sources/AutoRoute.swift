import Foundation

/// Decide before any model sees the request. The instant command parser still
/// gets first refusal on single commands, unless the person picked a model.
struct AutoRoute {
    enum Destination: Equatable { case local, groq, blocked, messageReminder, workspace(WorkspaceIntent), personal(PersonalIntent), routine(Routine.Request), search(SearchIntent), dictation(DictationIntent), clarify }
    private(set) var exactLaunch = false
    var isSearch: Bool {
        if case .search = destination { return true }
        return false
    }
    var handledOnDevice: Bool {
        switch destination {
        case .search, .dictation, .routine, .personal, .workspace, .messageReminder: return true
        default: return false
        }
    }

    // These routes may only reach the dedicated, on-screen review flow.
    var reviewedLiteral: Bool {
        switch destination {
        case .dictation(let intent): return intent.requiresReview
        case .search(.reviewGoogle): return true
        default: return false
        }
    }
    let destination: Destination
    let text: String
    let tryInstant: Bool
    let explicit: Bool

    // A click identifies an existing, user-authored routine. Its display
    // name is never reinterpreted as a search, dictation or model prompt.
    init(routine: Routine) {
        destination = .routine(.run(Routine.normalize(routine.name)))
        text = ""
        tryInstant = false
        explicit = false
    }

    init(_ input: String, attached: Bool, deep: Bool, continuingTask: Bool = false, personalKeys: Set<String> = []) {
        let spoken = CommandInput.body(input)
        let local = #"^(?:local\s*[,:]|ask locally\b)[\s,:]*"#
        let cloud = #"^(?:groq\s*[,:]|ask groq\b)[\s,:]*"#
        explicit = spoken.has(local) || spoken.has(cloud)
        // A provider override is never permission to turn a private search
        // into a prompt or to perform an action in a chat-only request.
        let request = explicit ? spoken.swap(spoken.has(local) ? local : cloud, "", [.caseInsensitive]).trimmed : input
        // This is a reminder about a person, never permission to send the
        // message or to disclose the contact or draft to a provider.
        if CommandInput.body(request).has(#"^remind me to (?:message|text|whats\s*app)\b"#) {
            destination = .messageReminder
            text = ""
            tryInstant = false
            return
        }
        if let literal = DictationIntent.parse(request) {
            destination = .dictation(attached ? .attachment : explicit ? .clarify : literal)
            text = ""
            tryInstant = false
            return
        }
        if let workspace = WorkspaceIntent.parse(request) {
            destination = .workspace(attached ? .attachment : explicit ? .blocked : workspace)
            text = ""
            tryInstant = false
            return
        }
        if let memory = PersonalIntent.parse(request, saved: personalKeys) {
            destination = .personal(attached ? .attachment : explicit ? .blocked : memory)
            text = ""
            tryInstant = false
            return
        }
        if let routine = Routine.request(request) {
            destination = .routine(explicit ? .blocked : routine)
            text = ""
            tryInstant = false
            return
        }
        // A failed match must not make a private request eligible for a model
        // or web search. A hint is enough to ask again, never to execute.
        let search = SearchIntent.parse(request)
        if search?.keepsQueryLocal != true, let held = Self.unresolvedPrivateRequest(request) {
            destination = held
            text = ""
            tryInstant = false
            return
        }
        if let search {
            let decision: SearchIntent = attached ? .attachment : explicit ? .clarify : search
            destination = .search(decision)
            text = ""
            tryInstant = decision.instant != nil
            return
        }
        if explicit {
            let privateChat = spoken.has(local)
            text = request
            tryInstant = false
            destination = text.isEmpty || (privateChat && attached) ? .blocked : privateChat ? .local : .groq
            return
        }

        text = input
        let words = Speech.bare(input).lowercased().swap(#"\s+"#, " ")
        let compound = words.has(#"\b(?:and then|then|phir|fir|uske baad|फिर|and|aur|और)\s+(?:open|close|type|send|click|search|play|check|read|find|set|write|save|create|copy|paste|summari[sz]e|go|switch|run|kholo|bhejo|likho|खोलो|भेजो)\b|\b(?:kholo|khol|karo|bhejo|खोलो)\s+(?:aur|and|phir|fir|और|फिर)\b"#)
        tryInstant = !attached && !compound && !Speech.blocksActions(input)
        let followUp = continuingTask && Speech.isContinuation(words)
        exactLaunch = tryInstant && SearchIntent.namedLaunch(words)
        if exactLaunch || (tryInstant && !followUp && Self.deviceCommand(words)) {
            // This is the fallback only when the instant action cannot be resolved.
            destination = .clarify
            return
        }
        destination = attached || deep || compound || followUp || Self.needsTools(words) ? .groq : .local
    }

    private static func unresolvedPrivateRequest(_ raw: String) -> Destination? {
        // Leave ordinary explanations and generic chat-only instructions alone.
        let command = CommandInput.body(raw)
        if DictationIntent.privateChannel(command) { return .dictation(.clarify) }
        if Self.conversationalUse(command) { return nil }
        if CommandInput.generalQuestion(command) || command.has(#"^send (?:a |the )?(?:message|text)[.!]?$"#) { return nil }
        // This lossy view is used only for withholding. Never use it as a payload.
        let words = raw.precomposedStringWithCompatibilityMapping
            .swap(#"\p{Cf}"#, "").swap(#"[^\p{L}\p{M}\p{N}]+"#, " ").trimmed
        if words.has(#"\b(?:remember|recall|forget|yaad rakh\w*|याद रख\w*)\b"#)
            || words.has(#"\b(?:my saved|actually my|my (?:project|code name) is)\b"#) {
            return .personal(.clarify)
        }
        if words.has(#"\b(?:workspace|work space|वर्कस्पेस)\b"#) { return .workspace(.clarify) }
        if words.has(#"\b(?:routine|रूटीन)\b"#) { return .routine(.blocked) }
        if words.has(#"\b(?:dictate|type|message|msg|likho|likh do|मैसेज|संदेश|टाइप|लिखो|लिख दो)\b"#)
            || words.has(#"\btext\b.{1,96}\b(?:saying|reading|that)\b|\b(?:send|ko|just|please|you|hey|also|maybe) (?:a )?text\b"#)
            || words.has(#"^text\b"#) || raw.has(#"\btext\b[^:\r\n]{1,96}:"#) {
            return .dictation(.clarify)
        }
        return nil
    }

    // Restrict exceptions to full question or advice forms. A quoted body,
    // second command, personal label or action stays behind the privacy gate.
    private static func conversationalUse(_ input: String) -> Bool {
        guard input.utf8.count <= 240, !input.has(#"[:;\p{C}]|\b(?:my|our|then|and|or|actually|instead|saying|send|type this|message to|recall|forget|workspace|run|open|save|password|pin|secret)\b"#) else { return false }
        let line = input.swap(#"[.?!]$"#, "").trimmed
        return line.has(#"^(?:what|which) type of (?:[\p{L}-]+ ){1,5}should (?:i|we) (?:buy|choose|get|use|pick)$"#)
            || line.has(#"^what does (?:this|that|the|an?) (?:error |warning |status )?message mean$"#)
            || line.has(#"^how (?:do|can) i (?:better )?remember (?:new |more |english |foreign )?(?:vocabulary|words|names|facts|formulas|dates|numbers|things)(?: better)?$"#)
            || line.has(#"^(?:make|create|suggest|design|give) (?:me )?(?:a |an )?(?:(?:daily|weekly|morning|evening|beginner|simple|short|home) ){0,2}(?:workout|fitness|exercise|study|stretching|yoga|skincare|sleep|morning|evening) routine$"#)
    }

    private static func deviceCommand(_ words: String) -> Bool {
        guard !words.has(#"^(?:what|how|why|when|which|explain|tell me about|kaise|कैसे)\b"#) else { return false }
        return words.has(#"^(?:bring up|pull up|open|launch|close|quit|scroll|skip|mute|unmute|next (?:song|track)|previous (?:song|track)|take me (?:back )?to the (?:top|bottom)|(?:turn|lower|raise|adjust) (?:the |my )?(?:volume|sound|speakers))\b"#)
            || words.has(#"\b(?:open it|launch it|start (?:karo|kar do|karna|kar dena)|khol(?:o|na|iye| do| dena)|खोलना|खोलो|खोल दीजिए|दिखाओ|चालू कर दीजिए|scroll|स्क्रॉल|mute|म्यूट|आवाज़|आवाज|गाना|नया टैब|page ke (?:top|bottom)|सबसे (?:ऊपर|नीचे))\b"#)
            || words.has(#"\b(?:volume|sound|awaaz|speakers?|tab|gaana|song|track)\b.*\b(?:karo|karna|kar do|kar dena|chalao|bajao|baja do|up|down)\b"#)
    }

    private static func needsTools(_ s: String) -> Bool {
        // Avoid treating "what is a screenshot?" as permission to take one.
        if s.has(#"^(?:what (?:is|are) (?:a |an )?|explain |how (?:can i|do i|to) |why )"#),
           !s.has(#"\b(?:my|this|current|latest|today|weather|now|on (?:the )?screen)\b"#) { return false }
        return s.has(#"^(?:open|launch|quit|close|click|tap|press|type|scroll|switch|send|post|delete|rename|move|copy|paste|save|call|play|pause|resume|download|upload|install|run|start|stop|set|mute|unmute|increase|decrease|turn|take a screenshot|go to|look up|search|google|browse|find|check|show me|remember|forget|remind|schedule|book|draft|email|message|text|debug|refactor|implement|review my code)\b"#)
            || s.has(#"\b(?:screen|screenshots?|display|active app|window|tabs?|clipboard|desktop|downloads|finder|files?|folders?|pdfs?|calendar|appointments?|meetings?|reminders?|timers?|alarms?|shortcuts?|inbox|notifications?|emails?|whatsapp|battery|brightness|storage|volume|settings|weather|forecast|news|latest|live score|stock price|current price|online|on the web|this (?:page|video|document|photo|image|app)|my mac|my notes|my messages|my schedule|my day|change your voice|write (?:a |some )?(?:code|python|swift|javascript)|step by step proof)\b"#)
            || s.has(#"\b(?:kholo|khol|band kar\w*|bhej\w*|likho|likh do|chalao|bajao|dikhao|lagao|dhundo|dhoondo|yaad dila\w*|yaad rakh\w*|mausam|khabar\w*|(?:click|send|type|paste|search|copy|scroll|open|save|play|download|share|close|delete|message|mute|volume|remind|check|add|change|call) (?:kar do|karo)|स्क्रीन|खोलो|खोल|भेजो|भेज|चलाओ|दिखाओ|लिखो|मौसम|समाचार|क्लिक|रिमाइंडर|फ़ाइल|फाइल|करो)\b"#)
    }
}
