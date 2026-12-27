import Foundation

/// Contact matching is stricter than control matching. Never rank ties, match
/// message previews, or turn a partial display name into a recipient.
enum RecipientPolicy {
    enum Match: Equatable {
        case missing, unique(Int), ambiguous, incomplete
    }

    static func key(_ raw: String) -> String {
        let text = raw.trimmed.precomposedStringWithCanonicalMapping
        guard !text.isEmpty, text.count <= 160, !raw.contains(where: \.isNewline),
              !text.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0) ||
                  (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value)
              }), text.has("[\\p{L}\\p{N}]") else { return "" }
        return text.lowercased().swap("\\s+", " ")
    }

    static func composer(_ label: String) -> Bool {
        label.has(#"\b(?:messages?|reply|compose|chat|send a text|type here)\b|संदेश|मैसेज|जवाब"#)
    }

    private static func head(_ name: String) -> String {
        key(String(name.prefix { $0 != "," && !$0.isNewline }))
    }

    static func resolve(_ request: String, rows: [String], complete: Bool = true, openHeader: Bool = false) -> Match {
        guard complete else { return .incomplete }
        let wanted = key(request)
        guard !wanted.isEmpty else { return .missing }
        var matches = [Int]()
        for (index, row) in rows.enumerated() {
            let label = head(row)
            if label == wanted || label.hasPrefix(wanted + " ") ||
                label.hasPrefix(wanted + "—") || label.hasPrefix(wanted + "–") || label.hasPrefix(wanted + "-") ||
                label.hasPrefix(wanted + "(") {
                matches.append(index)
            }
        }
        guard matches.count <= 1 else { return .ambiguous }
        guard let index = matches.first else { return .missing }
        guard head(rows[index]) == wanted else { return openHeader ? .ambiguous : .missing }
        return .unique(index)
    }

    /// Only an explicit address, not a widget ID or a guessed profile URL,
    /// can substitute for a separate on-screen identity check.
    static func address(_ raw: String) -> String? {
        let value = key(raw)
        if value.has(#"^\+[1-9][0-9]{7,14}$"#) { return value }
        if value.has(#"^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$"#) { return value }
        return nil
    }

    static func destination(_ url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(),
              ["tel", "mailto"].contains(scheme), url.query == nil, url.fragment == nil,
              let value = String(url.absoluteString.dropFirst(scheme.count + 1)).removingPercentEncoding,
              let id = address(value), (scheme == "tel") == id.hasPrefix("+") else { return nil }
        return id
    }

    /// All values stay in memory for this one action. UI identifiers are
    /// continuity signals only. They are often identical across conversations.
    struct Identity: Equatable {
        let name: String
        let identifier: String
        let link: URL?
        let selectedRowID: String?
        let selectedLink: URL?

        init?(heading: String, requested: String, identifier: String, link: URL?, selectedRowID: String?, selectedLink: URL? = nil) {
            let label = key(heading)
            let target = key(requested)
            guard !label.isEmpty, !target.isEmpty, label == target,
                  !["search", "messages", "chat", "message", "chats", "contacts", "new message"].contains(label)
            else { return nil }
            let addresses = [address(target), destination(link), destination(selectedLink)].compactMap { $0 }
            guard Set(addresses).count <= 1 else { return nil }
            self.name = heading.trimmed
            self.identifier = identifier
            self.link = link
            self.selectedRowID = selectedRowID
            self.selectedLink = selectedLink
        }

        var visibleAddress: String? { destination(link) ?? destination(selectedLink) }

        func matchesSelection(_ selectedAddress: String?) -> Bool {
            guard let selectedAddress else { return true }
            return visibleAddress == selectedAddress
        }

        var requiresReview: Bool {
            guard let explicit = address(name) else { return true }
            return destination(link) != explicit
        }
    }
}
