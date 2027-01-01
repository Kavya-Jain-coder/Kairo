import Foundation

extension Example {
    // Compare targets, terms and literal bodies in memory. A correct category
    // with the wrong folder or recipient is a miss. Never log a parsed payload.
    func classifyRoute(_ input: String) -> String {
        let route = AutoRoute(input, attached: false, deep: false)
        func match(_ kind: String, _ label: String, _ parts: String...) -> String {
            guard mode == kind else { return "wrong.route" }
            guard label == expected else { return label }
            return details == parts ? label : "wrong.details"
        }
        switch route.destination {
        case .messageReminder: return "reminder.private"
        case .personal: return "personal"
        case .workspace: return "workspace"
        case .search(.files(let folder, let query)):
            guard let term = query.name, query == FileQuery(name: term) else { return "wrong.details" }
            return match("search", "files", folder.rawValue, term)
        case .search(.reveal): return "finder.reveal"
        case .search(.copyPath): return "finder.copyPath"
        case .search(.resultHelp): return "finder.clarify"
        case .search(.filters): return "search.filters"
        case .search(.unsupported): return match("search", "unsupported")
        case .search(.clarify): return match("search", "clarify")
        case .search(.playback), .search(.externalPlayer): return "playback.clarify"
        case .search(.web), .search(.reviewGoogle): return "web"
        case .dictation(.type(let body)): return match("dictation", "type", body)
        case .dictation(.message(let to, let body, let app)):
            guard app == nil else { return "wrong.channel" }
            return match("dictation", "message", to, body)
        case .dictation(.clarify): return match("dictation", "clarify")
        case .routine(.run(let key)): return match("routine", "run", key)
        case .routine(.review(let key)): return match("routine", "review", key)
        case .local: return "local.fallback"
        case .groq: return "cloud.fallback"
        case .clarify: return "generic.clarify"
        case .dictation(.attachment), .search(.attachment): return "attachment"
        case .blocked, .routine(.blocked), .dictation(.cancelled), .search(.blocked): return "blocked"
        }
    }
}
