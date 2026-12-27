import Foundation

/// How a tool call reads in the activity feed.
struct Label {
    let now, what, done, failed: String
    init(_ tool: String, _ i: [String: Any]) {
        func s(_ k: String) -> String { (i[k] as? String ?? "").trimmed.replacingOccurrences(of: "\n", with: " ").clipped(90) }
        func file(_ k: String) -> String { (s(k) as NSString).lastPathComponent }
        func l(_ a: String, _ b: String, _ c: String, _ d: String? = nil) -> (String, String, String, String) { (a, b, c, d ?? "Could not finish: \(a.lowercased())\(b.isEmpty ? "" : " " + b)") }
        let host = URL(string: s("url"))?.host?.swap("^www\\.", "") ?? s("url"), t: (String, String, String, String)
        switch tool.replacingOccurrences(of: "mcp__mac__", with: "") {
        case "web_search": t = l("Searching the web", s("query"), "Searched the web: \(s("query"))", "The search gave nothing")
        case "read_page": t = l("Reading", host, "Read \(host)", "Could not read \(host)")
        case "WebSearch": t = l("Searching the web", s("query"), "Searched the web: \(s("query"))")
        case "WebFetch": t = l("Reading", host, "Read \(host)", "Could not read \(host)")
        case "open_app": t = l("Opening", s("name"), "Opened \(s("name"))", "Could not open \(s("name"))")
        case "quit_app": t = l("Quitting", s("name"), "Asked \(s("name")) to quit", "Could not quit \(s("name"))")
        case "open_url": t = l("Opening", host, "Sent \(host) to the browser", "Could not open \(host)")
        case "weather": t = l("Checking the weather", s("place"), "Checked the weather in \(s("place"))", "No weather for \(s("place"))")
        case "calculate": t = l("Calculating", "", "Calculated", "The calculation failed")
        case "system_status": t = l("Checking this Mac", "", "Checked this Mac")
        case "volume": t = l("Adjusting", "volume", i.isEmpty ? "Checked the volume" : "Set the volume")
        case "display": t = l("Adjusting", "display", i.isEmpty ? "Checked the display" : "Changed the display")
        case "music": t = l("Music", s("action").replacingOccurrences(of: "_", with: " "), "Music: \(s("action").replacingOccurrences(of: "_", with: " "))", "Music did not respond")
        case "timer": t = l("Timer", s("label"), s("action") == "set" ? "Set a timer\(s("label").isEmpty ? "" : ": " + s("label"))" : s("action") == "cancel" ? "Cancelled a timer" : "Checked the timers")
        case "look_at_screen": t = l("Looking at your screen", "", "Looked at your screen", "Did not look at your screen")
        case "read_clipboard": t = l("Reading the clipboard", "", "Read the clipboard", "Did not read the clipboard")
        case "copy_to_clipboard": t = l("Copying", "", "Copied to the clipboard")
        case "find_files": let q = s("name").isEmpty ? s("contains") : s("name"); t = l("Searching your files", q, "Searched your files\(q.isEmpty ? "" : ": " + q)", "Did not search your files")
        case "read_file": t = l("Reading", file("path"), "Read \(file("path"))", "Did not read \(file("path"))")
        case "open_file": t = l("Opening", file("path"), "Opened \(file("path"))", "Could not open \(file("path"))")
        case "calendar": t = l("Checking your calendar", "", "Checked your calendar", "Could not check your calendar")
        case "add_event": t = l("Adding to your calendar", s("title"), "Added to your calendar: \(s("title"))", "Could not add \(s("title"))")
        case "reminders": t = l("Checking your reminders", "", "Checked your reminders", "Could not check your reminders")
        case "add_reminder": t = l("Adding a reminder", s("title"), "Added a reminder: \(s("title"))", "Could not add the reminder")
        case "create_note": t = l("Writing a note", s("title"), "Wrote a note: \(s("title"))", "Could not write the note")
        case "draft_email": t = l("Drafting an email", s("subject"), "Drafted an email: \(s("subject"))", "Could not open a draft")
        case "list_shortcuts": t = l("Checking your shortcuts", "", "Checked your shortcuts")
        case "read_window": t = l("Reading the window", "", "Read the window", "Could not read the window")
        case "click": t = l("Clicking", s("name"), "Click requested", "Click unverified")
        case "message": t = l("Messaging", s("to"), "Send attempted", "Send incomplete")
        case "type_text": t = l("Typing", s("text"), "Typed: \(s("text"))", "Typing unverified")
        case "press_keys": t = l("Pressing", s("keys"), "Sent \(s("keys"))", "Key press unverified")
        case "scroll": t = l("Scrolling", s("direction"), "Scroll requested", "Scroll unverified")
        case "send": t = l("Sending", s("to"), "Send attempted", "Send incomplete")
        case "run_shortcut": t = l("Running", s("name"), "Ran \(s("name"))", "Did not run \(s("name"))")
        case "remember": t = l("Remembering", "", "Remembered: \(s("text"))", "Could not store that")
        case "forget": t = l("Forgetting", "", "Forgot a memory", "Could not forget that")
        case "kairo_settings": t = l("Changing my settings", "", "Changed my settings", "Could not change my settings")
        case let other: t = l("Using \(other)", "", "Used \(other)")
        }
        (now, what, done, failed) = t
    }
}
