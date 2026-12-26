import Foundation

var checks = 0
func check(_ condition: Bool, _ label: String, line: Int = #line) {
    guard condition else {
        FileHandle.standardError.write(Data("FAIL at line \(line) — \(label)\n".utf8))
        exit(1)
    }
    checks += 1
}

check(Speech.afterWake("Jarvis, Chrome kholo") == "Chrome kholo", "wake and strip")
check(Speech.afterWake("Please open Notes") == nil, "wake word required")
check(Speech.quick("ek kaam karo Chrome kholo") == .open("Chrome"), "Hinglish app")
check(Speech.quick("naya tab") == .keys("newtab"), "new tab")
check(Speech.quick("Mummy ko WhatsApp par message karo ki main aa raha hoon") == nil, "messaging needs reasoning")
check(Speech.isHush("bas karo"), "local stop")
check(!Speech.isHush("don't stop the music"), "no partial stop")
check(Speech.consent("haan bhej do", to: "Mummy ko bhej do") == .yes, "consent")
check(Speech.consent("nahi") == .no, "refusal")
check(Speech.consent("yes but change the message") == nil, "correction")
check(Speech.consent("scroll down") == nil, "aside")

let reply = "<say>Hello there.</say>**Details**"
for cut in 0...reply.count {
    var splitter = Splitter()
    var parts = splitter.feed(String(reply.prefix(cut)))
    parts += splitter.feed(String(reply.dropFirst(cut)))
    parts += splitter.finish()
    var speech = "", screen = ""
    for part in parts {
        switch part { case .say(let s): speech += s; case .show(let s): screen += s }
    }
    check(speech.trimmed == "Hello there." && screen.trimmed == "**Details**", "stream cut \(cut)")
}

let previous = try JSONDecoder().decode(Settings.self, from: Data(#"{"name":"Test","widget":true,"wake":false}"#.utf8))
check(previous.routines.isEmpty && previous.name == "Test" && !previous.wake, "old settings retain preferences")
var settings = previous
let routine = Routine(name: "Study time", lines: ["Open Notes", "Volume 25%", "Timer 25 min", "Mute", "Unmute"])
settings.routines = [routine]
let restored = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings))
check(restored.routines == [routine], "persist routines in settings")
check(Routine.invocation("Jarvis, run routine Study time") == "study time", "typed wake word")
check(try routine.plan() == [.open("Notes"), .volume(25), .timer(25), .mute(true), .mute(false)], "typed plan")
check(try JSONDecoder().decode(Routine.self, from: JSONEncoder().encode(routine)) == routine, "persist")
check(Routine.invocation("Run routine Study time!") == "study time", "English invocation")
check(Routine.invocation("Study time routine chalao") == "study time", "Hinglish invocation")
check(Routine.invocation("पढ़ाई रूटीन चलाओ") == "पढ़ाई", "Hindi invocation")
check(Routine.invocation("tell me about my morning routine") == nil, "no accidental run")
for lines in [[], ["Run routine study"], ["Timer 0 min"], ["timer 181 min"], ["volume 101"], ["volume -2"], ["Open"], ["Open /bin/sh"], ["Open Notes", "Send now"], Array(repeating: "mute", count: 9)] {
    check((try? Routine(name: "Study", lines: lines).plan()) == nil, "reject unsafe or invalid steps")
}
check((try? Routine(name: "Jarvis", lines: ["mute"]).plan()) == nil, "reject wake word")

let first = ActionScope(), next = ActionScope()
ActionScope.$current.withValue(first) {
    check(!ActionScope.stopped, "new request")
    first.stop()
    check(ActionScope.stopped, "stop")
    ActionScope.$current.withValue(next) { check(!ActionScope.stopped, "fresh request") }
    check((try? ActionScope.check()) == nil, "old work stays cancelled")
}
check(next.reserveSend(), "first send")
check(!next.reserveSend(), "reject a repeated send")
check(!first.reserveSend(), "no send after cancellation")
check(Draft.recipient("Mummy", matches: "MUMMY"), "case-insensitive recipient")
check(!Draft.recipient("Sam", matches: "Sam Taylor"), "no partial recipient")
check(!Draft.recipient("Sam", matches: "Sam and friends"), "no group confusion")
check(!Draft.recipient("राज", matches: "राजा"), "preserve Hindi vowels")
let target = ScreenTarget(bounds: .zero, pid: 10, captured: 1)
check(target.usable(by: 10, at: 2), "target valid")
check(!target.usable(by: 11, at: 2), "changed target")
check(!target.usable(by: 10, at: 32), "expired screenshot")
check(Draft.matches("Hi\r\nthere", "Hi\nthere"), "line endings")
check(!Draft.matches("", ""), "no unreadable draft")
check(!Draft.matches("a whole different text", "text"), "full comparison")
check(Draft.outcome(before: "Hi", after: nil).contains("Do not retry"), "lost focus")
check(Draft.outcome(before: "Hi", after: "Hi").contains("Do not retry"), "draft remains")
check(Draft.outcome(before: "Hi", after: "").contains("Delivery is not confirmed"), "no delivery claim")

let preset = Service(id: "openai", wire: "openai", base: "https://api.openai.com/v1", model: "test")
check(preset.request("/models", key: "test")?.value(forHTTPHeaderField: "Authorization") == "Bearer test", "provider request")
var changed = preset
changed.base = "https://example.org"
check(changed.request("/models", key: "test") == nil, "refuse credential redirection")
let official = "https://api.openai.com/v1"
check(Endpoint.accepts(id: "openai", base: official, preset: official), "provider")
check(!Endpoint.accepts(id: "openai", base: "https://another.example", preset: official), "changed preset")
check(Endpoint.accepts(id: "ollama", base: "http://localhost:11434/v1", preset: ""), "local")
check(!Endpoint.accepts(id: "ollama", base: "https://cloud.example/v1", preset: ""), "Ollama stays local")
check(Endpoint.account("custom", "https://a.example/v1") != Endpoint.account("custom", "https://b.example/v1"), "key separation")
for url in ["http://cloud.example", "http://localhost.example", "https://me@example.org", "https://example.org/?a=1", "file:///tmp"] {
    check(!Endpoint.accepts(id: "custom", base: url, preset: ""), "reject \(url)")
}
print("Passed \(checks) checks")
