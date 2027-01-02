import AppKit
import Carbon.HIToolbox

/* The HUD lives in one of two windows: the full-size one, or a small panel that floats over any app.
   Only a non-activating panel may appear above another app's full-screen space, so the small one is that. */

/// Lets the top strip drag the window while the timer buttons inside it stay clickable.
final class Strip: NSView {
    var hole: (CGFloat, CGFloat) = (0, 0)
    override func hitTest(_ p: NSPoint) -> NSView? { let q = convert(p, from: superview); return bounds.contains(q) && !(q.x >= hole.0 && q.x <= hole.1) ? self : nil }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {
        guard e.clickCount == 2 else { window?.performDrag(with: e); return }
        let wish = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick"); if wish == "None" { return }
        if wish == "Minimize", window?.styleMask.contains(.miniaturizable) == true { window?.miniaturize(nil) } else { window?.zoom(nil) }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    let kairo = Kairo()
    private(set) var window: NSWindow!, bridge: Bridge! // `window` is whichever one holds the HUD now
    let widget = Widget()
    private var stopKey: EventHotKeyRef?
    private var roomy: NSWindow!, small: NSPanel!, box: NSView!, strip: Strip!, item: NSStatusItem!, key: EventHotKeyRef?, tick: Timer?
    private var visiting = false, wasOpen = false // up as a small panel over another app, and whether the full window was open before
    private let tele = Telemetry()
    private var pocket: Bool { get { UserDefaults.standard.bool(forKey: "pocket") } set { UserDefaults.standard.set(newValue, forKey: "pocket") } }

    func applicationDidFinishLaunching(_ n: Notification) {
        let ev = NSAppleEventManager.shared().currentAppleEvent, login = ev?.eventID == AEEventID(kAEOpenApplication) && ev?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        NSApp.mainMenu = menu(); makeStatusItem(); makeHotKey()
        kairo.greetAloud = !login && !kairo.shouldWelcome && !CommandLine.arguments.contains("--quiet")
        bridge = Bridge { [weak self] m in self?.receive(m) }; kairo.ui = { [weak self] e in guard let self else { return }; self.widget.on(e); if e["t"] as? String != "level" || self.seen { self.bridge.on(e) }; if e["t"] as? String == "settings" { self.floating(self.kairo.store.settings.widget) } }
        kairo.liveCheck.send = { [weak self] event in self?.bridge.on(event) }
        kairo.practice.send = { [weak self] event in self?.bridge.on(event) }
        // The ordinary window can be on another Space. Use the same
        // all-Spaces panel as the user-initiated Review action when hidden.
        kairo.revealDesk = { [weak self] in self?.appear(key: true) }
        kairo.present = { [weak self] in guard let self, !self.widget.isOn else { return }; self.appear(key: false) }; kairo.onScreen = { [weak self] in self.map { $0.seen || $0.widget.isOn } ?? false }
        widget.act = { [weak self] a in self?.receive(a) }; widget.options = { [weak self] in self?.orbMenu() }
        bridge.web.onDrop = { [weak self] u in self?.appear(key: true); self?.kairo.attach(u) }

        roomy = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        dress(roomy, "top"); roomy.minSize = NSSize(width: 480, height: 560); roomy.collectionBehavior = [.fullScreenPrimary]
        if !roomy.setFrameUsingName("main") { let v = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900); roomy.setContentSize(NSSize(width: min(1240, v.width - 80), height: min(800, v.height - 60))); roomy.center() }; roomy.setFrameAutosaveName("main")
        small = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 640), styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        dress(small, "small"); small.minSize = NSSize(width: 360, height: 480); small.isFloatingPanel = true; small.hidesOnDeactivate = false; small.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if !small.setFrameUsingName("pocket") { corner(NSScreen.main) }; small.setFrameAutosaveName("pocket")
        box = NSView(frame: NSRect(x: 0, y: 0, width: 1240, height: 800)); bridge.web.frame = box.bounds; bridge.web.autoresizingMask = [.width, .height]; box.addSubview(bridge.web)
        strip = Strip(frame: NSRect(x: 0, y: box.bounds.height - 52, width: box.bounds.width, height: 52)); strip.autoresizingMask = [.width, .minYMargin]; box.addSubview(strip)
        _ = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.shown() }
        }
        move(to: pocket ? small : roomy); floating(kairo.store.settings.widget); kairo.start()
        if kairo.store.settings.opensWindow(login: login, floating: widget.isOn, welcome: kairo.shouldWelcome) { show() }
        #if PROBE
        Probe.run(self)
        #endif
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationDidBecomeActive(_ notification: Notification) {
        if bridge != nil { kairo.refreshAccess() }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { show(); return false }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) {
        kairo.quit(); UserDefaults.standard.synchronize()
        _exit(0) // everything is saved; a sentence still being synthesised must not trip over the voice library's own clean-up
    }
    func application(_ app: NSApplication, open urls: [URL]) { let f = urls.filter(\.isFileURL); if !f.isEmpty { appear(key: true); kairo.attach(f) } }

    // MARK: Windows

    private func dress(_ w: NSWindow, _ id: String) {
        w.title = "Kairo"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true; w.titlebarSeparatorStyle = .none; w.isReleasedWhenClosed = false; w.tabbingMode = .disallowed; w.delegate = self
        w.toolbar = NSToolbar(identifier: id); w.toolbarStyle = .unified // centres the window buttons on the header line
        w.appearance = NSAppearance(named: .darkAqua); w.backgroundColor = NSColor(red: 0.012, green: 0.027, blue: 0.043, alpha: 1)
        #if PROBE
        if Self.ghost { w.alphaValue = 0.02; w.ignoresMouseEvents = true; w.hasShadow = false }
        #endif
    }
    #if PROBE // tests stay out of the way: BACK never shows a window, GHOST shows one nobody can see, click or type into
    func tuck() { tuckAway() }
    var hotKeyReady: Bool { key != nil }
    static let ghost = ProcessInfo.processInfo.environment["KAIRO_GHOST"] != nil, back = ProcessInfo.processInfo.environment["KAIRO_BACK"] != nil
    #endif

    private var seen: Bool { window.isVisible && window.occlusionState.contains(.visible) }
    private func move(to w: NSWindow) {
        guard window !== w else { return }
        window?.contentView = NSView(); w.contentView = box; window = w; w.makeFirstResponder(bridge.web); shown()
    }
    private func corner(_ s: NSScreen?) { if let v = s?.visibleFrame { small.setFrame(NSRect(x: v.maxX - 424, y: v.maxY - 664, width: 400, height: 640), display: false) } }

    /// The person asked for Kairo itself: its own window, in front, ready for typing.
    func show() {
        if visiting { visiting = false; small.orderOut(nil); move(to: roomy) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        front(key: true)
    }
    /// Come up over whatever is on screen, a full-screen app included, without taking the person away from it.
    func appear(key: Bool) {
        if !seen {
            if window === roomy { visiting = true; wasOpen = roomy.isVisible; roomy.orderOut(nil); move(to: small) }
            let here = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }; if let here, !here.frame.intersects(small.frame) { corner(here) }
        } else if !key { return }
        front(key: key)
    }
    private func front(key: Bool) {
        #if PROBE
        if Self.back { return }; if Self.ghost { return window.orderFrontRegardless() }
        #endif
        guard key else { return window.orderFrontRegardless() }
        if window === roomy { NSApp.activate() }
        window.makeKeyAndOrderFront(nil); window.makeFirstResponder(bridge.web); bridge.on(["t": "view", "v": "focus"])
    }
    /// Put the small panel away; if it was only visiting, the HUD goes back to its own window.
    private func tuckAway() {
        window.orderOut(nil); guard visiting else { return }
        visiting = false; move(to: roomy); if wasOpen { roomy.orderBack(nil) }
    }
    func setPocket(_ on: Bool) {
        if roomy.styleMask.contains(.fullScreen) { roomy.toggleFullScreen(nil); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.setPocket(on) }; return }
        pocket = on; visiting = false; let old = window!; move(to: on ? small : roomy); if old !== window { old.orderOut(nil) }; show()
    }

    func windowShouldClose(_ s: NSWindow) -> Bool { kairo.hush(); if s === small { tuckAway() } else { s.orderOut(nil) }; return false }
    func windowShouldZoom(_ w: NSWindow, toFrame f: NSRect) -> Bool { if w === small { setPocket(false); return false }; return true } // the green button means "bigger"
    func window(_ w: NSWindow, willUseFullScreenPresentationOptions o: NSApplication.PresentationOptions = []) -> NSApplication.PresentationOptions { [.fullScreen, .autoHideToolbar, .autoHideMenuBar, .autoHideDock] }
    func windowDidChangeOcclusionState(_ n: Notification) { if n.object as? NSWindow === window { shown() } }
    private func floating(_ on: Bool) { if on, !widget.isOn { widget.show(); widget.covered = seen } else if !on, widget.isOn { widget.hide() } }
    func windowDidBecomeKey(_ n: Notification) { bridge.on(["t": "away", "on": false]) }
    func windowDidResignKey(_ n: Notification) {
        if n.object as? NSWindow === window { kairo.practice.cancelTake() }
        bridge.on(["t": "away", "on": true])
    }
    private func shown() {
        let saving = ProcessInfo.processInfo.isLowPowerModeEnabled
        widget.orb.lowPower = saving
        kairo.ears.setLowPower(saving)
        bridge.on(["t": "power", "saving": saving])
        if !seen { kairo.closePractice() }
        let on = seen; widget.covered = on; bridge.on(["t": "visible", "on": on]); bridge.on(["t": "away", "on": !window.isKeyWindow]); tick?.invalidate(); tick = nil; guard on else { return }
        measure(); let t = Timer(timeInterval: saving ? 6 : 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.measure() } }; t.tolerance = 0.3; RunLoop.main.add(t, forMode: .common); tick = t
    }
    private func measure() {
        Task(priority: .utility) { [weak self, tele] in
            let r = await tele.sample()
            guard let self, self.seen else { return }
            self.bridge.on(["t": "tele", "cpu": r.cpu, "mem": r.mem, "pwr": Double(r.battery ?? 100) / 100, "charging": r.charging, "rows": [["Net in", Telemetry.rate(r.down)], ["Net out", Telemetry.rate(r.up)], ["Disk free", "\(Int(r.diskFree)) GB"], ["Uptime", r.uptime]]])
        }
    }

    // MARK: From the HUD

    private func receive(_ m: [String: Any]) {
        let id = m["id"] as? String ?? ""
        switch m["t"] as? String {
        case "ready": kairo.ready(); shown()
        case "ask": kairo.ask(m["text"] as? String ?? "")
        case "revealResult": kairo.chooseResult(id, action: .reveal, foreground: seen && window.isKeyWindow)
        case "copyResultPath": kairo.chooseResult(id, action: .copyPath, foreground: seen && window.isKeyWindow)
        case "pageLost": kairo.invalidateFileReview(); kairo.liveCheck.clear(); kairo.closePractice()
        case "liveCheck": kairo.handleLiveCheck(m, foreground: seen && window.isKeyWindow)
        case "practice": kairo.handlePractice(m, foreground: seen && window.isKeyWindow)
        case "tryClock": kairo.tryClock(id)
        case "talk": kairo.talk()
        case "stop": kairo.stop()
        case "hush": kairo.hush()
        case "hide": if window === small { tuckAway() }
        case "set": if let k = m["k"] as? String, let v = m["v"] { kairo.change(k, v, preview: true) }
        case "changeResult":
            if let value = m["number"] as? String, let number = Int(value) {
                kairo.changeResult(id, number: number, foreground: seen && window.isKeyWindow)
            }
        case "fileReply":
            if seen, window.isKeyWindow, let text = m["text"] as? String { kairo.fileReply(id, text: text) }
        case "approve": kairo.answer(id, m["d"] as? String ?? "deny")
        case "studyAction": kairo.studyAction(m, foreground: seen && window.isKeyWindow)
        case "taskAction": kairo.workflowAction(m, foreground: seen && window.isKeyWindow)
        case "deskPresented": kairo.deskPresented(id)
        case "deskAction": kairo.deskAction(m)
        case "deskStart": kairo.deskStart(m)
        case "personalEdit": kairo.editPersonal(m)
        case "forget": _ = kairo.dropMemory(id)
        case "revoke": kairo.revoke(id)
        case "permit": kairo.permit(m["k"] as? String ?? "")
        case "brain": kairo.chooseBrain()
        case "saveRoutine":
            kairo.saveRoutine(id, m["name"] as? String ?? "", m["steps"] as? String ?? "")
        case "removeRoutine": kairo.removeRoutine(id)
        case "runRoutine": kairo.runRoutine(id)
        case "cancelTimer": kairo.cancelAlarm(id)
        case "detach": kairo.detach(m["i"] as? Int ?? -1)
        case "image": kairo.attach(image: m["data"] as? String ?? "")
        case "copy": NSPasteboard.general.clearContents(); NSPasteboard.general.setString(m["text"] as? String ?? "", forType: .string)
        case "open": if let u = URL(string: m["url"] as? String ?? ""), ["http", "https"].contains(u.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(u) }
        case "hole": strip.hole = (m["x0"] as? CGFloat ?? 0, m["x1"] as? CGFloat ?? 0)
        case "log": NSLog("HUD: %@", (m["text"] as? String ?? "").clipped(300))
        default: break
        }
    }

    private func receive(_ a: Widget.Act) {
        switch a {
        case .talk: kairo.talk()
        case .stop: kairo.stop()
        case .open: appear(key: true)
        case .ask(let s): kairo.ask(s)
        case .answer(let id, let d): kairo.answer(id, d)
        case .permit(let k): kairo.permit(k)
        case .hide: kairo.change("widget", false, preview: false)
        }
    }

    // MARK: Menus and the global shortcut

    /// With the floating icon there is no need to put a window over what the person is doing.
    @objc private func talk() { if !widget.isOn || seen { appear(key: true) }; kairo.talk() }
    @objc private func toggleWidget() { kairo.change("widget", !kairo.store.settings.widget, preview: false) }
    @objc private func toggleVoice() { kairo.change("voiceOn", !kairo.store.settings.voiceOn, preview: false) }
    @objc private func typeTo() { if widget.isOn, !seen { widget.write() } else { appear(key: true) } }
    @objc private func openPanel() { appear(key: true) }
    @objc private func service() { kairo.chooseBrain() }
    private func orbMenu() -> NSMenu { let m = NSMenu(); [entry("Open Kairo", #selector(openPanel)), entry("Type a Command", #selector(typeTo)), .separator(), entry("Wake on “Kairo”", #selector(toggleWake)), entry("Speak Answers", #selector(toggleVoice)), entry("AI Service…", #selector(service)), entry("Settings…", #selector(settings)), .separator(), entry("Hide Floating Icon", #selector(toggleWidget)), entry("Quit Kairo", #selector(NSApplication.terminate(_:)), mine: false)].forEach(m.addItem); return m }
    @objc private func newChat() { appear(key: true); kairo.fresh() }
    @objc private func settings() { appear(key: true); bridge.on(["t": "view", "v": "settings"]) }
    @objc private func answers() { appear(key: true); bridge.on(["t": "view", "v": "history"]) }
    @objc private func halt() { kairo.stop() }
    @objc private func togglePocket() { setPocket(window !== small) }
    @objc private func toggleWake() { kairo.change("wake", !kairo.store.settings.wake, preview: false) }
    @objc private func toggleWindow() { if window.isKeyWindow { if window === small { tuckAway() } else { window.orderOut(nil) } } else { show() } }
    @objc private func about() { NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: "Answers by Claude. Voice by Kokoro. Weather by Open-Meteo.com.\nListening and speaking stay on this Mac.", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])]) }
    func validateMenuItem(_ i: NSMenuItem) -> Bool { if i.action == #selector(toggleWake) { i.state = kairo.store.settings.wake ? .on : .off }; if i.action == #selector(toggleVoice) { i.state = kairo.store.settings.voiceOn ? .on : .off }; if i.action == #selector(toggleWidget), i.title.hasPrefix("F") { i.state = widget.isOn ? .on : .off }; if i.action == #selector(togglePocket) { i.state = window === small ? .on : .off }; if i.action == #selector(toggleWindow) { i.title = window.isKeyWindow ? "Hide Kairo" : "Show Kairo" }; return true }

    private func entry(_ t: String, _ a: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command, mine: Bool = true) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = mods; if mine { i.target = self }; return i }
    private func menu() -> NSMenu {
        func sub(_ t: String, _ items: [NSMenuItem]) -> NSMenuItem { let m = NSMenu(title: t); items.forEach(m.addItem); let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""); i.submenu = m; return i }
        let line = NSMenuItem.separator, bar = NSMenu()
        bar.addItem(sub("Kairo", [entry("About Kairo", #selector(about)), line(), entry("Settings…", #selector(settings), ","), entry("Wake on “Kairo”", #selector(toggleWake)), entry("Floating Icon", #selector(toggleWidget)), line(), entry("Hide Kairo", #selector(NSApplication.hide(_:)), "h", mine: false), entry("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option], mine: false), entry("Show All", #selector(NSApplication.unhideAllApplications(_:)), mine: false), line(), entry("Quit Kairo", #selector(NSApplication.terminate(_:)), "q", mine: false)]))
        bar.addItem(sub("Conversation", [entry("Talk", #selector(talk), "k", [.control, .option]), entry("Stop", #selector(halt), "."), line(), entry("New Conversation", #selector(newChat), "n"), entry("Show or Hide Answers", #selector(answers), "l")]))
        bar.addItem(sub("Edit", [entry("Undo", Selector(("undo:")), "z", mine: false), entry("Redo", Selector(("redo:")), "z", [.command, .shift], mine: false), line(), entry("Cut", #selector(NSText.cut(_:)), "x", mine: false), entry("Copy", #selector(NSText.copy(_:)), "c", mine: false), entry("Paste", #selector(NSText.paste(_:)), "v", mine: false), entry("Select All", #selector(NSText.selectAll(_:)), "a", mine: false)]))
        let win = sub("Window", [entry("Close", #selector(NSWindow.performClose(_:)), "w", mine: false), entry("Minimise", #selector(NSWindow.performMiniaturize(_:)), "m", mine: false), entry("Zoom", #selector(NSWindow.performZoom(_:)), mine: false), entry("Pocket Size", #selector(togglePocket), "p", [.command, .shift]), line(), entry("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control], mine: false)]); bar.addItem(win); NSApp.windowsMenu = win.submenu
        return bar
    }
    private func makeStatusItem() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { r in // the core: a broken ring around a point
            let c = NSPoint(x: 9, y: 9); NSColor.black.setStroke(); NSColor.black.setFill()
            for (a, b) in [(20.0, 160.0), (200.0, 340.0)] { let p = NSBezierPath(); p.appendArc(withCenter: c, radius: 6.8, startAngle: a, endAngle: b); p.lineWidth = 1.5; p.lineCapStyle = .round; p.stroke() }
            NSBezierPath(ovalIn: NSRect(x: 6, y: 6, width: 6, height: 6)).fill(); return true }
        icon.isTemplate = true; icon.accessibilityDescription = "Kairo"; item.button?.image = icon
        let m = NSMenu(); [entry("Talk", #selector(talk), "k", [.control, .option]), entry("Show Kairo", #selector(toggleWindow)), entry("New Conversation", #selector(newChat)), .separator(), entry("Floating Icon", #selector(toggleWidget)), entry("Pocket Size", #selector(togglePocket)), entry("Wake on “Kairo”", #selector(toggleWake)), entry("Settings…", #selector(settings)), .separator(), entry("Quit Kairo", #selector(NSApplication.terminate(_:)), mine: false)].forEach(m.addItem); item.menu = m
    }
    private func makeHotKey() { // Control-Option-K anywhere; this API needs no extra permission
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKey = EventHotKeyID(signature: 0, id: 0)
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, numericCast(MemoryLayout<EventHotKeyID>.size), nil, &hotKey) == noErr,
                  hotKey.signature == 0x4B414952 else { return OSStatus(eventNotHandledErr) }
            let stop = hotKey.id == 2
            onMain {
                guard let app = NSApp.delegate as? AppDelegate else { return }
                if stop { app.kairo.stop() } else { app.talk() }
            }
            return noErr
        }, 1, &spec, nil, nil)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_Period), UInt32(controlKey | optionKey),
                                         EventHotKeyID(signature: 0x4B414952, id: 2), GetApplicationEventTarget(), 0, &stopKey)
        if status != noErr { NSLog("Control-Option-Period is not available (%d)", status) }
        let r = RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4B414952, id: 1), GetApplicationEventTarget(), 0, &key)
        if r != noErr { NSLog("Control-Option-K is not available (%d)", r) }
    }
}
