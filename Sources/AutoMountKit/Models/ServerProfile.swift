import Foundation

public struct ServerProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var host: String
    public var port: Int
    public var username: String

    public init(id: String, name: String, host: String, port: Int = 445, username: String) {
        self.id = id; self.name = name; self.host = host
        self.port = port; self.username = username
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        host = try c.decode(String.self, forKey: .host)
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 445
        username = try c.decode(String.self, forKey: .username)
    }
}
