//
//  ApiKeyManager.swift
//  TurboHub
//
//  Secure storage for API keys using Keychain Services.
//  Keys typed by the user live in TMDBKeyStore; this manager can also import an optional
//  ENCRYPTED_KEYS.plist on first launch, but the bundled plist is intentionally empty now.
//

import Foundation
import Security
import CryptoKit

/// Manages secure storage of API keys in Keychain
class ApiKeyManager {

    // MARK: - Singleton

    static let shared = ApiKeyManager()

    private init() {
        initializeKeysFromEncryptedFile()
    }

    // MARK: - Properties

    // Use the app's bundle identifier as the service name
    private var service: String {
        return Bundle.main.bundleIdentifier ?? "com.lunbatic.TurboHub"
    }

    // UserDefaults key to track initialization
    private let initializationKey = "ApiKeyManager_Initialized"

    // Get project name from bundle (should match what Swifty used for encryption)
    private var projectName: String {
        if let bundleId = Bundle.main.bundleIdentifier {
            let components = bundleId.components(separatedBy: ".")
            return components.last ?? "TurboHub"
        }
        return "TurboHub"
    }

    // MARK: - Public Methods

    /// Retrieve an API key from Keychain
    func get(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecSuccess,
           let data = result as? Data,
           let string = String(data: data, encoding: .utf8) {
            return string
        }

        return nil
    }

    /// Check if an API key exists in Keychain
    func has(key: String) -> Bool {
        return get(key: key) != nil
    }

    /// Save or update an API key in Keychain
    @discardableResult
    func set(key: String, value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            _ = delete(key: key)
            return false
        }
        return save(key: key, value: trimmed)
    }

    /// Remove an API key from Keychain
    @discardableResult
    func remove(key: String) -> Bool {
        return delete(key: key)
    }

    // MARK: - Private Methods

    /// Initializes API keys from encrypted file on first launch
    private func initializeKeysFromEncryptedFile() {
        if UserDefaults.standard.bool(forKey: initializationKey) {
            return
        }

        guard let bundlePath = Bundle.main.path(forResource: "ENCRYPTED_KEYS", ofType: "plist"),
              let plistData = try? Data(contentsOf: URL(fileURLWithPath: bundlePath)),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            UserDefaults.standard.set(true, forKey: initializationKey)
            return
        }

        for (key, encryptedValue) in plist {
            guard let encryptedString = encryptedValue as? String,
                  let decryptedValue = decryptValue(encryptedString, projectName: projectName) else {
                continue
            }
            _ = save(key: key, value: decryptedValue)
        }

        UserDefaults.standard.set(true, forKey: initializationKey)
    }

    /// Save an API key to Keychain
    private func save(key: String, value: String) -> Bool {
        guard let data = value.data(using: .utf8) else {
            return false
        }

        delete(key: key)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    /// Delete an API key from Keychain
    private func delete(key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]

        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// Decrypts an encrypted API key value
    private func decryptValue(_ encryptedValue: String, projectName: String) -> String? {
        guard let encryptedData = Data(base64Encoded: encryptedValue) else {
            return nil
        }
        let decryptionKey = deriveKey(from: projectName)
        guard let sealedBox = try? AES.GCM.SealedBox(combined: encryptedData) else {
            return nil
        }
        do {
            let decryptedData = try AES.GCM.open(sealedBox, using: decryptionKey)
            return String(data: decryptedData, encoding: .utf8)
        } catch {
            return nil
        }
    }

    /// Derives a symmetric key from project name using SHA256
    private func deriveKey(from projectName: String) -> SymmetricKey {
        let keyData = SHA256.hash(data: projectName.data(using: .utf8) ?? Data())
        return SymmetricKey(data: keyData)
    }
}
