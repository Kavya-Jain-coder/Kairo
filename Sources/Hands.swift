import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Kairo's hands: it reads, clicks and types in the app in front, through the Accessibility permission.
/// What it must never do is decided here, in code, so no web page or message can talk it round.
final class Hands {
    typealias Fail = MacTools.Fail
    struct Item { let el: AXUIElement, role, name, value: String, frame: CGRect, editable, secret, search, picked: Bool }
    typealias Gate = TargetPolicy.Gate

    private let q = DispatchQueue(label: "kairo.hands", qos: .userInitiated)
    private var lastWindow: AXUIElement?
    private weak var lastScope: ActionScope?
    private var scanComplete = false
    private var items: [Item] = [], words: [(String, CGRect, AXUIElement)] = [], pid: pid_t = 0, read = Date.distantPast // from the last look at a window
    private let sessions = AccessibilitySessions()
    private var page = 0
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
    private static let chats = "^(?:net\\.whatsapp\\S*|desktop\\.WhatsApp|com\\.apple\\.(?:MobileSMS|iChat|mail|FaceTime)|ru\\.keepcoder\\.Telegram|org\\.telegram\\S*|com\\.tdesktop\\S*|com\\.tinyspeck\\S*|com\\.hnc\\.Discord\\S*|com\\.microsoft\\.(?:teams\\S*|Outlook)|org\\.whispersystems\\S*|com\\.skype\\S*|us\\.zoom\\S*|jp\\.naver\\.line\\S*|com\\.facebook\\S*|com\\.readdle\\S*|com\\.superhuman\\S*|com\\.google\\.Chrome\\.app\\S*)$"
    private static let browsers = "^(?:com\\.google\\.Chrome\\S*|com\\.apple\\.Safari\\S*|org\\.mozilla\\S*|com\\.microsoft\\.edgemac\\S*|com\\.brave\\S*|company\\.thebrowser\\S*|com\\.operasoftware\\S*|com\\.vivaldi\\S*|org\\.chromium\\S*|ai\\.perplexity\\S*|com\\.openai\\.atlas\\S*|app\\.zen-browser\\S*|com\\.duckduckgo\\S*)$"
    static func isClosed(_ id: String) -> Bool { id.has(closed) || id == Bundle.main.bundleIdentifier && !selfTest }
    static func isChat(_ id: String) -> Bool { id.has(chats) || selfTest && id == Bundle.main.bundleIdentifier }
    static func isBrowser(_ id: String) -> Bool { id.has(browsers) && !isChat(id) }

    // MARK: The app being worked in

    @MainActor private(set) static var focusRevision: UInt64 = 0
    @MainActor private(set) static var target: NSRunningApplication? {
        didSet {
            if oldValue?.processIdentifier != target?.processIdentifier { focusRevision &+= 1 }
        }
    }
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
    // Activation notifications can arrive just after openApplication returns.
    @MainActor static func trackLaunch(_ app: NSRunningApplication) {
        guard app.processIdentifier != getpid(), NSWorkspace.shared.frontmostApplication?.isEqual(app) == true else { return }
        target = app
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
        q.asyncAfter(deadline: .now() + 600) { [sessions] in sessions.releaseIdle() }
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
            let warming = sessions.enable(p, launched: a.launchDate, web: web)
            let fresh = warming > 0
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
        guard Self.allowed, let target = Self.target, !target.isTerminated,
              (target.bundleIdentifier ?? "").has(Self.browsers) else { return }
        let pid = target.processIdentifier, launched = target.launchDate
        q.async { [sessions] in
            // Do not keep a terminated browser alive or prepare a recycled process ID.
            guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
                  app.launchDate == launched, (app.bundleIdentifier ?? "").has(Self.browsers) else { return }
            sessions.enable(pid, launched: launched, web: true)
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
            let r: (Item?, [String]) = try await work { [self] in let (i, more) = TargetPolicy.pick(want, among: items.map { ($0.name, $0.editable, $0.secret, $0.search) }, field: field, row: row, exact: exact); return (i.map { items[$0] }, more) }
            if let i = r.0 { return i }
            if r.1.count > 1 { throw Fail("More than one thing fits “\(want.clipped(40))”. Ask for a unique name. Do not guess or retry by number.") }
        }
        throw Fail("Nothing in the window is called “\(want.clipped(40))”. This is what is there:\n\(listing)")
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
        items = []; words = []; page = 0; scanComplete = false; let hot = focused(top)
        guard let root = Self.node(w) else { return "" }; var lines: [String] = [], size = 0, seen = 0, cut = false, incomplete = false, last = ""
        let area = root.frame.width > 1 ? root.frame.insetBy(dx: -2, dy: -2) : .infinite
        func add(_ s: String) { if size + s.count > limit { cut = true; return }; lines.append(s); size += s.count + 1 }
        func walk(_ e: AXUIElement, _ depth: Int, _ over: String) {
            guard !halted, depth < 60, seen < 5000, items.count < 260, !cut, Date() < until, let n = Self.node(e) else { incomplete = true; return }; seen += 1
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
                    items.append(Item(el: e, role: n.role, name: label, value: field && !secret ? n.value : "", frame: n.frame, editable: field, secret: secret, search: find, picked: n.picked))
                    let kind = secret ? "password field (off limits)" : find && field ? "search field" : Self.plain[n.role] ?? "item"
                    var s = "[\(items.count)] \(kind) “\(label.flat.clipped(140))”"
                    if field, !secret, !n.value.isEmpty, n.value != label { s += " contains “\(n.value.flat.clipped(200))”" } else if ["AXCheckBox", "AXSwitch", "AXToggle", "AXRadioButton"].contains(n.role) { s += n.value == "0" ? " off" : n.value == "1" ? " on" : "" }
                    if n.picked { s += " (selected)" }; if let hot, CFEqual(hot, e) { s += " (has the keyboard)" }
                    add(s); over += "\u{1}" + label
                }
            } else if n.role == "AXStaticText" || n.role == "AXHeading" || (n.kids.isEmpty && !label.isEmpty) {
                let t = (n.value.isEmpty ? label : n.value).flat; if !t.isEmpty, t != last, !over.contains(t) { words.append((t, n.frame, e)); add("    " + t.clipped(400)); last = t }; if n.role == "AXStaticText" { return }
            } else if !label.isEmpty, label.count < 80 { words.append((label, n.frame, e)) }
            if n.role == "AXTable" || n.role == "AXOutline" || n.role == "AXList", let v = (Self.get(e, kAXVisibleRowsAttribute) ?? Self.get(e, kAXVisibleChildrenAttribute)) as? [AXUIElement], !v.isEmpty { for k in v { walk(k, depth + 1, over) }; return }
            if field, n.role != "AXComboBox" { return }
            for k in n.kids { walk(k, depth + 1, over) }
        }
        for k in root.kids { walk(k, 1, "") }
        if let m = Self.element(top, "AXFocusedUIElement"), Self.text(m, kAXRoleAttribute) == "AXMenu" { walk(m, 1, "") } // an open menu
        scanComplete = !incomplete && !cut && items.count < 260 && Date() < until
        let head = "\(name)\(root.title.isEmpty || root.title == name ? "" : ", window “\(root.title.flat.clipped(120))”")"
        return head + "\n" + (lines.isEmpty ? "(nothing in it can be read this way; look_at_screen shows it as a picture)" : lines.joined(separator: "\n")) + (cut || items.count >= 260 || Date() >= until ? "\n(there is more; scroll or narrow it down)" : "")
    }
    private static func can(_ e: AXUIElement, _ action: String) -> Bool { var a: CFArray?; return AXUIElementCopyActionNames(e, &a) == .success && (a as? [String])?.contains(action) == true }

    // A label alone cannot establish identity. Bind this request to the
    // observed header, composer and any selected contact through approval.
    struct Recipient {
        let identity: RecipientPolicy.Identity
        let window, composer, header: AXUIElement
        let selected: AXUIElement?

        func same(as other: Recipient) -> Bool {
            guard identity == other.identity, CFEqual(window, other.window),
                  CFEqual(composer, other.composer), CFEqual(header, other.header) else { return false }
            switch (selected, other.selected) {
            case (nil, nil): return true
            case let (a?, b?): return CFEqual(a, b)
            default: return false
            }
        }
    }

    private static let unclear = "I can't tell which contact you mean. Ask the person to give a unique full name or address, or handle this chat themselves. Stop this request. Do not retry by number, click or typing."

    // Always use a fresh scan. An ambiguous search must never fall back to
    // the first row, even if both rows have precisely the same name.
    private func checkedRow(_ requested: String, excluding header: AXUIElement? = nil) throws -> Item? {
        let rows = items.filter { item in
            !item.editable && !item.secret &&
                !(header.map { CFEqual($0, item.el) } ?? false)
        }
        switch RecipientPolicy.resolve(requested, rows: rows.map(\.name), complete: scanComplete, openHeader: header != nil) {
        case .missing: return nil
        case .ambiguous: throw Fail(Self.unclear)
        case .incomplete: throw Fail("The contact list is incomplete. Ask the person to narrow the search and try again.")
        case .unique(let i):
            let row = rows[i]
            guard Self.lines.contains(row.role) || ["AXButton", "AXGroup", "AXGenericElement"].contains(row.role),
                  TargetPolicy.gate(press: row.name) == .go else { throw Fail(Self.unclear) }
            return row
        }
    }

    private func checkScan(_ a: NSRunningApplication, _ original: AXUIElement) throws {
        guard lastScope === ActionScope.current, pid == a.processIdentifier, still(pid),
              let lastWindow, CFEqual(lastWindow, original),
              let current = window(app(a)), CFEqual(current, original) else {
            throw Fail("The conversation window changed. Stop and ask the person to check it.")
        }
    }

    struct ContactRow {
        let item: Item
        let identifier: String
        let link: URL?

        func same(as other: ContactRow) -> Bool {
            CFEqual(item.el, other.item.el) && item.name == other.item.name &&
                identifier == other.identifier && link == other.link
        }
    }

    func recipientRow(_ target: String, in a: NSRunningApplication, window original: AXUIElement) async throws -> ContactRow? {
        _ = try await look(a, limit: 60000)
        return try await work { [self] in
            try checkScan(a, original)
            guard let item = try checkedRow(target) else { return nil }
            let link = Self.link(item.el)
            if let explicit = RecipientPolicy.address(target), let address = RecipientPolicy.destination(link),
               explicit != address { throw Fail(Self.unclear) }
            return ContactRow(item: item, identifier: Self.text(item.el, "AXIdentifier"), link: link)
        }
    }

    func chatField(in a: NSRunningApplication, window original: AXUIElement, search: Bool) async throws -> Item {
        _ = try await look(a, limit: 60000)
        return try await work { [self] in
            try checkScan(a, original)
            let fields = items.filter {
                $0.editable && !$0.secret && $0.search == search &&
                (search ? !$0.name.has("address|url|web search|search the web") : RecipientPolicy.composer($0.name))
            }
            guard scanComplete, fields.count == 1 else {
                throw Fail("Could not identify a single chat field. Ask the person to open the intended chat and select its message box.")
            }
            return fields[0]
        }
    }

    private static func link(_ element: AXUIElement) -> URL? {
        get(element, "AXURL") as? URL
    }

    /// Snapshot only the top of the message column. Never include the draft,
    /// search text, a sidebar row, or a matching name inside a message preview.
    func recipient(_ requested: String, in a: NSRunningApplication, window original: AXUIElement,
                   field: Focus) async throws -> Recipient? {
        guard field.editable, !field.search, !field.secret, !field.terminal,
              RecipientPolicy.composer(field.name) || (field.name.isEmpty && field.role == "AXTextArea") else { return nil }
        _ = try await look(a, limit: 60000, patient: false)
        return try await work { [self] in
            try checkScan(a, original)
            guard let active = focused(app(a)), CFEqual(active, field.element),
                  let frame = Self.node(active)?.frame, frame.width > 1 else {
                throw Fail("The message field changed. Check the conversation first.")
            }
            var labels = words
            for item in items where !requested.isEmpty && !item.editable && !item.search && !Self.lines.contains(item.role) {
                labels.append((item.name, item.frame, item.el))
            }
            let above = labels.filter { text, rect, _ in
                !text.isEmpty && rect.height > 1 && rect.midY < frame.minY &&
                rect.width < frame.width * 1.6 && rect.midX > frame.minX - 60 && rect.minX < frame.maxX + 20
            }
            guard let top = above.map(\.1.minY).min() else { return nil }
            let nearby = above.filter { $0.1.minY < top + 30 }
            let wanted = RecipientPolicy.key(requested)
            let candidates = nearby.filter { text, rect, _ in
                requested.isEmpty ? rect.minY < top + 14 : RecipientPolicy.key(text) == wanted
            }
            guard let header = candidates.first else { return nil }
            let target = requested.isEmpty ? header.0 : requested
            guard candidates.count == 1 else { throw Fail(Self.unclear) }
            let row = try checkedRow(target, excluding: header.2)
            let selected = row.flatMap { $0.picked ? $0.el : nil }
            let identifier = Self.text(header.2, "AXIdentifier")
            let rowID = selected.map { Self.text($0, "AXIdentifier") }
            guard let identity = RecipientPolicy.Identity(heading: header.0, requested: target,
                      identifier: identifier, link: Self.link(header.2), selectedRowID: rowID,
                      selectedLink: selected.flatMap(Self.link)) else { return nil }
            let result = Recipient(identity: identity, window: original, composer: active,
                                   header: header.2, selected: selected)
            try verifyRecipient(result)
            return result
        }
    }

    // Re-read live AX attributes on the same serial queue as the actual input.
    private func verifyRecipient(_ recipient: Recipient) throws {
        let saved = recipient.identity
        guard let node = Self.node(recipient.header),
              (node.role == "AXStaticText" && !node.value.isEmpty ? node.value : Self.label(recipient.header, node)).flat == saved.name,
              Self.text(recipient.header, "AXIdentifier") == saved.identifier,
              Self.link(recipient.header) == saved.link else {
            throw Fail("The conversation header changed. Check the draft and do not retry.")
        }
        if let row = recipient.selected {
            guard let current = Self.node(row), current.picked,
                  RecipientPolicy.resolve(saved.name, rows: [Self.label(row, current)]) == .unique(0),
                  Self.text(row, "AXIdentifier") == saved.selectedRowID,
                  Self.link(row) == saved.selectedLink else {
                throw Fail("The selected contact changed. Check the draft and do not retry.")
            }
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
            if !i.editable, Self.label(i.el, here) != i.name {
                throw Fail("The item changed. Nothing was pressed.")
            }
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
    @MainActor func type(_ text: String, _ a: NSRunningApplication, replace: Bool, expected: AXUIElement? = nil, recipient: Recipient? = nil) async throws -> String {
        let id = a.bundleIdentifier ?? "", original = try await windowToken(a)
        for i in 0..<40 { let f = try await focus(a); if f?.editable == true || f != nil && i >= 12 || halted { break }; try? await Task.sleep(nanoseconds: 80_000_000) } // a busy app takes a moment to say where its cursor is
        guard let f = try await focus(a) else { throw Fail("It is not clear where the keyboard is in this window, so nothing was typed. Click a text field first.") }
        if f.secret || (IsSecureEventInputEnabled() && !f.editable) { throw Fail("The keyboard is in a password field. Kairo never types there.") }
        if f.terminal { throw Fail("The keyboard is in a terminal. Kairo never types there.") }
        guard f.editable else { throw Fail("No text field has the keyboard (it is on \(f.role.isEmpty ? "nothing" : "“\(f.name.isEmpty ? f.role : f.name)”")), so nothing was typed. Click the field first.") }
        if let expected, !CFEqual(expected, f.element) { throw Fail("The field changed. Nothing typed.") }
        if let recipient {
            guard CFEqual(original, recipient.window), CFEqual(f.element, recipient.composer),
                  !replace, f.value.isEmpty, !f.search else { throw Fail("The chat or draft changed. Nothing typed.") }
        }
        if replace, !f.value.isEmpty { try await keys("cmd+a", 1, a, inWindow: original, field: f) }
        let soft = Self.isChat(id) || Self.isBrowser(id) // there, Return on its own would send
        let done: Int = try await work { [self] in
            let src = CGEventSource(stateID: .privateState); var n = 0, buf: [UniChar] = []
            let top = app(a)
            func verify() throws {
                if let recipient {
                    try self.verifyRecipient(recipient)
                    if n == 0, Self.rawValue(f.element) != "" { throw Fail("Could not verify an empty draft. Nothing typed.") }
                }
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
                // A chat app may bind even Shift-Return to Send. Insert the
                // newline as draft text and verify the resulting field.
                if c == "\n", recipient == nil {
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
    func keys(_ s: String, _ times: Int, _ a: NSRunningApplication, inWindow: AXUIElement? = nil, field: Focus? = nil, recipient: Recipient? = nil) async throws {
        guard let (k, f) = Self.parse(s) else { throw Fail("“\(s)” is not a key or shortcut. Examples: return, escape, down, cmd+t, cmd+shift+n.") }
        guard let code = Self.named[k].map({ CGKeyCode($0) }) ?? Self.code(for: k) else { throw Fail("This keyboard has no “\(k)” key.") }
        try await work { [self] in
            let src = CGEventSource(stateID: .privateState), top = app(a)
            guard let original = inWindow ?? window(top) else { throw Fail("Cannot verify the active window.") }
            for _ in 0..<min(50, max(1, times)) {
                guard still(a.processIdentifier), let w = window(top), CFEqual(w, original) else { throw Fail("The target window changed. Stopped.") }
                if let recipient {
                    guard let field, CFEqual(original, recipient.window), CFEqual(field.element, recipient.composer)
                    else { throw Fail("The approved chat changed. Stopped.") }
                    try verifyRecipient(recipient)
                }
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

// Notes only uses literal accessibility attributes. No global paste,
// simulated keys, button clicks, sending, fallback or automatic retry.
extension Hands {
    @MainActor func noteSelection(_ source: NSRunningApplication) async throws -> String {
        guard ["com.apple.TextEdit","com.apple.Notes"].contains(source.bundleIdentifier ?? ""),
              Self.target === source, !source.isTerminated else { throw Fail("Select notes in TextEdit or Notes.") }
        return try await work { [self] in
            guard let field = focused(app(source)), Self.text(field,kAXRoleAttribute) == "AXTextArea",
                  Self.text(field,kAXSubroleAttribute) != "AXSecureTextField",
                  let text = Self.get(field,kAXSelectedTextAttribute) as? String,
                  !text.trimmed.isEmpty, text.utf8.count <= 50000 else { throw Fail("No text selected.") }
            return text
        }
    }

    @MainActor func noteDestination(_ target: NSRunningApplication, name: String, body: String) async throws -> (String, NoteSession.Insert) {
        let revision = Self.focusRevision, id = target.bundleIdentifier ?? ""
        let chat = ["com.apple.MobileSMS","com.apple.iChat","net.whatsapp.WhatsApp","desktop.WhatsApp"].contains(id)
        guard Self.target === target, !target.isTerminated, Self.allowed,
              chat ? !RecipientPolicy.key(name).isEmpty : (id == "com.apple.TextEdit" && name.isEmpty),
              try await front().processIdentifier == target.processIdentifier else { throw Fail("Unsupported target.") }
        let original = try await windowToken(target)
        guard let field = try await focus(target), field.editable, !field.secret, !field.terminal,
              !field.search, field.value.isEmpty, chat || field.role == "AXTextArea" else { throw Fail("Select an empty field.") }
        var label = (Self.name(target) ?? id) + " · " + id
        var saved: Recipient?
        if chat {
            guard let contact = try await recipient(name, in:target, window:original, field:field),
                  contact.identity.name.utf8.elementsEqual(name.utf8) else { throw Fail("Check the exact chat name.") }
            saved = contact
            label += "\n" + contact.identity.name
            if let address = contact.identity.visibleAddress { label += " · " + address }
        }
        let binding = saved
        let perform: NoteSession.Insert = { [self] in
            guard revision == Self.focusRevision, !target.isTerminated, Self.target === target,
                  target.bundleIdentifier == id else { throw Fail("App changed.") }
            try await recheck(target,original)
            guard let now = try await focus(target), CFEqual(now.element,field.element),
                  now.name == field.name, now.value.isEmpty, now.editable, !now.search, !now.secret, !now.terminal else {
                throw Fail("Field changed.")
            }
            if let binding {
                guard let current = try await recipient(name,in:target,window:original,field:now),
                      binding.same(as:current) else { throw Fail("Contact changed.") }
            }
            guard revision == Self.focusRevision else { throw Fail("App changed.") }
            try await work { [self] in
                let top = app(target)
                var writable: DarwinBoolean = false
                guard let w = window(top), CFEqual(w,original),
                      let active = focused(top), CFEqual(active,field.element),
                      AXUIElementIsAttributeSettable(active,kAXValueAttribute as CFString,&writable) == .success,
                      writable.boolValue else { throw Fail("No writable field.") }
                if let binding { try verifyRecipient(binding) }
                guard Self.rawValue(active) == "", still(target.processIdentifier), !halted,
                      AXUIElementSetAttributeValue(active,kAXValueAttribute as CFString,body as CFString) == .success,
                      Self.rawValue(active) == body else { throw Fail("Check the field.") }
            }
        }
        return (label,perform)
    }
}
