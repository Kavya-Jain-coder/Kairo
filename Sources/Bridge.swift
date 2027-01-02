import AppKit
import WebKit

/// Takes files dropped on the window; everything else is an ordinary web view.
final class Web: WKWebView {
    var onDrop: ([URL]) -> Void = { _ in }
    private func files(_ s: NSDraggingInfo) -> [URL] { s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { files(s).isEmpty ? [] : .copy }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { files(s).isEmpty ? [] : .copy }
    override func prepareForDragOperation(_ s: NSDraggingInfo) -> Bool { !files(s).isEmpty }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool { let f = files(s); if !f.isEmpty { onDrop(f) }; return !f.isEmpty }
    override func concludeDragOperation(_ s: NSDraggingInfo?) {}
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func willOpenMenu(_ m: NSMenu, with e: NSEvent) { m.items.removeAll { $0.identifier?.rawValue.contains("Reload") ?? false } }
}

/// The HUD's window on the world: serves its own files from the app bundle and nothing else.
@MainActor final class Bridge: NSObject, WKURLSchemeHandler, WKScriptMessageHandler, WKNavigationDelegate {
    let web: Web
    private let receive: ([String: Any]) -> Void
    private var live = false
    #if PROBE
    var tap: ([String: Any]) -> Void = { _ in }
    #endif

    private static let page = URL(string: "kairo://app/index.html")!

    init(_ receive: @escaping ([String: Any]) -> Void) {
        let c = WKWebViewConfiguration(), relay = Relay(); c.setURLSchemeHandler(relay, forURLScheme: "kairo"); c.userContentController.add(relay, name: "kairo")
        c.websiteDataStore = .nonPersistent(); c.mediaTypesRequiringUserActionForPlayback = .all; c.suppressesIncrementalRendering = true
        web = Web(frame: .zero, configuration: c); self.receive = receive; super.init()
        relay.to = self; web.navigationDelegate = self; web.underPageBackgroundColor = NSColor(red: 0.012, green: 0.027, blue: 0.043, alpha: 1); web.allowsMagnification = false; web.allowsBackForwardNavigationGestures = false
        web.load(URLRequest(url: Self.page))
    }

    func on(_ e: [String: Any]) {
        #if PROBE
        // Probe needs approval IDs, never result paths or one-use row IDs.
        switch e["t"] as? String {
        case "notesOpen", "notesEvent", "practice", "liveCheck", "fileMatches", "studyReview", "studyReady", "studyPacket",
             "studyAnswer", "studyQuestion", "studyWait", "studyWarning": break
        case "approve": tap(e.filter { $0.key != "detail" })
        default: tap(e)
        }
        #endif
        guard live, let d = try? JSONSerialization.data(withJSONObject: e) else { return }
        web.evaluateJavaScript("KairoUI.on(\(String(decoding: d, as: UTF8.self)))", completionHandler: nil)
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.frameInfo.isMainFrame, m.frameInfo.request.url == Self.page, let b = m.body as? [String: Any] else { return }
        if b["t"] as? String == "ready" { live = true }; receive(b)
    }
    func webView(_ w: WKWebView, start task: WKURLSchemeTask) {
        let url = task.request.url!, rel = String((url.path.isEmpty ? "/index.html" : url.path).dropFirst()), root = Bundle.main.resourceURL!.appendingPathComponent("UI").standardizedFileURL, f = root.appendingPathComponent(rel).standardizedFileURL
        guard url.host == "app", f.path.hasPrefix(root.path + "/"), let d = try? Data(contentsOf: f) else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
        let type = ["html": "text/html", "css": "text/css", "js": "text/javascript", "woff2": "font/woff2", "png": "image/png"][f.pathExtension] ?? "application/octet-stream"
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type + (type.hasPrefix("text") ? "; charset=utf-8" : ""), "Content-Length": "\(d.count)", "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"])!); task.didReceive(d); task.didFinish()
    }
    func webView(_ w: WKWebView, stop task: WKURLSchemeTask) {}
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) { decisionHandler(a.request.url == Self.page ? .allow : .cancel) }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { live = false; receive(["t": "pageLost"]); w.reload() } // macOS may reclaim it under memory pressure; Kairo redraws the conversation
}

/// WebKit keeps its handlers alive, so this holds the bridge weakly.
private final class Relay: NSObject, WKURLSchemeHandler, WKScriptMessageHandler {
    weak var to: Bridge?
    func webView(_ w: WKWebView, start t: WKURLSchemeTask) { MainActor.assumeIsolated { to?.webView(w, start: t) } }
    func webView(_ w: WKWebView, stop t: WKURLSchemeTask) {}
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { MainActor.assumeIsolated { to?.userContentController(c, didReceive: m) } }
}
