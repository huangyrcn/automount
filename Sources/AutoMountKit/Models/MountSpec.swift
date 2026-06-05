import Foundation

public struct MountSpec: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var serverId: String
    public var name: String
    public var share: String
    public var mountPoint: String
    public var enabled: Bool

    public init(id: String, serverId: String, name: String,
                share: String, mountPoint: String, enabled: Bool = true) {
        self.id = id; self.serverId = serverId; self.name = name
        self.share = share; self.mountPoint = mountPoint; self.enabled = enabled
    }
}
