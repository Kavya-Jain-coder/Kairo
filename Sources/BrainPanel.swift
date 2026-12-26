import AppKit

/// Choosing who does the thinking, and handing over a key. A window of macOS's own, so that a key never passes
/// through the page that shows answers.
@MainActor final class BrainPanel: NSObject {
    private let alert = NSAlert(), pick = NSPopUpButton(), key = NSSecureTextField(), address = NSTextField(), model = NSComboBox(), note = NSTextField(wrappingLabelWithString: ""), find = NSButton(title: "Find models", target: nil, action: nil)
    private var rows: [String: NSView] = [:], was: Service

    /// The choice and, if one was typed, the key for it. nil: cancelled.
    static func ask(current: Service) -> (Service, String?)? { BrainPanel(current).run() }

    private init(_ s: Service) {
        was = s; super.init()
        alert.messageText = "Who should Jarvis think with?"; alert.informativeText = "Your Claude plan, or any AI service you have a key for."
        alert.addButton(withTitle: "Use This"); alert.addButton(withTitle: "Cancel")
        for p in Service.presets { pick.addItem(withTitle: p.name) }
        pick.selectItem(at: Service.presets.firstIndex { $0.id == s.id } ?? 0); pick.target = self; pick.action = #selector(chosen)
        find.target = self; find.action = #selector(look); find.bezelStyle = .rounded; model.completes = true; model.placeholderString = "Press Find models, or type its name"
        address.placeholderString = "https://…/v1"; note.font = .systemFont(ofSize: 11.5); note.textColor = .secondaryLabelColor; note.preferredMaxLayoutWidth = 440
        func row(_ id: String, _ title: String, _ views: [NSView]) -> NSView {
            let l = NSTextField(labelWithString: title); l.alignment = .right; l.widthAnchor.constraint(equalToConstant: 64).isActive = true
            let r = NSStackView(views: [l] + views); r.orientation = .horizontal; r.spacing = 8; rows[id] = r; return r
        }
        let stack = NSStackView(views: [row("pick", "Service", [pick]), row("key", "Key", [key]), row("address", "Address", [address]), row("model", "Model", [model, find]), note])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 9; stack.frame = NSRect(x: 0, y: 0, width: 450, height: 190)
        for v in [pick, key, address] as [NSView] { v.widthAnchor.constraint(equalToConstant: 370).isActive = true }; model.widthAnchor.constraint(equalToConstant: 262).isActive = true
        stack.translatesAutoresizingMaskIntoConstraints = true; alert.accessoryView = stack
        fill(keep: true)
    }

    private var preset: Service.Preset { Service.presets[max(0, pick.indexOfSelectedItem)] }
    private var typedKey: String { key.stringValue.trimmed.isEmpty ? Keys.get(preset.id) : key.stringValue.trimmed }
    private var choice: Service { Service(id: preset.id, wire: preset.wire, base: preset.wire == "cli" ? "" : address.stringValue.trimmed.swap("/+$", "").swap("/(?:chat/completions|messages|models)$", ""), model: preset.wire == "cli" ? "" : model.stringValue.trimmed) }

    private func fill(keep: Bool) {
        let p = preset, mine = keep && p.id == was.id
        rows["key"]?.isHidden = !p.key; rows["address"]?.isHidden = p.wire == "cli"; rows["model"]?.isHidden = p.wire == "cli"
        address.stringValue = mine && !was.base.isEmpty ? was.base : p.base; address.isEditable = p.id == "custom" || p.id == "ollama"; address.isBezeled = address.isEditable; address.drawsBackground = address.isEditable
        key.stringValue = ""; key.placeholderString = Keys.get(p.id).isEmpty ? "Paste your key" : "A key is saved. Leave empty to keep it"
        model.removeAllItems(); model.stringValue = mine ? was.model : ""
        say(p.wire == "cli" ? "Uses whoever is signed in to Claude Code on this Mac. There is nothing to enter."
            : p.id == "ollama" ? "Models that run on this Mac itself. Nothing is sent anywhere, and small models follow commands less reliably."
            : (p.keys.isEmpty ? "" : "Keys: \(p.keys). ") + "The key stays on this Mac, in a file only your account can read. What you ask, and what Jarvis reads to answer, goes to this service and is charged to that key." + (p.id == "anthropic" ? " Claude Opus 5.6 needs an account that keeps data for 30 days." : ""), bad: false)
    }
    private func say(_ s: String, bad: Bool) { note.stringValue = s; note.textColor = bad ? .systemOrange : .secondaryLabelColor }
    @objc private func chosen() { fill(keep: true) }
    @objc private func look() {
        let s = choice, k = typedKey; guard URL(string: s.base)?.host != nil else { return say("Enter the address of the service first.", bad: true) }
        if preset.key, k.isEmpty { return say("Paste your key first.", bad: true) }
        find.isEnabled = false; say("Asking the service…", bad: false)
        Task { @MainActor in
            defer { find.isEnabled = true }
            do {
                let list = try await s.models(key: k); guard !list.isEmpty else { return say("The service listed no models.", bad: true) }
                let typed = model.stringValue; model.removeAllItems(); model.addItems(withObjectValues: list)
                model.stringValue = list.contains(typed) ? typed : s.wire == "anthropic" ? (list.first { $0 == Brain.model } ?? list[0]) : list[0]
                say("\(list.count) models. Choose one that can use tools (most recent large ones can)." + (s.wire == "anthropic" ? " Claude Opus 5.6 needs an account that keeps data for 30 days." : ""), bad: false)
            } catch let f as Remote.Failure { say(f.text, bad: true) } catch { say(preset.id == "ollama" ? "Nothing answers at that address. Is Ollama running?" : "Could not reach the service: \(error.localizedDescription)", bad: true) }
        }
    }
    #if PROBE
    /// A picture of the fields for each of a few choices, to look at how they are laid out. Shown almost invisibly for a moment, because a window that is not on screen does not draw.
    static func pictures(_ dir: String) async {
        for id in ["claude-code", "openai", "ollama", "custom"] {
            let p = BrainPanel(Service()); p.pick.selectItem(at: Service.presets.firstIndex { $0.id == id } ?? 0); p.fill(keep: true); if id == "openai" { p.model.addItems(withObjectValues: ["model-a", "model-b"]); p.model.stringValue = "model-a" }
            guard let v = p.alert.accessoryView else { continue }; let w = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 490, height: 230), styleMask: .borderless, backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: .aqua); w.backgroundColor = .windowBackgroundColor; w.alphaValue = 0.02; w.ignoresMouseEvents = true; v.frame = NSRect(x: 20, y: 20, width: 450, height: 190); w.contentView?.addSubview(v); w.orderFrontRegardless()
            v.layoutSubtreeIfNeeded(); try? await Task.sleep(nanoseconds: 250_000_000); guard let c = w.contentView, let rep = c.bitmapImageRepForCachingDisplay(in: c.bounds) else { continue }
            c.cacheDisplay(in: c.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/panel-\(id).png")); w.orderOut(nil)
        }
    }
    #endif
    private func run() -> (Service, String?)? {
        NSApp.activate(ignoringOtherApps: true)
        while true {
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            let s = choice, typed = key.stringValue.trimmed
            if s.wire == "cli" { return (Service(), nil) }
            if URL(string: s.base)?.host == nil { say("Enter the address of the service: it starts with https:// and usually ends in /v1.", bad: true); continue }
            if preset.key, typedKey.isEmpty { say("Paste your key first.", bad: true); continue }
            if s.model.isEmpty { say("Choose a model: press Find models, or type its name.", bad: true); continue }
            return (s, typed.isEmpty ? nil : typed)
        }
    }
}
