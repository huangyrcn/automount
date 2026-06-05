import Foundation

/// The three menu-bar icon states, derived purely from mount/server state.
/// The decision logic lives here (unit-testable); the SF Symbol mapping is the
/// only thing the view layer adds on top.
public enum MenuBarIconState: Equatable, Sendable {
    case healthy      // every enabled mount is mounted
    case attention    // something abnormal needs the user's attention
    case idle         // nothing mounted and nothing wrong (offline / no mounts yet)

    public var systemImageName: String {
        switch self {
        case .healthy:   return "externaldrive.connected.to.line.below"
        case .attention: return "externaldrive.badge.exclamationmark"
        case .idle:      return "externaldrive"
        }
    }

    /// Pure resolver. `mounts` is the full mount config; the dictionaries are the
    /// coordinator's current state keyed by `spec.id` / `server.id`.
    public static func resolve(mounts: [MountSpec],
                               mountStates: [String: MountState],
                               serverStates: [String: ServerState]) -> MenuBarIconState {
        let mountValues = mountStates.values
        let hasAbnormalMount = mountValues.contains { state in
            switch state {
            case .mounting, .deadPending, .stale, .mountError: return true
            case .unmounted, .mounted: return false
            }
        }
        let hasAuthFailed = serverStates.values.contains { $0 == .authFailed }
        // Unmounted while the server is online → it should be mounted: needs attention.
        // (Unmounted while offline/unknown is normal and stays idle.)
        let hasUnmountedButOnline = mounts.contains { spec in
            spec.enabled
            && mountStates[spec.id] == .unmounted
            && serverStates[spec.serverId] == .online
        }

        if hasAbnormalMount || hasAuthFailed || hasUnmountedButOnline { return .attention }
        if !mountValues.isEmpty && mountValues.allSatisfy({ $0 == .mounted }) { return .healthy }
        return .idle
    }
}
