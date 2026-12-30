import AppKit
import ApplicationServices
import CoreGraphics

struct DeskScreen: Sendable {
    let id: UInt32
    let frame: CGRect

    @MainActor static func current() -> [DeskScreen] {
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else { return [] }
        return screens.map { screen in
            let usable = screen.visibleFrame
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            return DeskScreen(id: id, frame: CGRect(x: usable.minX, y: top - usable.maxY, width: usable.width, height: usable.height))
        }
    }
}

/// Read only position, size and an optional file URL from a single standard
/// window. No screenshots, titles, clipboard reads or simulated keystrokes.
enum DeskWindows {
    private static func get(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success else { return nil }
        return value
    }
    private static func single(_ pid: Int32) -> AXUIElement? {
        guard Hands.allowed else { return nil }
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.35)
        guard let windows = get(app, kAXWindowsAttribute) as? [AXUIElement], windows.count == 1,
              let window = windows.first else { return nil }
        _ = AXUIElementSetMessagingTimeout(window, 0.35)
        guard get(window, kAXSubroleAttribute) as? String == "AXStandardWindow",
              get(window, kAXMinimizedAttribute) as? Bool != true,
              get(window, "AXFullScreen") as? Bool != true,
              (get(window, "AXSheets") as? [AXUIElement] ?? []).isEmpty else { return nil }
        return window
    }
    private static func frame(_ window: AXUIElement) -> CGRect? {
        var point = CGPoint.zero, size = CGSize.zero
        guard let p = get(window, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = get(window, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID(),
              AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }
    private static func document(_ window: AXUIElement) -> DeskFile? {
        guard let raw = get(window, kAXDocumentAttribute) as? String, raw.hasPrefix("file:///"),
              let url = URL(string: raw) else { return nil }
        return DeskFile.identify(url)
    }
    static func capture(_ target: DeskApp, pid: Int32, screens: [DeskScreen]) -> DeskApp {
        var output = target
        guard let window = single(pid) else { return output }
        if DeskPolicy.readers.contains(target.id) { output.document = document(window) }
        if let bounds = frame(window) {
            func area(_ display: DeskScreen) -> CGFloat {
                let part = display.frame.intersection(bounds)
                return part.isNull ? 0 : part.width * part.height
            }
            if let display = screens.max(by: { area($0) < area($1) }) {
                output.layout = DeskLayout(window: bounds, usable: display.frame, display: display.id)
            }
        }
        return output
    }
    static func place(_ layout: DeskLayout, pid: Int32, expected: DeskFile?, screens: [DeskScreen], scope: ActionScope) -> Bool {
        guard !scope.stopped, let screen = screens.first(where: { $0.id == layout.display }) ?? screens.first,
              let window = single(pid), expected == nil || document(window) == expected else { return false }
        let desired = layout.frame(in: screen.frame)
        var point = desired.origin, size = desired.size
        guard let p = AXValueCreate(.cgPoint, &point), let s = AXValueCreate(.cgSize, &size),
              !scope.stopped, AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s) == .success,
              !scope.stopped, AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p) == .success,
              let actual = frame(window) else { return false }
        return abs(actual.minX - desired.minX) < 5 && abs(actual.minY - desired.minY) < 5 &&
            abs(actual.width - desired.width) < 5 && abs(actual.height - desired.height) < 5
    }
}

@MainActor enum DeskMac {
    static func allowed(_ app: DeskApp) -> Bool {
        guard app.valid, app.id != Bundle.main.bundleIdentifier,
              !Hands.isClosed(app.id), !Hands.isChat(app.id) else { return false }
        let url = URL(fileURLWithPath: app.path)
        return url.resolvingSymlinksInPath().path == app.path && Bundle(url: url)?.bundleIdentifier == app.id
    }
    static func running(_ app: DeskApp) -> NSRunningApplication? {
        let matches = NSRunningApplication.runningApplications(withBundleIdentifier: app.id)
            .filter { !$0.isTerminated && $0.activationPolicy == .regular }
        guard matches.count == 1, let active = matches.first,
              active.bundleURL?.standardizedFileURL.path == app.path else { return nil }
        return active
    }
    static func candidates() -> [DeskApp] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications.compactMap { active -> DeskApp? in
            guard !active.isHidden, !active.isTerminated, active.activationPolicy == .regular,
                  active.processIdentifier != getpid(), let id = active.bundleIdentifier,
                  let path = active.bundleURL?.standardizedFileURL.path else { return nil }
            let item = DeskApp(id: id, path: path)
            guard allowed(item), seen.insert(id).inserted else { return nil }
            return item
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // Fixed script, no interpolation. Reject incognito or unknown window mode
    // before reading URLs, and never read titles, page content or cookies.
    static func chromeLinks(_ target: DeskApp) async -> [String]? {
        guard target.id == DeskPolicy.chrome, let pid = running(target)?.processIdentifier else { return nil }
        #if PROBE
        if MacTools.dry { return [] }
        #endif
        let script = """
        (function () {
          const app = Application('com.google.Chrome');
          if (!app.running() || app.windows.length < 1) return '[]';
          const win = app.windows[0];
          if (win.mode() !== 'normal') return '[]';
          const tabs = win.tabs();
          const urls = [];
          for (let i=0; i<Math.min(tabs.length, 40); i++) {
            const address = tabs[i].url();
            if (typeof address === 'string' && address.length <= 1024) urls.push(address);
          }
          return JSON.stringify(urls);
        })()
        """
        let result = await MacTools.run("/usr/bin/osascript", ["-l", "JavaScript", "-e", script], timeout: 25)
        guard result.code == 0, running(target)?.processIdentifier == pid,
              let urls = try? JSONDecoder().decode([String].self, from: Data(result.out.utf8)) else { return nil }
        var seen = Set<String>()
        return Array(urls.filter { DeskPolicy.link($0) && seen.insert($0).inserted }.prefix(12))
    }

    private static func open(_ urls: [URL], in app: DeskApp) async -> NSRunningApplication? {
        guard !ActionScope.stopped, allowed(app) else { return nil }
        let current = NSRunningApplication.runningApplications(withBundleIdentifier: app.id)
        guard current.isEmpty || running(app) != nil else { return nil }
        let target = URL(fileURLWithPath: app.path)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        let opened: NSRunningApplication?
        if urls.isEmpty {
            opened = try? await NSWorkspace.shared.openApplication(at: target, configuration: config)
        } else {
            opened = try? await NSWorkspace.shared.open(urls, withApplicationAt: target, configuration: config)
        }
        guard let opened, !opened.isTerminated, opened.bundleIdentifier == app.id,
              opened.bundleURL?.standardizedFileURL.path == app.path else { return nil }
        return opened
    }

    struct Outcome {
        var apps = 0, files = 0, links = 0, layouts = 0
        var skipped = [String]()
        var summary: String {
            "Apps opened or active · \(apps)\nDocuments requested · \(files)\nWeb links requested · \(links)\nWindow positions verified · \(layouts)" +
            (skipped.isEmpty ? "" : "\nSkipped or unverified\n" + skipped.joined(separator: "\n"))
        }
    }

    static func restore(_ snapshot: DeskSnapshot, scope: ActionScope) async -> Outcome {
        var result = Outcome()
        #if PROBE
        if MacTools.dry { result.skipped.append("Simulation only"); return result }
        #endif
        for app in snapshot.apps {
            guard !scope.stopped, !Task.isCancelled else { break }
            guard allowed(app) else { result.skipped.append(app.name + " · app missing or changed"); continue }
            // Open the document or links in a single request so a cold launch
            // doesn't first create an unrelated blank window.
            let file = app.document.flatMap { $0.matches ? $0 : nil }
            if app.document != nil && file == nil {
                result.skipped.append(app.name + " · document missing or changed")
            }
            var urls = app.links.compactMap { URL(string: $0) }
            guard urls.count == app.links.count else { result.skipped.append(app.name + " · links"); continue }
            if let file { urls.append(URL(fileURLWithPath: file.path)) }
            guard let launched = await open(urls, in: app), !scope.stopped else {
                result.skipped.append(app.name + " · open request failed")
                continue
            }
            result.apps += 1
            if file != nil { result.files += 1 }
            result.links += app.links.count
            if let layout = app.layout, !scope.stopped {
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard !scope.stopped, file == app.document, Hands.allowed, let pid = running(app)?.processIdentifier,
                      launched.processIdentifier == pid else { result.skipped.append(app.name + " · no unique window"); continue }
                let screens = DeskScreen.current()
                let placed = await Task.detached {
                    DeskWindows.place(layout, pid: pid, expected: app.document, screens: screens, scope: scope)
                }.value
                if placed { result.layouts += 1 } else { result.skipped.append(app.name + " · position") }
            }
        }
        return result
    }
}
