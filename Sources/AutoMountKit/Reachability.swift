import Foundation

public protocol Reachability: Sendable {
    /// True if the server's host:port accepts a TCP connection within the probe timeout.
    func probe(_ server: ServerProfile) async -> Bool
}

/// Test double. Not used by the app.
public final class FakeReachability: Reachability, @unchecked Sendable {
    /// Map of ServerProfile.id -> reachable. Missing id defaults to false.
    public var results: [String: Bool] = [:]
    private let lock = NSLock()
    public init() {}

    public func probe(_ server: ServerProfile) async -> Bool {
        lock.lock(); defer { lock.unlock() }
        return results[server.id] ?? false
    }
}
