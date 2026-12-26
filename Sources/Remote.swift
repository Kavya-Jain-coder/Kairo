import Foundation

/// Thinking with a service the person holds a key for. It does here what the Claude Code command line does on the other path:
/// sends the conversation and the tools, reads the answer while it streams, runs the tools the model asks for,
/// and goes round until the model has nothing more to ask. Two ways of talking are spoken: Anthropic's own Messages API,
/// and the "chat completions" format that nearly every other service offers.
final class Remote: Thinking {
    struct Failure: Error { let text: String; init(_ t: String) { text = t } }
    private struct Refused: Error {}
    private struct Call { let id, name: String; let input: [String: Any] }
    private struct Reply { var message: [String: Any], calls: [Call] }
    /// What one answer is fed through while it streams, so that the spoken part and the screen part come apart as they arrive.
    private final class Flow {
        var split = Splitter(); let out: (Brain.Event) -> Void
        init(_ out: @escaping (Brain.Event) -> Void) { self.out = out }
        func pass(_ parts: [Splitter.Part]) { for p in parts { switch p { case .say(let t): out(.say(t)); case .show(let t): out(.show(t)) } } }
        func block() { split.block() }
        func tool() { split.tool() }
        func text(_ t: String) { pass(split.feed(t)) }
        func end() { pass(split.finish()) }
    }

    var on: @MainActor (Brain.Event, Int) -> Void = { _, _ in }
    private let service: Service, key: String, session: URLSession
    private weak var tools: MacTools?
    private var history: [[String: Any]] = [], job: Task<Void, Never>?, deep = false
    private var plain = false, spared: Set<String> = [] // this model cannot use tools; request fields this service turned down
    private var lean: Bool, loaded: Set<String> = [], allowance = 0.0 // few words a minute are allowed: short instructions and only the tools a request needs

    init(_ s: Service, key: String, tools: MacTools) {
        service = s; self.key = key; self.tools = tools; lean = ["groq", "ollama"].contains(s.id) // their free plans and small models need it; a reply's headers correct the guess
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = s.id == "ollama" || s.base.has("localhost|127\\.0\\.0\\.1") ? 240 : 90 /* a model on this Mac has to load first */; c.httpCookieStorage = nil; c.urlCache = nil; session = URLSession(configuration: c)
    }

    func connect(_ mcp: URL) { emit(.link(good: true, text: service.label), 0) }
    func warm() {}
    func think(deep on: Bool) { deep = on }
    func ask(_ text: String, turn: Int) { let before = job; before?.cancel(); job = Task { [weak self] in await before?.value; await self?.run(text, turn) } }
    func interrupt() { job?.cancel() }
    func reset() { let before = job; before?.cancel(); job = Task { [weak self] in await before?.value; self?.history = [] } }
    func quit() { job?.cancel() }
    private func emit(_ e: Brain.Event, _ t: Int) { let on = on; onMain { on(e, t) } }

    // MARK: One request of the person's, from their words to the last word of the answer

    private func run(_ text: String, _ turn: Int) async {
        let flow = Flow { [weak self] e in self?.emit(e, turn) }, user: [String: Any] = ["role": "user", "content": text]
        var round: [[String: Any]] = [], stopped = false, trouble: Brain.Trouble?
        trim(); for (kind, cue) in Self.cues where text.has(cue) { loaded.insert(kind) }
        do {
            for step in 0..<25 { // a ceiling, so that a model going round in circles comes to an end
                try Task.checkCancellation()
                let reply = try await answer(history + [user] + round, flow)
                guard !reply.calls.isEmpty, step < 24 else { round.append(reply.message); break }
                var results: [(Call, [[String: Any]], Bool)] = []
                for c in reply.calls {
                    try Task.checkCancellation()
                    if c.name == "more_tools" { let kind = c.input["kind"] as? String ?? ""; let known = Self.extra[kind] != nil; if known { loaded.insert(kind) }; results.append((c, [["type": "text", "text": known ? "Loaded. Call the tool you need now." : "There is no such kind. Kinds: files, planner, system."]], !known)); continue }
                    emit(.tool(id: c.id, name: c.name, input: c.input), turn)
                    let (out, bad) = await tools?.modelCall(c.name, c.input) ?? ([["type": "text", "text": "Kairo is closing."]], true)
                    emit(.toolDone(id: c.id, failed: bad), turn); results.append((c, out, bad))
                }
                round.append(reply.message); round += wrap(results)
            }
            flow.end()
        } catch is CancellationError { stopped = true } catch let e as URLError where e.code == .cancelled { stopped = true }
        catch is Refused { trouble = .declined }
        catch let f as Failure { trouble = .other(f.text) }
        catch let e as URLError {
            let local = service.id == "ollama" || service.base.has("localhost|127\\.0\\.0\\.1")
            trouble = e.code == .timedOut ? .other(local ? "The model on this Mac did not start answering in time. It may be too large for this Mac: try a smaller one." : "\(service.preset.name.swap(",.*$| \\(.*$", "")) did not answer in time.")
                : local ? .other("Nothing answers at \(service.base). Is it running on this Mac?") : [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed].contains(e.code) ? .offline : .other(e.localizedDescription)
        }
        catch { trouble = .other(error.localizedDescription) }
        if Task.isCancelled { stopped = true; trouble = nil }
        // What was said stays in the conversation. A round that broke off halfway never got into `round`, so nothing dangles.
        if round.last?["role"] as? String != "assistant" { round.append(["role": "assistant", "content": stopped ? "(The person stopped this.)" : "(This did not get finished.)"]) }
        history += [user] + (service.wire == "openai" ? round.map { Self.lighter($0, keep: lean ? 500 : 1500) } : round)
        Trace.note("remote", "\(service.id) rounds=\(round.count)\(stopped ? " stopped" : "")\(trouble != nil ? " trouble" : "")")
        emit(.done(stopped: stopped, trouble: trouble), turn)
    }

    /// An old tool result has done its work: keep its gist, drop its bulk and its pictures. (Not for Anthropic: there the past is sent back exactly as it was.)
    private static func lighter(_ m: [String: Any], keep: Int) -> [String: Any] {
        var m = m
        if m["role"] as? String == "tool", let t = m["content"] as? String, t.count > keep { m["content"] = String(t.prefix(keep)) + "\n(the rest was dropped to keep the conversation short)" }
        if m["role"] as? String == "user", m["content"] is [[String: Any]] { m["content"] = "(A picture was here. It is no longer attached.)" }
        return m
    }
    /// A long conversation makes every answer slower and dearer. Past a size, the oldest half goes, at a point where a new request began.
    private func trim() {
        let size = (try? JSONSerialization.data(withJSONObject: history))?.count ?? 0
        if service.wire == "anthropic" { if size > 900_000 || history.count > 120 { history = [] }; return } // sent back unchanged or not at all
        guard size > (lean ? 10_000 : 160_000) || history.count > (lean ? 16 : 80) else { return }
        let starts = history.indices.filter { history[$0]["role"] as? String == "user" && history[$0]["content"] is String }
        if let cut = starts.first(where: { $0 >= history.count / 2 }) { history = Array(history[cut...]) } else { history = [] }
    }

    private var system: String { (lean && service.wire == "openai" ? Prompt.lean(for: service.who) : Prompt.system(for: service.who)) + (plain ? "\n\n# In this conversation\nThis model cannot use tools, so you can answer and explain but cannot do anything on the Mac, search the web or look anything up. When asked to do something, say in one short sentence that the chosen model cannot act, and that another model can be chosen under AI Service." : "") }
    private lazy var catalogue: [[String: Any]] = tools?.catalogue(web: true) ?? []

    // MARK: Asking in few words

    /// Tools that are only offered when a request needs them, while words are scarce.
    private static let extra: [String: Set<String>] = ["files": ["find_files", "read_file", "open_file"], "planner": ["calendar", "add_event", "reminders", "add_reminder", "create_note", "draft_email"],
                                                      "system": ["system_status", "display", "read_clipboard", "copy_to_clipboard", "list_shortcuts", "run_shortcut", "kairo_settings", "forget", "quit_app"]]
    private static let cues: [String: String] = ["files": "\\b(?:files?|folders?|documents?|pdfs?|downloads?|desktop|photos?|images?|pictures?|फ़ाइल)\\b",
                                                 "planner": "\\b(?:calendar|meetings?|events?|appointments?|schedule\\w*|remind\\w*|yaad|notes?|mails?|emails?|draft|tomorrow|kal|parso)\\b",
                                                 "system": "\\b(?:battery|storage|disk|brightness|dark mode|light mode|clipboard|copied|shortcuts?|settings?|voice|forget|bhool\\w*|quit)\\b"]
    private static let loader: [String: Any] = ["name": "more_tools", "description": "Load further tools: files (find, read, open), planner (calendar, reminders, notes, mail drafts), system (battery, display, clipboard, shortcuts, quitting apps, Kairo's own settings).",
                                                "inputSchema": ["type": "object", "properties": ["kind": ["type": "string", "enum": ["files", "planner", "system"]]], "required": ["kind"]] as [String: Any]]
    /// The first sentence of a description says what a tool is for; the rest is advice that the short instructions already give.
    private static func shorter(_ t: [String: Any]) -> [String: Any] {
        func gist(_ s: String, _ n: Int) -> String { let cut = s.swap("(?<=[.!?])\\s.*$", ""); return (cut.count < 12 ? s : cut).clipped(n) }
        var t = t; t["description"] = gist(t["description"] as? String ?? "", 130)
        if var shape = t["inputSchema"] as? [String: Any], var props = shape["properties"] as? [String: Any] {
            for (k, v) in props { guard var p = v as? [String: Any] else { continue }; let d = gist(p["description"] as? String ?? "", 70); p["description"] = d.isEmpty ? nil : d; props[k] = p }
            shape["properties"] = props; t["inputSchema"] = shape
        }
        return t
    }
    /// What is offered with this request: everything, or, while words are scarce, the everyday tools and whatever the request called for.
    private func offered() -> [[String: Any]] {
        guard lean, service.wire == "openai" else { return catalogue }
        let held = Set(Self.extra.filter { !loaded.contains($0.key) }.values.joined())
        return catalogue.filter { !held.contains($0["name"] as? String ?? "") }.map(Self.shorter) + (held.isEmpty ? [] : [Self.loader])
    }
    /// A reply's headers say how many tokens a minute this key may use. Under forty thousand, every word counts.
    private func learn(_ h: HTTPURLResponse?) {
        guard service.wire == "openai", let v = h?.value(forHTTPHeaderField: "x-ratelimit-limit-tokens"), let n = Double(v), n > 0 else { return }
        allowance = n; let scarce = n < 40_000; if scarce != lean { lean = scarce; Trace.note("remote", "\(service.id) \(Int(n)) tokens a minute: \(scarce ? "short" : "full") instructions") }
    }
    /// How long the service asks to wait, in seconds.
    private static func patience(_ h: HTTPURLResponse?, _ low: String) -> Double? {
        if let v = h?.value(forHTTPHeaderField: "retry-after"), let n = Double(v) { return n }
        guard let r = try? NSRegularExpression(pattern: "(?:try again in|retry in|retrydelay\\W+)\\s*(?:(\\d+)m)?\\s*([\\d.]+)\\s*(ms|s)"), let m = r.firstMatch(in: low, range: NSRange(low.startIndex..., in: low)) else { return nil }
        func g(_ i: Int) -> String { Range(m.range(at: i), in: low).map { String(low[$0]) } ?? "" }
        let n = (Double(g(2)) ?? 0) * (g(3) == "ms" ? 0.001 : 1) + (Double(g(1)) ?? 0) * 60; return n
    }
    private static func name(_ s: Service) -> String { s.id == "custom" ? (URL(string: s.base)?.host ?? "The service") : s.preset.name.swap(",.*$| \\(.*$", "") }
    /// The account has nothing left to spend. That is not a limit that passes with time, so it gets its own words.
    private static func spent(_ low: String) -> Bool { low.has("insufficient_quota|credit_balance|no credits|credit balance|insufficient balance|insufficient credits|insufficient funds|payment required|negative balance") }
    private static func noCredit(_ s: Service) -> String {
        "This \(name(s)) account has no credit for its API, so it answers nothing. Add credit" + (s.id == "openai" ? " at platform.openai.com under Billing; a ChatGPT subscription does not include it." : s.id == "anthropic" ? " at platform.claude.com under Billing; a Claude subscription does not include it (for that, choose “Claude, on your Claude plan”)." : " on its website.") + " Or choose another service."
    }
    private func limited(_ h: HTTPURLResponse?, _ low: String) -> String {
        let wait = Self.patience(h, low).map { $0 < 90 ? "in \(Int($0.rounded(.up))) seconds" : "in about \(Int(($0 / 60).rounded(.up))) minutes" }, n = Self.name(service)
        if low.has("per day|daily|tpd|rpd|per_day") { return "\(n) says this key has used up what it may use today. Choose another model or service, or try again tomorrow." }
        if low.has("tokens per min|tpm|too large"), allowance > 0 || low.has("limit \\d+") { let a = allowance > 0 ? "\(Int(allowance))" : "few"; return "\(n) lets this key use only \(a) tokens a minute with this model, and they are used up. Ask again \(wait ?? "in a minute"), or choose a model with a higher limit." }
        return "\(n) says this key has reached its limit for now. Ask again \(wait ?? "in a minute")."
    }

    /// Tool results in the form this service wants them back.
    private func wrap(_ results: [(Call, [[String: Any]], Bool)]) -> [[String: Any]] {
        func words(_ o: [[String: Any]]) -> String { let t = o.compactMap { $0["text"] as? String }.joined(separator: "\n"); return t.isEmpty ? "(done)" : t }
        func pictures(_ o: [[String: Any]]) -> [(String, String)] { o.compactMap { $0["type"] as? String == "image" ? ($0["data"] as? String ?? "", $0["mimeType"] as? String ?? "image/jpeg") : nil } }
        if service.wire == "anthropic" {
            return [["role": "user", "content": results.map { c, o, bad -> [String: Any] in
                var parts: [[String: Any]] = [["type": "text", "text": words(o)]]
                for (data, kind) in pictures(o) { parts.append(["type": "image", "source": ["type": "base64", "media_type": kind, "data": data]]) }
                return ["type": "tool_result", "tool_use_id": c.id, "content": parts, "is_error": bad]
            }]]
        }
        var out: [[String: Any]] = [], seen: [[String: Any]] = []
        for (c, o, _) in results {
            let p = pictures(o); out.append(["role": "tool", "tool_call_id": c.id, "name": c.name, "content": words(o) + (p.isEmpty ? "" : "\n(The picture follows in the next message.)")])
            for (data, kind) in p { seen.append(["type": "image_url", "image_url": ["url": "data:\(kind);base64,\(data)"]]) }
        }
        if !seen.isEmpty { out.append(["role": "user", "content": [["type": "text", "text": "The picture from the tool:"]] + seen]) }
        return out
    }

    // MARK: One answer from the model

    private func answer(_ messages: [[String: Any]], _ flow: Flow) async throws -> Reply {
        var waits = 0
        for _ in 0..<7 { // a service may turn a field down, or ask for a moment's patience; then the same is asked again
            try Task.checkCancellation()
            if service.preset.key && key.isEmpty {
                throw Failure("Open AI Service and enter the key for this address or unlock your login Keychain.")
            }
            guard var r = service.request(service.wire == "anthropic" ? "/messages" : "/chat/completions", key: key) else { throw Failure("The address of the service is not valid.") }
            let short = lean && service.wire == "openai"; tools?.brief = short
            var body: [String: Any]
            if service.wire == "anthropic" {
                body = ["model": service.model, "max_tokens": 16000, "stream": true, "messages": messages, "system": [["type": "text", "text": system, "cache_control": ["type": "ephemeral"]]]]
                if !catalogue.isEmpty { body["tools"] = catalogue.map { ["name": $0["name"] ?? "", "description": $0["description"] ?? "", "input_schema": $0["inputSchema"] ?? [:]] } }
                if !spared.contains("thinking") { body["thinking"] = ["type": "adaptive"] }
                if !spared.contains("output_config") { body["output_config"] = ["effort": deep ? "xhigh" : "medium"] }
                if !spared.contains("fallbacks") { body["fallbacks"] = "default"; r.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") } // a refused request is retried on another Claude model by the service itself
            } else {
                body = ["model": service.model, "stream": !spared.contains("stream"), "messages": [["role": "system", "content": system]] + messages]
                let offer = plain ? [] : offered()
                if !offer.isEmpty {
                    body["tools"] = offer.map { t -> [String: Any] in // a tool that takes nothing says so by leaving its parameters out: some services reject an empty list of them
                        var f: [String: Any] = ["name": t["name"] ?? "", "description": t["description"] ?? ""], shape = t["inputSchema"] as? [String: Any] ?? [:]
                        if (shape["required"] as? [Any])?.isEmpty == true { shape["required"] = nil }
                        if (shape["properties"] as? [String: Any])?.isEmpty == false { f["parameters"] = shape }
                        return ["type": "function", "function": f]
                    }
                    body["tool_choice"] = "auto"
                }
            }
            r.httpMethod = "POST"; r.httpBody = try JSONSerialization.data(withJSONObject: body); r.setValue("text/event-stream, application/json", forHTTPHeaderField: "accept")
            let began = Date(), (bytes, resp) = try await session.bytes(for: r, delegate: NoRedirects.shared), http = resp as? HTTPURLResponse, code = http?.statusCode ?? 0
            learn(http)
            guard code == 200 else {
                var d = Data(); for try await b in bytes { d.append(b); if d.count > 6000 { break } }
                let why = Self.reason(d, code, service), low = String(decoding: d, as: UTF8.self).lowercased()
                if [400, 404, 422].contains(code) {
                    if service.wire == "anthropic", let f = ["fallbacks", "output_config", "thinking"].first(where: { !spared.contains($0) && (low.contains($0) || $0 == "output_config" && low.contains("effort") || $0 == "fallbacks" && low.contains("beta")) }) { spared.insert(f); continue }
                    if service.wire == "anthropic", !history.isEmpty, low.has("thinking|signature|prefix") { history = []; throw Failure("The conversation had to be started afresh. Please ask once more.") }
                    if service.wire == "openai", !plain, low.has("(?:not|n't|unable to) support\\w* (?:tools?|function|tool use|tool calling)|(?:tools?|function calling|tool use|tool_choice)(?: \\w+){0,3} (?:is|are) not supported|support tool use|without tool support") { plain = true; Trace.note("remote", "\(service.id) model has no tools"); continue } // this model answers, but cannot act
                    if service.wire == "openai", !spared.contains("stream"), low.has("stream") { spared.insert("stream"); continue } // some accounts may not stream some models: take the answer in one piece
                }
                if code == 402 || [400, 403, 429].contains(code) && Self.spent(low) { throw Failure(Self.noCredit(service)) }
                if code == 429 || code == 413 {
                    if service.wire == "openai", !short, lean || low.has("tokens per min|tpm|too large") { lean = true; Trace.note("remote", "\(service.id) request too large for this key: asking again in the short form"); continue }
                    if let s = Self.patience(http, low), s <= 20, waits < 2 { waits += 1; Trace.note("remote", "\(service.id) asked to wait \(Int(s))s"); try await Task.sleep(nanoseconds: UInt64((s + 0.4) * 1e9)); continue }
                    throw Failure(limited(http, low))
                }
                throw Failure(why)
            }
            let reply = try await service.wire == "anthropic" ? claude(bytes, flow) : chat(bytes, flow)
            Trace.note("model", "\(service.id) \(Trace.ms(began)) calls=\(reply.calls.count) sent=\(r.httpBody?.count ?? 0)\(lean ? " short" : "")"); return reply
        }
        throw Failure("\(Self.name(service)) did not accept the request.")
    }

    private static func json(_ s: Substring) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] }
    private static func object(_ s: String) -> [String: Any]? { s.trimmed.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] }

    /// Anthropic's Messages API. Every block comes back exactly as it was sent, thinking and its signature included.
    private func claude(_ bytes: URLSession.AsyncBytes, _ flow: Flow) async throws -> Reply {
        var blocks: [Int: [String: Any]] = [:], partial: [Int: String] = [:], stop = ""
        for try await line in bytes.lines {
            guard line.hasPrefix("data:"), let e = Self.json(line.dropFirst(5)), let type = e["type"] as? String else { continue }
            let i = e["index"] as? Int ?? 0
            switch type {
            case "content_block_start":
                let b = e["content_block"] as? [String: Any] ?? [:], kind = b["type"] as? String ?? ""; blocks[i] = b
                if kind == "text" { flow.block(); if let t = b["text"] as? String, !t.isEmpty { flow.text(t) } } else if kind == "tool_use" { flow.tool(); partial[i] = "" }
            case "content_block_delta":
                guard let d = e["delta"] as? [String: Any] else { continue }
                var block = blocks[i] ?? [:]
                switch d["type"] as? String {
                case "text_delta": let t = d["text"] as? String ?? ""; block["text"] = (block["text"] as? String ?? "") + t; flow.text(t)
                case "input_json_delta": partial[i, default: ""] += d["partial_json"] as? String ?? ""
                case "thinking_delta": block["thinking"] = (block["thinking"] as? String ?? "") + (d["thinking"] as? String ?? "")
                case "signature_delta": block["signature"] = (block["signature"] as? String ?? "") + (d["signature"] as? String ?? "")
                default: break
                }
                blocks[i] = block
            case "content_block_stop": if let p = partial[i] { blocks[i]?["input"] = Self.object(p) ?? [:] }
            case "message_delta": stop = (e["delta"] as? [String: Any])?["stop_reason"] as? String ?? stop
            case "error": throw Failure(((e["error"] as? [String: Any])?["message"] as? String ?? "The service reported an error.").clipped(240))
            default: break // new kinds of event may appear; they are not needed here
            }
        }
        try Task.checkCancellation(); if stop == "refusal" { throw Refused() }
        var content = blocks.keys.sorted().compactMap { blocks[$0] }.filter { !($0["type"] as? String == "text" && ($0["text"] as? String ?? "").isEmpty) }
        let calls = stop == "tool_use" ? content.filter { $0["type"] as? String == "tool_use" }.map { Call(id: $0["id"] as? String ?? "", name: $0["name"] as? String ?? "", input: $0["input"] as? [String: Any] ?? [:]) } : []
        if stop != "tool_use" { content.removeAll { $0["type"] as? String == "tool_use" } } // cut off in the middle of asking for a tool: that request was never made
        if content.isEmpty { content = [["type": "text", "text": "(nothing to add)"]] }
        return Reply(message: ["role": "assistant", "content": content], calls: calls)
    }

    /// The "chat completions" format. Whatever a service adds to a tool call (some need a signature handed back) is kept and returned as it came.
    private func chat(_ bytes: URLSession.AsyncBytes, _ flow: Flow) async throws -> Reply {
        var text = "", raw: [[String: Any]] = [], open = false
        func merge(_ old: [String: Any], _ new: [String: Any]) -> [String: Any] {
            var o = old
            for (k, v) in new where !(v is NSNull) {
                if k == "function", let a = o[k] as? [String: Any], let b = v as? [String: Any] {
                    var f = a; let name = b["name"] as? String ?? "", was = a["name"] as? String ?? ""
                    if !name.isEmpty, name != was { f["name"] = was.isEmpty || name.hasPrefix(was) ? name : was + name }
                    f["arguments"] = (a["arguments"] as? String ?? "") + (b["arguments"] as? String ?? (b["arguments"] as? [String: Any]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }.map { String(decoding: $0, as: UTF8.self) } ?? "")
                    o[k] = f
                } else if k == "function", let b = v as? [String: Any] {
                    var f = b; if let obj = b["arguments"] as? [String: Any] { f["arguments"] = (try? JSONSerialization.data(withJSONObject: obj)).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }; o[k] = f
                } else if let s = v as? String, s.isEmpty, o[k] != nil { continue } else { o[k] = v }
            }
            return o
        }
        var whole = "", events = 0
        func take(_ e: [String: Any]) throws {
            if let err = e["error"] as? [String: Any] { throw Failure((err["message"] as? String ?? "The service reported an error.").clipped(240)) }
            guard let c = (e["choices"] as? [[String: Any]])?.first, let d = c["delta"] as? [String: Any] ?? c["message"] as? [String: Any] else { return }
            if let t = d["content"] as? String, !t.isEmpty { if !open { open = true; flow.block() }; text += t; flow.text(t) }
            for tc in d["tool_calls"] as? [[String: Any]] ?? [] {
                let fresh = !((tc["id"] as? String ?? "").isEmpty) || raw.isEmpty, i = tc["index"] as? Int ?? (fresh ? raw.count : raw.count - 1)
                if raw.isEmpty { flow.tool() }; while raw.count <= i { raw.append([:]) }; raw[i] = merge(raw[i], tc)
            }
        }
        for try await line in bytes.lines {
            if line.hasPrefix("data:") { let p = line.dropFirst(5); if p.trimmingCharacters(in: .whitespaces) == "[DONE]" { break }; if let e = Self.json(p) { events += 1; try take(e) } }
            else if events == 0, !line.hasPrefix("event:"), !line.hasPrefix(":"), whole.count < 4_000_000 { whole += line } // an answer that came in one piece, because streaming was refused
        }
        if events == 0, let e = Self.json(Substring(whole)) { try take(e) }
        try Task.checkCancellation()
        var calls: [Call] = []
        for i in raw.indices {
            var f = raw[i]["function"] as? [String: Any] ?? [:]; let name = f["name"] as? String ?? "", args = f["arguments"] as? String ?? ""
            if (raw[i]["id"] as? String ?? "").isEmpty { raw[i]["id"] = "call_" + UUID().uuidString.prefix(12).lowercased() }
            if args.trimmed.isEmpty { f["arguments"] = "{}" }; raw[i]["function"] = f; raw[i]["type"] = "function"; raw[i]["index"] = nil
            calls.append(Call(id: raw[i]["id"] as? String ?? "", name: name, input: Self.object(args) ?? ["_unreadable": args.clipped(200)]))
        }
        var m: [String: Any] = ["role": "assistant", "content": text.isEmpty ? (raw.isEmpty ? "(nothing to add)" : NSNull()) as Any : text]; if !raw.isEmpty { m["tool_calls"] = raw }
        return Reply(message: m, calls: calls)
    }

    /// What the service said when it turned a request down, in words for the person. Never contains the key.
    static func reason(_ d: Data, _ code: Int, _ s: Service) -> String {
        let j = try? JSONSerialization.jsonObject(with: d), o = (j as? [String: Any]) ?? (j as? [[String: Any]])?.first ?? [:], e = o["error"]
        let said = ((e as? [String: Any])?["message"] as? String ?? e as? String ?? o["message"] as? String ?? o["detail"] as? String ?? String(decoding: d.prefix(200), as: UTF8.self)).swap("\\s+", " ").trimmed.clipped(220)
        let name = s.id == "custom" ? (URL(string: s.base)?.host ?? "The service") : s.preset.name.swap(",.*$| \\(.*$", "")
        switch code {
        case 401, 403: return "\(name) did not accept the key. \(said)"
        case 404: return "\(name) does not know this model or address. \(said)"
        case 429: return "\(name) says this key has reached its limit for now. \(said)"
        case 500...599: return "\(name) is having trouble right now. \(said)"
        default: return said.isEmpty ? "\(name) turned the request down (\(code))." : "\(name): \(said)"
        }
    }
}
