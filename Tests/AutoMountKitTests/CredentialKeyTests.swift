import Testing
@testable import AutoMountKit

@Suite struct CredentialKeyTests {
    @Test func accountKeyIncludesUserHostPort() {
        let server = ServerProfile(id: "s", name: "S", host: "nas.local",
                                   port: 445, username: "ray")
        #expect(credentialAccount(for: server) == "smb:ray@nas.local:445")
    }

    @Test func inMemoryStoreRoundTrips() throws {
        let store = InMemoryCredentialStore()
        let server = ServerProfile(id: "s", name: "S", host: "h", port: 22, username: "u")
        try store.set("secret", for: server)
        #expect(try store.get(for: server) == "secret")
        try store.delete(for: server)
        #expect(try store.get(for: server) == nil)
    }
}
