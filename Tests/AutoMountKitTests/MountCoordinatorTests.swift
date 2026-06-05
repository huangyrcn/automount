import Testing
import Foundation
@testable import AutoMountKit

@Suite struct MountCoordinatorTests {
    @Test func fakeReachabilityReturnsProgrammedResult() async {
        let reach = FakeReachability()
        let server = ServerProfile(id: "s", name: "S", host: "h", username: "u")
        reach.results[server.id] = true
        #expect(await reach.probe(server) == true)
        reach.results[server.id] = false
        #expect(await reach.probe(server) == false)
    }

    @Test func fakeMounterRecordsCalls() async throws {
        let mounter = FakeMounter()
        let server = ServerProfile(id: "s", name: "S", host: "h", username: "u")
        let spec = MountSpec(id: "m", serverId: "s", name: "M", share: "sh", mountPoint: "~/m")
        try await mounter.mount(spec, on: server, password: "pw")
        #expect(mounter.mountCalls.map(\.id) == ["m"])
        #expect(mounter.isMounted(spec))
        try await mounter.unmount(spec, force: true)
        #expect(!mounter.isMounted(spec))
    }

    @MainActor
    private func makeCoordinator(now: @escaping () -> TimeInterval = { 0 })
        -> (MountCoordinator, FakeMounter, FakeReachability, InMemoryCredentialStore) {
        let server = ServerProfile(id: "s", name: "S", host: "h", username: "u")
        let spec = MountSpec(id: "m", serverId: "s", name: "M", share: "sh", mountPoint: "~/m")
        let config = Config(servers: [server], mounts: [spec])
        let mounter = FakeMounter(); let reach = FakeReachability()
        let creds = InMemoryCredentialStore(); try? creds.set("pw", for: server)
        let coord = MountCoordinator(config: config, mounter: mounter, reachability: reach,
            credentials: creds, settings: AppSettings(defaults: UserDefaults(suiteName: "c-\(UUID())")!),
            now: now)
        return (coord, mounter, reach, creds)
    }

    @MainActor
    @Test func mountsWhenReachableAndUnmounted() async {
        let (coord, mounter, reach, _) = makeCoordinator()
        reach.results["s"] = true
        _ = await coord.reconcile()
        #expect(mounter.mountCalls.map(\.id) == ["m"])
        #expect(coord.mountStates["m"] == .mounted)
    }

    @MainActor
    @Test func neverRetriesWhileAuthFailed() async {
        let (coord, mounter, reach, _) = makeCoordinator()
        reach.results["s"] = true
        mounter.failMountWith = .auth
        _ = await coord.reconcile()
        #expect(coord.serverStates["s"] == .authFailed)
        #expect(coord.mountStates["m"] == .unmounted)

        // Even if the mount would now succeed, an authFailed server is skipped:
        // no further attempt until update(config:) clears the latch.
        mounter.failMountWith = nil
        _ = await coord.reconcile()
        #expect(mounter.mountCalls.isEmpty)                // never successfully mounted
        #expect(coord.mountStates["m"] != .mounted)
        #expect(coord.serverStates["s"] == .authFailed)    // still latched

        // A config update (e.g. credential edit) clears the latch → retry succeeds.
        coord.update(config: coord.config)
        _ = await coord.reconcile()
        #expect(mounter.mountCalls.map(\.id) == ["m"])
        #expect(coord.mountStates["m"] == .mounted)
    }

    @MainActor
    @Test func firstOfflineReconcileMarksDeadPendingWithoutUnmount() async {
        // Contract the network-loss wiring depends on: a reconcile fired the
        // instant the path goes .unsatisfied must NOT force-unmount — it only
        // arms the watchdog. So the first offline pass leaves the share mounted
        // in .deadPending, and a brief blip that recovers before the debounce is
        // absorbed with zero unmount calls (covered by the test below).
        var clock: TimeInterval = 100
        let (coord, mounter, reach, _) = makeCoordinator(now: { clock })
        reach.results["s"] = true
        _ = await coord.reconcile()                       // mounted at t=100
        #expect(coord.mountStates["m"] == .mounted)

        reach.results["s"] = false
        _ = await coord.reconcile()                       // first offline pass (event-driven)
        #expect(mounter.unmountCalls.count == 0)      // never an instant unmount
        if case .deadPending = coord.mountStates["m"] {} else {
            Issue.record("expected .deadPending, got \(String(describing: coord.mountStates["m"]))")
        }

        // A second offline pass before the debounce (e.g. the periodic tick
        // landing right after the network event) must not re-stamp the clock or
        // unmount early.
        clock = 110                                   // 10s < 20s debounce
        _ = await coord.reconcile()
        #expect(mounter.unmountCalls.count == 0)
        clock = 125                                   // 25s > 20s, measured from t=100
        _ = await coord.reconcile()
        #expect(mounter.unmountCalls.count == 1)      // debounce honored, not reset
    }

    @MainActor
    @Test func watchdogUnmountsOnlyAfterDebounce() async {
        var clock: TimeInterval = 100
        let (coord, mounter, reach, _) = makeCoordinator(now: { clock })
        reach.results["s"] = true
        _ = await coord.reconcile()                       // mounted at t=100
        reach.results["s"] = false
        _ = await coord.reconcile()                       // t=100 -> deadPending
        #expect(mounter.unmountCalls.count == 0)
        clock = 115                                    // 15s < 20s debounce
        _ = await coord.reconcile()
        #expect(mounter.unmountCalls.count == 0)
        clock = 125                                    // 25s > 20s
        _ = await coord.reconcile()
        #expect(mounter.unmountCalls.count == 1)
    }

    @MainActor
    @Test func serverReturnBeforeDebounceDoesNotUnmount() async {
        var clock: TimeInterval = 0
        let (coord, mounter, reach, _) = makeCoordinator(now: { clock })
        reach.results["s"] = true
        _ = await coord.reconcile()                       // mounted
        reach.results["s"] = false
        _ = await coord.reconcile()                       // deadPending
        clock = 5
        reach.results["s"] = true                      // back before 20s
        _ = await coord.reconcile()
        #expect(mounter.unmountCalls.count == 0)
        #expect(coord.mountStates["m"] == .mounted)
    }

    @MainActor
    @Test func staleButReachableIsRemounted() async {
        let (coord, mounter, reach, _) = makeCoordinator()
        reach.results["s"] = true
        mounter.seedMounted("m")            // OS thinks it's mounted...
        mounter.healthById["m"] = false     // ...but health probe fails
        _ = await coord.reconcile()
        #expect(mounter.unmountCalls.first?.force == true)
        #expect(mounter.mountCalls.map(\.id) == ["m"])
        #expect(coord.mountStates["m"] == .mounted)
    }

    @MainActor
    @Test func oneShareErrorDoesNotBlockSibling() async {
        let server = ServerProfile(id: "s", name: "S", host: "h", username: "u")
        let m1 = MountSpec(id: "m1", serverId: "s", name: "M1", share: "a", mountPoint: "~/a")
        let m2 = MountSpec(id: "m2", serverId: "s", name: "M2", share: "b", mountPoint: "~/b")
        let creds = InMemoryCredentialStore(); try? creds.set("pw", for: server)
        let mounter = FakeMounter(); let reach = FakeReachability(); reach.results["s"] = true
        // m1 fails with a share-scoped error; m2 must still mount.
        mounter.failMountIdsWith["m1"] = .reason(.accessDenied)
        let coord = MountCoordinator(
            config: Config(servers: [server], mounts: [m1, m2]),
            mounter: mounter, reachability: reach, credentials: creds,
            settings: AppSettings(defaults: UserDefaults(suiteName: "x-\(UUID())")!))
        _ = await coord.reconcile()
        #expect(coord.mountStates["m1"] == .mountError(.accessDenied))
        #expect(coord.mountStates["m2"] == .mounted)
        #expect(mounter.mountCalls.map(\.id) == ["m2"])   // m1 threw before recording
        #expect(coord.serverStates["s"] == .online)       // share error ≠ server authFailed
    }

    @Test func parseSMBSourceHandlesStandardFormats() {
        // Full form: //user@host:port/share
        let r1 = NetFSMounter.parseSMBSource("//ray@192.168.1.178:445/workspace")
        #expect(r1?.host == "192.168.1.178")
        #expect(r1?.share == "workspace")

        // Bonjour name without port: //user@host/share
        let r2 = NetFSMounter.parseSMBSource("//ray@HNAS._smb._tcp.local/workspace")
        #expect(r2?.host == "HNAS._smb._tcp.local")
        #expect(r2?.share == "workspace")

        // No user: //host/share
        let r3 = NetFSMounter.parseSMBSource("//192.168.1.178/docs")
        #expect(r3?.host == "192.168.1.178")
        #expect(r3?.share == "docs")

        // Invalid inputs
        #expect(NetFSMounter.parseSMBSource("not-a-url") == nil)
        #expect(NetFSMounter.parseSMBSource("//host/") == nil)
        #expect(NetFSMounter.parseSMBSource("//host") == nil)
    }

    @MainActor
    @Test func overlappingReconcilesCoalesceToOneMount() async {
        // A probe that parks on first call lets us hold reconcile #1 in-flight
        // while we fire reconcile #2, which must hit the single-flight guard.
        let gate = GatedReachability()
        let server = ServerProfile(id: "s", name: "S", host: "h", username: "u")
        let spec = MountSpec(id: "m", serverId: "s", name: "M", share: "sh", mountPoint: "~/m")
        let creds = InMemoryCredentialStore(); try? creds.set("pw", for: server)
        let mounter = FakeMounter()
        let coord = MountCoordinator(
            config: Config(servers: [server], mounts: [spec]),
            mounter: mounter, reachability: gate, credentials: creds,
            settings: AppSettings(defaults: UserDefaults(suiteName: "g-\(UUID())")!))

        async let first = coord.reconcile()   // parks inside the gated probe
        await gate.waitUntilParked()
        // Coalesced caller now PARKS on a continuation (it no longer returns an
        // empty result), so fire it concurrently — it resumes once #1 drains.
        async let second = coord.reconcile()
        while coord.pendingWaiterCount == 0 { await Task.yield() }   // ensure it parked
        gate.release()                               // let #1 finish; redo runs one more pass
        let r1 = await first
        let r2 = await second

        // Exactly one successful mount despite two reconcile() calls.
        #expect(mounter.mountCalls.map(\.id) == ["m"])
        #expect(coord.mountStates["m"] == .mounted)
        // Both callers see the settled result; neither gets a bogus empty/failure.
        #expect(r1.failed.isEmpty)
        #expect(r2.failed.isEmpty)
    }

    @MainActor
    @Test func coalescedManualClickSeesRealFailureNotEmptySuccess() async {
        // Regression: a "Fix Mounts" (manual) click landing while a background
        // reconcile is in-flight must NOT return an empty result (which the UI
        // reads as success). It parks and is resumed with the real failure.
        let gate = GatedReachability()
        let server = ServerProfile(id: "s", name: "S", host: "h", username: "u")
        let spec = MountSpec(id: "m", serverId: "s", name: "M", share: "sh", mountPoint: "~/m")
        let creds = InMemoryCredentialStore(); try? creds.set("pw", for: server)
        let mounter = FakeMounter()
        mounter.failMountWith = .reason(.shareNotFound)   // every mount attempt fails
        let coord = MountCoordinator(
            config: Config(servers: [server], mounts: [spec]),
            mounter: mounter, reachability: gate, credentials: creds,
            settings: AppSettings(defaults: UserDefaults(suiteName: "gm-\(UUID())")!))

        async let first = coord.reconcile(reason: .automatic)   // parks in gated probe
        await gate.waitUntilParked()
        async let second = coord.reconcile(reason: .manual)     // coalesced manual click
        while coord.pendingWaiterCount == 0 { await Task.yield() }
        gate.release()
        _ = await first
        let manual = await second

        // The coalesced manual caller sees the real failure, not empty success.
        #expect(manual.failed.map(\.name) == ["M"])
        #expect(manual.failed.first?.reason == "share not found")
    }

    @MainActor
    @Test func manualUnlatchOnlyTouchesAuthFailedServers() async {
        // Manual mode must unlatch ONLY authFailed servers, leaving online/offline
        // servers' states untouched.
        let s1 = ServerProfile(id: "s1", name: "S1", host: "h1", username: "u")
        let s2 = ServerProfile(id: "s2", name: "S2", host: "h2", username: "u")
        let s3 = ServerProfile(id: "s3", name: "S3", host: "h3", username: "u")
        let m1 = MountSpec(id: "m1", serverId: "s1", name: "M1", share: "a", mountPoint: "~/a")
        let m2 = MountSpec(id: "m2", serverId: "s2", name: "M2", share: "b", mountPoint: "~/b")
        let m3 = MountSpec(id: "m3", serverId: "s3", name: "M3", share: "c", mountPoint: "~/c")
        let creds = InMemoryCredentialStore()
        try? creds.set("pw", for: s1); try? creds.set("pw", for: s2); try? creds.set("pw", for: s3)
        let mounter = FakeMounter(); let reach = FakeReachability()
        reach.results["s1"] = true   // authFailed candidate (reachable)
        reach.results["s2"] = true   // stays online
        reach.results["s3"] = false  // stays offline
        mounter.failMountIdsWith["m1"] = .auth   // s1 will latch authFailed
        let coord = MountCoordinator(
            config: Config(servers: [s1, s2, s3], mounts: [m1, m2, m3]),
            mounter: mounter, reachability: reach, credentials: creds,
            settings: AppSettings(defaults: UserDefaults(suiteName: "u-\(UUID())")!))

        _ = await coord.reconcile(reason: .automatic)
        #expect(coord.serverStates["s1"] == .authFailed)
        #expect(coord.serverStates["s2"] == .online)
        #expect(coord.serverStates["s3"] == .offline)

        // Fix creds, then manual reconcile: only s1 is unlatched + retried.
        mounter.failMountIdsWith["m1"] = nil
        _ = await coord.reconcile(reason: .manual)
        #expect(coord.serverStates["s1"] == .online)   // unlatched and remounted
        #expect(coord.mountStates["m1"] == .mounted)
        #expect(coord.serverStates["s2"] == .online)   // untouched
        #expect(coord.serverStates["s3"] == .offline)  // untouched
    }

    @MainActor
    @Test func reconcileReturnsEmptyResultWhenNothingToDo() async {
        let (coord, _, reach, _) = makeCoordinator()
        reach.results["s"] = false
        let result = await coord.reconcile()
        #expect(result.recovered.isEmpty)
        #expect(result.failed.isEmpty)
    }

    @MainActor
    @Test func reconcileResultReportsRecovery() async {
        let (coord, _, reach, _) = makeCoordinator()
        reach.results["s"] = true
        let result = await coord.reconcile()
        #expect(result.recovered == ["M"])
        #expect(result.failed.isEmpty)
    }

    @MainActor
    @Test func manualReconcileRetriesAuthFailed() async {
        let (coord, mounter, reach, _) = makeCoordinator()
        reach.results["s"] = true
        mounter.failMountWith = .auth
        let result1 = await coord.reconcile(reason: .automatic)
        #expect(coord.serverStates["s"] == .authFailed)
        #expect(result1.failed.map(\.name) == ["M"])

        // Automatic reconcile skips the latched server:
        mounter.failMountWith = nil
        let result2 = await coord.reconcile(reason: .automatic)
        #expect(result2.failed.isEmpty)
        #expect(mounter.mountCalls.isEmpty)  // never retried

        // Manual reconcile unlatches and retries — now succeeds:
        let result3 = await coord.reconcile(reason: .manual)
        #expect(mounter.mountCalls.map(\.id) == ["m"])
        #expect(coord.mountStates["m"] == .mounted)
        #expect(result3.recovered == ["M"])
        #expect(result3.failed.isEmpty)
    }

    @MainActor
    @Test func manualReconcileReLatchesOnPersistentAuthFailure() async {
        let (coord, mounter, reach, _) = makeCoordinator()
        reach.results["s"] = true
        mounter.failMountWith = .auth

        _ = await coord.reconcile(reason: .automatic)
        #expect(coord.serverStates["s"] == .authFailed)

        // Manual reconcile retries but creds are still bad → re-latches:
        let result2 = await coord.reconcile(reason: .manual)
        #expect(coord.serverStates["s"] == .authFailed)
        #expect(result2.failed.map(\.name) == ["M"])
    }

    @MainActor
    @Test func reconcileResultReportsMountError() async {
        let (coord, mounter, reach, _) = makeCoordinator()
        reach.results["s"] = true
        mounter.failMountWith = .reason(.shareNotFound)
        let result = await coord.reconcile()
        #expect(result.recovered.isEmpty)
        #expect(result.failed.count == 1)
        #expect(result.failed[0].name == "M")
        #expect(result.failed[0].reason == "share not found")
    }

    @MainActor
    @Test func reconcileResultReportsMissingCredential() async {
        let server = ServerProfile(id: "s", name: "S", host: "h", username: "u")
        let spec = MountSpec(id: "m", serverId: "s", name: "M", share: "sh", mountPoint: "~/m")
        let config = Config(servers: [server], mounts: [spec])
        let mounter = FakeMounter(); let reach = FakeReachability(); reach.results["s"] = true
        let creds = InMemoryCredentialStore()  // no credential set
        let coord = MountCoordinator(config: config, mounter: mounter, reachability: reach,
            credentials: creds, settings: AppSettings(defaults: UserDefaults(suiteName: "mc-\(UUID())")!))
        let result = await coord.reconcile()
        #expect(result.failed.count == 1)
        #expect(result.failed[0].reason == "missing credential")
    }
}

/// Reachability fake whose first probe suspends until `release()`, so a test can
/// hold one reconcile in-flight and observe coalescing of a second.
final class GatedReachability: Reachability, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var parked = false

    func probe(_ server: ServerProfile) async -> Bool {
        await withCheckedContinuation { c in
            lock.lock()
            if released { lock.unlock(); c.resume(); return }
            continuation = c; parked = true; lock.unlock()
        }
        return true
    }

    private var released = false
    func release() {
        lock.lock(); released = true
        let c = continuation; continuation = nil; lock.unlock()
        c?.resume()
    }

    func waitUntilParked() async {
        while true {
            lock.lock(); let p = parked; lock.unlock()
            if p { return }
            await Task.yield()
        }
    }
}
