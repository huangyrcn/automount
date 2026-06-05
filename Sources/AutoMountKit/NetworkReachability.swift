import Foundation
import Network

public final class NetworkReachability: Reachability, @unchecked Sendable {
    private let timeout: TimeInterval
    public init(timeout: TimeInterval = 2.0) { self.timeout = timeout }

    public func probe(_ server: ServerProfile) async -> Bool {
        let host = NWEndpoint.Host(server.host)
        guard let port16 = UInt16(exactly: server.port),
              let port = NWEndpoint.Port(rawValue: port16) else { return false }
        let conn = NWConnection(host: host, port: port, using: .tcp)

        return await withCheckedContinuation { cont in
            let done = ManagedAtomicFlag()
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if done.testAndSet() { conn.cancel(); cont.resume(returning: true) }
                case .failed, .cancelled:
                    if done.testAndSet() { cont.resume(returning: false) }
                default: break
                }
            }
            conn.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + self.timeout) {
                if done.testAndSet() { conn.cancel(); cont.resume(returning: false) }
            }
        }
    }
}

/// Minimal one-shot flag so the continuation resumes exactly once.
final class ManagedAtomicFlag: @unchecked Sendable {
    private var fired = false
    private let lock = NSLock()
    /// Returns true the first time only.
    func testAndSet() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if fired { return false }
        fired = true; return true
    }
}
