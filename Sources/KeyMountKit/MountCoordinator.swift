import Foundation

public enum ReconcileReason { case automatic, manual }

public struct ReconcileResult: Sendable {
    public var recovered: [String] = []
    public var failed: [(name: String, reason: String)] = []
    public init() {}
}

@MainActor
public final class MountCoordinator: ObservableObject {
    @Published public private(set) var serverStates: [String: ServerState] = [:]
    @Published public private(set) var mountStates: [String: MountState] = [:]

    public private(set) var config: Config
    private let mounter: Mounter
    private let reachability: Reachability
    private let credentials: CredentialStore
    private let settings: AppSettings
    private let now: () -> TimeInterval
    /// Called once when a server/mount first enters an error state (for notifications).
    public var onError: ((String) -> Void)?

    public init(config: Config, mounter: Mounter, reachability: Reachability,
                credentials: CredentialStore, settings: AppSettings,
                now: @escaping () -> TimeInterval = { Date().timeIntervalSinceReferenceDate }) {
        self.config = config; self.mounter = mounter
        self.reachability = reachability; self.credentials = credentials
        self.settings = settings; self.now = now
    }

    /// Replacing config (e.g. after a credential or server edit) clears latched
    /// error states so a previously authFailed server is retried on next reconcile.
    public func update(config: Config) {
        self.config = config
        for (id, state) in serverStates where state == .authFailed {
            serverStates[id] = .unknown
            clearErrorGuard(id)
        }
    }

    // Reconcile is single-flight: every `await` inside suspends the actor, so two
    // overlapping triggers (launch / network-settle / wake / tick) could otherwise
    // interleave and both mount the same share. A trigger arriving mid-reconcile
    // sets `redoRequested`, and we run one more pass when the current one finishes.
    private var reconciling = false
    private var redoRequested = false

    public func reconcile(reason: ReconcileReason = .automatic) async -> ReconcileResult {
        if reconciling { redoRequested = true; return ReconcileResult() }
        reconciling = true
        defer { reconciling = false }
        var result = ReconcileResult()
        repeat {
            redoRequested = false
            let pass = await reconcileOnce(reason: reason)
            result.recovered.append(contentsOf: pass.recovered)
            result.failed.append(contentsOf: pass.failed)
        } while redoRequested
        return result
    }

    private func reconcileOnce(reason: ReconcileReason) async -> ReconcileResult {
        var result = ReconcileResult()

        // Manual mode: temporarily unlatch authFailed so credentials are retried.
        if reason == .manual {
            for (id, state) in serverStates where state == .authFailed {
                serverStates[id] = .unknown
                clearErrorGuard(id)
            }
        }

        for server in config.servers {
            let mounts = config.mounts.filter { $0.serverId == server.id && $0.enabled }

            // Probe BEFORE the auth-block check: a mounted share whose server is
            // both authFailed and now offline must still reach the watchdog,
            // otherwise it stays a hung mount — the exact thing we prevent.
            let up = await reachability.probe(server)
            if !up {
                serverStates[server.id] = .offline
                await handleOffline(mounts)
                continue
            }

            // Server is reachable. Don't retry a server whose credentials already
            // failed; wait for update(config:) (a credential edit) to clear the
            // latch. (Reachable → no mounts to clean up here.)
            if serverStates[server.id]?.blocksMounts == true { continue }

            guard let password = (try? credentials.get(for: server)) ?? nil else {
                serverStates[server.id] = .authFailed
                emitErrorOnce(server.id, "\(server.name): missing credential")
                for spec in mounts { result.failed.append((name: spec.name, reason: "missing credential")) }
                continue
            }
            serverStates[server.id] = .online
            for spec in mounts {
                let mountResult = await reconcileMount(spec, server, password)
                switch mountResult {
                case .recovered: result.recovered.append(spec.name)
                case .failed(let r): result.failed.append((name: spec.name, reason: r))
                case .noop: break
                }
            }
        }
        return result
    }

    private func handleOffline(_ mounts: [MountSpec]) async {
        for spec in mounts where mounter.isMounted(spec) {
            switch mountStates[spec.id] {
            case .deadPending(let since):
                if now() - since > settings.watchdogDebounce {
                    try? await mounter.unmount(spec, force: true)
                    mountStates[spec.id] = .unmounted
                }
            default:
                mountStates[spec.id] = .deadPending(since: now())
            }
        }
    }

    private enum MountReconcileResult {
        case recovered
        case failed(String)
        case noop
    }

    private func reconcileMount(_ spec: MountSpec, _ server: ServerProfile,
                               _ password: String) async -> MountReconcileResult {
        // Server came back: clear any deadPending without unmounting if still healthy.
        if case .deadPending = mountStates[spec.id], mounter.isMounted(spec) {
            if await mounter.isHealthy(spec) { mountStates[spec.id] = .mounted; return .noop }
        }
        if mounter.isMounted(spec) {
            if await mounter.isHealthy(spec) { mountStates[spec.id] = .mounted; return .noop }
            mountStates[spec.id] = .stale
            try? await mounter.unmount(spec, force: true)
        }
        return await performMount(spec, server, password)
    }

    private func performMount(_ spec: MountSpec, _ server: ServerProfile,
                             _ password: String) async -> MountReconcileResult {
        mountStates[spec.id] = .mounting
        do {
            try await mounter.mount(spec, on: server, password: password)
            mountStates[spec.id] = .mounted
            clearErrorGuard(spec.id); clearErrorGuard(server.id)  // recovered → allow future notify
            return .recovered
        } catch MountFailure.auth {
            serverStates[server.id] = .authFailed
            mountStates[spec.id] = .unmounted
            emitErrorOnce(server.id, "\(server.name): bad credentials")
            return .failed("bad credentials")
        } catch MountFailure.reason(let r) {
            mountStates[spec.id] = .mountError(r)
            emitErrorOnce(spec.id, "\(spec.name): \(r)")
            return .failed(r.description)
        } catch {
            mountStates[spec.id] = .mountError(.mountFailed)
            emitErrorOnce(spec.id, "\(spec.name): mount failed")
            return .failed("mount failed")
        }
    }

    private var notified: Set<String> = []
    private func emitErrorOnce(_ key: String, _ message: String) {
        guard !notified.contains(key) else { return }
        notified.insert(key); onError?(message)
    }
    /// Clear the once-only guard when a key recovers (called on successful mount).
    public func clearErrorGuard(_ key: String) { notified.remove(key) }
}
