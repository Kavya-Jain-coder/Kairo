import Foundation

/// Only compare built-in meanings. No tools, app lookup, stored preferences or model.
struct PracticePreview: Equatable {
    let label: String
    let comparable: Bool
    let protective: Bool

    init(_ label: String, comparable: Bool = false, protective: Bool = false) {
        self.label = label
        self.comparable = comparable
        self.protective = protective
    }

    static func read(_ raw: String) -> Self {
        guard raw.utf8.count <= 640, !raw.has(#"[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]"#) else {
            return Self("Try one short sentence")
        }
        let input = Speech.spokenInput(raw)
        guard !input.isEmpty else { return Self("No command heard") }
        if Speech.isHush(input) { return Self("Stop listening", comparable: true, protective: true) }
        if PermissionReply.evaluate(raw, manual: false) == .deny {
            return Self("Refusal", comparable: true, protective: true)
        }
        if Speech.consent(input) != nil { return Self("No permission card in practice") }
        if let plan = WorkflowPlan.read(input, attached: false) {
            switch plan {
            case .steps(let list): return Self("Review task · " + list.map(\.title).joined(separator: " → "))
            case .refused: return Self("Task needs clarification", protective: true)
            }
        }
        let route = AutoRoute(input, attached: false, deep: false)
        if route.explicit { return Self("AI is off in practice") }
        switch route.destination {
        case .personal(.save), .personal(.correct), .personal(.forget), .personal(.note):
            return Self("Personal memory needs a review")
        case .messageReminder: return Self("Private reminder · Use Reminders")
        case .dictation(.type): return Self("Dictation needs a review")
        case .dictation(.message): return Self("Message needs a review")
        case .workspace(.capture(let name)): return Self("Save workspace · " + name, comparable: true)
        case .workspace(.resume(let name)): return Self("Resume workspace · " + name, comparable: true)
        case .workspace(.remove(let name)): return Self("Remove workspace · " + name, comparable: true)
        case .search(.files(let folder, let query)):
            return Self("Find in " + folder.rawValue + " · " + query.summary, comparable: true)
        case .search(.reveal(let number)): return Self("Review result \(number) in Finder", comparable: true)
        case .search(.copyPath(let number)):
            let name = number.map { "result \($0)" } ?? "one file"
            return Self("Review full path for " + name, comparable: true)
        case .search(.resultHelp): return Self("Name one result to show in Finder or copy its path")
        case .search(.filters): return Self("Check file type and filters · Use 1 to 12")
        case .search(.clarify): return Self("Search needs a destination")
        case .search(.playback): return Self("Playback needs a destination")
        case .search(.externalPlayer): return Self("Use the named player · No web lookup")
        case .search(.web("youtubePlay", let query)): return Self("Play on YouTube · " + query, comparable: true)
        case .personal(.clarify), .dictation(.clarify), .workspace(.clarify):
            return Self("Private request · Please rephrase")
        default: break
        }
        guard !Speech.blocksActions(input) else { return Self("Action blocked", protective: true) }
        guard route.tryInstant, let command = Speech.quick(input) else {
            return Self("No built-in match here")
        }
        return describe(command)
    }

    private static func describe(_ command: Speech.Quick) -> Self {
        let label: String
        switch command {
        case .tell(let item): label = "Read " + item
        case .open(let app): label = "Open " + app
        case .close(let app): label = "Close " + app
        case .volume(let action): label = "Volume · " + action
        case .music(let action): label = "Music · " + action
        case .scroll(let direction): label = "Scroll " + direction
        case .keys(let name): label = "Shortcut · " + (Speech.shortcuts[name]?.keys ?? name)
        case .find(let site, let query): label = "Search " + site + " · " + query
        case .nothing: return Self("Acknowledgement")
        }
        return Self(label, comparable: true)
    }
}
