import Foundation

/// Decide before any model sees the request. The instant command parser still
/// gets first refusal on single commands, unless the person picked a model.
struct AutoRoute {
    enum Destination { case local, groq, blocked }
    let destination: Destination
    let text: String
    let tryInstant: Bool
    let explicit: Bool

    init(_ input: String, attached: Bool, deep: Bool, continuingTask: Bool = false) {
        let spoken = Speech.afterWake(input, first: true) ?? input
        let local = #"^(?:local\s*[,:]|ask locally\b)[\s,:]*"#
        let cloud = #"^(?:groq\s*[,:]|ask groq\b)[\s,:]*"#
        explicit = spoken.has(local) || spoken.has(cloud)
        if explicit {
            let privateChat = spoken.has(local)
            text = spoken.swap(privateChat ? local : cloud, "", [.caseInsensitive]).trimmed
            tryInstant = false
            destination = text.isEmpty || (privateChat && attached) ? .blocked : privateChat ? .local : .groq
            return
        }

        text = input
        let words = Speech.bare(spoken).lowercased()
        let compound = words.has(#"\b(?:and then|then|phir|fir|uske baad|फिर|and|aur|और)\s+(?:open|close|type|send|click|search|play|check|read|find|set|write|save|create|copy|paste|summari[sz]e|go|switch|run|kholo|bhejo|likho|खोलो|भेजो)\b|\b(?:kholo|khol|karo|bhejo|खोलो)\s+(?:aur|and|phir|fir|और|फिर)\b"#)
        tryInstant = !attached && !compound && !Speech.blocksActions(input)
        let followUp = continuingTask && words.has(#"^(?:continue|the other one|the (?:first|second|third) one|do it|try again|make it shorter|next one|go ahead|dusra wala|pehla wala|aage badho)$"#)
        destination = attached || deep || compound || followUp || Self.needsTools(words) ? .groq : .local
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
