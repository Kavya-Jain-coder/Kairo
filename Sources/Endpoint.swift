import Foundation

/// The credential and its destination are a single choice. Never reuse a
/// custom server's key after its address changes, even on the same host.
enum Endpoint {
    static func accepts(id: String, base: String, preset: String) -> Bool {
        guard let c = URLComponents(string: base), let host = c.host?.lowercased(), !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.url != nil, !base.contains("\\") else { return false }
        let local = ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host)
        guard c.scheme == "https" || (c.scheme == "http" && local) else { return false }
        switch id {
        case "custom": return true
        case "ollama": return local
        default: return !preset.isEmpty && base == preset
        }
    }

    static func account(_ id: String, _ base: String) -> String {
        id == "custom" ? "custom|" + base : id
    }
}
