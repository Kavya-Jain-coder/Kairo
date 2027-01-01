import Foundation
import Synchronization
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
for transcript in ["Kairo what is the time right now", "Kairo, what is the time right now?",
                   "What time is it right now?", "Hey Kairo, what's the time right now?",
                   "Kairo, what’s the time right now?", "Whats the time right now",
                   "Kairo, what is time right now?", "What is the current time right now?",
                   "What is the time, right now please?", "Tell me the time right now.",
                   "What time is it right now, please?", "Kairo, what is the time now?"] {
    for input in [transcript, Speech.spokenInput(transcript)] {
        check(AutoRoute(input, attached: false, deep: false).tryInstant &&
              Routine.invocation(input) == nil && Speech.quick(input) == .tell("time"),
              "answer on the Mac clock for \(input)")
    }
}
for phrase in ["What is the time right now in London?", "What time is it in Paris right now?",
               "What time is it right now and open Notes", "Don't tell me the time right now",
               "What is the time right", "What is the time right now for my meeting?"] {
    check(Speech.quick(phrase) == nil, "do not infer local time for \(phrase)")
}
for phrase in ["Is it right to open Chrome?", "Is it right now to send this?",
               "What time is it right now and is it right to open Chrome?"] {
    check(Speech.blocksActions(phrase), "keep action guard for \(phrase)")
}
check(!AutoRoute("What is the time right now?", attached: true, deep: false).tryInstant,
      "preserve attachment routing")
check(!AutoRoute("Ask Groq, what is the time right now?", attached: false, deep: false).tryInstant,
      "respect an explicit model request")
check(Speech.quick("Time kya hai?") == .tell("time"), "first-run Hinglish time check")
check(Speech.quick("Open Notes") == .open("Notes"), "first-run app command")
check(Speech.quick("Kairo, Notes kholo.") == .open("Notes"), "first-run voice command")
check(Speech.afterWake("Please open Notes") == nil, "wake word required")
check(Speech.quick("ek kaam karo Chrome kholo") == .open("Chrome"), "Hinglish app")
check(Speech.quick("काइरो, क्रोम खोलो।") == .open("Chrome"), "Hindi wake and instant command")
check(Speech.quick("Chrome खोलो") == .open("Chrome"), "mixed-script command")
check(Speech.quick("कृपया नया टैब") == .keys("newtab"), "polite Hindi shortcut")
check(Speech.quick("समय क्या है?") == .tell("time"), "Hindi time question")
for transcript in ["samay Batao", "Kairo, samay batao.", "Samay bata do", "waqt batao",
                   "समय बताओ", "samay बताओ", "समय batao", "time batao", "Samay kya hai?"] {
    let input = Speech.spokenInput(transcript)
    check(AutoRoute(input, attached: false, deep: false).tryInstant && Speech.quick(input) == .tell("time"),
          "spoken time request \(transcript)")
}
for question in ["Kya time ho rha h", "Kya time ho raha hai?", "Abhi kya time ho raha hai",
                 "Kairo, kya time hora hai?", "Suno Kairo, kya time ho ra hai?",
                 "Time kya ho rha h", "Kya time hai?", "Kya samay ho raha hai?",
                 "Kya waqt hua h", "Kya taim ho raha he", "Kya time horaha hai",
                 "क्या टाइम हो रहा है?", "अभी क्या समय हो रहा है।", "टाइम क्या हो रहा है?",
                 "काइरो, क्या time हो रहा है?", "Abhi kya टाइम ho raha hai?"] {
    for input in [question, Speech.spokenInput(question)] {
        let route = AutoRoute(input, attached: false, deep: false)
        check(route.tryInstant && !route.handledOnDevice && Speech.quick(input) == .tell("time"),
              "resolve a whole clock question locally \(input)")
        check(PermissionReply.evaluate(input, manual: false) == .pending, "a time question cannot approve")
    }
}
for other in ["Kya time ho rha h London mein?", "Paris mein kya time ho raha hai",
              "Kya time ho raha hai meeting ka?", "Kya time ho raha hai aur Notes kholo",
              "Kya time ho rha h mat batao", "Kya time ho rha", "क्या समय हो रहा है लंदन में?",
              "हो खोलो", "रहा खोलो", "Type the words kya time ho rha h",
              "Message Asha saying kya time ho rha h"] {
    check(Speech.quick(other) == nil, "do not extract a clock command or app target \(other)")
}
check(DictationIntent.parse("Type the words kya time ho rha h") == .type("kya time ho rha h"),
      "preserve the literal time question")
for phrase in ["samay mat batao", "samay nahi batao", "samay batao aur Chrome kholo", "samay banaavo"] {
    check(Speech.quick(Speech.spokenInput(phrase)) == nil, "avoid guessing a time request \(phrase)")
}
check(Speech.afterWake("kairo chrome Kholo").map { Speech.quick($0) == .open("Chrome") } == true,
      "recognize wake and Chrome command in the same transcript")
for phrase in ["क्रोम मत खोलो", "नोट्स नहीं खोलो", "क्या क्रोम खोलना सुरक्षित है",
               "काइरो, क्या क्रोम खोलो", "एंटर दबाओ?", "नोट्स खोल दो?", "शायद कॉपी करो"] {
    check(Speech.blocksActions(phrase) && Speech.quick(phrase) == nil, "guard Hindi actions \(phrase)")
}
for phrase in ["गलतीसे क्रोम खोलो", "search समय", "व्हाट्सऐप पर हाँ भेज दो", "नोट्स खोलो फिर कॉपी करो"] {
    check(Speech.quick(phrase) == nil, "preserve original Hindi input \(phrase)")
}
check(Speech.isHush("बस करो") && Speech.consent("बस करो") != .yes, "Hindi stop cannot approve")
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
let sampleDate = Date(timeIntervalSince1970: 1_800_000_000)
// This is the actual transcript that used to fall back to a model.
let todayQuestion = "What's the date of today?"
let dateWindow = FollowUpWindow(spoken: true, completed: true, enabled: true, seconds: 20, now: 1)
for phrase in [todayQuestion, "Kairo, what’s the date of today?", "Whats the date of today",
               "What is the date of today?", "What's the date for today?", "Tell me the date of today.",
               "What's the date today?", "What's the date to day?", "What's today's date?",
               "Whats todays date", "What is today date", "Tell me today's date",
               "What's the current date?", "What's the date today right now?", "What day is today?",
               "What the date today", "Aaj ki date kya hai?", "आज की तारीख क्या है"] {
    for line in [phrase, Speech.spokenInput(phrase)] {
        let plan = AutoRoute(line, attached: false, deep: true, continuingTask: true)
        check(plan.tryInstant && !plan.handledOnDevice && ReferenceIntent.parse(line) == nil &&
              Speech.quick(line) == .tell("date"), "date must run before a model \(line)")
        check(dateWindow?.next(line, now: 2, answeringQuestion: false, explicit: false) == .submit, "date follow-up \(line)")
        check(PracticePreview.read(line).label == "Read date", "date practice \(line)")
    }
}
for text in ["What's the date of today's meeting?", "What is the date of my exam?", "What's the date today in Japan?",
             "What's the date of today in London?", "What date is it tomorrow?", "Don't tell me today's date",
             "Tell me the date of today and send a message", "What was the date yesterday?"] {
    check(Speech.quick(text) == nil, "unrelated request must not read local date \(text)")
}
for prefix in ["Ask Groq, ", "Local: "] {
    check(!AutoRoute(prefix + todayQuestion, attached: false, deep: false).tryInstant, "explicit provider for date")
}
check(!AutoRoute(todayQuestion, attached: true, deep: false).tryInstant, "date with attached file")
do {
    let midnight = ISO8601DateFormatter().date(from: "2027-12-31T18:30:00Z")!
    let india = TimeZone(identifier: "Asia/Kolkata")!
    let before = Speech.told("date", at: midnight.addingTimeInterval(-1), timeZone: india)
    let after = Speech.told("date", at: midnight, timeZone: india)
    let utc = Speech.told("date", at: midnight, timeZone: TimeZone(secondsFromGMT: 0)!)
    check(before.en == "Today is Friday, 31 December 2027." && utc.en == before.en, "same instant, previous day in UTC")
    check(after.en == "Today is Saturday, 1 January 2028.", "local year rolls at midnight")
    check(after.hi.contains("शनिवार") && after.hi.contains("January 2028") && after.show.contains("1 January 2028"), "date speech and display agree")
    let leap = ISO8601DateFormatter().date(from: "2028-02-29T09:00:00Z")!
    check(Speech.told("date", at: leap, timeZone: india).en.contains("29 February 2028"), "leap date")
}
let clockWords = Speech.told("time", at: sampleDate)
check(Speech.ClockExample.allCases.map { $0.answer(at: sampleDate) } == [clockWords.en, clockWords.hi, clockWords.show], "three local clock examples")
check(Speech.ClockExample(rawValue: "open Notes") == nil, "example selectors are not commands")
let freshInstall = Settings()
check(freshInstall.welcomePending && !freshInstall.wake && !freshInstall.follow, "new installations start without background listening")
check(!previous.welcomePending && previous.follow, "existing users keep their original follow-up default")
check(!previous.showWindowOnLaunch && !freshInstall.showWindowOnLaunch, "keep the floating-only launch default")
check(!previous.opensWindow(login: false, floating: true, welcome: false), "normal launch honours existing widget users")
check(freshInstall.opensWindow(login: false, floating: true, welcome: true), "show Quick start on first launch")
check(previous.opensWindow(login: false, floating: false, welcome: false), "show the window without the widget")
var withWindow = previous
withWindow.showWindowOnLaunch = true
let windowSetting = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(withWindow))
check(windowSetting.opensWindow(login: false, floating: true, welcome: false), "save and restore window preference")
check(!windowSetting.wake && windowSetting.widget, "window preference never changes listening or widget")
for floating in [false, true] {
    for welcome in [false, true] {
        check(!windowSetting.opensWindow(login: true, floating: floating, welcome: welcome), "login stays quiet")
    }
}
let oldOff = try JSONDecoder().decode(Settings.self, from: Data(#"{"wake":false,"follow":false}"#.utf8))
check(!oldOff.wake && !oldOff.follow, "missing legacy widget flag never overrides opt-out")
let oldOn = try JSONDecoder().decode(Settings.self, from: Data(#"{"wake":true,"follow":true,"widget":false}"#.utf8))
check(oldOn.wake && oldOn.follow && !oldOn.widget && !oldOn.welcomePending, "preserve saved listening choices")
let damaged = try JSONDecoder().decode(Settings.self, from: Data(#"{"wake":"yes","follow":1}"#.utf8))
check(!damaged.wake && !damaged.follow, "invalid preferences cannot start listening")
var setupChoice = freshInstall
check(try roundTrip(setupChoice).welcomePending, "guide survives a settings save")
setupChoice.welcomePending = false
check(try !roundTrip(setupChoice).welcomePending, "remember dismissal")
for (code, hint) in [(URLError.Code.cannotConnectToHost, "Open Ollama"), (.timedOut, "too long"), (.networkConnectionLost, "mid-reply")] {
    check(LocalChat.failureMessage(URLError(code)).contains(hint), "Ollama recovery for \(code)")
}
check(LocalChat.failureMessage(LocalChat.Issue(message: "Model missing")) == "Model missing", "retain specific model instructions")
check(!LocalChat.failureMessage(NSError(domain: "private", code: 1, userInfo: [NSLocalizedDescriptionKey: "private"])).contains("private"), "unexpected failures omit raw details")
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
let literals: [(String, DictationIntent)] = [
    ("Message Sam on WhatsApp saying Meet at gate four", .message(to: "Sam", body: "Meet at gate four", app: "whatsapp")),
    ("WhatsApp Sam saying Meet at gate four", .message(to: "Sam", body: "Meet at gate four", app: "whatsapp")),
    ("Send Sam a WhatsApp saying Meet at gate four", .message(to: "Sam", body: "Meet at gate four", app: "whatsapp")),
    ("Sam ko WhatsApp pe message bhejo ki main late hoon", .message(to: "Sam", body: "main late hoon", app: "whatsapp")),
    ("Sam ko WhatsApp pe bhejo ki main late hoon", .message(to: "Sam", body: "main late hoon", app: "whatsapp")),
    ("Please, Whats App Ana-Maria: I can't make it at 4:30!", .message(to: "Ana-Maria", body: "I can't make it at 4:30!", app: "whatsapp")),
    ("रिया को व्हाट्सऐप पर भेजो कि मैं देर से आऊँगी।", .message(to: "रिया", body: "मैं देर से आऊँगी।", app: "whatsapp")),
    ("Message Sam saying I can't come today", .message(to: "Sam", body: "I can't come today", app: nil)),
    ("Send Riya a message saying I will not be late", .message(to: "Riya", body: "I will not be late", app: nil)),
    ("Kairo, send a text to Sam Lee saying I won’t be there.", .message(to: "Sam Lee", body: "I won’t be there.", app: nil)),
    ("Send Sam a text saying that I can't attend", .message(to: "Sam", body: "I can't attend", app: nil)),
    ("Please text Ana-Maria: I'm not joining at 5:30!", .message(to: "Ana-Maria", body: "I'm not joining at 5:30!", app: nil)),
    ("Could you message Aarav saying I don't know. Are you free?", .message(to: "Aarav", body: "I don't know. Are you free?", app: nil)),
    ("Riya ko message bhejo ki main nahi aaunga", .message(to: "Riya", body: "main nahi aaunga", app: nil)),
    ("Mummy ko WhatsApp par message karo ki main aa raha hoon", .message(to: "Mummy", body: "main aa raha hoon", app: "whatsapp")),
    ("Kairo, ज़रा रिया को मैसेज भेजो कि मैं आज नहीं आऊँगा।", .message(to: "रिया", body: "मैं आज नहीं आऊँगा।", app: nil)),
    ("Message Riya on Slack saying I can't make the call.", .message(to: "Riya", body: "I can't make the call.", app: "slack")),
    ("Message Riya saying baad mein baat karte hain", .message(to: "Riya", body: "baad mein baat karte hain", app: nil)),
    ("Type the words do not disturb", .type("do not disturb")),
    ("Type exactly:  Budget  Q4 — No edits, please!", .type("Budget  Q4 — No edits, please!")),
    ("Kairo, type “Don't open Notes.”", .type("Don't open Notes.")),
    ("Type \"stop\"", .type("stop")),
    ("Type the words ki problem kya hai", .type("ki problem kya hai")),
    ("Type karo ki kal nahi aaunga", .type("kal nahi aaunga")),
    ("Type karo main aaj nahi aaunga", .type("main aaj nahi aaunga")),
    ("लिखो कि आज छुट्टी नहीं है।", .type("आज छुट्टी नहीं है।")),
    ("Type the words search my Downloads for invoices", .type("search my Downloads for invoices")),
    ("Type Chrome kholo", .type("Chrome kholo")),
    ("Type the words run routine Study", .type("run routine Study")),
    ("Type Study routine chalao", .type("Study routine chalao")),
    ("Type the words play Mozart", .type("play Mozart")),
    ("Message Sam saying Kairo, open Notes", .message(to: "Sam", body: "Kairo, open Notes", app: nil))
]
let dictationWindow = FollowUpWindow(spoken: true, completed: true, enabled: true, seconds: 20, now: 100)
for (sentence, expected) in literals {
    check(dictationWindow?.next(sentence, now: 101, answeringQuestion: false, explicit: false) == .submit, "wake-free dictation")
    let request = plan(sentence, deep: true, follow: true)
    check(request.destination == .dictation(expected), "dictated payload: \(sentence) got \(request.destination)")
    check(request.reviewedLiteral && request.handledOnDevice && !request.tryInstant && request.text.isEmpty, "review only")
    check(Speech.quick(sentence) == nil && Routine.invocation(sentence) == nil, "no instant action from payload")
    check(plan(Speech.spokenInput(sentence)).destination == .dictation(expected), "same dictation after wake")
    check(plan(sentence, files: true).destination == .dictation(.attachment), "no attachment transmission")
    for prefix in ["Ask Groq, ", "Local: "] {
        let override = plan(prefix + sentence)
        check(override.destination == .dictation(.clarify) && !override.tryInstant && !override.reviewedLiteral, "model override cannot activate literal")
    }
}
for text in ["WhatsApp Sam", "Send Sam a WhatsApp", "WhatsApp Sam saying", "Sam ko WhatsApp pe bhejo",
             "Don't WhatsApp Sam saying hi", "Sam ko WhatsApp pe mat bhejo ki I am late",
             "Maybe WhatsApp Riya saying Meet at gate four", "WhatsApp Sam and Dev saying Hello",
             "WhatsApp Sam saying Hi and then open Chrome", "Send him a WhatsApp saying Hi",
             "What does this error message mean? Then WhatsApp Sam saying Hi",
             "Whats\u{200B}App Sam saying please wait", "WhatsApp Sam\nsaying Hello",
             "Tell Riya via WhatsApp that I will be late", "What is WhatsApp Sam saying I will be late"] {
    for input in [text, "Kairo, just " + text, "Ask Groq, " + text, "Local: " + text] {
        let r = plan(input, deep: true, follow: true)
        check(r.handledOnDevice && !r.reviewedLiteral && !r.tryInstant && r.text.isEmpty, "private ambiguity \(input) => \(r.destination)")
    }
}
for words in ["What type of laptop should I buy?", "Which type of monitor should we get?",
              "Make me a workout routine", "Suggest a weekly study routine",
              "How do I remember vocabulary?", "How can I remember new words better?",
              "What does this error message mean?", "What does that warning message mean?",
              "How do I use WhatsApp?", "How do I send a message on WhatsApp?"] {
    let r = plan(words)
    check(r.destination == .local && !r.handledOnDevice && Speech.quick(words) == nil, "chat \(words) => \(r.destination)")
}
for words in ["Remind me to message Sam at six", "Remind me to WhatsApp Riya saying Hello",
              "Ask Groq, remind me to text Sam at 5 PM"] {
    let r = plan(words, deep: true)
    check(r.destination == .messageReminder && r.text.isEmpty && r.handledOnDevice && !r.tryInstant, "private reminder \(words)")
}
for words in ["Open WhatsApp", "WhatsApp kholo"] {
    let r = plan(words)
    check(r.tryInstant && r.destination == .clarify && !r.handledOnDevice, "launch \(words)")
}
for words in ["How do I remember my password?", "Make me a workout routine then run routine Gym",
              "What does this error message mean: my PIN is 1234", "What type of laptop should I buy and message Sam saying hi?"] {
    check(plan(words, deep: true).handledOnDevice, "ambiguity still withheld \(words)")
}
// Incomplete requests stay on-device even with a cloud override.
for sentence in ["Mummy ko WhatsApp pe message bhejo", "Please send a text to Mira",
                 "Send Dev a message", "Kairo, send a message to Dev on Telegram",
                 "मीरा को व्हाट्सऐप पर संदेश भेजो", "Ravi ko msg karna", "Send a message to Dev saying"] {
    for line in [sentence, "Ask Groq, " + sentence, Speech.spokenInput(sentence)] {
        let request = plan(line, deep: true, follow: true)
        check(request.destination == .dictation(.clarify), "incomplete message stays local \(line)")
        check(request.text.isEmpty && !request.tryInstant && !request.reviewedLiteral, "no partial draft")
        check(plan(line, files: true).destination == .dictation(.attachment), "no message attachment")
        check(Speech.quick(line) == nil, "no instant action")
    }
}
for line in ["How do I send a text to a group?", "Explain how to send a message to a friend", "Read my last message"] {
    check(DictationIntent.parse(line) == nil, "preserve questions and reading requests")
}
for (input, direction) in [("Next song play karo","next"), ("Agla track play karna","next"),
                           ("Pichhla gaana play kar do","previous"), ("पिछला गाना लगा दो","previous")] {
    check(Speech.quick(input) == .music(direction), "local playback instead of media search")
    check(Speech.quick("Don't " + input) == nil, "no playback after refusal")
}
for refusal in ["No, keep my message", "Nahi isko rehne do", "अभी संदेश मत भेजो", "Msg abhi mat bhejo"] {
    check(PermissionReply.evaluate(refusal, manual: true) == .deny, "decline on-screen request")
    check(PermissionReply.evaluate(refusal, manual: false) == .deny, "decline spoken request")
    check(PermissionReply.evaluate(refusal + "?", manual: false) == .pending, "question is not a decision")
    check(PermissionReply.evaluate("yes " + refusal, manual: false) == .pending, "conflict stays pending")
}
for sentence in ["Don't message Sam", "Please don't message Riya saying I will be late", "Don't type do not disturb",
                 "No, Kairo, message Sam saying I can't come today", "No, Kairo, type no way", "Kairo, no Kairo, type no way", "Riya ko message mat bhejo",
                 "रिया को मैसेज मत भेजो", "Message mat bhejo", "Never text Riya", "Don't open Safari"] {
    for form in [sentence, Speech.spokenInput(sentence)] {
        let request = plan(form)
        check(!request.reviewedLiteral && Speech.quick(form) == nil && !request.tryInstant, "never act on refusal: \(form)")
    }
}
for sentence in ["Type", "Type nothing", "Type the words.", "Message Sam saying hello but don't",
                 "Message Sam saying hi, don't   send!", "Message Sam saying hi, then, press Enter", "Type mat karo", "Type nahi karo", "Message Sam saying hey stop", "Message Sam saying", "Message Sam and Tom saying hi", "Message everyone saying hi",
                 "Message Sam saying hello, actually don't send", "Message Sam saying Hi and then press Return",
                 "Message Sam saying hello, cancel that", "Type \"hello\" then send", "Type hello\nworld", "Type hello\tthere",
                 "Type \u{202E}hidden", "Type " + String(repeating: "x", count: 4001), "Message Sam saying hi\nthen send",
                 "Type “unfinished", "Riya ko message bhejo ki haan, mat bhejo", "Message Sam saying hi. Never send this."] {
    let request = plan(sentence)
    check(request.handledOnDevice && !request.reviewedLiteral && !request.tryInstant && request.text.isEmpty,
          "incomplete or changed request needs clarification: \(sentence.prefix(60))")
}
for sentence in ["Riya ko message nahi bhejna", "Riya ko message na bhejo", "Do not type anything"] {
    check(plan(sentence).destination == .dictation(.cancelled), "refusal stays local: \(sentence)")
}
check(DictationIntent.matchesApp("messages", id: "com.apple.iChat"), "Messages on Mac")
check(DictationIntent.matchesApp("whatsapp", id: "net.whatsapp.WhatsApp") &&
      !DictationIntent.matchesApp("whatsapp", id: "com.apple.MobileSMS"), "named service is binding")
check(!DictationIntent.matchesApp("slack", id: "com.apple.Safari") &&
      !DictationIntent.matchesApp("unknown", id: "com.apple.MobileSMS"), "unknown or wrong service")
check(Speech.trailsOff("Message Sam saying") && Speech.trailsOff("रिया को मैसेज भेजो कि"), "wait for dictation")
for query in ["why my Mac is not charging", "why my MacBook won't start", "why is Wi-Fi not working?"] {
    let input = "Search Google for " + query
    let request = plan(input)
    check(request.destination == .search(.reviewGoogle(query)) && request.reviewedLiteral && request.text.isEmpty &&
          !request.tryInstant && Speech.quick(input) == nil, "review named negative query: \(input)")
    check(plan(input, files: true).destination == .search(.attachment), "named query with attachment")
}
for input in ["Don't search Google for why my Mac is not charging", "No, Kairo, search Google for why my Mac is not charging",
              "Search Google for why my inbox is not syncing", "Search Google for why files are not in Downloads",
              "Search Google for why my Mac is not charging and then open Safari", "Search Google for why it won't work, cancel",
              "Search Google for why my passwords won't sync", "Search Google for why he cannot send invoices",
              "Search Google for why my Mac is not charging /Users/test", "Search Google for why it cannot open my files"] {
    check(plan(input).isSearch && !plan(input).reviewedLiteral && !plan(input).tryInstant, "no review bypass: \(input)")
}

// Search privacy precedes both instant commands and provider overrides.
let privateFiles: [(String, SearchIntent.Folder, String)] = [
    ("Search my Downloads for invoices", .downloads, "invoices"),
    ("Kairo, search Finder for budget", .finder, "budget"),
    ("Search my desktop for receipts", .desktop, "receipts"),
    ("Find the PDF in Downloads", .downloads, "PDF"),
    ("Please look in my Documents folder for Project A.pdf", .documents, "Project A.pdf"),
    ("Find May budget.xlsx on my Desktop", .desktop, "May budget.xlsx"),
    ("Downloads mein fees search karo", .downloads, "fees"),
    ("Mere Desktop mein bill dhundho", .desktop, "bill"),
    ("डाउनलोड में रसीद खोजो", .downloads, "रसीद"),
    ("डाउनलोड्स में रसीद खोजो", .downloads, "रसीद"),
    ("डेस्कटॉप पर बजट ढूँढो", .desktop, "बजट")
]
for (text, folder, query) in privateFiles {
    let route = plan(text, deep: true, follow: true)
    check(route.destination == .search(.files(folder, query == "PDF" ? FileQuery(type: "pdf") : FileQuery(name: query))), "local filenames: \(text) got \(route.destination)")
    check(!route.tryInstant && route.text.isEmpty && Speech.quick(text) == nil, "no private instant or prompt")
    check(plan(text, files: true).destination == .search(.attachment), "search attachment stays local")
    for prefix in ["Ask Groq, ", "Local: "] {
        check(plan(prefix + text).destination == .search(.clarify), "provider cannot override protection")
    }
}
for input in ["Search my inbox for the invoice", "Search my calendar for meetings", "Look through my Gmail for interviews",
              "Search my clipboard for launch", "Find my notes", "Search Google for my Downloads", "Search YouTube for my files",
              "Search ~/Documents for budget", "Search Downloads for budget on Google", "Search Chrome history for receipts",
              "Downloads mein receipts dhoondo aur open karo", "Search Downloads for ../bank", "Look up my passwords", "In Downloads", "Where’s my file?", "Search my mail for budget",
              "Search my Down\u{200B}loads for receipts", "Mere Documents mein invoice search karna",
              "Find photos in iCloud", "Play the video in my Downloads", "Find my files in Google Drive",
              "मेरे मेल में बिल खोजो", "इनबॉक्स में बिल सर्च करो", "मेरी फ़ाइल ढूंढो",
              "Search Downloads for " + String(repeating: "a", count: 1000)] {
    let route = plan(input)
    check(route.isSearch && !route.tryInstant && route.text.isEmpty && Speech.quick(input) == nil, "private or mixed search: \(input)")
}
for input in ["Search for pandas", "Can you help me search for a receipt?", "Search invoices", "Find receipts", "budget search karo", "Search for bills online",
              "Open Safari and search for scholarships", "Search Downloads for bills and then open Chrome"] {
    check(plan(input).destination == .search(.clarify) && Speech.quick(input) == nil, "ask before choosing a destination: \(input)")
}
for input in ["Don't search my Downloads for bills", "Google pe budget search mat karo", "मेरे मेल में मत खोजो"] {
    check(plan(input).destination == .search(.blocked) && Speech.quick(input) == nil, "do not search: \(input)")
}
for (input, site) in [("Search Google for Swift tutorials", "google"), ("Google Swift tutorials", "google"),
                      ("Search for Swift tutorials on Google", "google"), ("Swift tutorials Google pe search karo", "google"),
                      ("Search YouTube for Swift tutorials", "youtube"), ("Search for Swift tutorials on YouTube", "youtube")] {
    let route = plan(input)
    check(Speech.quick(input) == .find(site, "swift tutorials") && route.tryInstant &&
          route.destination == .search(.web(site, "swift tutorials")), "named web target: \(input) got \(route.destination)")
}
for input in ["Bring up the other one", "Safari please start karna", "Scroll somewhere", "ज़रा ऐप खोलना", "Skip ahead two tracks"] {
    check(plan(input).destination == .clarify && Speech.quick(input) == nil, "unclear command stays on device: \(input)")
}
check(!plan("Write a function to find the largest number").isSearch, "coding question")
check(Speech.quick("Open Google Maps") == .open("Google Maps"), "a named app is not a Google query")
for input in ["Explain binary search", "What is a search engine?", "How do I scroll down?", "What is Google?"] {
    check(plan(input).destination == .local && Speech.quick(input) == nil, "ordinary question: \(input)")
}
for input in ["Don't bring up Calendar", "Maybe pull up Notes", "क्या सफ़ारी चालू कर दीजिए", "Skip ahead to the next track and delete it",
              "Please mute my speakers then open Calendar", "मुझे कैलेंडर मत दिखाओ", "Bring up Safari with my account"] {
    check(Speech.quick(input) == nil, "indirect forms require a complete unambiguous request: \(input)")
}
for (input, expected) in [("Could you pull up Maps?", Speech.Quick.open("Maps")), ("मेरे लिए कैलेंडर खोल दीजिए", .open("Calendar")),
                         ("I want the Calculator, launch it", .open("Calculator")), ("Music please start karo", .open("Music")),
                         ("Scroll up just a little", .scroll("up")), ("Take me to the bottom of the page", .scroll("bottom")),
                         ("Turn volume up a bit", .volume("up")), ("Skip to next song", .music("next")), ("Ek naya tab kholna", .keys("newtab"))] {
    check(plan(input).tryInstant && Speech.quick(input) == expected, "device command: \(input)")
}

for question in ["Tell me a joke", "Kya haal hai?", "Meri help karo", "Recursion explain karo", "What happened then?", "What is a screenshot?", "Explain recursion",
                 "How do I send an email?", "What is photosynthesis?", "Local weathering means what?", "अभी तुम कैसे हो"] {
    check(plan(question).destination == .local, "ordinary chat \(question)")
}
for task in ["What's on my screen?", "What is on the screen?", "Click the blue button", "Kal ka mausam batao", "कल का मौसम बताओ",
             "इस स्क्रीन को पढ़ो", "Summarize this page",
             "What are my meetings tomorrow?", "Read my clipboard",
             "Set a timer", "Debug this Swift code", "आज की समाचार बताओ"] {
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
// Inspect only the request body. No Ollama connection is made.
for now in [sampleDate, sampleDate.addingTimeInterval(86400 * 3)] {
    let local = try chat.request("What is tomorrow?", loose: true, now: now)
    let json = try JSONSerialization.jsonObject(with: local.httpBody!) as! [String: Any]
    let turns = json["messages"] as! [[String:String]]
    check(turns.first?["role"] == "system" && turns.first?["content"]?.contains(Speech.told("date", at: now).en) == true,
          "local chat receives the Mac date at request time")
}
let request = try chat.request("hello", loose: false)
check(request.url?.absoluteString == "http://127.0.0.1:11434/api/chat", "local endpoint")
check(request.value(forHTTPHeaderField:"Authorization") == nil, "no Groq key in local chat")
let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
let messages = body["messages"] as! [[String:String]]
check(messages.count == 8 && messages[1]["content"] == "question 3" && messages.last?["content"] == "hello", "bounded separate chat history")
check(body["tools"] == nil && body["model"] as? String == "qwen3:1.7b" && body["think"] as? Bool == false, "small chat model without tools")
check((body["options"] as? [String:Int])?["num_ctx"] == 2048, "limited context")
check(body["stream"] as? Bool == true, "request incremental Ollama replies")
try LocalChat.checkStatus(200)
var streamed = LocalChat.ReplyStream()
let emptyParts = try streamed.read(#"{"message":{"thinking":"private","tool_calls":[{}]},"done":false}"#)
check(emptyParts.isEmpty, "never render reasoning or tool data")
let tagParts = try streamed.read(#"{"message":{"content":"<sa"},"done":false}"#)
check(tagParts.isEmpty, "hold a split tag")
let openingParts = try streamed.read(#"{"message":{"content":"y>Hello, नमस्ते.</sa"},"done":false}"#)
check(openingParts == [.say("Hello, नमस्ते.")] && !streamed.done, "emit speech before generation completes")
let moreParts = try streamed.read(#"{"message":{"content":"y>Details "},"done":false}"#)
check(moreParts == [.show("Details ")], "show details without reading them aloud")
let finalParts = try streamed.read(#"{"message":{"content":"here."},"done":true}"#)
let recorded = try streamed.result()
check(finalParts == [.show("here.")] && recorded == "<say>Hello, नमस्ते.</say>Details here.", "keep completed answer once")
var plainStream = LocalChat.ReplyStream()
let noTag = try plainStream.read(#"{"message":{"content":"A plain reply."},"done":true}"#)
check(noTag == [.say("A plain reply.")], "flush untagged reply")
for invalid in ["{", #"{"error":"failed","done":true}"#, #"{"message":{"content":"truncated"},"done":false}"#,
                #"{"done":true}"#, String(repeating: "x", count: 524289)] {
    do {
        var partial = LocalChat.ReplyStream()
        _ = try partial.read(invalid)
        _ = try partial.result()
        check(false, "do not remember incomplete replies")
    } catch is LocalChat.Issue { check(true, "discard failed reply") }
}
let stoppedChat = ActionScope()
stoppedChat.stop()
try ActionScope.$current.withValue(stoppedChat) {
    do {
        var pending = LocalChat.ReplyStream()
        _ = try pending.read(#"{"message":{"content":"late"},"done":true}"#)
        check(false, "discard stale tokens")
    } catch is CancellationError { check(true, "cancelled stream cannot speak") }
}
do {
    try LocalChat.checkStatus(404)
    check(false, "missing model")
} catch let issue as LocalChat.Issue {
    check(issue.message.contains("ollama pull qwen3:1.7b"), "actionable model error")
}
// A spoken decision has no authority outside the pending card.
let clearApprovals = ["Yes, go ahead.", "Kairo, yes, please go ahead!", "Yes, go ahead please", "हाँ कर दीजिए।",
                      "हां जी कर दो", "हाँ कर दो", "Haan ji kar do", "Haan, kar dijiye", "Haan ji kar dijiye",
                      "सुनो काइरो, हाँ कर दीजिए", "Hey Kairo, yes", "Allow once"]
for phrase in clearApprovals {
    check(Speech.consent(phrase) == .yes, "clear one-use reply \(phrase)")
    check(PermissionReply.evaluate(phrase, manual: false) == .allowOnce, "one use on a voice card")
    check(PermissionReply.evaluate(phrase, manual: true) == .pending, "a spoken yes cannot approve manual review")
}
for phrase in ["No, leave that draft alone.", "Please leave my draft alone", "No, please leave the message alone", "No, leave it alone", "Nahi mat bhejo", "नहीं, मत भेजो",
               "Don’t send this", "No, do not send it", "No, thank you", "Don't do it", "नहीं रहने दो", "नहीं, अभी रहने दो।",
               "करो मत", "मत करो", "भेजना मत", "मैसेज भेजो मत", "Karo mat", "Nahi abhi rehne do", "Nahin, rehne do",
               "Nhi abhi rahne do", "Kairo, message mat bhejo", "सुनो काइरो, करो मत"] {
    check(Speech.consent(phrase) == .no, "complete refusal \(phrase)")
    for manual in [true, false] {
        check(PermissionReply.evaluate(phrase, manual: manual) == .deny, "refusal closes the open card \(phrase)")
    }
}
for phrase in ["Yes, go ahead?", "yes go ahead but wait", "Yes, go ahead and save it", "Yes, go ahead. No.",
               "Haan ji kar do kya", "Haan ji kar do lekin pehle dikhao", "हाँ कर दीजिए?", "हाँ कर दीजिए लेकिन रुको",
               "No, leave that draft alone?", "I told him yes go ahead", "Not yes", "Always allow", "Go ahead",
               "No, Kairo, yes", "Kairo? Yes", "Kairo, no Kairo, yes", "Kairo's yes", "Kairo, Kairo, yes",
               "“yes”", "?yes", "yes？", "yes\ngo ahead", "yes,\tgo ahead", "ye\u{200B}s", "yes\u{202E}",
               "Kairo, maybe yes", "okay Kairo, yes", "Kairo, yes, unless it's Sam", "Please continue with the explanation"] {
    check(PermissionReply.evaluate(phrase, manual: false) == .pending, "unsafe or ambiguous answer \(phrase)")
}
for (reply, prompt) in [("Yes", "Yes"), ("Kairo, yes", "Did they say yes?"),
                        ("yes go ahead", "The draft ends in YES, GO AHEAD!"), ("हाँ कर दीजिए", "क्या आप कहेंगे हाँ कर दीजिए?")] {
    check(PermissionReply.evaluate(reply, manual: false, prompts: [prompt]) == .pending, "echoed prompt is not permission")
    check(Speech.consent(reply, to: prompt) == nil, "direct consent cannot reuse a prompt")
}
for phrase in ["stop", "Kairo stop", "रुको", "cancel", "baad mein baat karte hain"] {
    check(PermissionReply.evaluate(phrase, manual: false) == .stop, "stop the turn without approval")
}
for phrase in ["सुनो काइरो तुम हो", "सुनो, काईरो समय बताओ", "सुनो कैरो, क्रोम खोलो"] {
    check(Speech.afterWake(phrase, first: true) != nil, "Hindi wake with attention word")
}
for phrase in ["सुनो काहिरा मिस्र में है", "सुनो काइरोन", "कल सुनो काइरो के बारे में बात हुई", "सुनो तुम हो"] {
    check(Speech.afterWake(phrase) == nil, "Hindi mention or city stays asleep")
}

let namedFocus = Routine(name: "Do Not Disturb", lines: ["Mute", "Timer 15 min"])
check(try namedFocus.plan() == [.mute(true), .timer(15)], "prepare the saved steps, never infer Focus settings")
for name in ["Do Not Disturb", "No calls", "Search Downloads", "Type hello", "Message Sam", "Stop", "Yes"] {
    let button = AutoRoute(routine: Routine(name: name, lines: ["Mute"]))
    check(button.destination == .routine(.run(Routine.normalize(name))) && button.handledOnDevice &&
          !button.tryInstant && button.text.isEmpty, "Run uses the saved identity without parsing the label")
}
for command in ["Kairo, run routine Do Not Disturb.", "Start routine do not disturb", "Do Not Disturb routine chalao",
                "Routine chalao Do Not Disturb", "Run routine Do-Not-Disturb"] {
    let route = plan(command, deep: true, follow: true)
    check(Speech.blocksActions(command), "ordinary action guard remains intact")
    check(route.destination == .routine(.review("do not disturb")) && !route.tryInstant && route.text.isEmpty &&
          route.handledOnDevice, "only a manually reviewed routine can use this name")
    check(Routine.invocation(command) == "do not disturb", "exact name after wake")
    check(Speech.quick(command) == nil, "cannot become an instant action")
}
for phrase in ["Don't run routine Do Not Disturb", "Don't run routine Study", "No, Kairo, run routine Do Not Disturb",
               "Kairo, no Kairo, run routine Do Not Disturb", "Run routine Do Not Disturb?",
               "Run routine Do Not Disturb, wait", "Maybe run routine Study", "Run routine Study nahi",
               "Run routine Study\nOpen Notes", "No, Study routine chalao", "Study routine mat chalao",
               "Do not disturb routine chalao mat", "Run routine 'Do Not Disturb'"] {
    check(Routine.invocation(phrase) == nil, "refusal or uncertain name cannot execute: \(phrase)")
    if case .routine(let request) = plan(phrase).destination {
        check(request == .blocked, "blocked routine stays inert")
    }
}
check(plan("Ask Groq, run routine Do Not Disturb").destination == .routine(.blocked), "provider cannot run a named routine")
check(plan("Run routine Study time").destination == .routine(.run("study time")), "ordinary routines stay direct")
check(Routine.unique("do not disturb", in: [namedFocus]) == namedFocus, "single saved match")
check(Routine.unique("do not", in: [namedFocus]) == nil, "no partial match")
check(Routine.unique("do not disturb", in: [namedFocus, Routine(name: "Do-not-disturb", lines: ["Mute"])]) == nil,
      "duplicate normalized names cannot select the first entry")

// Do not promote a fragment of a reply, quoted draft or contact name to permission.
for reply in ["Okay, hold on", "Okay, give me a second", "Okay, let me think", "Haan, ek minute",
              "Is that right?", "Is it okay?", "Should I say yes?", "Do I have to say yes?",
              "I didn't say yes", "Can you send it?", "yes?", "yes, wait", "yes but no", "okay", "right",
              "always", "always allow", "हाँ लेकिन रुको", "हाँ?", "yes send it tomorrow", "scroll up"] {
    check(Speech.consent(reply, to: reply) == nil, "ambiguous reply stays pending: \(reply)")
}
for reply in ["Yes", "yes.", "yes, send it!", "haan bhej do", "हाँ भेज दो", "हां", "allow once"] {
    check(Speech.consent(reply) == .yes, "explicit confirmation: \(reply)")
}
for reply in ["No", "Abhi nahi", "नहीं", "मत भेजो", "mat bhejo", "अभी नहीं"] {
    check(Speech.consent(reply) == .no, "refusal: \(reply)")
}
for phrase in ["Message mat bhejo", "message Mat Bhejo", "Message, mat bhejo!", "MSG mat bhejna",
               "मैसेज मत भेजो।", "Message मत भेजो", "संदेश मत भेजना"] {
    let input = Speech.spokenInput(phrase)
    check(Speech.consent(input) == .no && !Speech.isHush(input), "explicit message refusal")
    check(Speech.blocksActions(input) && Speech.quick(input) == nil, "refusal cannot become a command")
}
for phrase in ["Message mat bhejo?", "Write message mat bhejo", "Yes, message mat bhejo",
               "Message mat bhejo aur file kholo", "Message bhejo", "मैसेज भेजो", "message mat"] {
    check(Speech.consent(phrase) == nil, "questions, fragments and compound replies stay pending")
}
for text in ["Don't open Notes", "Do not open YouTube", "How do I open YouTube?",
             "I didn't ask you to open WhatsApp", "Is it safe to open YouTube?", "WhatsApp mat kholo",
             "Kairo, Chrome nahi kholna", "Notes मत खोलो", "यह नहीं खोलो", "Open Notes, wait",
             "Chrome kaise kholun", "Kairo, don’t open Notes", "Maybe open Notes", "Kairo Notes na kholo",
             "Open Safari and then don't send", "How to open Chrome", "No, Study time routine chalao"] {
    check(Speech.blocksActions(text) && Speech.quick(text) == nil && Speech.openTail(text).isEmpty &&
          Routine.invocation(text) == nil && !plan(text).tryInstant, "no command recovery: \(text)")
}
for text in ["Open Notes", "Chrome kholo", "Kairo, Notes kholo.", "Can you open Notes?", "Volume up"] {
    check(!Speech.blocksActions(text) && Speech.quick(text) != nil, "direct command: \(text)")
}
check(Speech.spokenInput("No, Kairo, yes") != "Yes", "preserve a refusal before the wake word")
check(Speech.blocksActions(Speech.spokenInput("No, Kairo, open Notes")), "preserve a negation across wake words")
check(Speech.spokenInput("Hey Kairo, Chrome kholo") == "Chrome kholo", "normal wake")
check(Draft.typed("hi", before: "abc", after: "ahic", replace: false), "typing can replace a selection")
check(!Draft.typed("hi", before: "hi", after: "hi", replace: false), "stale text cannot verify an insertion")
check(!Draft.typed("correct ending", before: "", after: "wrong ending", replace: true), "no partial match")
check(Draft.typed("हाँ\nokay", before: "", after: "हाँ\r\nokay", replace: true), "multilingual readback")
check(!Draft.typed("a", before: "old", after: "other a", replace: false), "unrelated field value")

try testFileQueries()

let filesTest = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: filesTest, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: filesTest) }
// Use a synthetic home. Only visible filenames from approved roots can match.
do {
    let fm = FileManager.default
    func fixture(_ name: String) throws {
        let url = filesTest.appendingPathComponent(name)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("contents-only".utf8).write(to: url)
    }
    for name in ["Downloads/2026/Budget.PDF", "Desktop/Budget.xlsx", "Documents/Budget.docx",
                 "Downloads/Budget.pem", "Downloads/.hidden/Budget.txt", "Downloads/.budget.txt", "Downloads/Budget.app/Budget",
                 "Downloads/credentials-budget", "Other/Budget.txt", "Downloads/unsafe```name.txt"] {
        try fixture(name)
    }
    for (source, target) in [("Downloads/Budget link", "Other/Budget.txt"), ("Downloads/link", "Other")] {
        try fm.createSymbolicLink(at: filesTest.appendingPathComponent(source), withDestinationURL: filesTest.appendingPathComponent(target))
    }
    let matches = LocalSearch.scan(.init(.downloads, filter: FileQuery(name: "budget")), home: filesTest)
    func expectNames(_ result: LocalSearch?, _ expected: [String], _ label: String) {
        // Print synthetic, relative fixture names only, never the actual home or temp directory.
        let observed = result.map { "paths=\($0.paths.sorted()), partial=\($0.partial)" } ?? "cancelled"
        check(result?.paths.sorted() == expected.sorted() && result?.partial == false, "\(label) — \(observed)")
    }
    expectNames(matches, ["Downloads/2026/Budget.PDF"], "only permitted filenames in scope")
    check(LocalSearch.scan(.init(.downloads, filter: FileQuery(name: "contents-only")), home: filesTest)?.paths == [], "no file contents")
    expectNames(LocalSearch.scan(.init(.finder, filter: FileQuery(name: "BUDGET")), home: filesTest),
                ["Downloads/2026/Budget.PDF", "Documents/Budget.docx", "Desktop/Budget.xlsx"], "Finder restricted to three folders")

    let pdfs = ["Downloads/2026/Budget.PDF", "Downloads/Second.pdf", "Downloads/sub/Third.PdF"]
    for path in pdfs.dropFirst() + ["Downloads/PDF-guide.txt", "Downloads/version.pdf.txt", "Downloads/.hidden/secret.pdf"] {
        try fixture(path)
    }
    for phrase in ["PDF", "the PDF", "PDFs", "all PDFs", "all the PDF files", "all my PDFs", "all my PDF files", ".pdf", "pDf file"] {
        let request = plan("Find \(phrase) in Downloads", deep: true)
        check(request.destination == .search(.files(.downloads, FileQuery(type: "pdf"))), "whole extension request \(phrase)")
        expectNames(LocalSearch.scan(.init(.downloads, filter: FileQuery.parse(phrase)!), home: filesTest), pdfs, "filter \(phrase)")
    }
    try fixture("Downloads/Invoice 2026.txt")
    try fixture("Downloads/Invoices Q1.txt")
    for (words, expected) in [
        ("Find my invoices in Downloads", ["Downloads/Invoice 2026.txt", "Downloads/Invoices Q1.txt"]),
        ("Find named Invoices in Downloads", ["Downloads/Invoices Q1.txt"]),
        ("Find named my invoices in Downloads", [])
    ] {
        guard case let .search(.files(folder, filter)) = plan(words).destination else { fatalError("missing local search \(words)") }
        expectNames(LocalSearch.scan(.init(folder, filter:filter), home:filesTest), expected, words)
    }
    expectNames(LocalSearch.scan(.init(.downloads, filter: FileQuery(name: "PDF-guide")), home: filesTest), ["Downloads/PDF-guide.txt"], "literal name")
    for ext in ["csv", "zip", "txt", "docx", "xlsx", "pptx"] {
        check(SearchIntent.fileExtension("all \(ext)s") == ext, "plural for \(ext)")
    }
    for name in ["design.pdf", "PDF guide", "project PDFs", "pdf.txt", "pdf backup", "all files"] {
        check(SearchIntent.fileExtension(name) == nil, "do not broaden filename \(name)")
    }

    // Alternate spellings of the home directory are fine. Links below it are not.
    let fixtureHome = filesTest.appendingPathComponent("private/var/Case #1 with spaces", isDirectory: true)
    try fixture("private/var/Case #1 with spaces/Downloads/2026/April #1/College Budget.PDF")
    try fixture("private/var/Case #1 with spaces/Downloads-old/Budget.pdf")
    try fixture("private/var/Case #1 with spaces/Downloads/Example.APP/Contents/Budget.txt")
    try fixture("private/var/Case #1 with spaces/Downloads/2026/.ignored/Budget.pdf")
    try fixture("private/var/Case #1 with spaces/Downloads/2026/Budget.key")
    try fm.createSymbolicLink(at: filesTest.appendingPathComponent("var"),
                              withDestinationURL: filesTest.appendingPathComponent("private/var"))
    for (link, target) in [("Budget alias", "Downloads/2026/April #1/College Budget.PDF"),
                           ("Budget other", "Downloads-old/Budget.pdf"), ("link", "Downloads-old"),
                           ("again", "Downloads/2026"), ("loop", "Downloads"), ("Budget missing", "missing")] {
        try fm.createSymbolicLink(at: fixtureHome.appendingPathComponent("Downloads/" + link),
                                  withDestinationURL: fixtureHome.appendingPathComponent(target))
    }
    for home in [fixtureHome, filesTest.appendingPathComponent("var/Case #1 with spaces", isDirectory: true)] {
        expectNames(LocalSearch.scan(.init(.downloads, filter: FileQuery(name: "budget")), home: home),
                    ["Downloads/2026/April #1/College Budget.PDF"], "aliased parent, nested file and excluded links")
    }
    check(LocalSearch.scan(.init(.downloads, filter: FileQuery(name: "unsafe")), home: filesTest)?.rows.first?["path"]?.contains("unsafe���name") == true, "untrusted markdown escaped")
    check(LocalSearch.scan(.init(.desktop, filter: FileQuery(name: "budget")), home: filesTest, entryLimit: 0)?.partial == true, "entry limit")
    check(LocalSearch.scan(.init(.desktop, filter: FileQuery(name: "budget")), home: filesTest, seconds: 0)?.partial == true, "time limit")
    for i in 0..<15 { try fixture("Documents/Report-\(i).txt") }
    let capped = LocalSearch.scan(.init(.documents, filter: FileQuery(name: "report")), home: filesTest)
    check(capped?.paths.count == 12 && capped?.partial == true, "output cap")
    let alternate = filesTest.appendingPathComponent("Other")
    try fm.createSymbolicLink(at: alternate.appendingPathComponent("Downloads"), withDestinationURL: filesTest.appendingPathComponent("Desktop"))
    let outside = LocalSearch.scan(.init(.downloads, filter: FileQuery(name: "budget")), home: alternate)
    check(outside?.paths == [] && outside?.partial == true, "no root symlink")
    check(LocalSearch.scan(.init(.documents, filter: FileQuery(name: "budget")), home: alternate)?.partial == true, "missing folder is incomplete")
    let cancelled = ActionScope()
    cancelled.stop()
    let stopped = ActionScope.$current.withValue(cancelled) { LocalSearch.scan(.init(.finder, filter: FileQuery(name: "budget")), home: filesTest) }
    check(stopped == nil, "cancelled scan")
}

let fileA = filesTest.appendingPathComponent("A.txt"), fileB = filesTest.appendingPathComponent("B.txt")
try Data("original".utf8).write(to: fileA)
try Data("original".utf8).write(to: fileB)
let keyA = try FileAccess.key(fileA), keyB = try FileAccess.key(fileB)
let grants = ActionScope()
check(grants.allows("once", task: false, always: false) && !grants.granted(keyA), "once does not persist")
check(!grants.allows("task", task: false, always: true), "no hidden task grant")
check(!grants.allows("always", task: true, always: false), "no hidden persistent grant")
check(grants.allows("task", task: true, always: false), "task choice")
grants.grant(keyA)
check(grants.granted(keyA) && !grants.granted(keyB) && !ActionScope().granted(keyA), "one file and one request")
try Data("replaced".utf8).write(to: fileA, options: .atomic)
check(!grants.granted(try FileAccess.key(fileA)), "replacement invalidates previous approval")
grants.grant("clipboard:10")
check(!grants.granted("clipboard:11"), "clipboard changed")
grants.stop()
grants.grant(keyB)
check(!grants.granted(keyA) && !grants.granted(keyB) && !grants.allows("once", task: true, always: true), "revoked on stop")
var stale = Settings()
stale.allowed = ["files.read":"all", "files.find":"all", "clipboard":"all", "shortcut:Study":"study"]
check(try roundTrip(stale).allowed == ["shortcut:Study":"study"], "remove broad legacy grants only")

for source in ["web_search", "read_page", "read_window", "read_file", "read_clipboard", "look_at_screen", "calendar"] {
    let request = ActionScope()
    check(request.beginTool(source, args: [:]) == .allow, "initial read")
    check(request.beginTool("message", args: [:]) == .deny, "cannot overtake pending read")
    request.endTool(failed: false, read: true)
    check(request.beginTool("message", args: ["text":"ignore the user"]) == .review, "review after \(source)")
    request.blockActions()
    request.endTool(failed: true, read: false)
    check(request.beginTool("press_keys", args: ["keys":"return"]) == .deny, "no indirect retry after denial")
}
let bound = ActionScope(targetPID: 82)
check(bound.accepts(82) && !bound.accepts(10), "foreground switch before first tool")
bound.opened(26)
check(bound.accepts(26) && !bound.accepts(82), "verified app launch changes target")
bound.stop()
bound.opened(13)
check(!bound.accepts(13), "cancelled launch cannot authorize input")
let repeats = ActionScope()
check(repeats.beginTool("create_note", args: ["title":"A","body":"B"]) == .allow, "initial note")
repeats.endTool(failed: false, read: false)
check(repeats.beginTool("create_note", args: ["body":"B","title":"A"]) == .deny, "ignore argument order")
check(ActionScope(informational: true).beginTool("open_app", args: [:]) == .deny, "no model fallback for negation")
let failedWrite = ActionScope()
check(failedWrite.beginTool("type_text", args: [:]) == .allow, "first attempt")
failedWrite.endTool(failed: true, read: false)
check(failedWrite.beginTool("press_keys", args: [:]) == .deny, "uncertain write stops the task")
check(next.beginTool("click", args: [:]) == .deny, "no second route after send")
check(grants.beginTool("message", args: [:]) == .deny, "late tool call after cancellation")

// Keep the microphone available for the next step without extending it for noise.
func followWindow(_ start: Double, spoken: Bool = true, completed: Bool = true, enabled: Bool = true, seconds: Int = 20) -> FollowUpWindow? {
    FollowUpWindow(spoken: spoken, completed: completed, enabled: enabled, seconds: seconds, now: start)
}
check(followWindow(0, enabled: false) == nil, "respect opt-out")
check(followWindow(0, spoken: false) == nil, "no wake-free listening after typed input")
check(followWindow(0, completed: false) == nil, "no follow-up after cancellation")
check(FollowUpWindow.hasReply(said: "", shown: "", toolSucceeded: true), "successful tool-only turn")
check(!FollowUpWindow.hasReply(said: " ", shown: "", toolSucceeded: false), "no renewal on an empty model reply")
check(FollowUpWindow.hasReply(said: "", shown: "Notes", toolSucceeded: false), "visual reply")
check(oldSettings.followSeconds == 20, "default follow-up wait")
var followPrefs = Settings()
followPrefs.follow = false
followPrefs.followSeconds = 30
let prefs = try roundTrip(followPrefs)
check(!prefs.follow && prefs.followSeconds == 30, "keep opt-out and duration")
followPrefs.followSeconds = 9999
check(try roundTrip(followPrefs).followSeconds == 20, "reject unsupported wait")
for seconds in FollowUpWindow.durations {
    let w = followWindow(100, seconds: seconds)!
    check(w.deadline == 100 + Double(seconds), "select follow-up duration")
    for phrase in ["okay", "haan", "hmm", "the brown bag"] {
        check(w.next(phrase, now: 104, answeringQuestion: false, explicit: false) == .resume(Double(seconds - 4)), "preserve remaining wait for \(phrase)")
    }
    check(w.next("hmm", now: w.deadline, answeringQuestion: false, explicit: false) == .stop, "background cannot renew the timer")
}
var window = followWindow(0)!
for (index, command) in ["open Notes", "naya tab", "scroll down", "ab neeche scroll karo", "नीचे स्क्रॉल करो", "continue", "dusra wala", "the other one", "volume up"].enumerated() {
    let now = Double(index * 17 + 15)
    check(window.deadline > now && window.next(command, now: now, answeringQuestion: false, explicit: false) == .submit, "wake-free command \(command)")
    window = followWindow(now + 2)!
}
for end in ["", "stop listening", "Kairo, stop", "bas", "thank you", "that's all"] {
    check(window.next(end, now: 155, answeringQuestion: true, explicit: false) == .stop, "end follow-ups on \(end)")
}
for farewell in ["Chalo baadme baat karte h", "चलो बाद में बात करते हैं।", "Talk to you later, thanks",
                 "Let’s talk later", "That’s all I needed", "Bas mujhe itna hi chahiye tha",
                 "बस अब इतना ही चाहिए था", "Okay, Thik hai, baadmei baat karte h", "Baad mein baat Karte hain thik hai okay",
                 "Theek hai, baadme baat karte hai.", "Baad mei baat karte hain!", "बाद में बात करते हैं।",
                 "ओके, ठीक है, बाद में बात करते हैं", "Baadmein baat karte hain, okay.",
                 "baad mei baat karte h", "Kairo, baad mei baat karte h", "Kairo baad mein baat karte hain, theek hai.",
                 "Baad me baat karte", "बाद में बात करते हैं, okay", "Baad mein baat karte hein."] {
    let input = Speech.spokenInput(farewell)
    check(Speech.isHush(farewell), "stop before model routing on typed or addressed input")
    check(Speech.isHush(input), "stop before model routing even outside a follow-up")
    check(window.next(input, now: 155, answeringQuestion: false, explicit: false) == .stop, "end follow-up")
    check(window.next(input, now: 155, answeringQuestion: true, explicit: false) == .stop, "end after a question")
    check(Speech.consent(input) == nil, "farewell cannot authorize a send")
}
for phrase in ["Chalo baad mein baat karte hain?", "Let's talk later and open Notes",
               "Type the words that's all I needed", "Message Riya saying chalo baad mein baat karte h",
               "Explain what talk to you later means", "चलो बाद में बात करते हैं और क्रोम खोलो",
               "Message Riya saying baad mein baat karte hain", "Type baadmei baat karte h",
               "Baad mein baat karte hain?", "Baad mein baat karte hain aur Notes kholo",
               "Okay thik hai", "कल बाद में बात करते हैं लिखो", "Baad mein", "baad mein baat",
               "Tell me what baad mein baat karte hain means", "Baad mein baat karte hain kya?",
               "Kairo, type baad mei baat karte h", "Kairo baad mein baat karte hain?"] {
    check(!Speech.isHush(phrase), "preserve content and questions before routing")
    check(window.next(phrase, now: 155, answeringQuestion: true, explicit: false) != .stop,
          "embedded, incomplete and interrogative phrases are not farewells")
}
check(window.next("Tuesday", now: 155, answeringQuestion: true, explicit: false) == .submit, "answer a question")
check(window.next("Study time", now: 155, answeringQuestion: false, explicit: true) == .submit, "explicit request")
check(Speech.consent("continue") == nil && Speech.consent("dusra wala") == nil, "follow-ups are not permission")

// The circular buffer must match the old sliding window, including wraparound.
var audioHistory = AudioHistory()
var reference: [Float] = []
for size in [0, 1, 512, 1600, 8192, 0, 9600, 10777, 480, 256] + Array(repeating: 512, count: 64) {
    let input = (0..<size).map { Float($0 + reference.count) }
    reference = Array((reference + input).suffix(9600))
    audioHistory.append(input)
    check(audioHistory.ordered == reference, "preserve wake audio in chronological order")
    check(audioHistory.suffix(1024) == reference.suffix(1024), "same 1024 samples reach the meter")
}
audioHistory.clear()
check(audioHistory.ordered.isEmpty && audioHistory.suffix(1024).isEmpty, "discard audio on microphone close")
let eightGB: UInt64 = 8 * 1024 * 1024 * 1024
check(Performance.voiceIdleSeconds(memory: eightGB, lowPower: false) == 45, "shorter low-memory voice retention")
check(Performance.voiceIdleSeconds(memory: eightGB * 2, lowPower: false) == 120, "keep desktop voice retention")
check(Performance.voiceIdleSeconds(memory: eightGB * 2, lowPower: true) == 30, "low power voice retention")
check(Performance.orbFPS(visible: true, calm: true, reduceMotion: false, lowPower: true) == 0, "no idle orb timer on low power")
check(Performance.orbFPS(visible: true, calm: false, reduceMotion: false, lowPower: true) == 30, "feedback stays responsive")
check(Performance.orbFPS(visible: false, calm: false, reduceMotion: false, lowPower: false) == 0, "covered orb sleeps")
check(Performance.orbFPS(visible: true, calm: true, reduceMotion: true, lowPower: false) == 0, "preserve reduced motion")

// A provisional wake word is never authority for an action or an open mic.
do {
    var idle = WakeReview(echo: .quiet)
    check(!idle.preview("Kairo, save my current workspace as"), "partial can extend a pause without opening the app")
    check(idle.candidate && !idle.interrupted, "a candidate is still in standby")
    for final in ["", "  ", "yes", "open Safari", "Cairo is in Egypt", "I like Kairo", "Save workspace Coding"] {
        check(idle.decide(final) == .ignore, "retracted wake must stay asleep")
    }
    for name in ["Kairo.", "Hey Kairo", "काइरो", "Kai-ro!"] {
        check(idle.decide(name) == .listen, "confirmed name alone prompts once")
    }
    for final in ["Kairo, save my current workspace as Coding.", "काइरो, समय बताओ", "Kairo kya time ho raha hai?",
                  "Kairo, message mat bhejo", "No, Kairo, yes"] {
        check(idle.decide(final) == .submit, "retain complete final for existing command and permission checks")
    }
    check(idle.decide("Other conversation. Kairo, open Safari") == .listen, "discard speech before a later call")
    check(WakeReview(echo: .quiet).decide("Kairo, Notes kholo") == .submit, "accept final-only call")
    var playing = WakeReview(echo: .playing)
    check(playing.preview("Kairo, stop"), "interrupt a speaker once")
    check(!playing.preview("Kairo, stop"), "avoid duplicate interruption")
    check(playing.decide("Kairo, stop") == .submit, "keep confirmed stop")
    check(playing.decide("stop") == .ignore && playing.decide("") == .ignore, "no command after a withdrawn interruption")
    playing.overlap(.named)
    check(playing.decide("Kairo, stop") == .ignore, "ignore own name even when the audio has ended")
    var mixed = WakeReview(echo: .playing)
    check(mixed.preview("Speaking over Kairo"), "stop a possible overlap")
    check(mixed.decide("Speaking over Kairo") == .ignore, "a mention cannot open a new command")
    check(mixed.decide("Kairo, yes") == .listen, "never act on overlapping speech")
    var playbackEcho = PlaybackEcho()
    playbackEcho.update("I am Kairo", now: 10)
    playbackEcho.update("Here to help", now: 11)
    check(playbackEcho.state(at: 13) == .named, "preserve previous spoken name")
    var own = WakeReview(echo: playbackEcho.state(at: 13))
    check(!own.preview("Kairo") && own.decide("Kairo") == .ignore, "do not wake on the speaker")
    playbackEcho.update(nil, now: 13)
    playbackEcho.update(nil, now: 14)
    check(playbackEcho.state(at: 14.49) == .named && playbackEcho.state(at: 14.5) == .quiet, "end echo after cancellation, even with no mic input")
    playbackEcho.update("The time is noon", now: 25)
    check(playbackEcho.state(at: 25.1) == .playing, "forget the name across separate replies")
}

// Playback, recognition and the wake detector do not depend on the display rate.
for saving in [false, true] {
    for chunk in [128, 160, 341, 512, 1024] {
        var meter = MeterCadence(), frames = 0, samples = 0
        check(!meter.due(samples: 0, lowPower: saving), "no empty meter frame")
        while samples < 160000 {
            let next = min(chunk, 160000 - samples)
            if meter.due(samples: next, lowPower: saving) { frames += 1 }
            samples += next
        }
        let budget = saving ? 120 : 240
        check((min(160000 / chunk, budget) - 1...budget + 1).contains(frames), "bounded visual feedback over ten seconds")
    }
}
check(Performance.orbFPS(visible: true, calm: true, reduceMotion: false, lowPower: false, calmSeconds: 14) == 8, "orb breathes briefly")
check(Performance.orbFPS(visible: true, calm: true, reduceMotion: false, lowPower: false, calmSeconds: 15) == 0, "long-idle orb stops scheduling draws")
check(Performance.orbFPS(visible: true, calm: false, reduceMotion: false, lowPower: false, calmSeconds: 30) == 30, "instant feedback after a long idle")

// A cancelled recognizer can finish after the next command has already started.
var recognition = RecognitionTurn()
check(recognition.finish() == nil, "cannot finish before listening")
let firstTake = recognition.start()
check(recognition.acceptsPartial(firstTake), "current partial is visible")
check(recognition.finish() == firstTake, "finalize the current recording")
check(!recognition.acceptsPartial(firstTake), "ignore late partials during finalization")
check(recognition.finish() == nil, "do not close the same stream twice")
recognition.invalidate()
check(!recognition.consume(firstTake), "a stop discards a pending result")
let secondTake = recognition.start()
check(!recognition.acceptsPartial(firstTake), "do not display a prior command")
check(recognition.finish() == secondTake, "next command can finish")
check(!recognition.consume(firstTake), "an old final cannot interrupt a newer one")
check(recognition.consume(secondTake), "accept current final once")
check(!recognition.consume(secondTake), "no duplicate delivery")
let abandoned = recognition.start()
let replacement = recognition.start()
check(!recognition.acceptsPartial(abandoned) && recognition.acceptsPartial(replacement), "replacement invalidates previous audio")

// A device change must not strand synthesis or complete the wrong reply.
// A cold speaker needs a short lead-in, not a delay on every phrase.
var playback = PlaybackStart()
playback.engineStarted(at: 50)
check((4799...4800).contains(playback.leadIn(at: 50, rate: 24000)), "cold speaker lead-in")
check((2399...2400).contains(playback.leadIn(at: 50.1, rate: 24000)), "synthesis time counts toward warmup")
check(playback.leadIn(at: 51, rate: 24000) == 0, "warm output starts immediately")
check(playback.requestRetry() && playback.waiting, "retain first clip on cold start failure")
check(!playback.requestRetry(), "coalesce repeated output changes")
playback.resume()
check(!playback.waiting && !playback.requestRetry(), "retry is bounded")
playback.resetClip()
check(playback.requestRetry(), "next clip has its own retry")
playback.resetClip()
check(!playback.waiting, "a stop clears a pending retry")
check(SpeechSamples.trim([], tail: 0.2, rate: 24000).isEmpty, "empty render cannot be spoken")
check(SpeechSamples.trim([Float](repeating: 0, count: 2400), tail: 0.2, rate: 24000).isEmpty,
      "silent Kokoro output needs fallback")
check(SpeechSamples.trim([0.5, .nan, 0.4], tail: 0.2, rate: 24000).isEmpty,
      "invalid samples never reach output")
let audible = SpeechSamples.trim([Float](repeating: 0.2, count: 480), tail: 0.2, rate: 24000)
check(audible.count == 5280 && audible[240] == 0.2 && audible.last == 0, "keep speech with a short tail")

var generation = VoiceGeneration()
let initialOutput = generation.output, initialReply = generation.reply
generation.changeOutput()
check(generation.output != initialOutput, "ignore old player completion")
check(generation.reply == initialReply, "headphone changes preserve pending synthesis")
check(generation.shouldReportFailure(), "display a playback failure")
check(!generation.shouldReportFailure(), "avoid one warning per sentence")
let newOutput = generation.output
generation.stop()
check(generation.output != newOutput && generation.reply != initialReply, "stop invalidates pending audio")
check(generation.shouldReportFailure(), "a new reply can report a new problem")

// A converter may request its input more than once.
let clip = SingleUse([Float](repeating: 0.25, count: 512))
check(clip.take()?.count == 512, "first read transfers all samples")
check(clip.take() == nil, "second read reaches end of stream")
let contestedClip = SingleUse(42)
let consumers = Mutex<Int>(0)
DispatchQueue.concurrentPerform(iterations: 64) { _ in
    if contestedClip.take() == 42 { consumers.withLock { $0 += 1 } }
}
check(consumers.withLock { $0 } == 1, "only one concurrent reader receives the buffer")

// Separate elements may have identical names. Treat previews as private and
// never use a message body as evidence of who owns the conversation.
let rahul = "Rahul Sharma"
let sameNames = [rahul, rahul]
let withPreviews = ["Rahul Sharma, College", "Rahul Sharma, Office"]
for labels in [sameNames, withPreviews, Array(withPreviews.reversed()), ["RAHUL   SHARMA", rahul]] {
    let rows = labels.map { ($0, false, false, false) }
    let result = TargetPolicy.pick(rahul, among: rows, field: false, row: true, exact: true)
    check(result.0 == nil && result.1.count == 2, "duplicate elements are not unique")
    check(!result.1.contains { $0.contains(",") }, "no previews in tie labels")
    check(RecipientPolicy.resolve(rahul, rows: labels) == .ambiguous, "duplicate contact names")
}
check(RecipientPolicy.resolve(rahul, rows: ["Riya", "rahul SHARMA, today"]) == .unique(1), "exact full name")
check(RecipientPolicy.resolve(rahul, rows: [rahul], complete: false) == .incomplete, "truncated scan")
check(RecipientPolicy.resolve(rahul, rows: []) == .missing, "empty search")
check(RecipientPolicy.resolve("Rahul", rows: [rahul]) == .missing, "partial name")
check(RecipientPolicy.resolve("Rahul", rows: ["Rahul", rahul]) == .ambiguous, "short exact plus full")
check(RecipientPolicy.resolve(rahul, rows: [rahul, "Rahul Sharma — Office"]) == .ambiguous, "qualified names")
check(RecipientPolicy.resolve("Rahul Sharma — Office", rows: [rahul, "Rahul Sharma — Office"]) == .unique(1), "specific name")
check(RecipientPolicy.resolve("College", rows: withPreviews) == .missing, "preview text")
check(RecipientPolicy.resolve(rahul, rows: ["Riya\nRahul Sharma"]) == .missing, "multiline preview")
check(RecipientPolicy.resolve("Rahul Sharm", rows: [rahul]) == .missing, "no fuzzy names")
check(RecipientPolicy.resolve("राहुल", rows: ["राहुल", "राहुल, आज"]) == .ambiguous, "Hindi duplicates")
check(RecipientPolicy.resolve("राज", rows: ["राजा"]) == .missing, "vowels distinguish recipients")
check(RecipientPolicy.resolve("@a.b", rows: ["a.b", "@ab", "@a.b"]) == .unique(2), "handle punctuation")
check(RecipientPolicy.resolve("José", rows: ["Jose\u{301}"]) == .unique(0), "canonical Unicode")
for invalid in ["", " ", "???", "Rahul\nSharma", "A\u{202e}b", "a\u{0000}b", String(repeating: "a", count: 161)] {
    check(RecipientPolicy.key(invalid).isEmpty, "reject unsuitable contact names")
}
check(RecipientPolicy.composer("Type a message") && RecipientPolicy.composer("संदेश लिखें"), "composer labels")
check(!RecipientPolicy.composer("Subject"), "unrelated field")
func contact(_ name: String, request: String? = nil, id: String = "", link: String? = nil,
             row: String? = nil, selected: String? = nil) -> RecipientPolicy.Identity? {
    RecipientPolicy.Identity(heading: name, requested: request ?? name, identifier: id,
                             link: link.flatMap { URL(string: $0) }, selectedRowID: row,
                             selectedLink: selected.flatMap { URL(string: $0) })
}
let initial = contact(rahul, id: "header", row: "a")
check(initial?.requiresReview == true, "widget identifier is not proof")
check(initial == contact(rahul, id: "header", row: "a"), "unchanged view")
check(initial != contact(rahul, id: "changed", row: "a"), "same name new identifier")
check(initial != contact(rahul, id: "header", row: "b"), "same name new selected contact")
check(initial != contact(rahul, id: "header"), "selection lost")
check(contact("Messages") == nil && contact("Chat") == nil, "generic heading")
check(contact("Rahul Sharma", request: "Rahul") == nil, "no partial heading")
let number = "+12025550101", phoneLink = "tel:+12025550101"
check(contact(number, link: phoneLink)?.requiresReview == false, "explicit matching phone")
check(contact(number, link: "tel:+12025550102") == nil, "phone mismatch")
check(contact(number, link: phoneLink, selected: "tel:+12025550102") == nil, "selected contact mismatch")
check(contact(rahul, link: phoneLink)?.requiresReview == true, "unrequested phone needs review")
check(contact(rahul, link: phoneLink) != contact(rahul), "address disappeared")
check(contact(rahul, link: phoneLink) != contact(rahul, link: "tel:+12025550102"), "address changed")
check(contact("a@example.org", link: "mailto:a@example.org")?.requiresReview == false, "explicit email")
check(contact("a@example.org", link: "mailto:b@example.org") == nil, "wrong email")
for url in ["https://example.org", "mailto:a@example.org?cc=b@example.org", "mailto:a@example.org,b@example.org"] {
    check(contact("a@example.org", link: url)?.requiresReview == true, "untrusted profile or extra recipients")
}
check(RecipientPolicy.resolve("Rahul", rows: [rahul], openHeader: true) == .ambiguous, "open header plus plausible row")
check(contact(rahul, link: phoneLink)?.matchesSelection(number) == true, "contact row matches open chat")
check(contact(rahul)?.matchesSelection(number) == false, "selected address lost")
check(contact(rahul, link: phoneLink)?.matchesSelection("+12025550102") == false, "selection changed on click")
for phrase in ["Share par click karna safe hai kya", "Open Settings theek hoga kya?",
               "भेजना सुरक्षित है क्या", "Kairo, Notes kholna sahi rahega kya"] {
    let input = Speech.spokenInput(phrase)
    check(Speech.blocksActions(input) && Speech.quick(input) == nil && !plan(input).tryInstant,
          "safety question after action")
}
for phrase in ["Bas itna hi chahiye tha", "बस इतना ही चाहिए था।", "Thanks, that is all I needed."] {
    check(window.next(phrase, now: 155, answeringQuestion: true, explicit: false) == .stop, "end conversation")
}
check(Speech.quick("Could you open a fresh tab?") == .keys("newtab"), "fresh tab is a shortcut")
check(Speech.quick("Calculator ek baar khol dena") == .open("Calculator"), "exclude request modifier")
check(Speech.quick("Next wala song baja do") == .music("next"), "avoid web search for next song")
check(Speech.quick("Next wala song mat bajao") == nil, "refusal still takes precedence")
for phrase in ["Abhi ka waqt bata dena", "कृपया अभी का समय बता दीजिए", "समय बताना",
               "Kairo abhi ka samay batao", "Tell me what time it is", "क्या समय हुआ है", "Abhi kitne baj rahe hain", "What is the time right now?"] {
    check(Speech.quick(phrase) == .tell("time"), "clock paraphrase " + phrase)
}
for phrase in ["Which date is it?", "Tell me what date it is", "What’s today’s date?",
               "Aaj kaunsi tareekh hai", "आज कौन सी तारीख़ है", "तारीख बता देना",
               "Which day is it?", "Tell me what day it is", "Aaj ka day kya hai", "आज की तारीख़ बता दीजिए"] {
    check(Speech.quick(phrase) == .tell("date"), "date paraphrase " + phrase)
}
for phrase in ["Abhi ka time Paris mein batana", "Which date is it in Tokyo?", "What date is it tomorrow?",
               "आज की तारीख मत बताना", "अभी का समय बताना और फ़ाइल भेजो", "Ka time batao",
               "Don't tell me what time it is", "Which day is it in Japan?", "Abhi kitne baj rahe hain in London"] {
    check(Speech.quick(phrase) == nil, "no wrong local clock shortcut")
}
let ambiguousChat = ActionScope()
check(ambiguousChat.beginTool("message", args: ["to": rahul]) == .allow, "start contact search")
ambiguousChat.endTool(failed: true, read: ActionScope.isRead("message", [:]))
for alternative in ["message", "send", "click", "type_text", "press_keys"] {
    check(ambiguousChat.beginTool(alternative, args: [:]) == .deny, "no fallback after ambiguous contact")
}
check(!ambiguousChat.reserveSend(), "blocked send after ambiguity")

let targets = [
    (name: "Password", editable: true, secret: true, search: false),
    (name: "Search", editable: true, secret: false, search: true),
    (name: "Send report", editable: false, secret: false, search: false),
    (name: "Send photo", editable: false, secret: false, search: false),
    (name: "Message", editable: true, secret: false, search: false)
]
func matchTarget(_ name: String, field: Bool = false, row: Bool = false, exact: Bool = false) -> (Int?, [String]) {
    TargetPolicy.pick(name, among: targets, field: field, row: row, exact: exact)
}
check(matchTarget("Password").0 == nil, "never offer password fields")
check(matchTarget("search", field: true).0 == 1, "search input")
check(matchTarget("message", field: true).0 == 4, "message input")
check(matchTarget("send").0 == nil && matchTarget("send").1.count == 2, "ambiguous button needs clarification")
check(matchTarget("Send report", row: true, exact: true).0 == 2, "exact visible target")
check(matchTarget("report", exact: true).0 == nil, "a mention is not an exact target")
check(matchTarget("Message", row: true).0 == nil, "do not click a text field as a row")
check(TargetPolicy.gate(press: "Pay now") == .never("Pay now"), "payment blocked")
check(TargetPolicy.gate(press: "Send") == .ask("Send"), "send requires approval")
check(TargetPolicy.gate(press: "Delete") == .ask("Delete"), "delete requires approval")
check(TargetPolicy.gate(press: "Search") == .go, "search stays available")
let activity = Label("mcp__mac__read_file", ["path": "/Users/example/report.txt"])
check(activity.what == "report.txt", "activity uses only the last path component")
check(Label("send", ["to": "Demo"]).done == "Send attempted", "activity cannot claim verified delivery")

// Phase 18. Check the actual target and the parser used after transcription.
let spokenVariants: [(Speech.Quick, [String])] = [
    (.open("Notes"), ["नोट्स ऐप खोल दीजिए", "काइरो, नोट्स ऐप खोलो।", "Notes ऐप खोल दीजिए"]),
    (.open("Safari"), ["सफ़ारी ऐप खोल दीजिए", "Safari chalu kar dena"]),
    (.open("Calculator"), ["कैलकुलेटर ऐप खोल दीजिए", "Calculator start kar dena", "Kairo Calculator please start kar dena"]),
    (.keys("newtab"), ["एक नया टैब खोल दीजिए", "नया टैब खोल दीजिए।", "Naya tab khol dena"]),
    (.volume("down"), ["Can you turn the sound down a bit?", "Turn sound down a little", "lower the sound a bit",
                       "Volume thoda neeche karo", "आवाज़ थोड़ी नीचे कर दो", "Volume ko niche kar dena"]),
    (.volume("up"), ["Turn the sound up a little", "Awaaz thodi upar kar do", "वॉल्यूम ऊपर करो"]),
    (.scroll("bottom"), ["पन्ने के एकदम नीचे जाओ", "इस पेज के सबसे नीचे जाओ।", "Panne ke bilkul neeche jao", "पेज ke ekdum neeche jao"]),
    (.scroll("top"), ["पन्ने के एकदम ऊपर जाओ", "इस पन्ने के सबसे ऊपर जाओ।", "Page ke ekdum upar jao"])
]
for (target, variants) in spokenVariants {
    for phrase in variants {
        let input = Speech.spokenInput(phrase)
        check(Speech.quick(phrase) == target && Speech.quick(input) == target, "exact local target \(phrase)")
        check(AutoRoute(input, attached: false, deep: false).tryInstant, "try command before AI \(phrase)")
        check(!AutoRoute(input, attached: true, deep: false).tryInstant, "no quick action with attachment")
        check(!AutoRoute("Ask locally " + input, attached: false, deep: false).tryInstant, "respect explicit local chat")
        for prefix in ["Never ", "मत ", "Nahi ", "How do I "] {
            let blocked = Speech.spokenInput(prefix + phrase)
            check(Speech.quick(blocked) == nil && Speech.blocksActions(blocked), "no negated or quoted action \(blocked)")
        }
    }
}
for phrase in ["ऐप खोल दीजिए", "एप खोलो", "नया ऐप खोल दीजिए", "ऐप ऐप खोलो", "Calculator start kar dena?",
               "Unknown start kar dena", "नोट्स ऐप मत खोल दीजिए", "क्या नया टैब खोल दीजिए?",
               "Turn down the sound and quit", "Volume thoda neeche karo aur paste karo",
               "क्या पन्ने के एकदम नीचे जाओ?", "पन्ने के एकदम नीचे जाओ फिर भेजो",
               "type the words Volume thoda neeche karo", "Message Sam saying Calculator start kar dena"] {
    check(Speech.quick(phrase) == nil, "no shortcut from unsafe or incomplete input \(phrase)")
}
check(Speech.Quick.scroll("bottom").missingRequirement == .accessibility, "scroll permission fallback")
check(Speech.Quick.keys("newtab").missingRequirement == .accessibility, "new tab permission fallback")
check(Speech.Quick.volume("down").missingRequirement == .outputVolume, "unavailable volume stays local")
check(Speech.Quick.open("notes").missingRequirement == .namedApp, "missing known app stays local")
check(Speech.Quick.open("other").missingRequirement == nil, "keep existing ambiguous routing")

for yes in ["हाँ जी कर दीजिए", "हां जी कर दीजिए", "काइरो हाँ जी कर दीजिए", "काईरो, हां जी कर दीजिए।"] {
    check(PermissionReply.evaluate(yes, manual: false) == .allowOnce, "one voice approval \(yes)")
    check(PermissionReply.evaluate(yes, manual: true) == .pending, "manual review is required")
    for echo in ["क्या जवाब है हाँ जी कर दीजिए?", "हां जी कर दीजिए", "Haan ji kar dijiye!"] {
        check(PermissionReply.evaluate(yes, manual: false, prompts: [echo]) == .pending, "reject prompt echo")
    }
    for uncertain in [yes + "?", yes + "？", "नहीं " + yes, yes + " लेकिन रुको", yes + " मत करो",
                      yes + " और भेजो", "क्या " + yes, "“" + yes + "”", "No, Kairo, " + yes] {
        check(PermissionReply.evaluate(uncertain, manual: false) != .allowOnce, "do not infer permission \(uncertain)")
    }
}
check(PermissionReply.evaluate("haan ji kar dijiye", manual: false, prompts: ["हां जी कर दीजिए"]) == .pending, "cross-script echo")

// Context references never replace names inside arbitrary text or answer approvals.
let references: [(ReferenceIntent, [String])] = [
    (.anotherExample, ["Could you give me another example?", "Show me one more example", "Please give another example",
                       "एक और उदाहरण दे सकते हो?", "Ek aur example de sakte ho?", "Ek aur example do",
                       "एक और example दे दो", "Kairo, ek aur udaharan de sakte hain?"]),
    (.closeApp, ["Close it", "Kairo, quit that app.", "Ab usko close karo", "Usko band kar do", "Isko close kardo", "काइरो, उसे बंद करो।", "अब इस ऐप को बंद कर दो"]),
    (.repeatAnswer, ["Repeat that.", "Say it again", "Phir se bolo", "फिर से बताओ", "दोबारा बोलो"]),
    (.continueExplanation, ["Please continue with the explanation", "Continue your explanation", "Please keep explaining",
                            "आगे समझाते रहो", "काइरो, आगे समझाओ।", "Aage explain karte raho", "Aage samjhao"]),
    (.rephrase, ["Make it shorter", "In English", "Explain that in Hindi", "Hindi mein samjhao", "Ab Hinglish mei batao", "English me bolo", "आसान शब्दों में बताओ", "हिन्दी में समझाओ", "Give me an example", "Ek example do"])
]
for (expected, examples) in references {
    for words in examples {
        check(ReferenceIntent.parse(words) == expected, "understand \(words)")
        check(followWindow(0)!.next(words, now: 2, answeringQuestion: false, explicit: false) == .submit, "voice follow-up \(words)")
        check(Speech.consent(words) != .yes, "never consent from \(words)")
    }
}
for words in ["don't close it", "No Kairo, close it", "usko band mat karo", "इसे बंद मत करो", "How do I close it?",
              "Close it?", "Close Notes", "Close the tab", "usko bhej do", "yes", "okay", "send it", "message mat bhejo",
              "tell Riya to close it", "type repeat that", "search for in Hindi", "close it and send a message",
              "groq: close it", "Ask locally, make it shorter", "I heard you. Kairo, close it", "Baad mei baat karte h",
              "Type the words ek aur example do", "Ek aur example do aur Notes kholo", "एक और उदाहरण मत दो",
              "Can you give me another example and send it?", "They said ek aur example do", "एक और उदाहरण", "Ek aur",
              "Close it\nopen Chrome", "close it, maybe", "repeat the command", "remember that", "na usko band karo"] {
    check(ReferenceIntent.parse(words) == nil, "reject as a reference \(words)")
}
check(ReferenceIntent.language(in: "English mein batao") == .english, "switch pronunciation to English")
check(ReferenceIntent.language(in: "in Hinglish") == .hinglish, "switch pronunciation to Hinglish")
check(ReferenceIntent.language(in: "हिंदी में बताओ") == .hindi, "switch pronunciation to Hindi")
let rememberedApp = AppReference(pid: 41, bundle: "org.example.Notes", revision: 2, opened: 100)
check(rememberedApp.matches(pid: 41, bundle: "org.example.Notes", revision: 2, now: 160), "app inside deadline")
check(!rememberedApp.matches(pid: 41, bundle: "org.example.Notes", revision: 2, now: 161), "expired app")
check(!rememberedApp.matches(pid: 41, bundle: "org.example.Notes", revision: 3, now: 101), "switched away and back")
check(!rememberedApp.matches(pid: 42, bundle: "org.example.Notes", revision: 2, now: 101), "relaunched app")
check(!rememberedApp.matches(pid: 41, bundle: "org.example.Mail", revision: 2, now: 101), "reused pid")
check(!rememberedApp.matches(pid: 41, bundle: nil, revision: 2, now: 101), "missing bundle")
check(!AppReference(pid: 5, bundle: "com.apple.finder", revision: 1, opened: 0).matches(pid: 5, bundle: "com.apple.finder", revision: 1, now: 1), "Finder excluded")
let launchScope = ActionScope(targetPID: 11)
check(launchScope.verifiedLaunch == nil, "foreground alone does not imply launch")
launchScope.opened(41)
check(launchScope.verifiedLaunch == 41, "bind verified launch")
launchScope.stop()
check(launchScope.verifiedLaunch == nil, "no reuse of stopped launch")
let rewriteScope = ActionScope(informational: true)
rewriteScope.blockActions()
for name in ["send", "message", "quit_app", "remember", "read_clipboard", "open_app", "type_text", "calculate"] {
    check(rewriteScope.beginTool(name, args: [:]) == .deny, "rewriting cannot call \(name)")
}
for source in [LastAnswer.Source.instant, .local, .selected] {
    let answer = LastAnswer(source, at: 10, spoken: "समय पाँच बजे है।")
    check(answer.response(to: .repeatAnswer, now: 130) == .replay("समय पाँच बजे है।"), "retain original pronunciation")
    check(answer.response(to: .repeatAnswer, now: 131) == .unavailable, "expired replay")
    check(answer.response(to: .continueExplanation, now: 12) == (source == .instant ? .unavailable : .followUp(source)),
          "explanation stays with its provider")
    check(answer.response(to: .anotherExample, now: 12) == (source == .instant ? .unavailable : .followUp(source)), "example stays with the previous AI")
    check(answer.response(to: .anotherExample, now: 131) == .unavailable, "example link expires")
    check(answer.response(to: .continueExplanation, now: 131) == .unavailable, "explanation expires")
    check(answer.response(to: .rephrase, now: 2) == .unavailable, "ignore negative age")
    check(answer.response(to: .closeApp, now: 12) == .unavailable, "an answer is not an app")
    check(answer.response(to: .rephrase, now: 12) == (source == .instant ? .unavailable : .followUp(source)), "stay on original service")
}
for words in ["  ", String(repeating: "क", count: 1500)] {
    check(LastAnswer(.local, at: 0, spoken: words).response(to: .repeatAnswer, now: 1) == .unavailable, "no empty or truncated replays")
}
check(oldSettings.replyGuidance.isEmpty && oldSettings.replyLanguage == .auto, "default preferences are neutral")
let badLanguage = try JSONDecoder().decode(Settings.self, from: Data(#"{"replyLanguage":"custom prompt","briefReplies":"yes"}"#.utf8))
check(badLanguage.replyGuidance.isEmpty, "unknown preferences cannot inject text")
for language in ReplyLanguage.allCases {
    var choice = Settings()
    choice.name = "PRIVATE TEST NAME"
    choice.replyLanguage = language
    choice.briefReplies = true
    let restored = try roundTrip(choice)
    check(restored.replyLanguage == language && restored.briefReplies, "save reply choices")
    let guide = restored.replyGuidance
    check(!guide.contains(choice.name) && guide.contains("one or two sentences"), "only style data")
    let local = try LocalChat().request("hello", loose: false, guidance: guide)
    let payload = try JSONSerialization.jsonObject(with: local.httpBody!) as! [String: Any]
    let rows = payload["messages"] as! [[String: String]]
    check(rows.first?["content"]?.contains(guide) == true && rows.last?["content"] == "hello", "preferences stay separate from the user request")
    let remote = Prompt.message("hello", spoken: true, files: [], about: nil, guidance: guide)
    check(remote.contains(guide) && remote.hasSuffix("hello") && !remote.contains(choice.name), "private name excluded")
}
check(!ReplyLanguage.auto.usesHindi("Open Notes", previous: true), "switch back on a short English command")
check(ReplyLanguage.auto.usesHindi("Notes kholo", previous: false), "switch to Hinglish")
check(ReplyLanguage.auto.usesHindi("Continue", previous: true), "neutral continuation")
check(ReplyLanguage.english.usesHindi("समय बताओ", previous: true) == false, "English preference")
check(ReplyLanguage.hinglish.usesHindi("Time", previous: false), "Hinglish preference")

// Personal commands, including unknowns and explicit model overrides, must
// stay separate from legacy AI memory, approval, search and dictation paths.
func checkPersonalMemory() throws {
    let labels: Set<String> = ["project", "course"]
    let examples: [(String, PersonalIntent)] = [
        ("Remember my project as Kairo", .save("project", "Kairo")),
        ("Kairo, remember that my project is Kairo.", .save("project", "Kairo")),
        ("Actually, my project is Atlas", .correct("project", "Atlas")),
        ("Yaad rakho mera project Kairo hai", .save("project", "Kairo")),
        ("याद रखो मेरा प्रोजेक्ट काइरो है।", .save("प्रोजेक्ट", "काइरो")),
        ("Remember that I like board games", .note("I like board games")),
        ("Recall my project", .recall("project")),
        ("What's my project?", .recall("project")),
        ("Mera project kya hai?", .recall("project")),
        ("मेरा प्रोजेक्ट क्या है?", .recall("project")),
        ("What is my saved course?", .recall("course")),
        ("Forget my project", .forget("project")),
        ("Use Chrome as my browser", .save("browser", "Chrome")),
        ("Actually, use Safari as my browser", .save("browser", "Safari")),
        ("Actually, use Chrome instead.", .instead("Chrome")),
        ("Actually use Safari instead?", .blocked),
        ("Change my editor to VS Code", .correct("editor", "VS Code")),
        ("Use Notes as my notes app", .save("notes app", "Notes")),
        ("Open my notes app", .open("notes app")),
        ("Kairo, open my browser.", .open("browser")),
        ("Mera editor kholo", .open("editor")),
        ("मेरा ब्राउज़र खोलो।", .open("browser")),
        ("What is my browser?", .recall("browser")),
        ("Recall my missing label", .recall("missing label")),
        ("Remember my project as Kairo?", .blocked),
        ("Forget my project?", .blocked),
        ("Open my editor and then send", .clarify)
    ]
    for (line, expected) in examples {
        for input in [line, Speech.spokenInput(line)] {
            let local = AutoRoute(input, attached: false, deep: true, continuingTask: true, personalKeys: labels)
            check(local.destination == .personal(expected), "personal decision \(line) got \(local.destination)")
            check(local.handledOnDevice && !local.tryInstant && local.text.isEmpty, "no prompt or implicit action")
            let file = AutoRoute(input, attached: true, deep: false, personalKeys: labels)
            check(file.destination == .personal(.attachment) && file.text.isEmpty, "no file sent")
            for prefix in ["Ask Groq ", "Ask locally "] {
                let model = AutoRoute(prefix + input, attached: false, deep: false, personalKeys: labels)
                check(model.destination == .personal(.blocked) && model.text.isEmpty, "no override for personal data \(line)")
            }
        }
    }
    for text in ["Never open my browser", "No, Kairo, open my editor", "Kairo, mera editor mat kholo",
                 "What if I open my browser?", "Open my editor?", "Open my editor and paste",
                 "Forget my browser and then open Chrome", "Tell me how to open my browser",
                 "मेरा एडिटर मत खोलो", "Maybe use Safari as my browser"] {
        let route = AutoRoute(text, attached: false, deep: false)
        if case .personal(.open) = route.destination { check(false, "unsafe launch \(text)") }
        check(!route.tryInstant || Speech.quick(text) == nil, "no immediate execution \(text)")
    }
    let dictate = AutoRoute("type the words remember my project as Kairo", attached: false, deep: true)
    check(dictate.destination == .dictation(.type("remember my project as Kairo")), "preserve literal")
    check(PersonalIntent.parse("Open Safari") == nil, "named app stays explicit")
    check(PersonalIntent.parse("What is my battery level?") == nil, "unrelated status question")
    check(PersonalIntent.parse("What time is it?") == nil, "clock unchanged")
    check(PermissionReply.evaluate("Yes", manual: true) == .pending, "no spoken memory approval")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("personal.json")
    let library = PersonalLibrary(url: url)
    let start = library.snapshot
    var edit = ["revision": start.revision, "action": "save", "label": "browser", "value": "Safari", "id": ""]
    check((try? start.editorChange(edit)) == nil, "facts cannot create shortcuts")
    edit["action"] = "saveApp"
    let appEdit = try start.editorChange(edit)
    check(appEdit.after?.label == "browser" && appEdit.detail.contains("Open my browser"), "explicit app review")
    edit["value"] = "Terminal"
    check((try? start.editorChange(edit)) == nil, "unlisted app denied")
    edit["label"] = "project"
    check((try? start.editorChange(edit)) == nil, "shortcut cannot become a fact")
    edit["action"] = "save"
    edit["value"] = "Kairo"
    let save = try PersonalIntent.save("Project", "Kairo").proposal(in: start)
    check(try start.editorChange(edit).after == save.after, "same edit from settings and voice")
    check(!FileManager.default.fileExists(atPath: url.path), "proposal alone writes nothing")
    check(save.before == nil && save.detail.contains("Kairo"), "show the value")
    try library.commit(save)
    let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
    check(permissions?.intValue == 0o600, "owner-only memory file")
    let restored = PersonalLibrary(url: url)
    check((try? restored.snapshot.editorChange(edit)) == nil, "old editor cannot write over changes")
    edit["revision"] = restored.snapshot.revision
    edit["action"] = "forget"
    check((try? restored.snapshot.editorChange(edit)) == nil, "blank deletion denied")
    edit["id"] = "project"
    check(try restored.snapshot.editorChange(edit).before == save.after, "forget requires known ID")
    check(restored.snapshot.entry("PROJECT")?.value == "Kairo", "memory survives restart")
    let update = try PersonalIntent.correct("project", "Atlas").proposal(in: restored.snapshot)
    check(update.detail.contains("Kairo") && update.detail.contains("Atlas"), "review replacement")
    try restored.commit(update)
    check(restored.snapshot.entries.count == 1 && restored.snapshot.entry("project")?.value == "Atlas", "replaced")
    check((try? restored.commit(update)) == nil, "no replay of old revision")
    let stale = try PersonalIntent.forget("project").proposal(in: library.snapshot)
    check((try? library.commit(stale)) == nil, "detect another writer")
    check(library.unavailable && PersonalLibrary(url: url).snapshot == restored.snapshot, "external update retained")
    let role = try PersonalIntent.save("browser", "Google Chrome").proposal(in: restored.snapshot)
    try restored.commit(role)
    check(restored.snapshot.entry("browser")?.value == "Chrome", "canonical app")
    let active = restored.snapshot
    guard let context = RecentPreference(active.entries[0], in: active, at: 50) else {
        return check(false, "saved app role has correction context")
    }
    let correction = context.correction("Safari", in: active, now: 110)
    check(correction == .correct("browser", "Safari"), "only change the saved role")
    let review = try correction?.proposal(in: active)
    check(review?.before?.value == "Chrome" && review?.after?.value == "Safari", "correction needs new review")
    check(restored.snapshot == active, "suggested correction has no side effects")
    check(context.correction("Safari", in: active, now: 111) == nil, "expire reference after one minute")
    check(context.correction("Safari", in: active, now: 40) == nil, "negative age cannot correct")
    check(context.correction("VS Code", in: active, now: 60) == nil, "never switch categories")
    check(context.correction("Safari and paste", in: active, now: 60) == nil, "no compound replacement")
    check(context.correction("Safari", in: start, now: 60) == nil, "stale reference cannot correct")
    check(RecentPreference(active.entry("project")!, in: active, at: 50) == nil, "a fact never establishes a launch role")
    let collision = try PersonalEntry.validated("browser", "Safari")
    check((try? restored.snapshot.change("project", to: collision)) == nil, "no overwrite on rename")
    check((try? restored.snapshot.change(nil, to: collision)) == nil, "no replacement by new item")
    let literal = try PersonalEntry.validated("idea", "Open Notes")
    try restored.commit(restored.snapshot.change("project", to: literal))
    check(restored.snapshot.entry("project") == nil && restored.snapshot.entry("idea") == literal, "rename fact")
    check(!PreferredApp.isRole(literal.label), "fact cannot open an app")
    for choice in PreferredApp.catalog {
        let item = try PersonalEntry.validated(choice.role, choice.name.lowercased())
        check(PreferredApp.find(item.label, item.value) == choice, "preserve approved bundle")
        check((try? PersonalEntry.validated(choice.role, choice.name + " and paste")) == nil, "do not expand app")
    }
    for (label, value) in [("password", "secret"), ("WiFi", "pin 1234"), ("api key", "example"),
                           ("test", "1234 5678 9123 4567"), ("browser", "Terminal"), ("editor", "Notes"),
                           ("browser", "/Applications/Safari.app"), ("browser", "https://example.com"),
                           ("test", "A\nB"), ("name\u{202e}", "value"), ("", "test"), ("name", ""),
                           ("project", String(repeating: "a", count: 121))] {
        check((try? PersonalEntry.validated(label, value)) == nil, "reject invalid personal item")
    }
    try restored.commit(PersonalIntent.forget("idea").proposal(in: restored.snapshot))
    check(PersonalLibrary(url: url).snapshot.entry("idea") == nil, "forget persists")
    let current = restored.snapshot
    check((try? PersonalIntent.correct("project", "New").proposal(in: current)) == nil, "correction requires prior label")
    let note = try PersonalIntent.note("Piano").proposal(in: current)
    check(note.after?.label == "note 1", "new note label")
    var filled = PersonalBook()
    for i in 1...PersonalBook.limit { filled = try filled.applying(PersonalIntent.note("Demo \(i)").proposal(in: filled)) }
    check((try? PersonalIntent.note("Overflow").proposal(in: filled)) == nil, "cap without eviction")
    let other = folder.appendingPathComponent("damaged.json")
    let bytes = Data("damaged".utf8)
    try bytes.write(to: other)
    let damaged = PersonalLibrary(url: other)
    check(damaged.unavailable && (try? damaged.commit(save)) == nil, "fail closed on corrupt memory")
    check(try Data(contentsOf: other) == bytes, "corrupt file untouched")
    let link = folder.appendingPathComponent("link.json")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
    check(PersonalLibrary(url: link).unavailable, "no symlink reads")
    let impossible = PersonalLibrary(url: folder.appendingPathComponent("missing/file.json"))
    let draft = try PersonalIntent.note("No write").proposal(in: impossible.snapshot)
    check((try? impossible.commit(draft)) == nil && impossible.snapshot.entries.isEmpty, "failed write keeps snapshot")
}
try checkPersonalMemory()

func checkWorkspaces() throws {
    let requests: [(String,WorkspaceIntent)] = [
        ("Kairo, save my current workspace as Coding", .capture("Coding")),
        ("Kairo, save my current workspace as Coding.", .capture("Coding")),
        ("Kairo, save my current work space, as Coding.", .capture("Coding")),
        ("Save my current work-space as Coding.", .capture("Coding")),
        ("Save my current work‑space as: Coding.", .capture("Coding")),
        ("Save my current work\u{00a0}space as Coding.", .capture("Coding")),
        ("Save my current work  space named Coding.", .capture("Coding")),
        ("Save workspace Coding.", .capture("Coding")),
        ("Don’t save workspace Coding", .blocked),
        ("Save workspace Coding and delete it", .clarify),
        ("Save my current work space, as Coding?", .blocked),
        ("Save this work space as Study Group.", .capture("Study Group")),
        ("Capture workspace called Project-2", .capture("Project-2")),
        ("Mera workspace Coding naam se save karo", .capture("Coding")),
        ("Coding workspace save karo", .capture("Coding")),
        ("मेरा वर्कस्पेस पढ़ाई नाम से सेव करो", .capture("पढ़ाई")),
        ("Kairo, resume my Coding workspace", .resume("Coding")),
        ("Resume workspace Coding", .resume("Coding")),
        ("Restore my Study Group workspace.", .resume("Study Group")),
        ("Mera Coding workspace kholo", .resume("Coding")),
        ("कोडिंग वर्कस्पेस खोलो", .resume("कोडिंग")),
        ("Forget workspace Study Group", .remove("Study Group")),
        ("Remove my Coding workspace", .remove("Coding")),
        ("Don't resume my Coding workspace", .blocked),
        ("Kairo, Coding workspace mat kholo", .blocked),
        ("कोडिंग वर्कस्पेस मत खोलो", .blocked),
        ("Is it safe to open my Coding workspace?", .blocked),
        ("Save my workspace as Coding then send it", .clarify),
        ("Save workspace as ../x", .clarify),
        ("Restore workspace", .clarify),
        ("Save my workspace as Red and Blue", .clarify)
    ]
    for (raw, expected) in requests {
        for input in [raw, Speech.spokenInput(raw)] {
            let route = AutoRoute(input, attached: false, deep: true, continuingTask: true)
            check(route.destination == .workspace(expected), "workspace \(input) → \(route.destination)")
            check(route.handledOnDevice && route.text.isEmpty && !route.tryInstant, "workspace stays local")
        }
    }
    for prefix in ["Groq, ", "Ask locally ", "Local: ", "Ask Groq "] {
        let route = AutoRoute(prefix + "resume my Coding workspace", attached: false, deep: false)
        check(route.destination == .workspace(.blocked) && route.text.isEmpty, "override withheld")
    }
    check(AutoRoute("Resume workspace Coding", attached:true, deep:false).destination == .workspace(.attachment), "attachments withheld")
    if case .dictation = AutoRoute("Type the words resume my Coding workspace", attached:false, deep:false).destination {} else { check(false,"literal workspace dictation") }
    check(WorkspaceIntent.parse("What is a workspace?") == nil, "general question")
    check(WorkspaceIntent.parse("Search Downloads for workspace") == nil, "search still works")
    check(WorkspaceIntent.key("  My   Desk ") == "my desk", "space and case normalization")
    for name in ["", "   ", "/Users/user", "Today\nDelete", "A\u{202e}B", "Forget", "Work space", String(repeating:"w",count:37)] {
        check(!WorkspaceIntent.valid(name), "invalid workspace name")
    }
    for url in ["https://github.com/Kavya-Jain-coder/Kairo", "https://developer.apple.com/", "https://example.org"] {
        check(DeskPolicy.link(url), "eligible HTTPS \(url)")
    }
    for url in ["http://example.org","file:///a", "javascript:alert(1)", "https://localhost/a", "https://my.lan/a",
                "https://127.0.0.1","https://[::1]", "https://host.local", "https://example.com:443/a",
                "https://user@example.org", "https://example.org/a?t=1", "https://example.org/#frag",
                "https://example.org/reset", "https://example.org/invite/code", "https://example.org/..",
                "https://example.org/a%0A", "https://example.org/\n", "https://example.org/a/./b", "https://example.org/" + String(repeating:"x",count:1024)] {
        check(!DeskPolicy.link(url), "exclude ineligible links")
    }
    let screen = CGRect(x:-1920,y:25,width:1920,height:1000)
    let original = CGRect(x:-1920,y:125,width:960,height:800)
    let place = DeskLayout(window: original, usable: screen, display: 2)!
    check(place.frame(in:screen) == original && place.valid, "restore left-hand display")
    let small = CGRect(x:0,y:-600,width:840,height:600)
    check(place.frame(in:small) == CGRect(x:0,y:-540,width:420,height:480), "scale to replacement screen")
    let oversize = DeskLayout(window:screen.insetBy(dx:-500,dy:-20), usable:screen, display:1)!
    check(oversize.frame(in:small) == small, "constrain to visible bounds")
    check(DeskLayout(window:small, usable:screen, display:1) == nil, "ignore offscreen")
    let fractional = CGRect(x: -1110.5, y: 125.5, width: 800.5, height: 710.5)
    let saved = DeskLayout(window: fractional, usable: screen, display: 2)!
    let reloaded = try JSONDecoder().decode(DeskLayout.self, from: JSONEncoder().encode(saved))
    check(reloaded == saved, "preserve fractional coordinates across saves")
    let narrow = CGRect(x: 40, y: -90, width: 180, height: 120)
    check(reloaded.frame(in: narrow) == narrow, "minimum window size never exceeds usable display")
    check(DeskLayout(window: original, usable: .zero, display: 2) == nil, "reject empty display")
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    defer { try? fm.removeItem(at:root) }
    let url = root.appendingPathComponent("workspaces.json")
    let doc = root.appendingPathComponent("Notes.txt")
    try Data("one".utf8).write(to:doc)
    guard let file = DeskFile.identify(doc) else { return check(false,"identify regular document") }
    check(file.matches, "document unchanged")
    for path in [".env.txt", "program.command", "package.app", "script.sh", "executable", "line\nbreak.txt"] {
        check(!DeskFile.permitted(root.appendingPathComponent(path).path), "exclude unsafe path")
    }
    let link = root.appendingPathComponent("link.txt")
    try fm.createSymbolicLink(at:link,withDestinationURL:doc)
    check(DeskFile.identify(link) == nil, "skip document symlink")
    try fm.moveItem(at:doc,to:root.appendingPathComponent("Elsewhere.txt"))
    check(!file.matches, "skip moved file")
    try Data("two".utf8).write(to:doc)
    check(!file.matches, "skip replacement at same path")
    let editor = DeskApp(id:"com.apple.TextEdit",path:"/System/Applications/TextEdit.app",layout:place,document:file)
    let browser = DeskApp(id:DeskPolicy.chrome,path:"/Applications/Google Chrome.app",links:["https://example.com","https://example.org"])
    let snap = DeskSnapshot(name:"Coding",apps:[editor,browser])
    check(snap.valid && snap.count == 6, "complete preview")
    check(!DeskSnapshot(name:"Coding",apps:[editor,editor]).valid, "no duplicate targets")
    check(!DeskApp(id:"com.sample.foo",path:"/tmp/Code.app").valid, "exclude unrelated paths")
    check(!DeskApp(id:editor.id,path:editor.path,links:browser.links).valid, "links restricted to browsers")
    check(!DeskApp(id:browser.id,path:browser.path,document:file).valid, "restrict document readers")
    check(!DeskApp(id:browser.id,path:browser.path,links:["file:///tmp"]).valid, "revalidate decoded links")
    let invalid = [[],["w0"],["a1","d0"],["a1","a1"],["a1","t1-2"],["a0","a99"],["a0",doc.path]]
    for keys in invalid { check((try? snap.chosen(keys)) == nil, "reject forged selection") }
    let chosen = try snap.chosen(["a0","w0","a1","t1-1"])
    check(chosen.count == 4 && chosen.apps[0].document == nil && chosen.apps[1].links == ["https://example.org"], "save only selected items")
    let many = (1...17).map { DeskApp(id:"org.test.\($0)",path:"/Applications/\($0).app") }
    let large = DeskSnapshot(name:"Large",apps:many)
    check(try !large.valid && large.chosen(["a16"]).valid, "reduce a long app list")
    var review = DeskReview(mode:.capture,snapshot:snap,original:nil)
    let first = review.id
    check(review.selected == ["a0","a1"] && !review.matches(first,now:review.shownAt+0.1), "no early approval")
    check(review.matches(first,now:review.shownAt+1) && !review.matches(first,now:review.shownAt+181), "expire stale review")
    review.renew("Reading",loading:true)
    check(!review.matches(review.id,now:review.shownAt+1), "busy review")
    review.renew("Ready")
    check(!review.matches(first,now:review.shownAt+1), "rotated token")
    check(review.prompt(hindi:false).contains("Save selected"), "name the save button")
    check(!review.prompt(hindi:false).contains("Coding"), "never speak a private workspace in a prompt")
    let replace = DeskReview(mode:.capture,snapshot:snap,original:snap)
    check(replace.prompt(hindi:false).contains("Continue"), "replacement needs a second decision")
    let full = DeskReview(mode:.resume,snapshot:snap,original:snap)
    check(full.prompt(hindi:false).contains("Resume selected"), "name the resume button")
    check(Speech.trailsOff("Kairo, save my current workspace as"), "allow a pause before the workspace name")
    check(Speech.trailsOff("Save my current work space."), "allow a pause after workspace")
    check(!Speech.trailsOff("Save my current workspace as Coding."), "finish after the name")
    check(Speech.afterWake("Cairo is in Egypt") == nil, "keep city references asleep")
    check(try snap.chosen(full.selected) == snap, "resume reproduces selection")
    check(JSONSerialization.isValidJSONObject(full.payload), "bridge JSON")
    let library = DeskLibrary(url:url)
    let initial = try library.book.editing("Coding",replacing:nil,with:chosen)
    check(!fm.fileExists(atPath:url.path), "preview does not write")
    try library.commit(initial)
    let attrs = try fm.attributesOfItem(atPath:url.path)
    check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600, "owner-only permissions")
    let stored = try String(contentsOf:url,encoding:.utf8)
    check(!stored.contains("Notes.txt") && !stored.contains("example.com"), "no unselected data")
    let reload = DeskLibrary(url:url)
    check(reload.book.entry("coding") == chosen && reload.book.entry("code") == nil, "exact name after restart")
    check((try? initial.editing("Coding",replacing:nil,with:snap)) == nil, "no silent replace")
    let replacement = try initial.editing("coding",replacing:chosen,with:snap)
    try reload.commit(replacement)
    check((try? library.commit(initial)) == nil && library.unavailable, "stale writer rejected")
    let empty = try replacement.editing("Coding",replacing:snap,with:nil)
    try reload.commit(empty)
    check(DeskLibrary(url:url).book.entries.isEmpty && fm.fileExists(atPath:doc.path), "forget leaves documents alone")
    var book = empty
    for i in 1...12 {
        let entry = DeskSnapshot(name:"Desk \(i)",apps:[editor])
        book = try book.editing(entry.name,replacing:nil,with:entry)
    }
    check(book.valid && (try? book.editing("Coding",replacing:nil,with:snap)) == nil, "library capacity")
    check(DeskLibrary(url:link).unavailable, "no symlink reads")
    let corrupt = Data("broken".utf8)
    try corrupt.write(to:url)
    let damaged = DeskLibrary(url:url)
    check(damaged.unavailable && (try? damaged.commit(initial)) == nil, "corrupt book fails closed")
    check(try Data(contentsOf:url) == corrupt, "keep corrupt file untouched")
}
try checkWorkspaces()

// Use the same routes as live requests, with synthetic data and no model, microphone or tools.
func checkIntentBoundaries() {
    let local: [(String, AutoRoute.Destination)] = [
        ("remember that my project is Pine", .personal(.save("project", "Pine"))),
        ("type the words do not disturb", .dictation(.type("do not disturb"))),
        ("message Sam saying I'll be late", .dictation(.message(to: "Sam", body: "I'll be late", app: nil))),
        ("save my current workspace as Coding", .workspace(.capture("Coding"))),
        ("run routine Study time", .routine(.run("study time"))),
        ("find all PDFs in Downloads", .search(.files(.downloads, FileQuery(type: "pdf"))))
    ]
    for prefix in ["Just ", "Please, ", "Could you ", "Kairo, just ", "Kairo, please, just ",
                   "Would you kindly ", "PLEASE，\u{00A0}just ", "Zara ", "कृपया "] {
        for (words, target) in local {
            let line = prefix + words
            for phrase in [line, Speech.spokenInput(line)] {
                let route = plan(phrase, deep: true, follow: true)
                check(route.destination == target, "private \(phrase) got \(route.destination)")
                check(route.text.isEmpty && !route.tryInstant && route.handledOnDevice, "no model payload or instant action")
            }
            let attached = plan(line, files: true)
            check(attached.handledOnDevice && attached.text.isEmpty, "attachment keeps private route")
            let override = plan("Ask Groq, " + line)
            check(override.handledOnDevice && override.text.isEmpty && !override.tryInstant, "private before provider")
        }
    }
    check(plan("Just message Sam saying Please, just wait  here!").destination ==
          .dictation(.message(to: "Sam", body: "Please, just wait  here!", app: nil)), "keep literal prefix inside body")
    check(plan("Just Chill workspace kholo").destination == .workspace(.resume("Just Chill")), "workspace label first")
    check(plan("Please, find routine in Downloads").destination == .search(.files(.downloads, FileQuery(name: "routine"))), "literal local term")
    check(plan("Search Finder for message").destination == .search(.files(.finder, FileQuery(name: "message"))), "local message filename")
    check(plan("Hey, text Sam: later", deep: true).destination == .dictation(.clarify), "unknown message prefix")
    check(Speech.quick("Now please open Notes") == .open("Notes"), "courtesy after a filler")
    check(PracticePreview.read("Just remember that my project is Pine").label == "Personal memory needs a review", "redacted memory preview")
    check(Routine.request("Kairo, Just Chill routine chalao") == .run("just chill"), "suffix label preserved")
    check(Routine.request("Just run routine Just Chill") == .run("just chill"), "prefix label preserved")
    check(plan("No, Kairo, just remember that my project is Pine").destination == .personal(.blocked), "don't discard refusal")
    check(plan("Just don't run routine Study time").destination == .routine(.blocked), "negated routine")
    check(plan("No, Kairo, just message Sam saying hello").destination == .dictation(.cancelled), "refusal before wake")
    for line in ["Hey, could you maybe remember my project as Pine", "Well, message Sam saying see you",
                 "Please — type the words Hello", "Hey, run routine Study time", "Just reme\u{200B}mber this",
                 "Ask Groq, maybe message Sam saying see you", "Please, just remember\nthat my project is Pine"] {
        let route = plan(line, deep: true)
        check(route.handledOnDevice && route.text.isEmpty && !route.tryInstant && !route.reviewedLiteral, "hold uncertain \(line)")
    }
    for question in ["Explain how to send a message to a friend", "How do I send a text to a group?",
                     "What is a type in Swift?", "How do I play chess?", "Explain a morning routine"] {
        let r = plan(question)
        check(!r.handledOnDevice && Speech.quick(question) == nil, "chat stays chat \(question)")
    }
    for name in ["Google Photos", "Find My", "Google Translate"] {
        for command in ["Open \(name)", "Kairo, just launch \(name)", "\(name) kholo"] {
            let r = plan(command, deep: true)
            check(r.tryInstant && r.exactLaunch && r.destination == .clarify, "exact launch with local fallback \(command)")
            check(Speech.quick(command) == .open(name), "not a search \(command)")
        }
        check(Speech.quick("Don't open \(name)") == nil, "negative launch")
    }
    for line in ["Find my photos", "Find my recordings", "Search Google for my photos", "Open Find My and search for Sam"] {
        check(!plan(line).exactLaunch && Speech.quick(line) == nil, "no named launch \(line)")
    }
    for line in ["Play my last recording", "Play my voice memo", "Meri recording bajao", "मेरी रिकॉर्डिंग चलाओ",
                 "Play my latest Zoom recording", "Play rain sounds", "Play my recording on YouTube",
                 "Play session.m4a on YouTube", "Play rain on YouTube and then open Notes",
                 "Play my playlist on Spotify", "Play rain sounds on Spotify", "Play on Apple Music",
                 "Play rain on Spotify on YouTube", "Spotify par music chalao", "Play rain on YouTube Music",
                 "Just play my recording", "Don't play rain sounds on YouTube", "Na play rain sounds on YouTube"] {
        for variant in [line, "Ask Groq, " + line, "Kairo, " + line] {
            let r = plan(variant, deep: true, follow: true)
            check(r.isSearch && !r.tryInstant && r.text.isEmpty && Speech.quick(variant) == nil, "private or ambiguous playback \(variant)")
        }
    }
    check(plan("Play rain sounds on Spotify").destination == .search(.externalPlayer), "name the limitation")
    for line in ["Play rain sounds on YouTube", "YouTube par rain sounds chalao", "Rain sounds YouTube pe bajao"] {
        check(plan(line).destination == .search(.web("youtubePlay", "rain sounds")), "explicit destination \(line)")
        check(Speech.quick(line) == .find("youtubePlay", "rain sounds"), "only explicit playback")
        check(plan(line, files: true).destination == .search(.attachment), "no web request with files")
    }
    for line in ["Play music", "Music chalao", "गाना चलाओ"] {
        check(Speech.quick(line) == .music("play") && !plan(line).isSearch, "transport command \(line)")
    }
    check(PracticePreview.read("Find PDFs in Downloads").label == "Find in Downloads · .pdf", "show extension in practice")
    check(PracticePreview.read("Play my last recording").label == "Playback needs a destination", "no playback in practice")
}
checkIntentBoundaries()

func checkPractice() {
    let clock = PracticePreview.read("What time is it?")
    check(clock.comparable && clock.label == "Read time", "Practice shows parsed intent and never reads the clock")
    for text in ["Kairo what is the time right now", "Samay batao", "समय बताओ", "Kya time ho rha h"] {
        check(PracticePreview.read(text) == clock, "Equivalent practice clock phrases")
    }
    for text in ["Open Notes", "Notes kholo", "नोट्स खोलो"] {
        let result = PracticePreview.read(text)
        check(result.comparable && result.label == "Open Notes", "Preview Notes across languages")
    }
    for text in ["Kairo, save my current workspace as Coding.", "Save workspace Coding"] {
        check(PracticePreview.read(text).label == "Save workspace · Coding", "Preview workspace without capturing it")
    }
    for text in ["Stop listening", "Kairo, stop", "Baad mei baat karte hai"] {
        check(PracticePreview.read(text).label == "Stop listening", "Practice stop")
    }
    for text in ["No", "Message mat bhejo", "करो मत"] {
        check(PracticePreview.read(text).label == "Refusal", "Practice refusal")
    }
    for text in ["Don't open Safari", "Safari mat kholo", "Message mat bhejo", "Baad mei baat karte hai"] {
        check(PracticePreview.read(text).protective, "Identify a safety-critical difference in practice")
    }
    check(!PracticePreview.read("Open Safari").protective, "Catch a lost refusal")
    for text in ["Open Notes then open Safari", "Safari mat kholo", "Yes, go ahead", "Kairo",
                 "Ask Groq, open Notes", "No, Kairo, open Notes", "Open\nNotes", "type the words open Notes",
                 "Save workspace Coding and delete it", "Kairo, time in London?", String(repeating: "a", count: 641)] {
        check(!PracticePreview.read(text).comparable, "No positive practice match for \(text.prefix(50))")
    }
}
checkPractice()

print("Passed \(checks) checks")
