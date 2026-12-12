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
              let data = item as? Data, !isWiped(data) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// What `delete` leaves behind when macOS won't let this version remove an item (see `delete`).
    static let wipedValue = Data([0])
    static func isWiped(_ data: Data) -> Bool { data.isEmpty || data == wipedValue }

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

    /// Removes a secret. Notchy is signed with its own certificate (no Apple team), so macOS ties the right to *delete* an
    /// item to the exact build that saved it: after an update, deleting fails (errSecInvalidOwnerEdit) or would ask for
    /// the login password, while reading and changing it still work. So when the delete is refused, the secret is
    /// overwritten instead, and `read` treats the leftover as empty: the key is gone either way, without a prompt.
    static func delete(_ account: String) {
        guard isEnabled else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        var noPrompt = query
        noPrompt[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        let status = SecItemDelete(noPrompt as CFDictionary)
        guard needsWipe(afterDelete: status) else { return }
        SecItemUpdate(noPrompt as CFDictionary, [kSecValueData as String: wipedValue] as CFDictionary)
    }

    /// Whether a delete that returned `status` left the secret in place, so it has to be overwritten.
    static func needsWipe(afterDelete status: OSStatus) -> Bool { status != errSecSuccess && status != errSecItemNotFound }
}
