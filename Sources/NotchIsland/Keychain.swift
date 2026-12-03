import Foundation
import Security

/// Tiny wrapper around the login keychain for the few secrets Notchy keeps (your Claude API key and its T3 Code token).
enum Keychain {
    static let service = "dev.notchisland.app"

    /// Demo mode (`--demo`, used for website screenshots and clips) never touches the keychain. Those runs are
    /// usually unsigned debug builds, so reading Notchy's items made macOS ask for the login password on every
    /// rebuild. Demo mode shows sample data and doesn't need your keys.
    static let isEnabled = enabled(arguments: CommandLine.arguments)
    static func enabled(arguments: [String]) -> Bool { !arguments.contains("--demo") }

    static func read(_ account: String) -> String? {
        guard isEnabled else { return nil }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ value: String, for account: String) -> Bool {
        guard isEnabled else { return false }
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let data = Data(value.utf8)
        let status = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) {
        guard isEnabled else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
