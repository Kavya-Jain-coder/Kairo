import Foundation

/// The portable part of an instant action. Only device-specific commands
/// need the Mac adapter. A clock answer reads the time when it runs.
struct InstantCommand {
    typealias Result = (ok: Bool, en: String, hi: String)
    let now, what: String
    var aloud = false
    var exactApp: URL?
    let run: @MainActor () async -> Result

    static func clock(_ item: String) -> Self {
        Self(now: item == "time" ? "The time" : "The date", what: "", aloud: true) {
            let answer = Speech.told(item)
            return (true, answer.en, answer.hi)
        }
    }
}

/// The controller makes one decision before starting a turn. A review,
/// follow-up or missing permission cannot fall through to a model.
@MainActor struct CommandPlan {
    enum Operation {
        case workflow(WorkflowPlan)
        case follow(ReferenceIntent)
        case instant(InstantCommand, remember: Bool)
        case missing(Speech.Quick.Missing)
        case routed(AutoRoute)
        case selectedProvider
    }

    let operation: Operation
    let informational: Bool
    let display: String
    let canReferenceTarget: Bool
    let resetCloudContext: Bool
    let routeLabel: String?
    let trace: String

    /// nil represents a spoken acknowledgement. It consumes neither a turn
    /// nor a pending file selection. Stop and approval replies take priority
    /// in the controller before planning.
    init?(_ text: String, spoken: Bool, automatic: Bool, attached: Bool,
          deep: Bool, continuingTask: Bool, personalKeys: Set<String>,
          selectedRoutine: Routine?, consent: Speech.Consent?,
          resolveDevice: (Speech.Quick) -> InstantCommand?) {
        if selectedRoutine == nil, let request = WorkflowPlan.read(text, attached: attached) {
            operation = .workflow(request)
            informational = false
            display = "Local task plan"
            canReferenceTarget = false
            resetCloudContext = true
            routeLabel = "On Mac · Task plan"
            trace = "built-in"
            return
        }
        let plan = selectedRoutine.map(AutoRoute.init(routine:)) ??
            AutoRoute(text, attached: attached, deep: deep, continuingTask: continuingTask, personalKeys: personalKeys)
        let route = automatic || plan.handledOnDevice || plan.exactLaunch ? plan : nil
        let heard = !plan.handledOnDevice && !attached && spoken ? Speech.quick(text) : nil
        if heard == .nothing { return nil }
        let reference = plan.handledOnDevice || route?.explicit == true ? nil : ReferenceIntent.parse(text)
        if case .routine(let request) = plan.destination {
            informational = request == .blocked
        } else {
            informational = consent != nil || !plan.reviewedLiteral &&
                (Speech.blocksActions(text) || (reference != nil && reference != .closeApp))
        }

        let candidate: Speech.Quick?
        if case let .search(search) = plan.destination {
            candidate = search.instant
        } else if !plan.handledOnDevice && !attached && reference == nil && route?.tryInstant != false {
            candidate = spoken ? heard : Speech.quick(text)
        } else {
            candidate = nil
        }

        let instant: InstantCommand?
        if case .tell(let item)? = candidate {
            instant = .clock(item)
        } else {
            instant = candidate.flatMap(resolveDevice)
        }
        let missing = instant == nil && !plan.isSearch ? candidate?.missingRequirement : nil
        if let reference { operation = .follow(reference) }
        else if let instant { operation = .instant(instant, remember: !plan.handledOnDevice) }
        else if let missing { operation = .missing(missing) }
        else if let route { operation = .routed(route) }
        else { operation = .selectedProvider }

        // Only a request that can use tools can authorize a later app target.
        canReferenceTarget = !plan.handledOnDevice && reference == nil && missing == nil && !informational &&
            (route == nil || route?.destination == .groq || instant != nil)
        switch plan.destination {
        case .personal: display = "Personal memory"
        case .workspace: display = "Workspace"
        default: display = text
        }
        resetCloudContext = route != nil
        if plan.isSearch { routeLabel = instant == nil ? "On Mac · Search" : "Web · Search" }
        else if route != nil && (instant != nil || missing != nil) { routeLabel = "On Mac · Command" }
        else { routeLabel = nil }
        if plan.handledOnDevice || missing != nil { trace = "built-in" }
        else if reference != nil { trace = "follow-up" }
        else { trace = instant.map { "instant " + $0.now } ?? "model" }
    }
}

extension CommandTurns {
    /// A newer turn may have taken over while the device was working.
    /// Keep the second check and delivery on the same actor without a yield.
    func perform(_ command: InstantCommand, for expected: Int, active: () -> Bool,
                 deliver: (InstantCommand.Result) -> Void) async {
        guard id == expected, active(), !ActionScope.stopped else { return }
        let result = await command.run()
        guard id == expected, active(), !ActionScope.stopped else { return }
        live.finish(expected, result.ok ? .ended : .issue)
        deliver(result)
    }
}
