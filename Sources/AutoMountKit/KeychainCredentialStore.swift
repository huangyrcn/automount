import Foundation
import Security

public struct KeychainCredentialStore: CredentialStore {
    public static let service = "AutoMount"
    public init() {}

    private func query(_ server: ServerProfile) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Self.service,
         kSecAttrAccount as String: credentialAccount(for: server)]
    }

    public func get(for server: ServerProfile) throws -> String? {
        var q = query(server)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw KeychainError(status)
        }
        return String(data: data, encoding: .utf8)
    }

    public func set(_ password: String, for server: ServerProfile) throws {
        let data = Data(password.utf8)
        let status = SecItemUpdate(query(server) as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        if status == errSecItemNotFound {
            var add = query(server)
            add[kSecValueData as String] = data
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            if addStatus != errSecSuccess { throw KeychainError(addStatus) }
            return
        }
        throw KeychainError(status)
    }

    public func delete(for server: ServerProfile) throws {
        let status = SecItemDelete(query(server) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw KeychainError(status)
        }
    }
}

public struct KeychainError: Error { public let status: OSStatus
    init(_ s: OSStatus) { status = s } }
