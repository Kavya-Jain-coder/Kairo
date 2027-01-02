import AppKit
import AVFoundation

/// `Kairo --check <file>`: can this copy of Kairo hear, see and read the apps that are open, and how long does reading take?
/// It writes counts and times only: never a name, a word or a number that an app shows.
enum Check {
    static func run(to path: String?) -> Never {
        let out = URL(fileURLWithPath: path ?? NSTemporaryDirectory() + "kairo-check.txt"); var lines: [String] = []
        func say(_ s: String) { lines.append(s); try? (lines.joined(separator: "\n") + "\n").write(to: out, atomically: true, encoding: .utf8) }
        let v = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        say("Kairo check, build \(v)")
        say("accessibility \(AXIsProcessTrusted() ? "on" : "OFF"), microphone \(["not asked", "restricted", "DENIED", "allowed"][AVCaptureDevice.authorizationStatus(for: .audio).rawValue]), screen recording \(CGPreflightScreenCaptureAccess() ? "on" : "off")")
        guard AXIsProcessTrusted() else { say("cannot read apps without accessibility"); exit(2) }
        Task {
            let hands = Hands(), mine = getpid()
            let wanted = ["com.google.Chrome", "com.apple.Safari", "net.whatsapp.WhatsApp", "com.apple.MobileSMS", "com.apple.Notes", "com.apple.finder"]
            var apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != mine && wanted.contains($0.bundleIdentifier ?? "") }
            if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != mine, !apps.contains(front), !Hands.isClosed(front.bundleIdentifier ?? "") { apps.append(front) }
            for a in apps {
                let kind = Hands.isBrowser(a.bundleIdentifier ?? "") ? "browser" : Hands.isChat(a.bundleIdentifier ?? "") ? "chat" : "app"
                for round in ["first", "again"] {
                    let t = Date(); let r = try? await hands.look(a)
                    if round == "first", kind == "browser" { try? await Task.sleep(nanoseconds: 1_000_000_000) }
                    say("\(kind) \(wanted.firstIndex(of: a.bundleIdentifier ?? "").map { ["Chrome", "Safari", "WhatsApp", "Messages", "Notes", "Finder"][$0] } ?? "the app in front") \(round): \(String(format: "%.2f", -t.timeIntervalSinceNow))s, \(r == nil ? "NOT READABLE" : "\(r!.count) characters"), \(hands.census)")
                }
            }
            say("done"); exit(0)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { say("gave up after a minute"); exit(3) }
        dispatchMain()
    }
}

/// Standalone speaker test. Run before creating the app delegate so no
/// microphone, account, wake listener or automation service is started.
@MainActor
enum VoiceCheck {
    static func run() -> Never {
        let voice = Voice()
        let clock = ProcessInfo.processInfo.systemUptime
        let switching = CommandLine.arguments.contains("--switch-output")
        var completed = 0
        var started = false
        voice.onChunk = { _, duration in
            if !started && completed == 0 {
                let ms = Int((ProcessInfo.processInfo.systemUptime - clock) * 1000)
                print("First speech scheduled after \(ms) ms in the voice check. Audible output requires a listener.")
            }
            started = true
            print("Reply \(completed + 1) scheduled · \(Int(duration * 1000)) ms of speech")
            fflush(stdout)
        }
        voice.onOutputFailure = {
            print("Reply \(completed + 1) failed during synthesis or playback.")
            exit(1)
        }
        voice.onQuiet = {
            guard started else { print("No speech was scheduled."); exit(1) }
            completed += 1
            if completed == 2 {
                print("Both playback callbacks finished. Only you can confirm whether both were audible.")
                exit(0)
            }
            started = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                voice.say("This is the second reply.")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
            print("Voice check timed out.")
            exit(2)
        }
        print("Listen for two replies. This check uses only the speaker.")
        fflush(stdout)
        voice.say(switching ? "This is the first reply, and now you can disconnect the headphones and check whether you hear the rest of this sentence on your Mac." : "This is the first reply.")
        RunLoop.main.run()
        exit(2)
    }
}
