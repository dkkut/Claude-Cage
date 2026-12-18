import Foundation
import Security

/// Errors returned by the standalone app's private Keychain namespace.
public enum StandaloneCredentialError: Error, Equatable {
    case invalidIdentifier
    case keychainStatus(OSStatus)
}

/// Stores opaque secret data in this app's own Keychain namespace.
///
/// This store deliberately does not read or migrate credentials from the
/// existing paired-client target. Callers must obtain credentials through an
/// explicit, user-visible authentication flow.
public struct StandaloneCredentialVault {
    private let service: String

    public init(service: String = "io.github.dkkut.claude-cage.standalone.credentials") {
        self.service = service
    }

    /// Save or replace a secret. The item is device-only and accessible only
    /// while the device is unlocked.
    public func set(_ data: Data, for identifier: String) throws {
        try validate(identifier)
        let query = baseQuery(identifier: identifier)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw StandaloneCredentialError.keychainStatus(updateStatus)
        }

        var addQuery = query
        attributes.forEach { addQuery[$0.key] = $0.value }
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw StandaloneCredentialError.keychainStatus(addStatus)
        }
    }

    /// Return the stored secret, or nil when no item exists.
    public func data(for identifier: String) throws -> Data? {
        try validate(identifier)
        var query = baseQuery(identifier: identifier)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw StandaloneCredentialError.keychainStatus(status)
        }
        guard let data = result as? Data else {
            throw StandaloneCredentialError.keychainStatus(errSecDecode)
        }
        return data
    }

    /// Remove one item. Removing a missing item is intentionally idempotent.
    public func remove(_ identifier: String) throws {
        try validate(identifier)
        let status = SecItemDelete(baseQuery(identifier: identifier) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw StandaloneCredentialError.keychainStatus(status)
        }
    }

    private func baseQuery(identifier: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: identifier
        ]
    }

    private func validate(_ identifier: String) throws {
        guard !identifier.isEmpty,
              identifier.utf8.count <= 256,
              !identifier.contains("\\0") else {
            throw StandaloneCredentialError.invalidIdentifier
        }
    }
}
