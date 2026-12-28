#if PROBE
import AppKit
import AVFoundation
import Carbon.HIToolbox
import WebKit

/// Test driver, compiled only into test builds. Plays a scripted scene against the real app.
@MainActor enum Probe {
    static var log: [[String: Any]] = [], t0 = Date(), app: AppDelegate!
    nonisolated static func did(_ tool: String, _ a: [String: Any]) { let s = a.map { "\($0.key)=\("\($0.value)".prefix(160))" }.sorted().joined(separator: " "); onMain { say("DID \(tool) \(s)") } }
    static func say(_ s: String) { print(String(format: "%7.2f  ", Date().timeIntervalSince(t0)) + s); fflush(stdout) }
    static func run(_ a: AppDelegate) {
        app = a; guard let p = ProcessInfo.processInfo.environment["KAIRO_PROBE"], let d = FileManager.default.contents(atPath: p), let steps = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return }
        a.bridge.tap = { e in let t = e["t"] as? String ?? ""; if !["level", "tele", "settings", "say", "show"].contains(t) { say("ui \(t) " + e.filter { $0.key != "t" && $0.key != "settings" }.map { "\($0.key)=\("\($0.value)".prefix(150))" }.sorted().joined(separator: " ")) }; log.append(e) }
        Task { @MainActor in for s in steps { await step(s) }; say("END"); NSApp.terminate(nil) }
    }
    static func text(_ k: String) -> String { let from = log.lastIndex { $0["t"] as? String == "ask" } ?? 0; return log[from...].filter { $0["t"] as? String == k }.compactMap { $0["d"] as? String }.joined() }
    static func until(_ max: Double, _ ok: () -> Bool) async -> Bool { let e = Date().addingTimeInterval(max); while Date() < e { if ok() { return true }; try? await Task.sleep(nanoseconds: 40_000_000) }; return false }
    static func seen(_ t: String, since n: Int) -> Bool { log[min(n, log.count)...].contains { $0["t"] as? String == t } }
    static func step(_ s: [String: Any]) async {
        let j = app.kairo
        for (k, v) in s.sorted(by: { $0.key < $1.key }) { switch k {
        case "bg": let l = v as! [[String: Any]]; Task { @MainActor in for x in l { await step(x) } }
        case "until": let w = v as! String, ok = await until(s["max"] as? Double ?? 20) { (log.last { $0["t"] as? String == "state" }?["s"] as? String) == w }; if !ok { say("never \(w)") }
        case "sleep": try? await Task.sleep(nanoseconds: UInt64((v as! Double) * 1e9))
        case "ask": say(">>> \(v)"); let n = log.count; j.ask(v as! String); if s["nowait"] == nil { let ok = await until(s["max"] as? Double ?? 90) { seen("end", since: n) }; say(ok ? "" : "TIMEOUT"); say("SAY  \(text("say"))"); say("SHOW \(text("show"))") }
        case "quiet": let ok = await until(v as! Double) { !j.voice.active && !log.isEmpty && (log.last { $0["t"] as? String == "state" }?["s"] as? String) != "speaking" }; say(ok ? "quiet" : "STILL SPEAKING")
        case "wait": let n = s["all"] == nil ? log.count : 0; let ok = await until(s["max"] as? Double ?? 60) { seen(v as! String, since: n) }; say(ok ? "got \(v)" : "NO \(v)")
        case "wav": j.ears.speak(load(v as! String)); say("[speaking \((v as! NSString).lastPathComponent)]")
        case "talk": j.talk()
        case "stop": j.stop()
        case "fresh": j.fresh()
        case "set": let a = v as! [Any]; j.change(a[0] as! String, a[1], preview: false)
        case "js": say("js \(String(describing: try? await app.bridge.web.evaluateJavaScript(v as! String)))")
        case "answer": let a = v as! String; Task { @MainActor in if await until(60, { log.last { ["approve", "approveGone"].contains($0["t"] as? String ?? "") }?["t"] as? String == "approve" }) { try? await Task.sleep(nanoseconds: 500_000_000); if let id = log.last(where: { $0["t"] as? String == "approve" })?["id"] as? String { say("[card: \(a)]"); j.answer(id, a) } } }
        case "attach": j.attach([URL(fileURLWithPath: v as! String)])
        case "shot": if let i = try? await app.bridge.web.takeSnapshot(configuration: nil), let t = i.tiffRepresentation, let r = NSBitmapImageRep(data: t), let d = r.representation(using: .png, properties: [:]) { try? d.write(to: URL(fileURLWithPath: v as! String)); say("[shot \((v as! NSString).lastPathComponent)]") }
        case "answers": let a = v as! [String]; Task { @MainActor in var done = Set<String>(); for x in a { var c: [String: Any] = [:]; if await until(90, { c = log.last { ["approve", "approveGone"].contains($0["t"] as? String ?? "") } ?? [:]; return c["t"] as? String == "approve" && !done.contains(c["id"] as? String ?? "") }) { let id = c["id"] as! String; done.insert(id); try? await Task.sleep(nanoseconds: 700_000_000); say("[card “\(c["title"] ?? "")” → \(x)]"); j.answer(id, x) } } }
        case "tool": let a = v as! [Any]; let (o, bad) = await j.tools.call(a[0] as! String, a[1] as! [String: Any]); say("TOOL \(a[0]) \(bad ? "FAILED " : "")" + o.map { ($0["text"] as? String) ?? "<image \((($0["data"] as? String) ?? "").count * 3 / 4 / 1024) KB>" }.joined(separator: " | "))
        case "tts": let a = v as! [String], x = j.voice.render(a[0])
            guard !x.isEmpty else { say("[tts failed]"); return }
            let f = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!, b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(x.count))!; b.frameLength = b.frameCapacity; x.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: x.count) }
            if let o = try? AVAudioFile(forWriting: URL(fileURLWithPath: a[1]), settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 24000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16]) { try? o.write(from: b) }; say(String(format: "[tts %.2f s] ", Double(x.count) / 24000) + a[0])
        case "wakes": var hit = 0; let list = v as! [String]; for p in list { let x = load(p), n = log.count; j.ears.speak(x); let ok = await until(Double(x.count) / 16000 + 2.6) { log[min(n, log.count)...].contains { $0["t"] as? String == "state" && $0["s"] as? String == "listening" } }; if ok { hit += 1; _ = await until(3) { log[min(n, log.count)...].contains { $0["t"] as? String == "ask" } } }
                say("\(ok ? "WOKE" : "slept") \((p as NSString).lastPathComponent) → \(log[min(n, log.count)...].last { $0["t"] as? String == "ask" }?["text"] ?? "")"); j.stop(); try? await Task.sleep(nanoseconds: 700_000_000) }; say("WOKE \(hit) of \(list.count)")
        case "own": j.ears.speaking(v as? String)
        case "say": j.voice.say(v as! String)
        case "focus": app.window.makeKeyAndOrderFront(nil); app.window.makeFirstResponder(app.bridge.web); try? await Task.sleep(nanoseconds: 250_000_000)
            say("key=\(app.window.isKeyWindow) kairo active=\(NSApp.isActive) front app=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")")
        case "type": for c in v as! String { for k in [NSEvent.EventType.keyDown, .keyUp] { if let e = NSEvent.keyEvent(with: k, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber, context: nil, characters: String(c), charactersIgnoringModifiers: String(c), isARepeat: false, keyCode: c == "\r" ? 36 : c == "\u{1b}" ? 53 : 0) { NSApp.sendEvent(e) } }; try? await Task.sleep(nanoseconds: 25_000_000) }
        case "cmd": let c = v as! String; if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: [",": 43, ".": 47, "l": 37, "n": 45][c] ?? 0) { NSApp.sendEvent(e) }
        case "hotkey": var e: EventRef?; CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, EventAttributes(kEventAttributeUserEvent), &e); if let e { say("hotkey ready=\(app.hotKeyReady) sent=\(SendEventToEventTarget(e, GetApplicationEventTarget()))") }
        case "crash": if let p = app.bridge.web.value(forKey: "_webProcessIdentifier") as? Int32 { say("[killing web process]"); kill(p, SIGKILL) }
        case "pocket": app.setPocket(v as! Bool)
        case "appear": app.appear(key: v as! Bool)
        case "hide": app.tuck()
        case "size": let a = v as! [Double]; app.window.setFrame(NSRect(x: 60, y: 60, width: a[0], height: a[1]), display: true)
        case "win": let w = app.window!; say("window \(type(of: w)) \(Int(w.frame.width))x\(Int(w.frame.height)) shown=\(w.isVisible) seen=\(w.occlusionState.contains(.visible)) key=\(w.isKeyWindow)")
        case "hit": let w = app.window!, f = w.contentView!.superview!; for x in v as! [Double] { let p = NSPoint(x: x, y: w.frame.height - 26); say("hit x=\(x): \(f.hitTest(p).map { String(describing: type(of: $0)) } ?? "nil")") }
        case "room": Room.open(v as! String); try? await Task.sleep(nanoseconds: 300_000_000)
        case "pretend": let t = v as! String; t.isEmpty ? j.pretendOver() : j.pretend(t, spoken: s["spoken"] != nil)
        case "hear": Task { @MainActor in if await until(40, { (log.last { $0["t"] as? String == "state" }?["s"] as? String) == "listening" }) { try? await Task.sleep(nanoseconds: 300_000_000); say("[answering \((v as! NSString).lastPathComponent)]"); j.ears.speak(load(v as! String)) } }
        case "card": let a = v as! [String], r = await j.approval(.init(key: "confirm", title: a[0], detail: a[1], always: false, en: a[2], hi: a[3])); say("CARD → \(r)")
        case "cardalways": let a = v as! [String], r = await j.approval(.init(key: a[0], title: a[1], detail: "", en: a[1], hi: a[1])); say("CARD → \(r)")
        case "screen": j.tools.shotWindow = try? await j.tools.hands.windowToken(.current); j.tools.shot = ScreenTarget(bounds: NSScreen.screens[0].frame, pid: getpid(), captured: ProcessInfo.processInfo.systemUptime) // as if a screenshot had been taken, so that clicks by position can be tried
        case "heard": say(">>> (spoken) \(v)"); let n = log.count; j.ask(v as! String, spoken: true); _ = await until(s["max"] as? Double ?? 8) { seen("end", since: n) }; say("SAY  \(text("say"))")
        case "panel": await BrainPanel.pictures(v as! String); say("[panel pictures]")
        case "ears": say(j.ears.report)
        case "unplug": j.ears.unplug()
        case "lock": j.pretendLock(v as! Bool)
        case "leave": Room.panel.orderOut(nil)
        case "chat": Room.head.stringValue = v as! String
        case "rename": let a = (v as! String).components(separatedBy: "|"); Room.rename(a[0], a[1])
        case "look": say("ROOM\n" + ((try? await j.tools.hands.look(.current)) ?? "nothing"))
        case "field": say("FIELD \(Room.state)")
        case "tap": app.widget.orb.tap()
        case "menu": say("menu " + (app.widget.orb.options()?.items.map { $0.isSeparatorItem ? "|" : $0.title + ($0.isEnabled ? "" : " (off)") }.joined(separator: ", ") ?? "none"))
        case "tray": app.widget.orb.over(v as! Bool)
        case "write": app.widget.write()
        case "compose": // write in the bubble with real key events of its own window, and only while nobody is typing on this Mac
            guard await until(25, { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 10 }) else { say("someone is typing, skipped"); break }
            let b = app.widget.bubble, n = log.count, front = { NSWorkspace.shared.frontmostApplication?.localizedName ?? "?" }
            func press(_ c: String, _ code: UInt16) { for k in [NSEvent.EventType.keyDown, .keyUp] { if let e = NSEvent.keyEvent(with: k, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: b.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code) { b.sendEvent(e) } } }
            app.widget.write(); try? await Task.sleep(nanoseconds: 150_000_000); say("writing key=\(b.isKeyWindow) kairo active=\(NSApp.isActive) front=\(front())")
            for c in v as! String { press(String(c), 0) }
            press(s["escape"] == nil ? "\r" : "\u{1b}", s["escape"] == nil ? 36 : 53); try? await Task.sleep(nanoseconds: 300_000_000)
            say("after key=\(b.isKeyWindow) front=\(front()) asked=\(log[min(n, log.count)...].last { $0["t"] as? String == "ask" }?["text"] ?? "nothing")")
        case "orb": Pictures.orb(v as! String); say("[orb pictures]")
        case "cost": Pictures.cost()
        case "bubble": await Pictures.bubble(app.widget, v as! String); say("[bubble picture]")
        case "place": let a = v as! [Double]; UserDefaults.standard.set(a, forKey: "widgetSpot"); app.widget.hide(); app.widget.show(); say("orb \(app.widget.orbPane.frame) bubble \(app.widget.bubble.frame)")
        case "widget": let w = app.widget; say("widget on=\(w.isOn) shown=\(w.orbPane.isVisible) seen=\(w.orbPane.occlusionState.contains(.visible)) bubble=\(w.bubble.isVisible) key=\(w.bubble.isKeyWindow) level=\(w.orbPane.level.rawValue) front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?") kairo active=\(NSApp.isActive) hud=\(app.window.isVisible)")
        case "mem": var i = rusage_info_current(); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_CURRENT, $0) } }; say("memory \(i.ri_phys_footprint / 1_048_576) MB, cpu \(Double(i.ri_user_time + i.ri_system_time) / 1e9 * 125 / 3) s")
        default: break } }
    }
    static func load(_ p: String) -> [Float] {
        guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: p)),
              file.length > 0, file.length <= AVAudioFramePosition(UInt32.max),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              let to = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
              let converter = AVAudioConverter(from: file.processingFormat, to: to)
        else { say("cannot read \(p)"); return [] }
        do { try file.read(into: buffer) } catch { say("cannot decode \(p)"); return [] }
        let frames = Double(buffer.frameLength) * 16000 / file.processingFormat.sampleRate + 64
        guard frames.isFinite, frames <= Double(UInt32.max), frames > 0,
              let output = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(frames)) else { return [] }
        let source = SingleUse(buffer)
        let status = converter.convert(to: output, error: nil) { _, state in
            guard let next = source.take() else { state.pointee = .endOfStream; return nil }
            state.pointee = .haveData
            return next
        }
        guard status != .error, let samples = output.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: samples, count: Int(output.frameLength)))
    }
}
#endif
