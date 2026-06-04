import Testing
import Foundation
@testable import KeyMountKit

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
        await coord.reconcile()
        #expect(mounter.mountCalls.map(\.id) == ["m"])
        #expect(coord.mountStates["m"] == .mounted)
    }

    @MainActor
    @Test func neverRetriesWhileAuthFailed() async {
        let (coord, mounter, reach, _) = makeCoordinator()
        reach.results["s"] = true
        mounter.failMountWith = .auth
        await coord.reconcile()
        #expect(coord.serverStates["s"] == .authFailed)
        #expect(coord.mountStates["m"] == .unmounted)

        // Even if the mount would now succeed, an authFailed server is skipped:
        // no further attempt until update(config:) clears the latch.
        mounter.failMountWith = nil
        await coord.reconcile()
        #expect(mounter.mountCalls.isEmpty)                // never successfully mounted
        #expect(coord.mountStates["m"] != .mounted)
        #expect(coord.serverStates["s"] == .authFailed)    // still latched

        // A config update (e.g. credential edit) clears the latch → retry succeeds.
        coord.update(config: coord.config)
        await coord.reconcile()
        #expect(mounter.mountCalls.map(\.id) == ["m"])
        #expect(coord.mountStates["m"] == .mounted)
    }

    @MainActor
    @Test func watchdogUnmountsOnlyAfterDebounce() async {
        var clock: TimeInterval = 100
        let (coord, mounter, reach, _) = makeCoordinator(now: { clock })
        reach.results["s"] = true
        await coord.reconcile()                       // mounted at t=100
        reach.results["s"] = false
        await coord.reconcile()                       // t=100 -> deadPending
        #expect(mounter.unmountCalls.count == 0)
        clock = 115                                    // 15s < 20s debounce
        await coord.reconcile()
        #expect(mounter.unmountCalls.count == 0)
        clock = 125                                    // 25s > 20s
        await coord.reconcile()
        #expect(mounter.unmountCalls.count == 1)
    }

    @MainActor
    @Test func serverReturnBeforeDebounceDoesNotUnmount() async {
        var clock: TimeInterval = 0
        let (coord, mounter, reach, _) = makeCoordinator(now: { clock })
        reach.results["s"] = true
        await coord.reconcile()                       // mounted
        reach.results["s"] = false
        await coord.reconcile()                       // deadPending
        clock = 5
        reach.results["s"] = true                      // back before 20s
        await coord.reconcile()
        #expect(mounter.unmountCalls.count == 0)
        #expect(coord.mountStates["m"] == .mounted)
    }

    @MainActor
    @Test func staleButReachableIsRemounted() async {
        let (coord, mounter, reach, _) = makeCoordinator()
        reach.results["s"] = true
        mounter.seedMounted("m")            // OS thinks it's mounted...
        mounter.healthById["m"] = false     // ...but health probe fails
        await coord.reconcile()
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
        await coord.reconcile()
        #expect(coord.mountStates["m1"] == .mountError(.accessDenied))
        #expect(coord.mountStates["m2"] == .mounted)
        #expect(mounter.mountCalls.map(\.id) == ["m2"])   // m1 threw before recording
        #expect(coord.serverStates["s"] == .online)       // share error ≠ server authFailed
    }
}
