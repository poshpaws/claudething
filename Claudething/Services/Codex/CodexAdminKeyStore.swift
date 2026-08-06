import Foundation
import Security

/// Keychain-backed store for a user-supplied OpenAI Admin API key. Unlike
/// KeychainCredentialStore (read-only access to Claude Code's own item),
/// this app owns the item and writes to it — Codex CLI's ChatGPT-login
/// session in ~/.codex/auth.json cannot authorise the Organization Usage
/// API, so the key has to come from the user via Settings.
struct CodexAdminKeyStore: CredentialStore {
    private static let service = "claudething-codex-admin-key"
    private static let account = "openai-admin-api-key"

    private static var itemQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func credential() throws -> OAuthCredential? {
        var query = Self.itemQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status != errSecItemNotFound else { return nil }
        guard status == errSecSuccess, let data = item as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty
        else {
            throw KeychainError(status: status)
        }
        // A static API key has no server-issued expiry.
        return OAuthCredential(accessToken: key, expiresAt: .distantFuture)
    }

    /// Stores or replaces the key. Overwrites any previously saved value.
    func save(_ key: String) throws {
        let data = Data(key.utf8)
        let updateStatus = SecItemUpdate(
            Self.itemQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary
        )
        guard updateStatus != errSecSuccess else { return }
        guard updateStatus == errSecItemNotFound else { throw KeychainError(status: updateStatus) }

        var addQuery = Self.itemQuery
        addQuery[kSecValueData as String] = data
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
    }

    func clear() throws {
        let status = SecItemDelete(Self.itemQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }
}
