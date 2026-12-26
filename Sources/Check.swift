import AppKit
import AVFoundation

/// `Jarvis --check <file>`: can this copy of Jarvis hear, see and read the apps that are open, and how long does reading take?
/// It writes counts and times only: never a name, a word or a number that an app shows.
enum Check {
    static func run(to path: String?) -> Never {
        let out = URL(fileURLWithPath: path ?? NSTemporaryDirectory() + "jarvis-check.txt"); var lines: [String] = []
        func say(_ s: String) { lines.append(s); try? (lines.joined(separator: "\n") + "\n").write(to: out, atomically: true, encoding: .utf8) }
        let v = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        say("Jarvis check, build \(v)")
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
