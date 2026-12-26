import Foundation
import Network

/// The door between Claude and this Mac: a tiny MCP server that only listens on this machine
/// and only answers callers holding a random key made fresh at each launch.
final class MCPServer {
    private let q = DispatchQueue(label: "kairo.mcp"), tools: MacTools
    private let key = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    private var listener: NWListener?, port: UInt16 = 0

    private var turn = -1
    func bind(_ id: Int) { q.async { self.turn = id } }

    init(_ tools: MacTools) { self.tools = tools }

    /// Calls back with the config file that tells Claude Code how to reach this server.
    func start(_ ready: @escaping (URL) -> Void) {
        let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any); p.acceptLocalOnly = true
        guard let l = try? NWListener(using: p) else { return }
        l.newConnectionHandler = { [weak self] c in guard let self else { return }; c.start(queue: self.q); self.read(c, Data()) }
        l.stateUpdateHandler = { [weak self] s in
            guard let self, case .ready = s, let port = l.port?.rawValue else { return }
            self.port = port
            let cfg = ["mcpServers": ["mac": ["type": "http", "url": "http://127.0.0.1:\(port)/mcp", "headers": ["Authorization": "Bearer \(self.key)"]] as [String: Any]]]
            if let d = try? JSONSerialization.data(withJSONObject: cfg) { ready(Store.save(d, "mcp.json")) }
        }
        l.start(queue: q); listener = l
    }

    private func read(_ c: NWConnection, _ had: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { [weak self] d, _, done, err in
            guard let self else { return }
            var buf = had; if let d { buf.append(d) }
            if buf.count > 32 << 20 { return c.cancel() }
            guard let split = buf.range(of: Data("\r\n\r\n".utf8)) else { if done || err != nil { c.cancel() } else { self.read(c, buf) }; return }
            let head = String(decoding: buf[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n"), first = head[0].split(separator: " ")
            var h: [String: String] = [:]; for l in head.dropFirst() { if let i = l.firstIndex(of: ":") { h[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) } }
            let need = Int(h["content-length"] ?? "0") ?? 0, body = buf[split.upperBound...]
            if body.count < need { if done || err != nil { c.cancel() } else { self.read(c, buf) }; return }
            let rest = Data(body.dropFirst(need))
            func reply(_ code: Int, _ json: Any?) {
                let out = json.flatMap { try? JSONSerialization.data(withJSONObject: $0) } ?? Data()
                let name = [200: "OK", 202: "Accepted", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed", 400: "Bad Request"][code] ?? "OK"
                let hd = "HTTP/1.1 \(code) \(name)\r\nContent-Type: application/json\r\nContent-Length: \(out.count)\r\n\r\n"
                c.send(content: Data(hd.utf8) + out, completion: .contentProcessed { e in if e != nil || done { c.cancel() } else { self.q.async { self.read(c, rest) } } })
            }
            // a web page in some browser must never be able to drive this Mac
            guard h["origin"] == nil, h["host"] == "127.0.0.1:\(self.port)" else { return reply(403, nil) }
            guard h["authorization"] == "Bearer \(self.key)" else { return reply(401, nil) }
            guard first.count >= 2, first[1] == "/mcp" else { return reply(404, nil) }
            guard first[0] == "POST" else { return reply(405, nil) }
            guard let m = try? JSONSerialization.jsonObject(with: body.prefix(need)) as? [String: Any], let method = m["method"] as? String else { return reply(400, nil) }
            guard let id = m["id"], !(id is NSNull) else { return reply(202, nil) }
            func result(_ r: Any) { reply(200, ["jsonrpc": "2.0", "id": id, "result": r]) }
            let params = m["params"] as? [String: Any] ?? [:]
            switch method {
            case "initialize": result(["protocolVersion": params["protocolVersion"] ?? "2025-06-18", "capabilities": ["tools": [:] as [String: Any]], "serverInfo": ["name": "mac", "version": "1.0"]] as [String: Any])
            case "ping": result([:] as [String: Any])
            case "tools/list": result(["tools": self.tools.catalogue])
            case "tools/call":
                let id = self.turn
                Task { @MainActor in
                    guard let scope = self.tools.host?.scopeForClaude(id) else {
                        self.q.async { result(["content": [["type": "text", "text": "Request ended."]], "isError": true] as [String: Any]) }
                        return
                    }
                    let (content, failed) = await ActionScope.$current.withValue(scope) {
                        await self.tools.modelCall(params["name"] as? String ?? "", params["arguments"] as? [String: Any] ?? [:])
                    }
                    self.q.async { result(["content": content, "isError": failed] as [String: Any]) }
                }
            default: reply(200, ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Unknown method"] as [String: Any]])
            }
        }
    }
}
