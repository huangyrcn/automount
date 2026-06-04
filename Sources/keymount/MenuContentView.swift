import SwiftUI
import KeyMountKit

struct MenuContentView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    private func glyph(_ id: String) -> String {
        switch model.coordinator.mountStates[id] {
        case .mounted: return "●"
        case .mounting, .deadPending, .stale: return "…"
        case .mountError: return "⚠︎"
        default: return "○"
        }
    }

    var body: some View {
        let config = model.coordinator.config
        ForEach(config.servers) { server in
            let online = model.coordinator.serverStates[server.id] != .offline
            let auth = model.coordinator.serverStates[server.id] == .authFailed
            Text("\(server.name) — \(auth ? "Bad credentials" : (online ? "Online" : "Offline"))")
            ForEach(config.mounts.filter { $0.serverId == server.id }) { spec in
                Button("\(glyph(spec.id)) \(spec.name)") {
                    NSWorkspace.shared.open(
                        URL(fileURLWithPath: (spec.mountPoint as NSString).expandingTildeInPath))
                }
            }
            Divider()
        }
        Button("Remount All") { Task { await model.coordinator.reconcile() } }
        Button("Preferences…") {
            // LSUIElement (.accessory) apps don't activate themselves, so the
            // Preferences window opens behind everything / unfocused and looks
            // like nothing happened. Bring the app forward, then open/focus it.
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "preferences")
        }
        Divider()
        Button("Quit") { NSApplication.shared.terminate(nil) }
    }
}
