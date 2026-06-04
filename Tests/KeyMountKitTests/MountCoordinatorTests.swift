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
}
