import Foundation
import Security

/// Stores the TMDB API key the user enters in Settings.
///
/// The key lives in the Keychain through `ApiKeyManager` under `TMDB_API_KEY`, so Settings, the cloud
/// backup and the metadata services all read the same value. Keys written by older builds to the
/// separate `.tmdb` keychain service are migrated on first read.
enum TMDBKeyStore {
    private static let account = "TMDB_API_KEY"

    private static var legacyService: String {
        (Bundle.main.bundleIdentifier ?? "TurboHub") + ".tmdb"
    }

    static var apiKey: String? {
        if let stored = ApiKeyManager.shared.get(key: account)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty {
            return stored
        }
        guard let legacy = legacyValue(), !legacy.isEmpty else { return nil }
        _ = ApiKeyManager.shared.set(key: account, value: legacy)
        return legacy
    }

    @discardableResult
    static func save(_ raw: String) -> Bool {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            clear()
            return false
        }
        deleteLegacy()
        return ApiKeyManager.shared.set(key: account, value: key)
    }

    static func clear() {
        ApiKeyManager.shared.remove(key: account)
        deleteLegacy()
    }

    static var hasKey: Bool { apiKey != nil }

    // MARK: - Legacy keychain entry

    private static func legacyValue() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let text = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func deleteLegacy() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
