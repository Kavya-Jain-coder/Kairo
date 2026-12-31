import Foundation

/// A workspace is always a local, whole-turn request. No fuzzy matching or
/// interpretation of a saved name as another command.
enum WorkspaceIntent: Equatable {
    case capture(String), resume(String), remove(String)
    case clarify, blocked, attachment

    // Only generic vocabulary goes into Apple's on-device speech context.
    static let speechHints = ["workspace", "save my current workspace", "resume my workspace"]

    static func key(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased().trimmed.swap(" +", " ")
    }

    static func valid(_ name: String) -> Bool {
        guard name.count <= 36, name.utf8.count <= 144,
              name.has(#"^[\p{L}\p{N}][\p{L}\p{M}\p{N} -]*$"#),
              !name.has(#"\b(?:and|then|or|also|aur|phir|fir|ya|और|फिर|या|नहीं|मत|cancel|stop|delete|forget|send|click|paste|work[ ‐‑-]?spaces?|वर्कस्पेस|instead|actually|please|as)\b"#),
              !Speech.blocksActions(name) else { return false }
        return name == name.trimmed
    }

    static func parse(_ raw: String) -> Self? {
        guard raw.has(#"\b(?:work(?:\p{Zs}+|[‐‑-])?spaces?|वर्कस्पेस)\b"#) else { return nil }
        // In a label-first phrase, a word such as “Just” may belong to
        // the name. Never silently select a shorter workspace instead.
        let original = CommandInput.withoutWake(raw)
        let labelFirst = original.has(#"^just .+ work[ ‐‑-]?space (?:kholo|resume karo|restore karo|save karo)[.!।]?$"#)
        let subject = labelFirst ? original : CommandInput.stripCourtesy(original)
        let prefix = #"^ab "#
        let marker = #"(?:work[ ‐‑-]?space|वर्कस्पेस)"#
        // Normalize punctuation at command boundaries only. Keep the
        // actual name and all refusal words intact.
        let body = subject.swap(#"[.!।]$"#, "").swap(#"\p{Zs}+"#, " ")
            .swap(prefix, "", [.caseInsensitive])
            .swap(#"(?i)\b(space|workspace|work-space), +(?=as |called )"#, "$1 ")
            .swap(#"(?i)\b(as|called)[,:] +"#, "$1 ")
        let related = body.has(#"\b(?:save|capture|resume|restore|open|load|remove|delete|forget|start|kholo|karo|सेव|खोलो|करो)\b"#)
        guard related || body.has(#"^(?:my )?work ?spaces?$"#) else { return nil }
        guard raw.utf8.count <= 360, !raw.has(#"[\p{Cc}\p{Cf}?？]"#),
              !Speech.blocksActions(raw), !Speech.refusalBeforeWake(raw) else { return .blocked }
        func name(_ pattern: String) -> String? {
            guard body.has(pattern) else { return nil }
            let result = body.swap(pattern, "$1", [.caseInsensitive])
            return valid(result) ? result : nil
        }
        if let label = name(#"^(?:save|capture) (?:my |this |the )?(?:current )?\#(marker) (?:as|called|named) (.+)$"#)
            ?? name(#"^save \#(marker) (.+)$"#)
            ?? name(#"^(?:mera|मेरा) \#(marker) (.+) (?:naam se save karo|नाम से सेव करो)$"#)
            ?? name(#"^(?:(?:mera|मेरा) )?(.+) \#(marker) (?:save karo|सेव करो)$"#) { return .capture(label) }
        if let label = name(#"^(?:resume|restore|open|load) (?:my )?(.+) \#(marker)$"#)
            ?? name(#"^(?:resume|restore|open|load) (?:my )?\#(marker) (.+)$"#)
            ?? name(#"^(?:(?:mera|मेरा) )?(.+) \#(marker) (?:kholo|resume karo|restore karo|खोलो|रिज़्यूम करो)$"#) { return .resume(label) }
        if let label = name(#"^(?:delete|forget|remove) (?:my )?(.+) \#(marker)$"#)
            ?? name(#"^(?:delete|forget|remove) (?:my )?\#(marker) (.+)$"#) { return .remove(label) }
        return .clarify
    }
}
