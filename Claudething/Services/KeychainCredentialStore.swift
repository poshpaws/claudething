import Foundation
import os
import Security

private let logger = Logger(subsystem: "com.swissunixsupport.claudething", category: "credentials")

/// Access token plus its Anthropic-issued expiry, so callers can cache it for
/// exactly as long as it's valid instead of re-reading the Keychain on a fixed
/// schedule.
struct OAuthCredential: Equatable, Sendable {
    let accessToken: String
    let expiresAt: Date
}

/// Parses the JSON stored in Claude Code's Keychain item. Read-only — this app
/// never writes or refreshes credentials; Claude Code owns that lifecycle.
enum OAuthCredentials {
    private struct Payload: Decodable {
        struct OAuth: Decodable {
            let accessToken: String
            /// Epoch milliseconds.
            let expiresAt: Double
        }

        let claudeAiOauth: OAuth?
    }

    static func parse(_ data: Data) throws -> OAuthCredential? {
        guard let oauth = try JSONDecoder().decode(Payload.self, from: data).claudeAiOauth else {
            return nil
        }
        return OAuthCredential(
            accessToken: oauth.accessToken,
            expiresAt: Date(timeIntervalSince1970: oauth.expiresAt / 1000)
        )
    }
}

struct KeychainError: Error {
    let status: OSStatus
}

/// Reads Claude Code's OAuth token from the login Keychain. First read triggers
/// the one-time system permission prompt naming this app.
struct KeychainCredentialStore: CredentialStore {
    private static let service = "Claude Code-credentials"

    func credential() throws -> OAuthCredential? {
        logger.info("Keychain read starting for service \(Self.service, privacy: .public)")
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status != errSecItemNotFound else {
            logger.warning("Keychain item not found (errSecItemNotFound)")
            return nil
        }
        guard status == errSecSuccess, let data = item as? Data else {
            logger.error("Keychain read failed, status \(status, privacy: .public)")
            throw KeychainError(status: status)
        }
        let credential = try OAuthCredentials.parse(data)
        if let credential {
            logger.info("Keychain read succeeded, token expires \(credential.expiresAt.description, privacy: .public)")
        } else {
            logger.warning("Keychain read succeeded but payload had no claudeAiOauth object")
        }
        return credential
    }
}
