import AppKit

/// Retain the verified running instance, never reopen or resolve a name at quit time.
@MainActor struct OpenedApp {
    private let app: NSRunningApplication
    private let reference: AppReference
    let name: String

    init?(pid: Int32, url: URL, now: TimeInterval) {
        guard pid != getpid(), let running = NSWorkspace.shared.frontmostApplication,
              running.processIdentifier == pid, running.activationPolicy == .regular,
              running.bundleURL?.standardizedFileURL == url.standardizedFileURL,
              let bundle = running.bundleIdentifier, let label = running.localizedName,
              !label.isEmpty, !label.contains("\n") else { return nil }
        Hands.trackLaunch(running)
        app = running
        name = label
        reference = AppReference(pid: pid, bundle: bundle, revision: Hands.focusRevision, opened: now)
        guard valid(at: now) else { return nil }
    }

    func valid(at now: TimeInterval) -> Bool {
        guard !app.isTerminated, let front = NSWorkspace.shared.frontmostApplication else { return false }
        let target = front.processIdentifier == getpid() ? Hands.target : front
        guard let target, target.isEqual(app) else { return false }
        return reference.matches(pid: target.processIdentifier, bundle: target.bundleIdentifier,
                                 revision: Hands.focusRevision, now: now)
    }

    func quit() async -> Bool {
        #if PROBE
        if MacTools.dry { return false }
        #endif
        guard !ActionScope.stopped, valid(at: ProcessInfo.processInfo.systemUptime),
              ActionScope.current?.accepts(app.processIdentifier) == true, app.terminate() else { return false }
        for _ in 0..<20 where !app.isTerminated {
            if ActionScope.stopped { return false }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        return app.isTerminated
    }
}
