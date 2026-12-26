import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Kairo's hands: it reads, clicks and types in the app in front, through the Accessibility permission.
/// What it must never do is decided here, in code, so no web page or message can talk it round.
final class Hands {
    typealias Fail = MacTools.Fail
    struct Item { let el: AXUIElement, role, name, value: String, frame: CGRect, editable, secret, search: Bool }
    /// What stands between a step and doing it.
    enum Gate: Equatable { case go, ask(String), never(String) }

    private let q = DispatchQueue(label: "kairo.hands", qos: .userInitiated)
    private var lastWindow: AXUIElement?
    private weak var lastScope: ActionScope?
    private var items: [Item] = [], words: [(String, CGRect)] = [], pid: pid_t = 0, read = Date.distantPast // from the last look at a window
    private var opened: [pid_t: AXUIElement] = [:], used: [pid_t: Date] = [:], since: [pid_t: Date] = [:], page = 0
    private var halted: Bool { ActionScope.stopped }
    @MainActor private(set) var typed = "" // what Kairo last put into a field

    // MARK: Permission

    static var allowed: Bool {
        #if PROBE
        if selfTest { return true }
        #endif
        return AXIsProcessTrusted()
    }
    /// Shows macOS's own dialog. Only the person can say yes to it.
    static func request() { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }

    // MARK: Which apps are off limits

    private static let closed = "^(?:com\\.apple\\.(?:Terminal|systempreferences|ScriptEditor2|Automator|shortcuts|keychainaccess|Passwords|DiskUtility|SecurityAgent|UserNotificationCenter|loginwindow|installer|ActivityMonitor|MigrateAssistant|LocalAuthentication\\S*|coreservices\\.uiagent)|com\\.googlecode\\.iterm2|dev\\.warp\\S*|net\\.kovidgoyal\\.kitty|org\\.alacritty|com\\.github\\.wez\\.wezterm|co\\.zeit\\.hyper|com\\.mitchellh\\.ghostty|com\\.1password\\S*|com\\.agilebits\\S*|com\\.bitwarden\\S*|com\\.lastpass\\S*|com\\.dashlane\\S*|org\\.keepassxc\\S*|com\\.(?:markmcguill\\.)?strongbox\\S*|in\\.sinew\\S*|com\\.nordsec\\S*|me\\.proton\\.pass\\S*)$"
    private static let chats = "^(?:net\\.whatsapp\\S*|desktop\\.WhatsApp|com\\.apple\\.(?:MobileSMS|mail|FaceTime)|ru\\.keepcoder\\.Telegram|org\\.telegram\\S*|com\\.tdesktop\\S*|com\\.tinyspeck\\S*|com\\.hnc\\.Discord\\S*|com\\.microsoft\\.(?:teams\\S*|Outlook)|org\\.whispersystems\\S*|com\\.skype\\S*|us\\.zoom\\S*|jp\\.naver\\.line\\S*|com\\.facebook\\S*|com\\.readdle\\S*|com\\.superhuman\\S*|com\\.google\\.Chrome\\.app\\S*)$"
    private static let browsers = "^(?:com\\.google\\.Chrome\\S*|com\\.apple\\.Safari\\S*|org\\.mozilla\\S*|com\\.microsoft\\.edgemac\\S*|com\\.brave\\S*|company\\.thebrowser\\S*|com\\.operasoftware\\S*|com\\.vivaldi\\S*|org\\.chromium\\S*|ai\\.perplexity\\S*|com\\.openai\\.atlas\\S*|app\\.zen-browser\\S*|com\\.duckduckgo\\S*)$"
    static func isClosed(_ id: String) -> Bool { id.has(closed) || id == Bundle.main.bundleIdentifier && !selfTest }
    static func isChat(_ id: String) -> Bool { id.has(chats) || selfTest && id == Bundle.main.bundleIdentifier }
    static func isBrowser(_ id: String) -> Bool { id.has(browsers) && !isChat(id) }

    /// Paying is always left to the person; anything that sends, publishes, deletes or agrees is asked about first.
    static func gate(press name: String) -> Gate {
        let first = name.lowercased().split(separator: ",").first.map(String.init) ?? "", w = first.split(separator: " "), n = w.count > 5 ? w.prefix(2).joined(separator: " ") : first // a chat row that quotes "pay me" is not a pay button
        if n.has("\\b(?:buy|purchase|checkout|check out|place (?:the |your )?order|order now|pay(?: now)?|proceed to pay|confirm (?:payment|order|purchase)|send money|transfer (?:money|funds)|withdraw|donate|add (?:money|card))\\b|₹|भुगतान|खरीद") && !n.has("\\b(?:paypal\\.com|payments? (?:tab|history|settings)|pay(?:roll|load))\\b") { return .never(name) }
        if n.has("\\b(?:send|post|publish|submit|delete|remove|trash|erase|empty|clear all|discard|don.t save|block|report|leave|log ?out|sign ?out|confirm|accept|agree|allow|approve|authori[sz]e|grant|install|uninstall|(?:un)?subscribe|share|tweet|invite|reset|overwrite|replace all|deactivate|unfriend|unfollow|(?:voice|video|audio) ?call|start call|call now)\\b|भेज|हटा|मिटा|डिलीट") && !n.has("^(?:search|find|view|show|open|go to)\\b") { return .ask(name) }
        return .go
    }

    // MARK: The app being worked in

    @MainActor private(set) static var target: NSRunningApplication?
    /// What the person calls this app.
    static func name(_ a: NSRunningApplication?) -> String? {
        #if PROBE
        if selfTest { return "WhatsApp" } // the rehearsal window plays a chat app
        #endif
        return a?.localizedName
    }
    @MainActor static func follow() { // the last app in front that is not Kairo
        if let a = NSWorkspace.shared.frontmostApplication, a.processIdentifier != getpid() { target = a }
        #if PROBE
        if selfTest { target = .current; return }
        #endif
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.processIdentifier != getpid() else { return }; MainActor.assumeIsolated { target = a }
        }
    }
    /// The app to act in, brought to the front if Kairo itself is there.
    @MainActor private func front() async throws -> NSRunningApplication {
        #if PROBE
        if Self.selfTest { return .current }
        #endif
        try ActionScope.check()
        guard Self.allowed else { throw Fail("") }
        guard let t = Self.target, !t.isTerminated else { throw Fail("No app is open to work in. Open one first.") }
        guard ActionScope.current?.accepts(t.processIdentifier) != false else { throw Fail("The active app changed. Select the intended app and ask again.") }
        let id = t.bundleIdentifier ?? "", name = Self.name(t) ?? "That app"
        if Self.isClosed(id) { throw Fail("\(name) is off limits: Kairo never types, clicks or reads in terminals, system settings, automation tools or password managers. Tell the person this step is theirs.") }
        if NSApp.isActive { NSApp.yieldActivation(to: t); t.activate() }
        for _ in 0..<25 where NSWorkspace.shared.frontmostApplication?.processIdentifier != t.processIdentifier { try? await Task.sleep(nanoseconds: 40_000_000) }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == t.processIdentifier else { throw Fail("\(name) could not be brought to the front.") }
        try ActionScope.check()
        return t
    }
    private func still(_ p: pid_t) -> Bool {
        #if PROBE
        if Self.selfTest { return !halted }
        #endif
        return !halted && NSWorkspace.shared.frontmostApplication?.processIdentifier == p
    }
    private func work<T>(_ f: @escaping () throws -> T) async throws -> T {
        try ActionScope.check()
        let scope = ActionScope.current
        return try await withCheckedThrowingContinuation { k in
            q.async {
                // Dispatch queues do not inherit a Task's local values.
                ActionScope.$current.withValue(scope) {
                    k.resume(with: Result { try ActionScope.check(); return try f() })
                }
            }
        }
    }
    @MainActor func app() async throws -> NSRunningApplication { try await front() }
    /// A browser that describes every page uses more memory, so after ten quiet minutes it may stop. Switching it back on takes it seconds, so not sooner.
    func rest() {
        q.asyncAfter(deadline: .now() + 600) { [self] in
            for (p, e) in opened where -(used[p] ?? .distantPast).timeIntervalSinceNow > 590 { AXUIElementSetAttributeValue(e, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse); opened[p] = nil; used[p] = nil; since[p] = nil }
        }
    }

    // MARK: Looking

    private static let asked = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXPlaceholderValueAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute, kAXEnabledAttribute, kAXSelectedAttribute, kAXHelpAttribute]
    private struct Node { var role = "", sub = "", title = "", about = "", value = "", hint = "", help = "", frame = CGRect.zero, kids: [AXUIElement] = [], on = true, picked = false }

    private static func node(_ e: AXUIElement) -> Node? {
        var a: CFArray?; guard AXUIElementCopyMultipleAttributeValues(e, asked as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &a) == .success, let v = a as? [AnyObject], v.count == asked.count else { return nil }
        func s(_ i: Int) -> String { (v[i] as? String ?? (v[i] as? NSAttributedString)?.string ?? "").replacingOccurrences(of: "\u{200e}", with: "").trimmed }
        func num(_ i: Int) -> NSNumber? { CFGetTypeID(v[i]) == CFNumberGetTypeID() || CFGetTypeID(v[i]) == CFBooleanGetTypeID() ? v[i] as? NSNumber : nil }
        var n = Node(role: s(0), sub: s(1), title: s(2), about: s(3), value: s(4), hint: s(5), help: s(11)); if n.value.isEmpty, let x = num(4) { n.value = x.stringValue }
        var p = CGPoint.zero, z = CGSize.zero
        if CFGetTypeID(v[6]) == AXValueGetTypeID() { AXValueGetValue(v[6] as! AXValue, .cgPoint, &p) }; if CFGetTypeID(v[7]) == AXValueGetTypeID() { AXValueGetValue(v[7] as! AXValue, .cgSize, &z) }
        n.frame = CGRect(origin: p, size: z); n.kids = v[8] as? [AXUIElement] ?? []; n.on = num(9)?.boolValue ?? true; n.picked = num(10)?.boolValue ?? false
        return n
    }
    private static func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
    private static func element(_ e: AXUIElement, _ k: String) -> AXUIElement? { guard let v = get(e, k), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }; return (v as! AXUIElement) }
    private static func text(_ e: AXUIElement, _ k: String) -> String { (get(e, k) as? String ?? "").trimmed }

    private static let press: Set<String> = ["AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXMenuItem", "AXMenuBarItem", "AXSlider", "AXIncrementor", "AXDisclosureTriangle", "AXTab", "AXSwitch", "AXToggle", "AXColorWell", "AXDockItem"]
    private static let fields: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    private static let lines: Set<String> = ["AXRow", "AXCell", "AXOutlineRow"]
    private static let plain: [String: String] = ["AXButton": "button", "AXLink": "link", "AXCheckBox": "checkbox", "AXRadioButton": "option", "AXPopUpButton": "menu", "AXMenuButton": "menu", "AXMenuItem": "menu item", "AXSlider": "slider", "AXTextField": "field", "AXTextArea": "text area", "AXComboBox": "field", "AXSearchField": "search field", "AXRow": "row", "AXCell": "row", "AXOutlineRow": "row", "AXDisclosureTriangle": "arrow", "AXSwitch": "switch", "AXToggle": "switch"]

    private func app(_ a: NSRunningApplication) -> AXUIElement {
        let e = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(e, 1.5); return e
    }
    private func window(_ e: AXUIElement) -> AXUIElement? {
        #if PROBE
        if Self.selfTest { return (Self.get(e, kAXWindowsAttribute) as? [AXUIElement])?.first { Self.text($0, kAXTitleAttribute) == "Room" } }
        #endif
        var v: CFTypeRef?; let r = AXUIElementCopyAttributeValue(e, kAXFocusedWindowAttribute as CFString, &v)
        if r == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() { return (v as! AXUIElement) }
        if r == .cannotComplete { return nil } // the app is not answering just now: asking twice more would only wait twice more
        return Self.element(e, kAXMainWindowAttribute) ?? (Self.get(e, kAXWindowsAttribute) as? [AXUIElement])?.first
    }

    func windowToken(_ a: NSRunningApplication) async throws -> AXUIElement {
        try await work { [self] in
            guard let w = window(app(a)) else { throw Fail("Could not verify the active window. Select it and ask again.") }
            return w
        }
    }
    @MainActor func recheck(_ a: NSRunningApplication, _ expected: AXUIElement) async throws {
        let active = try await front()
        guard active.processIdentifier == a.processIdentifier,
              CFEqual(try await windowToken(a), expected) else {
            throw Fail("The app or window changed. Check it before asking again.")
        }
        try ActionScope.check()
    }

    private func focused(_ top: AXUIElement) -> AXUIElement? {
        #if PROBE // the rehearsal window never takes the keyboard from the person, so it says itself where its cursor is
        if Self.selfTest { guard let w = window(top), let p = DispatchQueue.main.sync(execute: { Self.cursor?() }) else { return window(top) }; return (Self.get(w, kAXChildrenAttribute) as? [AXUIElement])?.first { Self.node($0)?.frame.contains(p) == true } }
        #endif
        return Self.element(top, kAXFocusedUIElementAttribute)
    }

    /// Everything a person could use or read in the front window, as a numbered list.
    func look(_ a: NSRunningApplication, limit: Int = 9000, patient: Bool = true) async throws -> String {
        let id = a.bundleIdentifier ?? "", name = Self.name(a) ?? "The app", p = a.processIdentifier, web = id.has(Self.browsers)
        return try await work { [self] in
            items = []; words = []; page = 0; let top = app(a), began = Date(), wait = began.addingTimeInterval(-(a.launchDate?.timeIntervalSinceNow ?? -99) < 30 ? 6 : 2)
            while window(top) == nil, Date() < wait, !halted, still(p) { Thread.sleep(forTimeInterval: 0.15) } // just opened, or macOS is still sliding to its desktop
            if opened[p] == nil { // web views only describe themselves when asked
                AXUIElementSetAttributeValue(top, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                if web { AXUIElementSetAttributeValue(top, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
                opened[p] = top; since[p] = Date()
            }
            used[p] = Date()
            // A browser needs some seconds after being asked before it can describe its page (about seven, measured with Chrome). Other apps answer at once.
            let warming = max(0, 9 + (since[p] ?? .distantPast).timeIntervalSinceNow), fresh = warming > 0
            let until = began.addingTimeInterval(!patient ? 1.5 : web ? max(3, warming) : 2.5)
            var out = "", tries = 0
            repeat {
                if tries > 0 { Thread.sleep(forTimeInterval: 0.4) }; tries += 1
                guard let w = window(top) else { continue }; lastWindow = w; lastScope = ActionScope.current; out = scan(w, top, name, limit, until: min(Date().addingTimeInterval(3), max(until, Date().addingTimeInterval(1))))
            } while Date() < until && !halted && (items.count < 3 && words.count < 4 || web && page == 0)
            pid = p; read = Date(); Trace.note("read", "\(name) \(Trace.ms(began)) tries=\(tries) items=\(items.count) words=\(words.count) page=\(page) chars=\(out.count)\(fresh ? " first" : "")\(web ? " browser" : "")")
            guard !out.isEmpty else { throw Fail("\(name) has no open window that can be read.") }; return out
        }
    }
    /// The last look in numbers, for the self-test: how many things of which kind, and nothing of what they say.
    var census: String { q.sync { var n: [String: Int] = [:]; for i in items { n[i.role.replacingOccurrences(of: "AX", with: ""), default: 0] += 1 }
        return "\(items.count) things (\(n.sorted { $0.value > $1.value }.prefix(6).map { "\($0.value) \($0.key)" }.joined(separator: ", "))), \(items.filter(\.editable).count) fields, \(items.filter(\.search).count) search, \(words.count) texts, \(page) from a web page" } }
    /// The person has just called Kairo. If a browser is in front, ask it now to start describing its page:
    /// that takes it seconds, and this way it is ready by the time they have finished speaking.
    @MainActor func prepare() {
        guard Self.allowed, let a = Self.target, !a.isTerminated, (a.bundleIdentifier ?? "").has(Self.browsers) else { return }; let p = a.processIdentifier
        q.async { [self] in
            if opened[p] == nil { let top = app(a); AXUIElementSetAttributeValue(top, "AXManualAccessibility" as CFString, kCFBooleanTrue); AXUIElementSetAttributeValue(top, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue); opened[p] = top; since[p] = Date() }
            used[p] = Date()
        }
    }
    /// Could the last look read what the window shows, or only its frame?
    var blind: Bool { q.sync { items.count < 3 && words.count < 4 } }

    /// The thing in the window that is called this, after a fresh look. `field`: only places to type. `row`: only things to press.
    func find(_ want: String, _ a: NSRunningApplication, field: Bool = false, row: Bool = false, tries: Int = 1, exact: Bool = false) async throws -> Item {
        var listing = ""
        for t in 0..<max(1, tries) {
            if t > 0 { try? await Task.sleep(nanoseconds: 500_000_000) }
            listing = try await look(a, limit: 5000, patient: t == 0)
            let r: (Item?, [String]) = try await work { [self] in let (i, more) = Self.pick(want, among: items.map { ($0.name, $0.editable, $0.secret, $0.search) }, field: field, row: row, exact: exact); return (i.map { items[$0] }, more) }
            if let i = r.0 { return i }
            if r.1.count > 1 { throw Fail("More than one thing fits “\(want.clipped(40))”: \(r.1.prefix(5).map { "“\($0.clipped(50))”" }.joined(separator: ", ")). If the person's words do not settle which, ask them. Otherwise give its full name or its item number.\n\n\(listing)") }
        }
        throw Fail("Nothing in the window is called “\(want.clipped(40))”. This is what is there:\n\(listing)")
    }
    /// Which of these is meant by a name: the place in the list, or the names that fit equally well.
    static func pick(_ want: String, among all: [(name: String, editable: Bool, secret: Bool, search: Bool)], field: Bool, row: Bool, exact: Bool = false) -> (Int?, [String]) {
        func norm(_ s: String) -> String { s.lowercased().swap("[^\\p{L}\\p{N}]+", " ").trimmed }
        func head(_ s: String) -> String { norm(String(s.split(separator: ",").first ?? "")) } // a chat row reads "Name, last message, time"
        let w = norm(want); guard !w.isEmpty else { return (nil, []) }
        let pool = all.indices.filter { !all[$0].secret && (!field || all[$0].editable) && (!row || !all[$0].editable) }
        if field {
            if w.has("^(?:search|find|khoj|dhoo?ndh?)"), let i = pool.first(where: { all[$0].search }) { return (i, []) }
            if w.has("^(?:message|msg|reply|chat|text|compose|sandesh)") { let boxes = pool.filter { !all[$0].search }; if let i = boxes.last(where: { norm(all[$0].name).has("message|type|reply|write|compose|comment|text|sandesh") }) ?? boxes.last { return (i, []) } }
            if w.has("^(?:address|url|link)"), let i = pool.first(where: { norm(all[$0].name).has("address|url|search or type|location") }) { return (i, []) }
        }
        var fits: [(Int, Int)] = []
        for i in pool {
            let n = norm(all[i].name), h = head(all[i].name); guard !n.isEmpty else { continue }
            var score = 0
            if n == w || h == w { score = 100 } else if h.hasPrefix(w + " ") || n.hasPrefix(w + " ") { score = 85 } else if (" " + n + " ").contains(" " + w + " ") { score = 70 }
            else if w.split(separator: " ").allSatisfy({ (" " + n + " ").contains(" \($0) ") }) { score = 55 }
            else if w.count >= 5, !w.contains(" "), n.split(separator: " ").contains(where: { abs($0.count - w.count) <= 1 && Speech.far(String($0), w) <= 1 }) { score = 40 }
            if score >= (exact ? 85 : 1) { fits.append((score, i)) } // `exact`: it is, or begins with, the name; not merely something that mentions it
        }
        guard let top = fits.map(\.0).max() else { return (nil, []) }
        let best = fits.filter { $0.0 == top }.map(\.1); var heads: [String] = []; for i in best where !heads.contains(head(all[i].name)) { heads.append(head(all[i].name)) }
        if top < 100, heads.count > 1 { var names: [String] = []; for i in best { let n = String(all[i].name.split(separator: ",").first ?? "").trimmed; if !names.contains(n) { names.append(n) } }; return (nil, names) }
        return (best.first, [])
    }

    /// What a thing that can be pressed is called: its own name, or the words on it.
    private static func label(_ e: AXUIElement, _ n: Node) -> String {
        if let own = [n.title, n.about, n.hint, n.help].first(where: { !$0.isEmpty }) { return own }; if fields.contains(n.role) { return "" }
        var left = 60
        func inside(_ e: AXUIElement, _ depth: Int) -> [String] {
            guard depth < 7, left > 0, let n = node(e) else { return [] }; left -= 1
            let own = [n.title, n.role == "AXStaticText" ? n.value : "", n.about].first { !$0.isEmpty }; if let own { return [own] }
            var t: [String] = []; for k in n.kids.prefix(12) where t.count < 5 { t += inside(k, depth + 1) }; return t
        }
        if !lines.contains(n.role), !n.value.isEmpty { return n.value }; return inside(e, 0).joined(separator: ", ")
    }

    private func scan(_ w: AXUIElement, _ top: AXUIElement, _ name: String, _ limit: Int, until: Date) -> String {
        items = []; words = []; page = 0; let hot = focused(top)
        guard let root = Self.node(w) else { return "" }; var lines: [String] = [], size = 0, seen = 0, cut = false, last = ""
        let area = root.frame.width > 1 ? root.frame.insetBy(dx: -2, dy: -2) : .infinite
        func add(_ s: String) { if size + s.count > limit { cut = true; return }; lines.append(s); size += s.count + 1 }
        func walk(_ e: AXUIElement, _ depth: Int, _ over: String) {
            guard !halted, depth < 60, seen < 5000, items.count < 260, !cut, Date() < until, let n = Self.node(e) else { return }; seen += 1
            let isPage = n.role == "AXWebArea", before = items.count + words.count; defer { if isPage { page += items.count + words.count - before } }
            if n.role == "AXMenuBar" || n.role == "AXScrollBar" || n.role == "AXSplitter" || n.sub == "AXCloseButton" || n.sub == "AXMinimizeButton" || n.sub == "AXFullScreenButton" || n.sub == "AXZoomButton" { return }
            let shown = n.frame.width < 1 || n.frame.intersects(area); if !shown, depth > 1 { return }
            var label = [n.title, n.about, n.hint, n.help].first { !$0.isEmpty } ?? "", over = over
            let field = Self.fields.contains(n.role), secret = n.sub == "AXSecureTextField"
            let live = field || Self.press.contains(n.role) || Self.lines.contains(n.role) || (!label.isEmpty && ["AXImage", "AXGroup", "AXGenericElement", "AXUnknown"].contains(n.role) && Self.can(e, kAXPressAction))
            if live, n.frame.width >= 1, n.on || field {
                if label.isEmpty { label = Self.label(e, n) }
                if !label.isEmpty || field {
                    let find = n.sub == "AXSearchField" || n.role == "AXSearchField" || label.has("\\b(?:search|find|filter)\\b|address and search bar|address bar|खोज")
                    items.append(Item(el: e, role: n.role, name: label, value: field && !secret ? n.value : "", frame: n.frame, editable: field, secret: secret, search: find))
                    let kind = secret ? "password field (off limits)" : find && field ? "search field" : Self.plain[n.role] ?? "item"
                    var s = "[\(items.count)] \(kind) “\(label.flat.clipped(140))”"
                    if field, !secret, !n.value.isEmpty, n.value != label { s += " contains “\(n.value.flat.clipped(200))”" } else if ["AXCheckBox", "AXSwitch", "AXToggle", "AXRadioButton"].contains(n.role) { s += n.value == "0" ? " off" : n.value == "1" ? " on" : "" }
                    if n.picked { s += " (selected)" }; if let hot, CFEqual(hot, e) { s += " (has the keyboard)" }
                    add(s); over += "\u{1}" + label
                }
            } else if n.role == "AXStaticText" || n.role == "AXHeading" || (n.kids.isEmpty && !label.isEmpty) {
                let t = (n.value.isEmpty ? label : n.value).flat; if !t.isEmpty, t != last, !over.contains(t) { words.append((t, n.frame)); add("    " + t.clipped(400)); last = t }; if n.role == "AXStaticText" { return }
            } else if !label.isEmpty, label.count < 80 { words.append((label, n.frame)) }
            if n.role == "AXTable" || n.role == "AXOutline" || n.role == "AXList", let v = (Self.get(e, kAXVisibleRowsAttribute) ?? Self.get(e, kAXVisibleChildrenAttribute)) as? [AXUIElement], !v.isEmpty { for k in v { walk(k, depth + 1, over) }; return }
            if field, n.role != "AXComboBox" { return }
            for k in n.kids { walk(k, depth + 1, over) }
        }
        for k in root.kids { walk(k, 1, "") }
        if let m = Self.element(top, "AXFocusedUIElement"), Self.text(m, kAXRoleAttribute) == "AXMenu" { walk(m, 1, "") } // an open menu
        let head = "\(name)\(root.title.isEmpty || root.title == name ? "" : ", window “\(root.title.flat.clipped(120))”")"
        return head + "\n" + (lines.isEmpty ? "(nothing in it can be read this way; look_at_screen shows it as a picture)" : lines.joined(separator: "\n")) + (cut || items.count >= 260 || Date() >= until ? "\n(there is more; scroll or narrow it down)" : "")
    }
    private static func can(_ e: AXUIElement, _ action: String) -> Bool { var a: CFArray?; return AXUIElementCopyActionNames(e, &a) == .success && (a as? [String])?.contains(action) == true }

    /// Is this name shown at the head of the column that holds the message box? That is where chats and mail say who gets it.
    func addressed(to who: String) async -> Bool {
        (try? await work { [self] in
            guard let f = focused(AXUIElementCreateApplication(pid)).flatMap(Self.node)?.frame, f.width > 1 else { return false }
            // Only the top of that column counts: that is where a chat says whose it is. The same name further down is just a word in somebody's message.
            let above = (words + items.map { ($0.name + " " + $0.value, $0.frame) }).filter { _, r in r.height > 1 && r.midY < f.minY && r.width < f.width * 1.6 && r.midX > f.minX - 60 && r.minX < f.maxX + 20 }
            guard let top = above.map(\.1.minY).min() else { return false }
            return above.contains { t, r in r.minY < top + 70 && Draft.recipient(who, matches: t) }
        }) ?? false
    }

    /// Whose chat is open: the first words at the head of the column that holds the message box.
    func heading() async -> String? {
        try? await work { [self] in
            guard let f = focused(AXUIElementCreateApplication(pid)).flatMap(Self.node)?.frame, f.width > 1 else { return nil }
            let above = words.filter { t, r in r.height > 1 && r.midY < f.minY && r.width < f.width * 1.6 && r.midX > f.minX - 60 && r.minX < f.maxX + 20 && t.count < 60 }
            guard let top = above.map(\.1.minY).min() else { return nil }
            return above.filter { $0.1.minY < top + 14 }.min { $0.1.minX < $1.1.minX }?.0
        }
    }

    // MARK: Where the keyboard is

    private static func rawValue(_ e: AXUIElement) -> String? {
        let v = get(e, kAXValueAttribute)
        return (v as? String) ?? (v as? NSAttributedString)?.string
    }
    struct Focus { let element: AXUIElement; let role, name, value: String, editable, secret, search, terminal: Bool }
    func focus(_ a: NSRunningApplication) async throws -> Focus? {
        try await work { [self] in
            guard let e = focused(app(a)), let n = Self.node(e) else { return nil }
            let label = [n.title, n.about, n.hint, n.help].filter { !$0.isEmpty }.joined(separator: " "); var room: DarwinBoolean = false
            let can = Self.fields.contains(n.role) || (AXUIElementIsAttributeSettable(e, kAXSelectedTextAttribute as CFString, &room) == .success && room.boolValue) || Self.text(e, "AXDOMRole") == "textbox"
            return Focus(element: e, role: n.role, name: label.flat.clipped(80), value: n.sub == "AXSecureTextField" ? "" : (Self.rawValue(e) ?? n.value), editable: can, secret: n.sub == "AXSecureTextField", search: n.sub == "AXSearchField" || n.role == "AXSearchField" || label.has("\\b(?:search|find|filter)\\b|address and search bar|address bar|खोज"), terminal: label.has("\\bterminal\\b"))
        }
    }

    // MARK: Clicking

    func item(_ n: Int, _ a: NSRunningApplication) async throws -> Item {
        try await work { [self] in
            guard lastScope === ActionScope.current, pid == a.processIdentifier, -read.timeIntervalSinceNow < 30,
                  let lastWindow, let front = window(app(a)), CFEqual(lastWindow, front) else { throw Fail("The list is out of date. Call read_window again and use its numbers.") }
            guard items.indices.contains(n - 1) else { throw Fail("There is no item \(n) in the last list.") }; return items[n - 1]
        }
    }
    func press(_ i: Item, _ a: NSRunningApplication, how: String) async throws {
        if i.secret { throw Fail("That is a password field. Kairo leaves those to the person.") }
        try await work { [self] in
            guard still(a.processIdentifier) else { throw Fail("The person switched to another app, so nothing was clicked.") }
            guard lastScope === ActionScope.current, let lastWindow, let front = window(app(a)), CFEqual(lastWindow, front),
                  let here = Self.node(i.el), here.sub != "AXSecureTextField" else { throw Fail("That item is no longer there. Call read_window again.") }
            let now = Self.label(i.el, here); if !i.editable, now != i.name { throw Fail("Item “\(i.name.clipped(60))” now reads “\(now.clipped(60))”, so it was not pressed. Call read_window again.") } // lists reuse their rows
            try ActionScope.check()
            if how == "click" {
                if i.editable { _ = Self.main { AXUIElementSetAttributeValue(i.el, kAXFocusedAttribute as CFString, kCFBooleanTrue) }; Thread.sleep(forTimeInterval: 0.12); if (Self.get(i.el, kAXFocusedAttribute) as? Bool) == true { return } }
                else {
                    let r = Self.main { AXUIElementPerformAction(i.el, kAXPressAction as CFString) }
                    if r == .success { return }
                    guard r == .actionUnsupported else { throw Fail("The press could not be verified. Check the app. Do not retry.") }
                }
                if Self.lines.contains(i.role), AXUIElementSetAttributeValue(i.el, kAXSelectedAttribute as CFString, kCFBooleanTrue) == .success, (Self.get(i.el, kAXSelectedAttribute) as? Bool) == true { return }
            }
            guard let n = Self.node(i.el), n.frame.width > 1 else { throw Fail("That item is no longer there. Call read_window again.") }
            let point = CGPoint(x: n.frame.midX, y: n.frame.midY)
            guard let current = window(app(a)), CFEqual(current, lastWindow),
                  ownsPoint(point, element: i.el) else { throw Fail("The control moved or is covered. Nothing clicked.") }
            try mouse(point, a, how)
        }
    }
    private func ownsPoint(_ point: CGPoint, element: AXUIElement) -> Bool {
        #if PROBE
        if Self.selfTest { return true }
        #endif
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success else { return false }
        for _ in 0..<8 {
            guard let current = hit else { return false }
            if CFEqual(current, element) { return true }
            hit = Self.element(current, kAXParentAttribute)
        }
        return false
    }
    /// What is under a point, so that it can be judged before it is clicked.
    func under(_ p: CGPoint, _ a: NSRunningApplication) async throws -> String {
        try await work {
            #if PROBE // the rehearsal window answers for itself, so a test never reads what the person has on screen behind it
            if Self.selfTest { let l = DispatchQueue.main.sync { Self.peek?(p) } ?? ""; if l == "\u{1}" { throw Fail("That is a password field. Kairo leaves those to the person.") }; return l }
            #endif
            var e: AXUIElement?; guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e) == .success, let e else { return "" }
            var o: pid_t = 0; AXUIElementGetPid(e, &o); if o == getpid(), !Self.selfTest { throw Fail("Kairo's own window is there. It does not click on itself.") }
            guard o == a.processIdentifier else { throw Fail("That point belongs to a different app. Look again.") }
            guard let containing = Self.element(e, kAXWindowAttribute),
                  let current = self.window(self.app(a)), CFEqual(current, containing) else { throw Fail("This point is outside the active window.") }
            var at: AXUIElement? = e; for _ in 0..<4 { guard let x = at, let n = Self.node(x) else { break }; if n.sub == "AXSecureTextField" { throw Fail("That is a password field. Kairo leaves those to the person.") }
                if ["AXWindow", "AXApplication", "AXWebArea", "AXScrollArea"].contains(n.role) { break }
                if let s = [n.title, n.about, n.role == "AXStaticText" ? n.value : ""].first(where: { !$0.isEmpty }) { return s.flat }; at = Self.element(x, kAXParentAttribute) }
            return ""
        }
    }
    func click(at p: CGPoint, _ a: NSRunningApplication, how: String) async throws { try await work { [self] in guard still(a.processIdentifier) else { throw Fail("The person switched to another app, so nothing was clicked.") }; try mouse(p, a, how) } }

    private func mouse(_ p: CGPoint, _ a: NSRunningApplication, _ how: String) throws {
        let src = CGEventSource(stateID: .privateState), was = CGEvent(source: nil)?.location, right = how == "right"
        for n in 1...(how == "double" ? 2 : 1) {
            guard still(a.processIdentifier) else { throw Fail("Click stopped.") }
            for t in right ? [CGEventType.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
                guard let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: right ? .right : .left) else { throw Fail("The click could not be made.") }
                e.setIntegerValueField(.mouseEventClickState, value: Int64(n)); e.flags = []; post(e); Thread.sleep(forTimeInterval: 0.045)
            }
        }
        if let was { Thread.sleep(forTimeInterval: 0.05); CGWarpMouseCursorPosition(was) } // hand the pointer back
    }

    func scroll(_ way: String, _ pages: Double, _ a: NSRunningApplication) async throws {
        try await work { [self] in
            guard still(a.processIdentifier) else { throw Fail("The person switched to another app.") }
            guard let original = window(app(a)) else { throw Fail("No active window to scroll.") }
            let f = Self.node(original)?.frame ?? .zero, m = CGEvent(source: nil)?.location ?? .zero, at = f.contains(m) || f.isEmpty ? m : CGPoint(x: f.midX, y: f.midY)
            let far = way == "top" || way == "bottom", sign: Int32 = way == "up" || way == "top" ? 1 : -1, steps = far ? 60 : max(1, Int(pages * 12)), tall = Int32(max(300, f.height) / 14)
            for i in 0..<steps {
                guard still(a.processIdentifier), let current = window(app(a)), CFEqual(original, current) else { throw Fail("Scrolling stopped. The target changed.") }
                guard let e = CGEvent(scrollWheelEvent2Source: CGEventSource(stateID: .privateState), units: .pixel, wheelCount: 1, wheel1: sign * (far ? 4000 : max(6, tall)), wheel2: 0, wheel3: 0) else { throw Fail("Could not create a scroll event.") }
                e.location = at; e.flags = []; post(e); Thread.sleep(forTimeInterval: far ? 0.012 : 0.010 + 0.0006 * Double(i)) // glides to a stop
            }
        }
    }

    // MARK: Typing

    @MainActor func resetDraft() { typed = "" }

    /// Types text where the keyboard is, and says what the field holds afterwards.
    @MainActor func type(_ text: String, _ a: NSRunningApplication, replace: Bool, expected: AXUIElement? = nil) async throws -> String {
        let id = a.bundleIdentifier ?? "", original = try await windowToken(a)
        for i in 0..<40 { let f = try await focus(a); if f?.editable == true || f != nil && i >= 12 || halted { break }; try? await Task.sleep(nanoseconds: 80_000_000) } // a busy app takes a moment to say where its cursor is
        guard let f = try await focus(a) else { throw Fail("It is not clear where the keyboard is in this window, so nothing was typed. Click a text field first.") }
        if f.secret || (IsSecureEventInputEnabled() && !f.editable) { throw Fail("The keyboard is in a password field. Kairo never types there.") }
        if f.terminal { throw Fail("The keyboard is in a terminal. Kairo never types there.") }
        guard f.editable else { throw Fail("No text field has the keyboard (it is on \(f.role.isEmpty ? "nothing" : "“\(f.name.isEmpty ? f.role : f.name)”")), so nothing was typed. Click the field first.") }
        if let expected, !CFEqual(expected, f.element) { throw Fail("The field changed. Nothing typed.") }
        if replace, !f.value.isEmpty { try await keys("cmd+a", 1, a, inWindow: original, field: f) }
        let soft = Self.isChat(id) || Self.isBrowser(id) // there, Return on its own would send
        let done: Int = try await work { [self] in
            let src = CGEventSource(stateID: .privateState); var n = 0, buf: [UniChar] = []
            let top = app(a)
            func verify() throws {
                guard still(a.processIdentifier), let w = window(top), CFEqual(w, original),
                      let active = focused(top), CFEqual(active, f.element), !halted else {
                    throw Fail("The typing target changed. Text may be incomplete. Check the field and do not retry.")
                }
            }
            func flush() throws {
                guard !buf.isEmpty else { return }
                try verify()
                for down in [true, false] {
                    guard let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down) else { throw Fail("Typing interrupted. Check the field.") }
                    e.flags = []
                    e.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: buf)
                    post(e)
                }
                n += buf.count; buf = []
                Thread.sleep(forTimeInterval: 0.009)
            }
            for c in text.replacingOccurrences(of: "\r\n", with: "\n") {
                if c == "\n" {
                    try flush(); try verify()
                    try key(CGKeyCode(kVK_Return), soft ? .maskShift : [], src)
                    n += 1; continue
                }
                let u = Array(String(c).utf16)
                if buf.count + u.count > 16 { try flush() }
                buf += u
            }
            try flush()
            return n
        }
        try await Task.sleep(nanoseconds: 180_000_000)
        try ActionScope.check()
        guard done > 0, let now = try await focus(a), CFEqual(f.element, now.element),
              !now.secret, now.editable, !now.terminal,
              Draft.typed(text, before: f.value, after: now.value, replace: replace) else {
            throw Fail("Typing was attempted but could not be verified. Check the field. Do not type again or press Return.")
        }
        try ActionScope.check()
        typed = text
        return "Verified the typed text in the field."
    }

    private static let named: [String: Int] = ["return": kVK_Return, "enter": kVK_Return, "tab": kVK_Tab, "space": kVK_Space, "escape": kVK_Escape, "esc": kVK_Escape, "delete": kVK_Delete, "backspace": kVK_Delete, "forwarddelete": kVK_ForwardDelete, "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow, "right": kVK_RightArrow, "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown, "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6, "f11": kVK_F11, "f12": kVK_F12]
    private static let held: [String: CGEventFlags] = ["cmd": .maskCommand, "command": .maskCommand, "⌘": .maskCommand, "shift": .maskShift, "⇧": .maskShift, "alt": .maskAlternate, "option": .maskAlternate, "opt": .maskAlternate, "⌥": .maskAlternate, "ctrl": .maskControl, "control": .maskControl, "⌃": .maskControl]

    static func parse(_ s: String) -> (key: String, flags: CGEventFlags)? {
        var t = s.lowercased().replacingOccurrences(of: " ", with: ""); if t.hasSuffix("++") { t = String(t.dropLast(1)) + "plus" }
        let p = t.split(separator: "+").map(String.init); guard let k = p.last, !k.isEmpty else { return nil }; var f: CGEventFlags = []
        for m in p.dropLast() { guard let x = held[m] else { return nil }; f.insert(x) }
        let key = k == "plus" ? "=" : k; if k == "plus" { f.insert(.maskShift) }; return named[key] != nil || key.count == 1 ? (key, f) : nil
    }
    /// Shortcuts with consequences: some are asked about, some are never pressed.
    static func gate(keys s: String) -> Gate {
        guard let (k, f) = parse(s) else { return .go }; let c = f.contains(.maskCommand), o = f.contains(.maskAlternate), sh = f.contains(.maskShift), del = k == "delete" || k == "backspace" || k == "forwarddelete"
        if c, del, sh || o { return .never("permanent deletion") }; if f.contains([.maskCommand, .maskAlternate]), k == "escape" || k == "esc" { return .never("Force Quit") }
        if c, sh, k == "q" { return .never("logging out") }; if c, del { return .ask("delete") }
        if c, k == "return" || k == "enter" { return .ask("send or submit") }; if c, sh, k == "d" { return .ask("send or bookmark") }; if c, k == "q" { return .ask("quit the app") }
        return .go
    }
    func keys(_ s: String, _ times: Int, _ a: NSRunningApplication, inWindow: AXUIElement? = nil, field: Focus? = nil) async throws {
        guard let (k, f) = Self.parse(s) else { throw Fail("“\(s)” is not a key or shortcut. Examples: return, escape, down, cmd+t, cmd+shift+n.") }
        guard let code = Self.named[k].map({ CGKeyCode($0) }) ?? Self.code(for: k) else { throw Fail("This keyboard has no “\(k)” key.") }
        try await work { [self] in
            let src = CGEventSource(stateID: .privateState), top = app(a)
            guard let original = inWindow ?? window(top) else { throw Fail("Cannot verify the active window.") }
            for _ in 0..<min(50, max(1, times)) {
                guard still(a.processIdentifier), let w = window(top), CFEqual(w, original) else { throw Fail("The target window changed. Stopped.") }
                if let field {
                    guard let e = focused(top), CFEqual(e, field.element),
                          !field.secret, !field.terminal, !field.editable || Self.rawValue(e) == field.value else {
                        throw Fail("The focused field changed. Stopped.")
                    }
                }
                guard still(a.processIdentifier) else { throw Fail("The target app changed. Stopped.") }
                try key(code, f, src)
                Thread.sleep(forTimeInterval: 0.03)
            }
        }
        try await Task.sleep(nanoseconds: 120_000_000)
        try ActionScope.check()
    }
    private func key(_ c: CGKeyCode, _ f: CGEventFlags, _ src: CGEventSource?) throws {
        try ActionScope.check()
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: c, keyDown: down) else { throw Fail("Key press interrupted. Check the app.") }
            e.flags = f; post(e); Thread.sleep(forTimeInterval: 0.012)
        }
    }
    /// The key that makes this character on the keyboard layout in use.
    private static func code(for c: String) -> CGKeyCode? {
        DispatchQueue.main.sync {
            guard let s = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(), let p = TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData) else { return nil }
            let d = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
            return d.withUnsafeBytes { b in for i in 0..<UInt16(110) { var dead: UInt32 = 0, n = 0, u = [UniChar](repeating: 0, count: 4)
                if UCKeyTranslate(b.bindMemory(to: UCKeyboardLayout.self).baseAddress!, i, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &n, &u) == noErr, n > 0, String(utf16CodeUnits: u, count: n).lowercased() == c { return i } }; return nil }
        }
    }

    /// Another app answers on its own thread. The rehearsal window lives in this app, whose buttons only work on the main one.
    private static func main<T>(_ f: () -> T) -> T { selfTest ? DispatchQueue.main.sync(execute: f) : f() }
    private func post(_ e: CGEvent) {
        #if PROBE
        if Self.selfTest { DispatchQueue.main.async { if let n = NSEvent(cgEvent: e) { Self.sink?(n) } }; return }
        #endif
        e.post(tap: .cghidEventTap)
    }
    #if PROBE // tests work on a window of the test app itself, which needs no permission and touches nobody else's
    static let selfTest = ProcessInfo.processInfo.environment["KAIRO_HANDS"] != nil
    static var sink: ((NSEvent) -> Void)?, cursor: (() -> CGPoint?)?, peek: ((CGPoint) -> String)?
    #else
    static let selfTest = false
    #endif
}

extension String { var flat: String { swap("\\s+", " ").trimmed } }
