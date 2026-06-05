import Foundation

public struct Config: Codable, Equatable, Sendable {
    public var servers: [ServerProfile]
    public var mounts: [MountSpec]

    public init(servers: [ServerProfile] = [], mounts: [MountSpec] = []) {
        self.servers = servers; self.mounts = mounts
    }

    /// MountSpecs whose serverId has no matching ServerProfile.
    public var danglingMounts: [MountSpec] {
        let ids = Set(servers.map(\.id))
        return mounts.filter { !ids.contains($0.serverId) }
    }
}
