import Testing
import Foundation
@testable import AutoMountKit

@Suite struct ConfigRoundTripTests {
    @Test func configEncodesAndDecodesUnchanged() throws {
        let config = Config(
            servers: [ServerProfile(id: "home-nas", name: "Home NAS",
                                    host: "nas.local", port: 445, username: "ray")],
            mounts: [MountSpec(id: "workspace", serverId: "home-nas", name: "Workspace",
                               share: "workspace", mountPoint: "~/workspace", enabled: true)]
        )
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(Config.self, from: data)
        #expect(decoded == config)
    }

    @Test func portDefaultsTo445WhenMissing() throws {
        let json = """
        {"servers":[{"id":"s","name":"S","host":"h","username":"u"}],"mounts":[]}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(Config.self, from: json)
        #expect(decoded.servers.first?.port == 445)
    }
}
