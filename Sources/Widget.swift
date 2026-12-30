import AppKit

/* The floating icon. It stays above every app, full-screen ones included, and never takes the keyboard away
   from the app underneath unless the person asks to type to it. The orb says what Kairo is doing, the bubble says the rest. */

enum Tint {
    static let ice = NSColor(red: 0.886, green: 0.953, blue: 0.992, alpha: 1), beam = NSColor(red: 0.561, green: 0.831, blue: 1, alpha: 1), amber = NSColor(red: 1, green: 0.718, blue: 0.396, alpha: 1), alert = NSColor(red: 1, green: 0.49, blue: 0.408, alpha: 1)
    static let mid = NSColor(red: 0.729, green: 0.847, blue: 0.922, alpha: 0.82), void = NSColor(red: 0.012, green: 0.027, blue: 0.043, alpha: 1)
}

/// The core in miniature: the same four shapes as the full interface, with a few hundred particles.
final class Orb: NSView {
    static let side: CGFloat = 76
    private struct Mode { let w: [Double], warm, hot, spin, turn: Double; var red = 0.0 }
    private static let modes: [String: Mode] = [ // sphere, iris, disk, globe
        "idle": Mode(w: [1, 0, 0, 0], warm: 0, hot: 0.85, spin: 0.16, turn: 0.1), "listening": Mode(w: [0, 1, 0, 0], warm: 1, hot: 1, spin: 0.1, turn: 0.3), "thinking": Mode(w: [0, 0, 1, 0], warm: 0, hot: 1.05, spin: 0.3, turn: 1.6),
        "working": Mode(w: [0, 0, 0, 1], warm: 0, hot: 1.05, spin: 0.3, turn: 1), "speaking": Mode(w: [1, 0, 0, 0], warm: 0, hot: 1.1, spin: 0.3, turn: 0.35), "waiting": Mode(w: [0, 1, 0, 0], warm: 1, hot: 0.9, spin: 0.1, turn: 0.1), "error": Mode(w: [1, 0, 0, 0], warm: 0, hot: 0.8, spin: 0.05, turn: 0.05, red: 1)]
    private static let count = 300
    private let seeds: [SIMD4<Double>] = (0..<Orb.count).map { i in func h(_ k: Double) -> Double { let x = sin(Double(i) * 12.9898 + k * 78.233) * 43758.5453; return x - floor(x) }; return SIMD4(h(1), h(2), h(3), h(4)) }
    private var w = [1.0, 0, 0, 0], warm = 0.0, red = 0.0, hot = 0.85, spin = 0.0, turn = 0.0, size = 0.7, level = 0.0, bands = [Double](repeating: 0, count: 32), beat = 0.0
    private var goal = 0.0, goals = [Double](repeating: 0, count: 32), last = CACurrentMediaTime(), clock: Timer?, calmAt = CACurrentMediaTime(), pace = 0.0
    var mode = "idle" { didSet { if mode != oldValue { calmAt = CACurrentMediaTime() + 1.6; run() } } }
    var hover = false { didSet { calmAt = CACurrentMediaTime() + 0.8; run() } }
    var tap: () -> Void = {}, moved: (_ done: Bool) -> Void = { _ in }, over: (Bool) -> Void = { _ in }, options: () -> NSMenu? = { nil }

    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Kairo"); setAccessibilityHelp("Talk to Kairo")
    }
    required init?(coder: NSCoder) { nil }
    override var isOpaque: Bool { false }
    func sound(_ l: Double, _ b: [Double]) { goal = l; if b.count == 32 { goals = b } }

    // MARK: Time: 30 frames a second while something happens, 8 while settling, then still, none when nobody can see it

    var lowPower = false { didSet { if lowPower != oldValue { run() } } }
    var awake = false { didSet { if awake != oldValue { run() } } }
    private func run() {
        let calm = mode == "idle" && !hover && CACurrentMediaTime() > calmAt
        let want = Performance.orbFPS(visible: awake, calm: calm,
                                      reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                                      lowPower: lowPower, calmSeconds: CACurrentMediaTime() - calmAt)
        guard want != pace else { return }; pace = want; clock?.invalidate(); clock = nil; last = CACurrentMediaTime(); needsDisplay = true; guard want > 0 else { return }
        let t = Timer(timeInterval: 1 / want, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }; t.tolerance = 0.2 / want; RunLoop.main.add(t, forMode: .common); clock = t
    }
    private func step() { advance(min(0.2, CACurrentMediaTime() - last)); last = CACurrentMediaTime(); needsDisplay = true; run() }
    func advance(_ dt: Double) {
        let m = Self.modes[mode] ?? Self.modes["idle"]!; func ease(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * (1 - exp(-k * dt)) }
        for i in 0..<4 { w[i] = ease(w[i], m.w[i], 5) }; warm = ease(warm, m.warm, 6); red = ease(red, m.red, 6); hot = ease(hot, m.hot, 4); level = ease(level, goal, goal > level ? 22 : 9)
        for i in 0..<32 { bands[i] = ease(bands[i], goals[i], goals[i] > bands[i] ? 26 : 11) }
        size = ease(size, mode == "idle" && !hover ? 0.7 : 1, 9); spin += dt * m.spin; turn += dt * m.turn; beat += dt
    }

    // MARK: Drawing

    private static func color(_ h: Double, _ warm: Double, _ red: Double) -> SIMD3<Double> {
        func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> SIMD3<Double> { a + (b - a) * t }
        func ss(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        let ice = mix([0.16, 0.48, 0.95], mix([0.42, 0.81, 1], [0.84, 0.965, 1], ss(0.55, 1, h)), ss(0, 0.62, h)), amb = mix([0.90, 0.34, 0.07], mix([1, 0.62, 0.22], [1, 0.87, 0.6], ss(0.55, 1, h)), ss(0, 0.62, h)), al = mix([0.7, 0.1, 0.08], [1, 0.5, 0.4], h)
        return mix(mix(ice, amb, warm), al, red)
    }
    override func draw(_ r: NSRect) { if let c = NSGraphicsContext.current?.cgContext { paint(c) } }
    private var plate: CGImage? // the still parts, kept while it rests, so that resting costs next to nothing
    func paint(_ c: CGContext) {
        let rests = mode == "idle" && !hover && size < 0.701 && level < 0.004 && w[0] > 0.997 && red < 0.01 && warm < 0.01 && bands.allSatisfy { $0 < 0.01 }
        if !rests { plate = nil } else if plate == nil, let b = CGContext(data: nil, width: Int(Self.side * 2), height: Int(Self.side * 2), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) { b.scaleBy(x: 2, y: 2); paint(b, still: true, dots: false); plate = b.makeImage() }
        if let plate { c.draw(plate, in: bounds); paint(c, still: false, dots: true) } else { paint(c, still: true, dots: true) }
    }
    private func paint(_ c: CGContext, still: Bool, dots: Bool) {
        let mid = CGPoint(x: bounds.midX, y: bounds.midY), rim = CGFloat(size) * (Self.side / 2 - 5), R = rim * 0.70, live = Self.color(0.62, warm, red), sp = CGColorSpaceCreateDeviceRGB()
        func rgb(_ v: SIMD3<Double>, _ a: Double) -> CGColor { CGColor(srgbRed: v.x, green: v.y, blue: v.z, alpha: a) }
        func disc(_ r: CGFloat) -> CGRect { CGRect(x: mid.x - r, y: mid.y - r, width: r * 2, height: r * 2) }
        // glass: near-black, so it holds up on a white page and a dark one alike
        c.saveGState(); defer { if still { edge(c, mid, rim, live) } }; if still { c.saveGState(); c.setShadow(offset: .zero, blur: 5 + 5 * CGFloat(level), color: rgb(mode == "idle" ? [0, 0, 0] : live, mode == "idle" ? 0.42 : 0.55 + 0.35 * level)); c.setFillColor(CGColor(srgbRed: 0.016, green: 0.035, blue: 0.055, alpha: 0.96)); c.fillEllipse(in: disc(rim)); c.restoreGState(); c.addEllipse(in: disc(rim)); c.clip() }; defer { c.restoreGState() }
        if still, let g = CGGradient(colorsSpace: sp, colors: [rgb(live, 0.34 + 0.3 * level), rgb(live, 0.09), rgb(live, 0)] as CFArray, locations: [0, 0.5, 1]) { c.drawRadialGradient(g, startCenter: mid, startRadius: 0, endCenter: mid, endRadius: rim, options: []) }
        c.setBlendMode(.plusLighter)
        let heart = (0.20 + 0.10 * level + 0.07 * w[2]) * (1 - 0.75 * w[1] - 0.6 * w[3])
        if still, heart > 0.02, let g = CGGradient(colorsSpace: sp, colors: [rgb([0.95, 0.99, 1], 0.95), rgb(live, 0.5), rgb(live, 0)] as CFArray, locations: [0, 0.35, 1]) { c.drawRadialGradient(g, startCenter: mid, startRadius: 0, endCenter: mid, endRadius: R * CGFloat(heart) * 2.4, options: []) }
        guard dots else { return }; let T = beat, n = Double(Self.count), cs = cos(spin), sn = sin(spin), only = w.firstIndex { $0 > 0.997 }
        for (i, s) in seeds.enumerated() {
            let id = Double(i), y = 1 - 2 * (id + 0.5) / n, rr = sqrt(max(0, 1 - y * y)), a = 2.39996323 * id
            var x = SIMD3<Double>(0, 0, 0), h = 0.0, al = 0.0
            var k = SIMD4<Double>(0, 0, 0, 0); if let only { k[only] = 1 } else { for j in 0..<4 { k[j] = pow(w[j] + 1e-4, 0.65 + 2.05 * s.z) } }; let sum = k.sum()
            if w[0] > 0.004 { // sphere
                let dx = rr * cos(a), dz = rr * sin(a), wave = sin(dx * 2.1 + T * 0.7) * sin(y * 2.7 - T * 0.5) , v = bands[min(31, Int(abs(y) * 22))], q = 0.92 + wave * 0.07 + v * 0.30 * (0.6 + 0.4 * s.x)
                let point = SIMD3<Double>(dx * cs - dz * sn, y, dx * sn + dz * cs)
                let weight: Double = k[0] / sum
                x += (point * q) * weight
                h += (0.42 + wave * 0.25 + v * 0.8) * weight
                al += weight
            }
            if w[1] > 0.004 { // iris
                let inflow = s.w > 0.82, f = (s.z - T * 0.26) - floor(s.z - T * 0.26), kk = abs((s.x + 0.25).truncatingRemainder(dividingBy: 1) * 2 - 1), v = bands[Int(kk * 31)], e = s.y - 0.5, q = inflow ? 0.10 + 1.05 * f : 0.90 + e * e * e * 0.9 + v * 0.42 * s.y * s.y, th = s.x * 2 * .pi + (inflow ? (1 - f) * 0.9 : 0)
                let point = SIMD3<Double>(cos(th) * q, sin(th) * q, (s.z - 0.5) * 0.1)
                x += point * (k[1] / sum)
                h += (inflow ? 0.36 + 0.5 * (1 - f) : 0.45 + v * 0.8 + s.y * 0.2) * k[1] / sum; al += (inflow ? min(1, (1 - f) * 4) * min(1, f * 3.3) * (0.3 + level * 1.4) : 1) * k[1] / sum
            }
            if w[2] > 0.004 { // disk
                let f = (s.x - T * 0.11) - floor(s.x - T * 0.11), q = 0.16 + 0.98 * f, z = s.z - 0.5, arm = floor(s.y * 3) * 2.0944 + z * abs(z) * 4.6 * (1.25 - q * 0.7), th = arm + 2.5 * log(q) - T * 2.3, px = cos(th) * q, pz = sin(th) * q, py = (s.w - 0.5) * 0.1
                let ty: Double = py * 0.52 + pz * 0.85
                let tz: Double = -py * 0.85 + pz * 0.52
                let point = SIMD3<Double>(px * 0.975 - ty * 0.22, px * 0.22 + ty * 0.975, tz)
                let weight: Double = k[2] / sum
                x += point * weight
                h += (1.05 - q * 0.7) * weight
                al += min(1, f * 12) * min(1, (1 - f) * 3.5) * weight
            }
            if w[3] > 0.004 { // globe
                var lat = 0.0, lon = 0.0; if s.y < 0.42 { lat = ((floor(s.x * 7) + 0.5) / 7 - 0.5) * .pi; lon = s.z * 2 * .pi } else { lon = floor(s.x * 12) / 12 * 2 * .pi; lat = asin(s.z * 2 - 1) }
                lon += T * 0.8; var p = SIMD3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon)) * 0.94; let sweep = exp(-pow((p.y - 0.95 * sin(T * 2.1)) * 5, 2)); p = SIMD3(p.x * 0.917 - p.y * 0.398, p.x * 0.398 + p.y * 0.917, p.z)
                x += p * (k[3] / sum); h += (0.38 + sweep * 0.75) * k[3] / sum; al += 0.95 * k[3] / sum
            }
            let q = 3.5 / (3.5 - x.z), dep = min(1, max(0, (x.z + 1.05) / 2.1)), face = (0.16 + 0.84 * dep * dep) * (1 - w[1]) + 0.9 * w[1], g = CGFloat((0.36 + 0.62 * s.y * s.y) * q * (1 + level * 0.3)) * (0.55 + 0.45 * CGFloat(size)), v = Self.color(min(1, max(0, h * hot + dep * 0.16)), warm, red)
            c.setFillColor(red: v.x, green: v.y, blue: v.z, alpha: min(1, al * face)); let at = CGRect(x: mid.x + CGFloat(x.x * q) * R - g, y: mid.y + CGFloat(x.y * q) * R - g, width: g * 2, height: g * 2); if g < 0.5 { c.fill(at) } else { c.fillEllipse(in: at) }
        }
    }
    private func edge(_ c: CGContext, _ mid: CGPoint, _ rim: CGFloat, _ live: SIMD3<Double>) {
        func rgb(_ v: SIMD3<Double>, _ a: Double) -> CGColor { CGColor(srgbRed: v.x, green: v.y, blue: v.z, alpha: a) }
        // rim: a hairline, brighter when it is someone's turn; it turns while working and pulses when it needs an answer
        let pulse = mode == "waiting" ? 0.55 + 0.45 * sin(beat * 4) : mode == "idle" ? 0.34 : 0.62 + 0.38 * level
        c.setStrokeColor(rgb(live, pulse)); c.setLineWidth(mode == "idle" ? 0.9 : 1.3); c.strokeEllipse(in: CGRect(x: mid.x - rim + 0.6, y: mid.y - rim + 0.6, width: (rim - 0.6) * 2, height: (rim - 0.6) * 2))
        let busy = w[2] + w[3]; if busy > 0.03 { c.setStrokeColor(rgb([0.88, 0.97, 1], 0.95 * busy)); c.setLineWidth(1.9); c.setLineCap(.round); for o in [0.0, .pi] { c.addArc(center: mid, radius: rim - 0.8, startAngle: turn * 1.7 + o, endAngle: turn * 1.7 + o + 0.75, clockwise: false); c.strokePath() } }
    }

    // MARK: Pointer

    private var from = NSPoint.zero, origin = NSPoint.zero, dragging = false
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { let q = convert(p, from: superview); return hypot(q.x - bounds.midX, q.y - bounds.midY) < Self.side / 2 - 3 ? self : nil }
    override func mouseEntered(with e: NSEvent) { hover = true; over(true) }
    override func mouseExited(with e: NSEvent) { hover = false; over(false) }
    override func mouseDown(with e: NSEvent) { from = NSEvent.mouseLocation; origin = window?.frame.origin ?? .zero; dragging = false }
    override func mouseDragged(with e: NSEvent) {
        let p = NSEvent.mouseLocation, d = NSPoint(x: p.x - from.x, y: p.y - from.y); if !dragging, hypot(d.x, d.y) < 4 { return }
        dragging = true; window?.setFrameOrigin(NSPoint(x: origin.x + d.x, y: origin.y + d.y)); moved(false)
    }
    override func mouseUp(with e: NSEvent) { if dragging { dragging = false; moved(true) } else { tap() } }
    override func rightMouseDown(with e: NSEvent) { if let m = options() { NSMenu.popUpContextMenu(m, with: e, for: self) } }
    override func accessibilityPerformPress() -> Bool { tap(); return true }
}

/// A small button that reads well on dark glass.
final class Chip: NSButton {
    var strong = false, run: () -> Void = {}, shown = CACurrentMediaTime(), guarded = false
    convenience init(_ t: String, strong: Bool = false, guarded: Bool = false, _ f: @escaping () -> Void) {
        self.init(frame: .zero); title = t; self.strong = strong; self.guarded = guarded; run = f; target = self; action = #selector(go); isBordered = false; wantsLayer = true; setButtonType(.momentaryChange); focusRingType = .exterior
        attributedTitle = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: strong ? .semibold : .medium), .foregroundColor: strong ? Tint.void : Tint.ice])
    }
    @objc private func go() { if guarded, CACurrentMediaTime() - shown < 0.45 { return }; run() } // a click meant for something else must not answer a card
    override var intrinsicContentSize: NSSize { NSSize(width: ceil(attributedTitle.size().width) + 22, height: 27) }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func draw(_ r: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8), down = isHighlighted
        (strong ? Tint.amber.withAlphaComponent(down ? 0.8 : 1) : Tint.beam.withAlphaComponent(down ? 0.26 : 0.11)).setFill(); p.fill(); if !strong { Tint.beam.withAlphaComponent(0.26).setStroke(); p.lineWidth = 1; p.stroke() }
        let s = attributedTitle.size(); attributedTitle.draw(at: NSPoint(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2))
    }
}

final class Pane: NSPanel {
    var typing = false
    override var canBecomeKey: Bool { typing }
    override var canBecomeMain: Bool { false }
    convenience init(_ size: NSSize) {
        self.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; level = .statusBar; isFloatingPanel = true; hidesOnDeactivate = false; isReleasedWhenClosed = false; animationBehavior = .none; becomesKeyOnlyIfNeeded = true; isMovable = false
        level = .statusBar; collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]; appearance = NSAppearance(named: .darkAqua); title = "Kairo"
    }
}

@MainActor final class Widget: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    enum Act { case talk, stop, open, ask(String), answer(String, String), permit(String), hide }
    var act: (Act) -> Void = { _ in }, options: () -> NSMenu? = { nil }

    let orbPane = Pane(NSSize(width: Orb.side, height: Orb.side)), bubble = Pane(NSSize(width: 300, height: 80)), orb = Orb(frame: NSRect(x: 0, y: 0, width: Orb.side, height: Orb.side))
    private let glass = NSVisualEffectView(), shade = NSView(), stack = NSStackView(), tag = NSTextField(labelWithString: ""), body = NSTextField(wrappingLabelWithString: ""), note = NSTextField(wrappingLabelWithString: ""), row = NSStackView(), entry = NSTextField()
    private(set) var isOn = false
    /// The full interface is on screen and shows everything itself.
    var covered = false { didSet { if covered != oldValue { covered ? fold() : refresh() } } }

    private var followUp = false, reviewingDesk = false
    private var state = "idle", running: [String: (String, String)] = [:], card: (id: String, title: String, detail: String, manual: Bool)?, failing = false, aloud = false
    private var said = "", asked = "", hearing = "", more = false, words: [String] = [], lit = 0, timed: [(Double, Int)] = [], glow: Timer?, voiceOn = true
    private var up = false, inside = false, tray = false, writing = false, leaving: DispatchWorkItem?, coming: DispatchWorkItem?, mic = true, hands = true, wake = true, queued = false

    override init() {
        super.init()
        orbPane.contentView = orb; orbPane.delegate = self; orbPane.ignoresMouseEvents = false
        orb.tap = { [weak self] in self?.tapped() }; orb.moved = { [weak self] d in self?.place(); if d { self?.keepSpot() } }; orb.options = { [weak self] in self?.options() }; orb.over = { [weak self] o in self?.pointer(o) }
        let v = Hover(frame: bubble.contentLayoutRect); v.over = { [weak self] o in self?.pointer(o) }; bubble.contentView = v; bubble.hasShadow = true
        glass.material = .hudWindow; glass.blendingMode = .behindWindow; glass.state = .active; glass.maskImage = Self.round(17); glass.frame = v.bounds; glass.autoresizingMask = [.width, .height]; v.addSubview(glass)
        shade.wantsLayer = true; shade.layer?.backgroundColor = Tint.void.withAlphaComponent(0.80).cgColor; shade.layer?.cornerRadius = 17; shade.layer?.cornerCurve = .continuous; shade.layer?.borderWidth = 1; shade.layer?.borderColor = Tint.beam.withAlphaComponent(0.20).cgColor; shade.frame = v.bounds; shade.autoresizingMask = [.width, .height]; v.addSubview(shade)
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 6; stack.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 13, right: 16); stack.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: v.leadingAnchor), stack.topAnchor.constraint(equalTo: v.topAnchor)])
        body.isSelectable = false; body.maximumNumberOfLines = 9; body.lineBreakMode = .byWordWrapping; body.cell?.truncatesLastVisibleLine = true; note.isSelectable = false; note.maximumNumberOfLines = 8; note.cell?.truncatesLastVisibleLine = true; row.spacing = 7; row.orientation = .horizontal
        entry.isBordered = false; entry.drawsBackground = false; entry.focusRingType = .none; entry.font = .systemFont(ofSize: 15); entry.textColor = Tint.ice; entry.delegate = self; entry.widthAnchor.constraint(equalToConstant: 268).isActive = true; entry.cell?.isScrollable = true; entry.cell?.usesSingleLineMode = true
        entry.placeholderAttributedString = NSAttributedString(string: "Type a command", attributes: [.foregroundColor: Tint.mid.withAlphaComponent(0.55), .font: NSFont.systemFont(ofSize: 15)]); entry.setAccessibilityLabel("Command for Kairo")
        for x in [tag, body, note, entry, row] { stack.addArrangedSubview(x) }
        stack.setCustomSpacing(10, after: note); stack.setCustomSpacing(10, after: body)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.toSpot() } }
        #if PROBE
        if AppDelegate.ghost { for p in [orbPane, bubble] { p.alphaValue = 0.02; p.ignoresMouseEvents = true; p.hasShadow = false } }
        #endif
    }
    private static func round(_ r: CGFloat) -> NSImage {
        let i = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { b in NSColor.black.setFill(); NSBezierPath(roundedRect: b, xRadius: r, yRadius: r).fill(); return true }; i.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r); i.resizingMode = .stretch; return i
    }

    // MARK: Where it sits (kept as a share of the screen, so it survives a change of display)

    private var screen: NSScreen { orbPane.screen ?? NSScreen.main ?? NSScreen.screens[0] }
    private func toSpot() {
        let s = UserDefaults.standard.array(forKey: "widgetSpot") as? [Double] ?? [1, 0.2], v = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame, r = NSSize(width: v.width - Orb.side, height: v.height - Orb.side)
        orbPane.setFrameOrigin(NSPoint(x: v.minX + r.width * min(1, max(0, s[0])), y: v.minY + r.height * min(1, max(0, s.count > 1 ? s[1] : 0.2)))); place()
    }
    private func keepSpot() {
        let v = screen.visibleFrame, r = NSSize(width: v.width - Orb.side, height: v.height - Orb.side), f = orbPane.frame, x = min(1, max(0, (f.minX - v.minX) / r.width)), y = min(1, max(0, (f.minY - v.minY) / r.height))
        UserDefaults.standard.set([Double(x), Double(y)], forKey: "widgetSpot"); orbPane.setFrameOrigin(NSPoint(x: v.minX + r.width * x, y: v.minY + r.height * y)); place()
    }
    /// The bubble opens towards the middle of the screen and stays inside it.
    private func place() {
        let z = NSSize(width: ceil(stack.arrangedSubviews.filter { !$0.isHidden }.map(\.fittingSize.width).max() ?? 0) + 32, height: ceil(stack.fittingSize.height)), o = orbPane.frame, v = screen.visibleFrame.insetBy(dx: 8, dy: 8), left = o.midX > v.midX, x = left ? o.minX + 2 - z.width : o.maxX - 2
        bubble.setFrame(NSRect(x: min(max(v.minX, x), v.maxX - z.width), y: min(max(v.minY, o.midY - z.height / 2), v.maxY - z.height), width: z.width, height: z.height), display: true); bubble.invalidateShadow()
    }

    func show() {
        guard !isOn else { return }; isOn = true; toSpot()
        #if PROBE
        if AppDelegate.back { return }
        #endif
        orbPane.orderFrontRegardless(); orb.awake = true
    }
    func hide() { isOn = false; fold(); orb.awake = false; orbPane.orderOut(nil) }
    func windowDidChangeOcclusionState(_ n: Notification) { orb.awake = isOn && orbPane.occlusionState.contains(.visible) }

    private func unfold() {
        leaving?.cancel(); guard isOn, !covered else { return }; layout()
        #if PROBE
        if AppDelegate.back { up = true; return }
        #endif
        if !up { up = true; let a: CGFloat = bubble.alphaValue < 0.1 && bubble.ignoresMouseEvents ? 0.02 : 1; bubble.alphaValue = 0; bubble.orderFrontRegardless(); NSAnimationContext.runAnimationGroup { $0.duration = 0.16; bubble.animator().alphaValue = a } }
    }
    private func fold() {
        leaving?.cancel(); coming?.cancel(); tray = false; if writing { endWriting() }; guard up else { return }; up = false
        #if PROBE
        if AppDelegate.back { return }; if AppDelegate.ghost { return bubble.orderOut(nil) }
        #endif
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.22; bubble.animator().alphaValue = 0 }) { [weak self] in MainActor.assumeIsolated { if self?.up == false { self?.bubble.orderOut(nil) } } }
    }
    /// Leave once there has been time to read it, but not under the pointer or in the middle of something.
    private func leave(after s: Double) {
        leaving?.cancel(); let w = DispatchWorkItem { [weak self] in guard let self else { return }; if self.inside || self.writing || self.card != nil || self.state != "idle" { return self.leave(after: 1.5) }; self.fold() }
        leaving = w; DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
    }
    private func pointer(_ on: Bool) {
        inside = on; coming?.cancel(); guard on else { if up, state == "idle", card == nil { leave(after: 0.9) }; return }
        guard state == "idle", card == nil else { return }; if up { return refresh() }
        let w = DispatchWorkItem { [weak self] in guard let self, self.inside, self.state == "idle", !self.up else { return }; self.tray = true; self.refresh() }; coming = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }
    private func tapped() { if reviewingDesk { act(.open); return }; if writing { endWriting() }; tray = false; if card != nil || state == "idle" || state == "listening" { act(.talk) } else { act(.stop) } }

    // MARK: What Kairo reports

    func on(_ e: [String: Any]) {
        func s(_ k: String) -> String { e[k] as? String ?? "" }
        switch s("t") {
        case "level": orb.sound(e["l"] as? Double ?? 0, e["b"] as? [Double] ?? []); return
        case "state":
            state = s("s")
            followUp = state == "listening" && e["follow"] as? Bool == true
            if state == "listening" { hearing = ""; tray = false; failing = false }; if state == "idle", said.isEmpty, hearing.isEmpty, asked.isEmpty, !failing, card == nil, !tray { fold() }
        case "partial": hearing = s("text")
        case "ask": aloud = false; asked = s("text"); hearing = ""; said = ""; words = []; lit = 0; timed = []; more = false; running = [:]; failing = false; tray = false
        case "tool": if e["done"] as? Bool == true { running[s("id")] = nil } else { running[s("id")] = (s("label"), s("detail")) }
        case "say": said += s("d"); words = said.split(whereSeparator: { $0.isWhitespace }).map(String.init); if !voiceOn { lit = words.count }
        case "show": if !s("d").trimmed.isEmpty { more = true }
        case "spoken": aloud = true; speak(s("text"), e["dur"] as? Double ?? 1)
        case "quiet": lit = words.count; timed = []
        case "end": running = [:]; if e["stopped"] as? Bool == true { lit = words.count }; asked = ""; if said.trimmed.isEmpty, !more, !failing { said = ""; if state != "listening" { fold() }; return }
        case "line": aloud = false; tray = false; failing = false; said = s("text"); words = said.split(whereSeparator: { $0.isWhitespace }).map(String.init); lit = e["speaking"] as? Bool == true ? 0 : words.count; asked = ""; hearing = ""; more = false
        case "notice": guard e["caption"] as? Bool == true || e["bad"] as? Bool == true || state == "idle" else { return }; aloud = false; tray = false; said = s("text"); words = said.split(whereSeparator: { $0.isWhitespace }).map(String.init); lit = words.count; failing = e["bad"] as? Bool ?? false; asked = ""
        case "deskReview": reviewingDesk = true; tray = false
        case "deskGone": reviewingDesk = false
        case "approve": card = (s("id"), s("title"), s("detail"), e["manual"] as? Bool ?? false); tray = false
        case "approveGone": if card?.id == s("id") { card = nil }
        case "settings": settings(e["settings"] as? [String: Any] ?? [:]); if !tray { return }
        case "init": settings(e["settings"] as? [String: Any] ?? [:]); var g = s("greet"); guard !g.isEmpty else { return }
            if isOn, !covered, !UserDefaults.standard.bool(forKey: "metIcon") { UserDefaults.standard.set(true, forKey: "metIcon"); g = "Drag me anywhere. Click to talk or open the Kairo window to type." }
            aloud = false; said = g; words = g.split(separator: " ").map(String.init); lit = e["speaking"] as? Bool == true ? 0 : words.count
        case "cleared": said = ""; words = []; asked = ""; hearing = ""; more = false; card = nil; failing = false; return fold()
        default: return
        }
        refresh()
    }
    private func settings(_ s: [String: Any]) { voiceOn = s["voiceOn"] as? Bool ?? true; mic = s["mic"] as? Bool ?? true; hands = s["hands"] as? Bool ?? true; wake = s["wake"] as? Bool ?? true }

    private func refresh() {
        orb.mode = (reviewingDesk || card != nil) && state != "listening" ? "waiting" : failing && ["idle", "speaking"].contains(state) ? "error" : state == "thinking" && !running.isEmpty ? "working" : state
        guard isOn, !covered else { return }
        if card != nil || tray || writing || state != "idle" || !said.isEmpty { unfold() } else { fold() }
        if state == "idle", card == nil, !writing { leave(after: tray ? 3 : aloud && !failing ? 4 : min(14, 3 + Double(words.count) * 0.32)) }
    }

    // MARK: The bubble

    private func line(_ s: String, _ size: CGFloat, _ c: NSColor, _ w: NSFont.Weight = .regular) -> NSAttributedString {
        let p = NSMutableParagraphStyle(); p.lineHeightMultiple = 1.12; p.lineBreakMode = .byWordWrapping; return NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: w), .foregroundColor: c, .paragraphStyle: p])
    }
    /// Words light up as they are spoken, as they do in the full interface.
    private var caption: NSAttributedString {
        let list = words.count > 70 ? Array(words[max(0, min(words.count - 70, lit - 45))...]) : words, from = words.count - list.count, o = NSMutableAttributedString()
        for (i, w) in list.enumerated() { o.append(line((i > 0 ? " " : "") + w, 15, failing ? Tint.alert : Tint.ice.withAlphaComponent(i + from < lit ? 1 : 0.42))) }; return o
    }
    private func speak(_ t: String, _ d: Double) {
        let ws = t.split(whereSeparator: { $0.isWhitespace }), cost = ws.map { Double($0.count + 2 + (".!?…।".contains($0.last!) ? 5 : ",;:".contains($0.last!) ? 3 : 0)) }, sum = max(1, cost.reduce(0, +)), now = CACurrentMediaTime(); var at = 0.0, n = max(lit, timed.last?.1 ?? 0)
        for c in cost { n += 1; timed.append((now + d * at / sum, n)); at += c }
        if glow == nil { let g = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.light() } }; RunLoop.main.add(g, forMode: .common); glow = g }
    }
    private func light() {
        let now = CACurrentMediaTime(), was = lit; while let f = timed.first, f.0 <= now { lit = f.1; timed.removeFirst() }
        if timed.isEmpty { glow?.invalidate(); glow = nil }; if lit != was, up, card == nil, !reviewingDesk, !tray { body.attributedStringValue = caption }
    }

    private func layout() { if queued { return }; queued = true; DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.queued = false; self?.fill() } } }
    func fill() {
        var top = "", tint = Tint.beam, text = NSAttributedString(), under = NSAttributedString(), chips: [Chip] = []
        if writing { top = "Command" }
        else if reviewingDesk {
            top = "Workspace review"
            tint = Tint.amber
            text = line("Check the list in Kairo before continuing.", 15, Tint.ice)
            chips = [Chip("Review", strong: true) { [weak self] in self?.act(.open) },
                     Chip("Cancel") { [weak self] in if self?.reviewingDesk == true { self?.act(.stop) } }]
        } else if let c = card {
            top = state == "listening" ? "Say yes or no" : "Needs your OK"; tint = Tint.amber; text = line(c.title, 15, Tint.ice, .semibold); if !c.detail.isEmpty { under = line(c.detail, 13, Tint.mid) }
            if state == "listening", !hearing.isEmpty { let both = NSMutableAttributedString(attributedString: under); both.append(line((under.length > 0 ? "\n" : "") + "You: \(hearing)", 13, Tint.amber)); under = both } // what is being agreed to stays in sight
            if c.manual {
                top = "Review in Kairo"
                under = line("Open the full request before allowing it.", 13, Tint.mid)
            }
            chips = c.manual ? [] : [Chip("Once", strong: true, guarded: true) { [weak self] in self?.act(.answer(c.id, "once")) }]
            chips.append(Chip("Review") { [weak self] in self?.act(.open) })
            chips.append(Chip("No") { [weak self] in self?.act(.answer(c.id, "deny")) })
        } else if state == "listening" {
            top = followUp ? "Listening · No wake word" : "Listening"; tint = Tint.amber
            if !hearing.isEmpty { text = line(hearing, 15, Tint.amber) } else if !said.isEmpty { text = line(said, 15, Tint.ice.withAlphaComponent(0.6)) } else { text = line("Say a command", 15, Tint.mid.withAlphaComponent(0.6)) }
        } else if tray {
            top = "Kairo"; text = line(!mic ? "Click to set up voice, or open Kairo to type." : wake ? "Say “Kairo”, or click me and talk." : "Click me and talk.", 15, Tint.ice); if mic, !hands { under = line("Typing in other apps is off.", 13, Tint.mid) }
            if !mic { chips.append(Chip("Turn on microphone", strong: true) { [weak self] in self?.act(.permit("mic")) }) } else if !hands { chips.append(Chip("Turn on typing", strong: true) { [weak self] in self?.act(.permit("hands")) }) }
            chips += [Chip("Type") { [weak self] in self?.write() }, Chip("Open") { [weak self] in self?.act(.open) }]
        } else {
            let now = running.values.first; if state == "thinking" { top = now?.0 ?? "Thinking" } else if failing { top = "Problem"; tint = Tint.alert } else { top = "Kairo" }
            if !said.isEmpty { text = caption } else if !hearing.isEmpty || !asked.isEmpty { text = line(asked.isEmpty ? hearing : asked, 15, Tint.amber) }
            if state == "thinking", let d = now?.1, !d.isEmpty { under = line(d.clipped(120), 13, Tint.mid) }
            if state == "idle", inside || more { chips = [Chip(more ? "Details" : "Open", strong: false) { [weak self] in self?.act(.open) }]; if inside { chips.insert(Chip("Type") { [weak self] in self?.write() }, at: 0) } }
        }
        tag.attributedStringValue = NSAttributedString(string: top.uppercased(), attributes: [.font: NSFont.systemFont(ofSize: 10, weight: .semibold, width: .expanded), .kern: 1.3, .foregroundColor: tint])
        body.attributedStringValue = text; note.attributedStringValue = under; body.isHidden = text.length == 0; note.isHidden = under.length == 0; row.isHidden = chips.isEmpty; entry.isHidden = !writing
        if row.arrangedSubviews.compactMap({ ($0 as? Chip)?.title }) != chips.map(\.title) || card != nil && !(row.arrangedSubviews.first?.identifier?.rawValue == card?.id) { row.arrangedSubviews.forEach { $0.removeFromSuperview() }; chips.forEach(row.addArrangedSubview); chips.first?.identifier = card.map { NSUserInterfaceItemIdentifier($0.id) } }
        for l in [body, note] { l.preferredMaxLayoutWidth = min(272, ceil(l.attributedStringValue.boundingRect(with: NSSize(width: 272, height: 4000), options: [.usesLineFragmentOrigin, .usesFontLeading]).width) + 4) }
        place()
    }

    // MARK: Typing to Kairo

    func write() {
        guard isOn, !covered else { return }; tray = false; writing = true; bubble.typing = true; entry.stringValue = ""; unfold(); fill()
        #if PROBE
        if AppDelegate.back { return }
        #endif
        bubble.makeKeyAndOrderFront(nil); bubble.makeFirstResponder(entry); (entry.currentEditor() as? NSTextView)?.insertionPointColor = Tint.beam
    }
    private func endWriting() { // the keyboard goes back to the app underneath before anything is done there
        writing = false; bubble.typing = false; bubble.makeFirstResponder(nil); if bubble.isKeyWindow { bubble.orderOut(nil); up = false }; bubble.resignKey()
    }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.insertNewline(_:)) { let t = entry.stringValue.trimmed; endWriting(); if t.isEmpty { fold() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.act(.ask(t)) } }; return true }
        if s == #selector(NSResponder.cancelOperation(_:)) { endWriting(); fold(); return true }
        return false
    }
}

/// Tells the widget when the pointer is over the bubble, so it does not close while being read.
private final class Hover: NSView {
    var over: (Bool) -> Void = { _ in }
    override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)) }
    override func mouseEntered(with e: NSEvent) { over(true) }
    override func mouseExited(with e: NSEvent) { over(false) }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}
