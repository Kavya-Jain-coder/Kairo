import Foundation
import os

/// What happened and how long it took, kept in the Mac's own log so that "why was that slow?" has an answer later.
/// Only names, counts and times: never what was said, typed or read.
enum Trace {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "local.jarvis.assistant", category: "trace") // a test build writes under its own name
    static func note(_ what: String, _ detail: String = "") {
        log.notice("\(what, privacy: .public) \(detail, privacy: .public)")
        #if PROBE
        if ProcessInfo.processInfo.environment["JARVIS_TRACE"] != nil { print("TRACE \(what) \(detail)") }
        #endif
    }
    static func ms(_ since: Date) -> String { "\(Int(-since.timeIntervalSinceNow * 1000))ms" }
}
