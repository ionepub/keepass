import Foundation
import Security

nonisolated enum KeychainService {
    static let defaultService = "com.keepassnotebook.KeePassApp"

    private static func baseQuery(forKey key: String, service: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        #if os(iOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    static func set(_ data: Data, forKey key: String, service: String = defaultService) -> OSStatus {
        let query = baseQuery(forKey: key, service: service)

        var updateAttrs: [String: Any] = [kSecValueData as String: data]
        #if os(iOS)
        updateAttrs[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #endif

        // Try update first; if item doesn't exist fall through to add.
        let updateStatus = SecItemUpdate(query as CFDictionary, updateAttrs as CFDictionary)
        if updateStatus == errSecSuccess { return errSecSuccess }
        if updateStatus != errSecItemNotFound { return updateStatus }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        #if os(iOS)
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #endif
        return SecItemAdd(addQuery as CFDictionary, nil)
    }

    static func getData(forKey key: String, service: String = defaultService) -> Data? {
        var query = baseQuery(forKey: key, service: service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return data
    }

    @discardableResult
    static func delete(forKey key: String, service: String = defaultService) -> OSStatus {
        SecItemDelete(baseQuery(forKey: key, service: service) as CFDictionary)
    }

    static func setString(_ value: String, forKey key: String, service: String = defaultService) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        return set(data, forKey: key, service: service) == errSecSuccess
    }

    static func getString(forKey key: String, service: String = defaultService) -> String? {
        guard let data = getData(forKey: key, service: service) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
