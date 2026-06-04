import Foundation

/// Keychain account key for a server's credential: `smb:<user>@<host>:<port>`.
public func credentialAccount(for server: ServerProfile) -> String {
    "smb:\(server.username)@\(server.host):\(server.port)"
}

public protocol CredentialStore: Sendable {
    func get(for server: ServerProfile) throws -> String?
    func set(_ password: String, for server: ServerProfile) throws
    func delete(for server: ServerProfile) throws
}

/// Test double. Not used by the app.
public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private var storage: [String: String] = [:]
    private let lock = NSLock()
    public init() {}

    public func get(for server: ServerProfile) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        return storage[credentialAccount(for: server)]
    }
    public func set(_ password: String, for server: ServerProfile) throws {
        lock.lock(); defer { lock.unlock() }
        storage[credentialAccount(for: server)] = password
    }
    public func delete(for server: ServerProfile) throws {
        lock.lock(); defer { lock.unlock() }
        storage[credentialAccount(for: server)] = nil
    }
}
