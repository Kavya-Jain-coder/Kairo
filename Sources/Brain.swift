import Foundation
import Network

/// Claude, reached through the signed-in Claude Code command line, kept running between questions
/// so answers start quickly. Everything here happens on `q`; events are delivered on the main thread.
final class Brain {
    static let model = "claude-opus-5-6", modelName = "Claude Opus 5.6", effort = "medium"
    /// Tests may try another model or effort; the app itself always uses its own.
    private static func pick(_ k: String, _ v: String) -> String {
        #if PROBE
        if let e = ProcessInfo.processInfo.environment[k], !e.isEmpty { return e }
        #endif
        return v
    }

    enum Trouble: Equatable { case missing, signedOut, offline, limit(String), declined, other(String) }
    enum Event {
        case say(String), show(String)
        case tool(id: String, name: String, input: [String: Any]), toolDone(id: String, failed: Bool)
        case done(stopped: Bool, trouble: Trouble?)
        case link(good: Bool, text: String)
    }
    var onSend: (Int) -> Void = { _ in }
    var on: @MainActor (Event, Int) -> Void = { _, _ in }

    private let q = DispatchQueue(label: "jarvis.brain", qos: .userInitiated)
    private var config: URL?, deep = false
    private var proc: Process?, input: FileHandle?, session: String?, generation = 0
    private var busy = false, stopping = false, stale = false, retried = false
    private var turn = 0, current: Data?, waiting: (Data, Int)?
    private var split = Splitter(), errors = "", refused = false, lastError = ""
    private var idle: DispatchWorkItem?, watchdog: DispatchWorkItem?
    private let net = NWPathMonitor(); private var down = false

    // MARK: Called from the main thread

    func connect(_ mcp: URL) {
        net.pathUpdateHandler = { [weak self] p in guard let self else { return }; let down = p.status == .unsatisfied; if down != self.down { self.down = down; self.emit(.link(good: !down, text: down ? "Offline" : Self.modelName)) } }
        net.start(queue: q); q.async { self.config = mcp; if !self.ensure() { self.emit(.link(good: false, text: Self.find() == nil ? "Claude Code not found" : "Not connected")) } }
    }
    func warm() { q.async { if self.config != nil, !self.busy { self.ensure(); self.rest() } } }
    func think(deep on: Bool) { q.async { if self.deep != on { self.deep = on; self.stale = true } } }
    func ask(_ text: String, turn: Int) {
        q.async { [self] in
            guard var line = try? JSONSerialization.data(withJSONObject: ["type": "user", "message": ["role": "user", "content": text]] as [String: Any]) else { return }
            line.append(10)
            if busy { waiting = (line, turn); halt() } else { send(line, turn) }
        }
    }
    func interrupt() { q.async { self.waiting = nil; if self.busy { self.halt() } } }
    /// Forget the conversation; the next question starts a new one.
    func reset() { q.async { self.waiting = nil; self.busy = false; self.kill(); self.session = nil; self.stale = false; self.ensure() } }
    func quit() { q.sync { self.kill() } }

    // MARK: The process

    static func find() -> String? {
        let home = NSHomeDirectory()
        #if PROBE
        if let p = ProcessInfo.processInfo.environment["JARVIS_CLI"] { return FileManager.default.isExecutableFile(atPath: p) ? p : nil }
        #endif
        return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    @discardableResult private func ensure() -> Bool {
        if proc?.isRunning == true { return true }
        guard let config, let path = Self.find() else { return false }
        let dir = Store.dir.appendingPathComponent("brain"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let p = Process(), i = Pipe(), o = Pipe(), e = Pipe(), home = NSHomeDirectory()
        p.executableURL = URL(fileURLWithPath: path); p.currentDirectoryURL = dir
        p.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
                       "--model", Self.pick("JARVIS_MODEL", Self.model), "--effort", deep ? "xhigh" : Self.pick("JARVIS_EFFORT", Self.effort), "--system-prompt", Prompt.system,
                       "--tools", "WebSearch,WebFetch", "--allowedTools", "WebSearch,WebFetch,mcp__mac", "--strict-mcp-config", "--mcp-config", config.path,
                       "--restricted", "--setting-sources", "", "--disable-slash-commands", "--permission-prompts", "none"] + (session.map { ["--resume", $0] } ?? [])
        // a clean environment: nothing from the shell or another app leaks into the assistant
        p.environment = ["HOME": home, "USER": NSUserName(), "LANG": "en_US.UTF-8", "TMPDIR": NSTemporaryDirectory(), "PATH": "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                         "MCP_TOOL_TIMEOUT": "180000", "MAX_MCP_OUTPUT_TOKENS": "60000", "ENABLE_TOOL_SEARCH": "false", "CLAUDE_CODE_MAX_RETRIES": "3"]
        #if PROBE
        for kv in ProcessInfo.processInfo.environment["JARVIS_ENV"]?.split(separator: ",") ?? [] { let f = kv.split(separator: "=", maxSplits: 1); p.environment?[String(f[0])] = String(f[1]) }
        #endif
        p.standardInput = i; p.standardOutput = o; p.standardError = e
        generation += 1; let g = generation; var pending = Data(); errors = ""
        o.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil }
            self?.q.async { guard let self, self.generation == g else { return }
                pending.append(d); var from = pending.startIndex
                while let nl = pending[from...].firstIndex(of: 10) { self.line(pending[from..<nl]); if self.generation != g { return }; from = pending.index(after: nl) }
                pending = Data(pending[from...])
            }
        }
        e.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; return }
            self?.q.async { if let self, self.generation == g { self.errors = String((self.errors + String(decoding: d, as: UTF8.self)).suffix(2000)) } }
        }
        p.terminationHandler = { [weak self] _ in self?.q.asyncAfter(deadline: .now() + 0.15) { if let self, self.generation == g { self.died() } } }
        do { try p.run() } catch { errors = error.localizedDescription; return false }
        proc = p; input = i.fileHandleForWriting
        try? input?.write(contentsOf: Data(#"{"type":"control_request","request_id":"hello","request":{"subtype":"initialize"}}"#.utf8) + [10]) // costs nothing; says whether anyone is signed in
        return true
    }

    private func kill() { generation += 1; idle?.cancel(); watchdog?.cancel(); try? input?.close(); proc?.terminate(); proc = nil; input = nil }

    private func died() {
        proc = nil; input = nil; guard busy else { return }
        if !retried, !stopping, let c = current { // for example a session that can no longer be resumed: start clean, once
            retried = true; session = nil; busy = false; send(c, turn)
        } else { finish(stopping ? nil : trouble(errors.isEmpty ? "Claude stopped unexpectedly." : errors)) }
    }

    /// After 20 quiet minutes give the memory back. The conversation resumes from disk.
    private func rest() {
        idle?.cancel(); let w = DispatchWorkItem { [weak self] in guard let self, !self.busy else { return }; self.kill() }
        idle = w; q.asyncAfter(deadline: .now() + 1200, execute: w)
    }

    private func send(_ line: Data, _ t: Int) {
        turn = t; if net.currentPath.status == .unsatisfied { return emit(.done(stopped: false, trouble: .offline)) }
        idle?.cancel(); if stale { kill(); stale = false }
        split = Splitter(); refused = false; lastError = ""; stopping = false; current = line
        guard ensure(), let input else { emit(.done(stopped: false, trouble: Self.find() == nil ? .missing : .other(errors))); return }
        busy = true
        onSend(t)
        do { try input.write(contentsOf: line) } catch { died() }
    }

    private func halt() {
        guard !stopping else { return }; stopping = true
        try? input?.write(contentsOf: Data(#"{"type":"control_request","request_id":"stop-\#(turn)","request":{"subtype":"interrupt"}}"#.utf8) + [10])
        let g = generation, w = DispatchWorkItem { [weak self] in guard let self, self.busy, self.stopping, self.generation == g else { return }; self.kill(); self.finish(nil) }
        watchdog = w; q.asyncAfter(deadline: .now() + 4, execute: w)
    }

    // MARK: What comes back

    private func line(_ d: Data) {
        guard let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let type = m["type"] as? String else { return }
        #if PROBE
        if ProcessInfo.processInfo.environment["JARVIS_RAW"] != nil, type != "stream_event" { print("RAW", String(decoding: d.prefix(700), as: UTF8.self)) }
        #endif
        if let p = m["parent_tool_use_id"], !(p is NSNull) { return }
        switch type {
        case "control_response":
            guard !busy, let r = m["response"] as? [String: Any], r["request_id"] as? String == "hello", let a = (r["response"] as? [String: Any])?["account"] as? [String: Any] else { return }
            let out = a["tokenSource"] as? String == "none"; if !down { emit(.link(good: !out, text: out ? "Signed out of Claude" : Self.modelName)) }
        case "system":
            if m["subtype"] as? String == "init" { session = m["session_id"] as? String ?? session; emit(.link(good: true, text: Self.modelName)) }
            if m["subtype"] as? String == "api_retry" { emit(.link(good: false, text: "Reconnecting")) }
        case "stream_event":
            guard busy, !stopping, let e = m["event"] as? [String: Any] else { return }
            switch e["type"] as? String {
            case "content_block_start":
                let kind = (e["content_block"] as? [String: Any])?["type"] as? String ?? ""
                if kind == "text" { split.block() } else if kind.hasSuffix("tool_use") { split.tool() }
            case "content_block_delta": if let t = (e["delta"] as? [String: Any])?["text"] as? String { pass(split.feed(t)) }
            case "message_delta": if (e["delta"] as? [String: Any])?["stop_reason"] as? String == "refusal" { refused = true }
            default: break
            }
        case "assistant":
            guard busy, !stopping, let msg = m["message"] as? [String: Any], let blocks = msg["content"] as? [[String: Any]] else { return }
            if m["error"] != nil { lastError = (m["error"] as? String ?? "") + " " + blocks.compactMap { $0["text"] as? String }.joined(separator: " ") }
            for b in blocks where b["type"] as? String == "tool_use" { if let id = b["id"] as? String, let n = b["name"] as? String { emit(.tool(id: id, name: n, input: b["input"] as? [String: Any] ?? [:])) } }
        case "user":
            guard busy, let blocks = (m["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return }
            for b in blocks where b["type"] as? String == "tool_result" { if let id = b["tool_use_id"] as? String { emit(.toolDone(id: id, failed: b["is_error"] as? Bool ?? false)) } }
        case "result":
            guard busy else { return }
            let failed = m["is_error"] as? Bool ?? false
            if !failed { retried = false }
            finish(failed && !stopping ? trouble(lastError + " " + (m["result"] as? String ?? "") + " " + ((m["errors"] as? [String]) ?? []).joined(separator: " ")) : refused ? .declined : nil)
        default: break
        }
    }

    private func pass(_ parts: [Splitter.Part]) { for p in parts { switch p { case .say(let t): emit(.say(t)); case .show(let t): emit(.show(t)) } } }

    private func finish(_ trouble: Trouble?) {
        watchdog?.cancel(); if !stopping { pass(split.finish()) }
        busy = false; let was = stopping; stopping = false; emit(.done(stopped: was, trouble: trouble))
        if let (l, t) = waiting { waiting = nil; send(l, t) } else { rest() }
    }

    private func trouble(_ s: String) -> Trouble {
        if s.has("authentication|/login|invalid api key|oauth|401|not logged in|log ?in") { return .signedOut }
        if s.has("usage limit|hit your .*limit|rate.?limit|limit reached|429|out of .*usage") { return .limit(s.swap("^\\s*\\w*rate_limit\\w*\\s*", "").trimmed) }
        if s.has("ENOTFOUND|ECONN|ETIMEDOUT|EAI_AGAIN|fetch failed|unable to connect|connection error|network|offline") { return .offline }
        return .other(s.trimmed.clipped(240))
    }

    private func emit(_ e: Event) { let t = turn; onMain { self.on(e, t) } }
}

/// What Jarvis needs from whatever does the thinking.
protocol Thinking: AnyObject {
    var on: @MainActor (Brain.Event, Int) -> Void { get set }
    func connect(_ mcp: URL)
    func warm()
    func think(deep on: Bool)
    func ask(_ text: String, turn: Int)
    func interrupt()
    func reset()
    func quit()
}
extension Brain: Thinking {}
