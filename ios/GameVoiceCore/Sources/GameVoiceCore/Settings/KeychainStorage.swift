import Foundation

// MARK: - Keychain-backed secure storage for API keys
// API keys are NEVER stored in UserDefaults, files, or logs.

#if canImport(Security)
import Security

public enum KeychainKey: String {
    case googleAPIKey  = "com.gamevoice.google_api_key"
    case openAIAPIKey  = "com.gamevoice.openai_api_key"
    case adFree        = "com.gamevoice.ad_free"       // persists through reinstall
}

public enum KeychainError: Error, LocalizedError {
    case unexpectedData
    case unhandledError(OSStatus)
    case itemNotFound

    public var errorDescription: String? {
        switch self {
        case .unexpectedData: return "Keychain: unexpected data format"
        case .unhandledError(let status): return "Keychain error: \(status)"
        case .itemNotFound: return "Keychain: item not found"
        }
    }
}

public final class KeychainStorage {
    public static let shared = KeychainStorage()
    private init() {}

    public func set(_ value: String, for key: KeychainKey) throws {
        let data = Data(value.utf8)
        // Try to update first
        let updateQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: key.rawValue,
        ]
        let updateAttrs: [CFString: Any] = [kSecValueData: data]
        let updateStatus = SecItemUpdate(updateQuery as CFDictionary, updateAttrs as CFDictionary)
        if updateStatus == errSecItemNotFound {
            let addQuery: [CFString: Any] = [
                kSecClass: kSecClassGenericPassword,
                kSecAttrAccount: key.rawValue,
                kSecValueData: data,
                kSecAttrAccessible: key == .openAIAPIKey
                    ? kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                    : kSecAttrAccessibleWhenUnlocked,
            ]
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError.unhandledError(addStatus) }
        } else if updateStatus != errSecSuccess {
            throw KeychainError.unhandledError(updateStatus)
        }
    }

    public func get(_ key: KeychainKey) throws -> String {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: key.rawValue,
            kSecReturnData: kCFBooleanTrue!,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else {
            if status == errSecItemNotFound { throw KeychainError.itemNotFound }
            throw KeychainError.unhandledError(status)
        }
        guard let data = item as? Data, let value = String(data: data, encoding: .utf8) else {
            throw KeychainError.unexpectedData
        }
        return value
    }

    public func delete(_ key: KeychainKey) {
        try? remove(key)
    }

    public func remove(_ key: KeychainKey) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: key.rawValue,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unhandledError(status)
        }
    }

    public func has(_ key: KeychainKey) -> Bool {
        (try? get(key)) != nil
    }
}
#endif
