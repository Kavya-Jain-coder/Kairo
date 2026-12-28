import Foundation

extension Kairo {
    // MARK: Personal routines

    private func routineError(_ message: String) { ui(["t": "routineResult", "error": message]) }

    func saveRoutine(_ old: String, _ name: String, _ steps: String) {
        let r = Routine(name: name.trimmed, lines: steps.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty })
        var list = store.settings.routines
        if list.contains(where: { $0.name != old && Routine.normalize($0.name) == Routine.normalize(r.name) }) {
            return routineError("This name is already in use.")
        }
        do { _ = try prepare(r) }
        catch { return routineError((error as? Routine.Issue)?.message ?? "Check your steps.") }
        if let i = list.firstIndex(where: { $0.name == old }) { list[i] = r } else { list.append(r) }
        store.settings.routines = list
        pushSettings()
        ui(["t": "routineResult", "saved": r.name])
    }

    func removeRoutine(_ name: String) {
        store.settings.routines.removeAll { $0.name == name }
        pushSettings()
    }

    func runRoutine(_ name: String) {
        guard let saved = store.settings.routines.first(where: { $0.name == name }) else { return }
        ask("Run routine " + saved.name, selectedRoutine: saved)
    }

    /// Resolve every app before the first action so a missing app has no side effects.
    func prepare(_ routine: Routine) throws -> [(String, MacTools.Args)] {
        try routine.plan().map { step -> (String, MacTools.Args) in
            switch step {
            case .open(let name):
                guard let (url, score) = MacTools.match(name), score == 200,
                      let id = Bundle(url: url)?.bundleIdentifier, !Hands.isClosed(id) else {
                    throw Routine.Issue("Choose an installed app by its full name. I cannot open “\(name)” in a routine.")
                }
                return ("open_app", ["name": name])
            case .volume(let level): return ("volume", ["level": level])
            case .mute(let mute): return ("volume", ["mute": mute])
            case .timer(let minutes): return ("timer", ["action": "set", "seconds": minutes * 60, "label": routine.name])
            }
        }
    }
}
