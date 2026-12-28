import AppKit

#if PROBE // a test build runs only its script: opened any other way it leaves at once, and a crash shows no window on the person's screen
if ProcessInfo.processInfo.environment["KAIRO_PROBE"] == nil { exit(0) }
NSSetUncaughtExceptionHandler { e in print("CRASH \(e.name.rawValue): \(e.reason ?? "")\n" + e.callStackSymbols.prefix(16).joined(separator: "\n")); fflush(stdout); _exit(134) }
for s in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE] { signal(s) { n in var f = [UnsafeMutableRawPointer?](repeating: nil, count: 24); let c = backtrace(&f, 24); print("CRASH signal \(n)"); fflush(stdout); backtrace_symbols_fd(&f, c, 1); _exit(128 + n) } }
#endif
if CommandLine.arguments.dropFirst().first == "--check-voice" { MainActor.assumeIsolated { VoiceCheck.run() } }
if let i = CommandLine.arguments.firstIndex(of: "--check") { Check.run(to: CommandLine.arguments.dropFirst(i + 1).first) } // a self-test that writes counts and times, then leaves
signal(SIGPIPE, SIG_IGN) // a closed pipe to Claude is handled where it is written to
let delegate = MainActor.assumeIsolated { AppDelegate() }
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.run()
