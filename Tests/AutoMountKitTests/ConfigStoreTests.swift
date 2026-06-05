import Testing
import Foundation
@testable import AutoMountKit

@Suite struct ConfigStoreTests {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("automount-test-\(UUID().uuidString)")
            .appendingPathComponent("config.json")
    }

    @Test func loadReturnsEmptyConfigWhenFileMissing() throws {
        let store = ConfigStore(url: tempURL())
        #expect(try store.load() == Config())
    }

    @Test func saveThenLoadRoundTrips() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = ConfigStore(url: url)
        let config = Config(
            servers: [ServerProfile(id: "s", name: "S", host: "h", username: "u")],
            mounts: [MountSpec(id: "m", serverId: "s", name: "M",
                               share: "sh", mountPoint: "~/m")]
        )
        try store.save(config)
        #expect(try store.load() == config)
    }
}
