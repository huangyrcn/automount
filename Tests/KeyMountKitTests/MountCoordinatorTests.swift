import Testing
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
}
