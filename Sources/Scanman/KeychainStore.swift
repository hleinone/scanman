import Foundation
import Security

/// Keeps the Anthropic API key in the user's macOS Keychain as a generic password.
/// The key is never written to UserDefaults, the set manifests or logs.
enum KeychainStore {
    static let service = "local.scanman.Scanman"
    static let apiKeyAccount = "anthropic-api-key"

    enum KeychainError: LocalizedError {
        case status(OSStatus)

        var errorDescription: String? {
            switch self {
            case .status(let status):
                let detail = SecCopyErrorMessageString(status, nil) as String? ?? "\(status)"
                return String(localized: "Keychain: \(detail)")
            }
        }
    }

    private static func baseQuery(account: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
    }

    /// The saved API key, or nil if there is none (or it can't be read).
    static func readAPIKey() -> String? {
        var query = baseQuery(account: apiKeyAccount)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty
        else { return nil }
        return key
    }

    static var hasAPIKey: Bool { readAPIKey() != nil }

    /// Saves the key, replacing any earlier one.
    static func saveAPIKey(_ key: String) throws {
        let data = Data(key.utf8)
        let query = baseQuery(account: apiKeyAccount)
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        switch update {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var add = query
            add[kSecValueData] = data
            add[kSecAttrLabel] = "Scanman: Anthropic API key"
            let status = SecItemAdd(add as CFDictionary, nil)
            guard status == errSecSuccess else { throw KeychainError.status(status) }
        default:
            throw KeychainError.status(update)
        }
    }

    static func deleteAPIKey() throws {
        let status = SecItemDelete(baseQuery(account: apiKeyAccount) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError.status(status) }
    }
}
