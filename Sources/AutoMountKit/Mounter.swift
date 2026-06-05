import Foundation

public enum MountFailure: Error, Equatable {
    case auth                       // bad credentials (maps to ServerState.authFailed)
    case reason(MountErrorReason)   // share-scoped failure
}

public protocol Mounter: Sendable {
    func mount(_ spec: MountSpec, on server: ServerProfile, password: String) async throws
    func unmount(_ spec: MountSpec, force: Bool) async throws
    /// Mount-table check only — never touches the SMB path. Safe when server is down.
    func isMounted(_ spec: MountSpec) -> Bool
    /// Path-level probe; MUST be called only when the server is reachable. Has its
    /// own internal timeout and returns false (unhealthy) on timeout — never hangs.
    func isHealthy(_ spec: MountSpec) async -> Bool
}

/// Test double. Not used by the app.
public final class FakeMounter: Mounter, @unchecked Sendable {
    public struct MountCall { public let id: String; public let password: String }
    public private(set) var mountCalls: [MountCall] = []
    public private(set) var unmountCalls: [(id: String, force: Bool)] = []
    private var mounted: Set<String> = []
    public var failMountWith: MountFailure?
    /// Per-share failure override, keyed by MountSpec.id (takes priority over failMountWith).
    public var failMountIdsWith: [String: MountFailure] = [:]
    public var healthById: [String: Bool] = [:]
    private let lock = NSLock()
    public init() {}

    public func mount(_ spec: MountSpec, on server: ServerProfile, password: String) async throws {
        lock.lock(); defer { lock.unlock() }
        if let f = failMountIdsWith[spec.id] { throw f }
        if let f = failMountWith { throw f }
        mountCalls.append(.init(id: spec.id, password: password))
        mounted.insert(spec.id)
    }
    public func unmount(_ spec: MountSpec, force: Bool) async throws {
        lock.lock(); defer { lock.unlock() }
        unmountCalls.append((spec.id, force))
        mounted.remove(spec.id)
    }
    public func isMounted(_ spec: MountSpec) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return mounted.contains(spec.id)
    }
    public func isHealthy(_ spec: MountSpec) async -> Bool {
        lock.lock(); defer { lock.unlock() }
        return healthById[spec.id] ?? true
    }
    /// Test helper to seed a pre-existing mount.
    public func seedMounted(_ id: String) {
        lock.lock(); defer { lock.unlock() }; mounted.insert(id)
    }
}
