import Foundation

public enum MountErrorReason: Equatable, Sendable, CustomStringConvertible {
    case shareNotFound
    case accessDenied
    case mountpointBusy
    /// The same share is already mounted at a different path (e.g. by Finder
    /// via a Bonjour name) and could not be unmounted non-forcefully.
    case conflictMount(path: String)
    case mountFailed

    public var description: String {
        switch self {
        case .shareNotFound: return "share not found"
        case .accessDenied: return "access denied"
        case .mountpointBusy: return "mount point not empty"
        case .conflictMount(let path):
            return "already mounted at \(path) — please eject first"
        case .mountFailed: return "mount failed"
        }
    }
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
