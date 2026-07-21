import Foundation
import Security

/// Parses the JSON stored in Claude Code's Keychain item. Read-only — this app
/// never writes or refreshes credentials; Claude Code owns that lifecycle.
enum OAuthCredentials {
    private struct Payload: Decodable {
        struct OAuth: Decodable {
            let accessToken: String
        }

        let claudeAiOauth: OAuth?
    }

    static func parse(_ data: Data) throws -> String? {
        try JSONDecoder().decode(Payload.self, from: data).claudeAiOauth?.accessToken
    }
}

struct KeychainError: Error {
    let status: OSStatus
}

/// Reads Claude Code's OAuth token from the login Keychain. First read triggers
/// the one-time system permission prompt naming this app.
struct KeychainCredentialStore: CredentialStore {
    private static let service = "Claude Code-credentials"

    func accessToken() throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status != errSecItemNotFound else { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw KeychainError(status: status)
        }
        return try OAuthCredentials.parse(data)
    }
}
