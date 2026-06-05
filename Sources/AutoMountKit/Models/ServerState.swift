public enum ServerState: Equatable, Sendable {
    case unknown
    case online
    case offline
    case authFailed

    /// When true, no share on this server should be (re)mounted.
    public var blocksMounts: Bool { self == .authFailed }
}
