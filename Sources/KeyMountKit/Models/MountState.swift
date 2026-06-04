import Foundation

public enum MountErrorReason: Equatable, Sendable {
    case shareNotFound
    case accessDenied
    case mountpointBusy
    case mountFailed
}

public enum MountState: Equatable, Sendable {
    case unmounted
    case mounting
    case mounted
    case stale
    /// Mounted but its server is unreachable; `since` is a monotonic timestamp
    /// (seconds) used by the watchdog debounce.
    case deadPending(since: TimeInterval)
    case mountError(MountErrorReason)

    /// True when the OS still has a mount for this share (live or stale/dead).
    public var isMounted: Bool {
        switch self {
        case .mounted, .stale, .deadPending: return true
        case .unmounted, .mounting, .mountError: return false
        }
    }
}
