import Foundation
import Security

/// Login Keychain, with a separate generic password for each destination.
/// A probe must never read or change the person's Keychain or legacy file.
@MainActor enum Keys {
    private static let legacy = Store.dir.appendingPathComponent("keys.json")
    private static func query(_ s: Service) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.jarvis.assistant.api",
         kSecAttrAccount as String: Endpoint.account(s.id, s.base),
         kSecAttrSynchronizable as String: false]
    }

    private static func read(_ s: Service) -> (OSStatus, String?) {
        var q = query(s)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        return (status, (item as? Data).flatMap { String(data: $0, encoding: .utf8) })
    }

    static func get(_ s: Service) -> String {
        #if PROBE
        return ProcessInfo.processInfo.environment["JARVIS_KEY"] ?? ""
        #else
        guard s.validEndpoint, s.preset.key else { return "" }
        let (status, saved) = read(s)
        if let saved { return saved }
        // Old custom keys lack an address. Require a deliberate re-entry.
        guard status == errSecItemNotFound, s.id != "custom",
              let old = legacyValues()?[s.id], !old.isEmpty, set(s, old) else { return "" }
        return old
        #endif
    }

    /// Only retire a legacy entry after a successful write and read-back.
    static func set(_ s: Service, _ key: String) -> Bool {
        #if PROBE
        return true
        #else
        guard s.validEndpoint, s.preset.key, !key.isEmpty else { return false }
        let q = query(s), changes = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(q as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var item = q
            item[kSecValueData as String] = Data(key.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess, read(s).1 == key else { return false }
        if var old = legacyValues(), old[s.id] == key {
            old.removeValue(forKey: s.id)
            do {
                if old.isEmpty { try FileManager.default.removeItem(at: legacy) }
                else {
                    try JSONEncoder().encode(old).write(to: legacy, options: .atomic)
                    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: legacy.path)
                }
            } catch { NSLog("Jarvis could not retire a legacy key from keys.json.") }
        }
        return true
        #endif
    }

    private static func legacyValues() -> [String: String]? {
        guard let data = try? Data(contentsOf: legacy) else { return nil }
        return try? JSONDecoder().decode([String: String].self, from: data)
    }
}
