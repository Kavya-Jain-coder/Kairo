import AppKit
import ApplicationServices
import Synchronization

/// Only the serial Hands queue enables and expires accessibility sessions.
/// Only process identifiers and timestamps are shared between callbacks.
/// Never keep a lock across an interprocess accessibility call.
final class AccessibilitySessions: Sendable {
    private struct Entry: Sendable {
        let pid: pid_t
        let web: Bool
        let launched: Date?
        let enabled: Date
        var used: Date
    }
    private let entries = Mutex<[pid_t: Entry]>([:])

    /// Returns the remaining warm-up time in seconds.
    @discardableResult
    func enable(_ pid: pid_t, launched: Date?, web: Bool) -> TimeInterval {
        let now = Date()
        if let start = entries.withLock({ state -> Date? in
            guard let entry = state[pid], entry.launched == launched else { return nil }
            state[pid]?.used = now
            return entry.enabled
        }) {
            return max(0, 9 - now.timeIntervalSince(start))
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.5)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if web { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
        entries.withLock { state in
            state[pid] = Entry(pid: pid, web: web, launched: launched, enabled: Date(), used: Date())
        }
        return 9
    }

    func releaseIdle() {
        let cutoff = Date().addingTimeInterval(-590)
        let expired = entries.withLock { state in
            let ids = state.compactMap { $0.value.used < cutoff ? $0.key : nil }
            return ids.compactMap { state.removeValue(forKey: $0) }
        }
        for entry in expired where entry.web {
            guard let launched = entry.launched,
                  let target = NSRunningApplication(processIdentifier: entry.pid),
                  !target.isTerminated, target.launchDate == launched else { continue }
            let app = AXUIElementCreateApplication(entry.pid)
            AXUIElementSetMessagingTimeout(app, 1.5)
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
        }
    }
}
