import Foundation
import Security

/// Passwords in the login keychain. Only the signed passpass binary reads them without a system prompt.
public struct SecretStore {
    let service: String
    public init(service: String = Policy.ownLabel) { self.service = service }

    private func query(_ name: String?) -> [CFString: Any] {
        var query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
        query[kSecAttrAccount] = name
        return query
    }

    /// Recreates the item so that its access list belongs to the current binary.
    public func set(_ password: String, name: String) throws {
        try delete(name)
        var item = query(name)
        item[kSecAttrLabel] = "\(Policy.ownLabel): \(name)"
        item[kSecValueData] = Data(password.utf8)
        try check(SecItemAdd(item as CFDictionary, nil))
    }

    public func get(_ name: String) throws -> String? {
        var item = query(name)
        item[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return (result as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }

    @discardableResult
    public func delete(_ name: String) throws -> Bool {
        let status = SecItemDelete(query(name) as CFDictionary)
        if status == errSecItemNotFound { return false }
        try check(status)
        return true
    }

    public func names() throws -> [String] {
        var item = query(nil)
        item[kSecReturnAttributes] = true
        item[kSecMatchLimit] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        try check(status)
        return (result as? [[String: Any]] ?? []).compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw PromptError("keychain: \(SecCopyErrorMessageString(status, nil) as String? ?? "error") (\(status))")
        }
    }
}
