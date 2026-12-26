import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

var checks = 0
func check(_ condition: Bool, _ label: String, line: Int = #line) {
    guard condition else {
        FileHandle.standardError.write(Data("FAIL at line \(line) — \(label)\n".utf8))
        exit(1)
    }
    checks += 1
}

for name in ["Kairo", "KAIRO", "Kai ro", "Kai-ro", "Kyro", "काइरो", "काईरो", "कैरो"] {
    check(Speech.afterWake("Hey \(name), open Notes") == "Open Notes", "wake variant \(name)")
    check(Speech.isNamed("Hello \(name)"), "echo detection \(name)")
    check(Speech.isHush("\(name), stop"), "interrupt \(name)")
}
check(Speech.afterWake("Kairo") == "", "wake without a command")
check(Speech.afterWake("Kairo, Kairo, open Notes") == "Open Notes", "repeated wake")
check(Speech.afterWake("काइरो, समय बताओ") == "समय बताओ", "Hindi wake and request")
check(Speech.isHush("काइरो, रुको"), "Hindi stop")
check(Speech.afterWake("We spoke about Kairo today") == nil, "mid-sentence mention")
check(Speech.afterWake("Kairon open Notes") == nil, "longer name")
check(Speech.afterWake("Cairo is in Egypt") == nil, "avoid city as wake word")
check(Speech.afterWake("Hello. Kairo, open Notes") == "Open Notes", "new sentence wake")
check(Speech.afterWake("Hello. Kairo, open Notes", first: true) == nil, "opening wake only")
check(Roman.from("काइरो") == "Kairo", "Hindi name in captions")
check(Prompt.system.hasPrefix("You are Kairo,") && Prompt.lean(for: "test").hasPrefix("You are Kairo,"), "AI identity")
check(Speech.afterWake("Kairo, Chrome kholo") == "Chrome kholo", "wake and strip")
check(Speech.quick("What time is it?") == .tell("time"), "first-run time check works without AI")
check(Speech.quick("Time kya hai?") == .tell("time"), "first-run Hinglish time check")
check(Speech.quick("Open Notes") == .open("Notes"), "first-run app command")
check(Speech.quick("Kairo, Notes kholo.") == .open("Notes"), "first-run voice command")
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
check(Routine.invocation("Kairo, run routine Study time") == "study time", "typed wake word")
check(try routine.plan() == [.open("Notes"), .volume(25), .timer(25), .mute(true), .mute(false)], "typed plan")
check(try JSONDecoder().decode(Routine.self, from: JSONEncoder().encode(routine)) == routine, "persist")
check(Routine.invocation("Run routine Study time!") == "study time", "English invocation")
check(Routine.invocation("Study time routine chalao") == "study time", "Hinglish invocation")
check(Routine.invocation("पढ़ाई रूटीन चलाओ") == "पढ़ाई", "Hindi invocation")
check(Routine.invocation("tell me about my morning routine") == nil, "no accidental run")
for lines in [[], ["Run routine study"], ["Timer 0 min"], ["timer 181 min"], ["volume 101"], ["volume -2"], ["Open"], ["Open /bin/sh"], ["Open Notes", "Send now"], Array(repeating: "mute", count: 9)] {
    check((try? Routine(name: "Study", lines: lines).plan()) == nil, "reject unsafe or invalid steps")
}
check((try? Routine(name: "Kairo", lines: ["mute"]).plan()) == nil, "reject wake word")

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

func plan(_ text: String, files: Bool = false, deep: Bool = false, follow: Bool = false) -> AutoRoute {
    AutoRoute(text, attached: files, deep: deep, continuingTask: follow)
}
for question in ["Tell me a joke", "Kya haal hai?", "Meri help karo", "Recursion explain karo", "What happened then?", "What is a screenshot?", "Explain recursion",
                 "How do I send an email?", "What is photosynthesis?", "Local weathering means what?", "अभी तुम कैसे हो"] {
    check(plan(question).destination == .local, "ordinary chat \(question)")
}
for task in ["What's on my screen?", "What is on the screen?", "Click the blue button", "Kal ka mausam batao", "कल का मौसम बताओ",
             "इस स्क्रीन को पढ़ो", "Mummy ko WhatsApp pe message bhejo", "Summarize this page",
             "Open Safari and search for scholarships", "What are my meetings tomorrow?", "Read my clipboard",
             "Find the PDF in Downloads", "Set a timer", "Debug this Swift code", "आज की समाचार बताओ"] {
    check(plan(task).destination == .groq, "cloud task \(task)")
}
check(plan("Chrome kholo").tryInstant && plan("volume up", deep: true).tryInstant, "instant actions have priority")
check(!plan("Chrome kholo aur search karo").tryInstant, "do not partially run a compound command")
check(plan("Explain this", files: true).destination == .groq && !plan("Open Notes", files:true).tryInstant, "attachments")
check(plan("hello", deep:true).destination == .groq, "Deep switch")
let privateText = plan("Kairo, ask locally, send a message", deep: true)
check(privateText.destination == .local && !privateText.tryInstant && privateText.text == "send a message", "private override")
check(plan("Ask locally Study routine chalao").explicit, "explicit chat bypasses routines")
check(plan("Local: open Safari").destination == .local && !plan("Local: open Safari").tryInstant, "local chat has no actions")
check(plan("Ask locally explain this", files: true).destination == .blocked, "private attachment fails closed")
check(plan("Local:").destination == .blocked, "empty override")
check(plan("Groq: hello").destination == .groq && plan("ask Groq Hi").text == "Hi", "explicit cloud")
check(plan("Continue").destination == .local && plan("Continue", follow:true).destination == .groq, "short continuation")
check(plan("Tell me a joke", follow:true).destination == .local, "do not forward unrelated follow-ups")

var hybrid = Settings()
hybrid.service = Service(id:"groq", wire:"openai", base:"https://api.groq.com/openai/v1", model:"test")
check(hybrid.canSwitch && !hybrid.automatic, "Groq requires opt in")
hybrid.automatic = true
func roundTrip(_ s: Settings) throws -> Settings {
    try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
}
let restoredHybrid = try roundTrip(hybrid)
check(restoredHybrid.automatic, "remember opt-in")
hybrid.service.base = "https://example.org/v1"
let invalid = try roundTrip(hybrid)
check(!invalid.automatic, "no routing to custom Groq host")
hybrid.service = preset
let manual = try roundTrip(hybrid)
check(!manual.automatic, "manual service")
let oldSettings = try JSONDecoder().decode(Settings.self, from: Data("{}".utf8))
check(!oldSettings.automatic, "old settings remain manual")

var chat = LocalChat()
for i in 1...5 { chat.remember("question \(i)", "answer \(i)") }
let request = try chat.request("hello", loose: false)
check(request.url?.absoluteString == "http://127.0.0.1:11434/api/chat", "local endpoint")
check(request.value(forHTTPHeaderField:"Authorization") == nil, "no Groq key in local chat")
let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
let messages = body["messages"] as! [[String:String]]
check(messages.count == 8 && messages[1]["content"] == "question 3" && messages.last?["content"] == "hello", "bounded separate chat history")
check(body["tools"] == nil && body["model"] as? String == "qwen3:1.7b" && body["think"] as? Bool == false, "small chat model without tools")
check((body["options"] as? [String:Int])?["num_ctx"] == 2048, "limited context")
let answer = try LocalChat.decode(Data(#"{"message":{"content":"<say>Hello</say>","tool_calls":[{}]}}"#.utf8), status:200)
check(answer == "<say>Hello</say>", "accept text only")
do {
    _ = try LocalChat.decode(Data(), status:404)
    check(false, "missing model")
} catch let issue as LocalChat.Issue {
    check(issue.message.contains("ollama pull qwen3:1.7b"), "actionable model error")
}
print("Passed \(checks) checks")
