import SwiftUI
import AutoMountKit

struct MenuContentView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    private func label(_ id: String) -> String {
        switch model.coordinator.mountStates[id] {
        case .mounted: return "✓"
        case .mounting: return "⏳"
        case .deadPending: return "⏳"
        case .stale: return "↻"
        case .mountError: return "✗"
        default: return "○"
        }
    }

    private func detail(_ id: String) -> String? {
        switch model.coordinator.mountStates[id] {
        case .deadPending: return "reconnecting"
        case .stale: return "stale"
        case .mountError(let reason): return reason.description
        default: return nil
        }
    }

    var body: some View {
        let config = model.coordinator.config
        ForEach(config.servers) { server in
            let serverState = model.coordinator.serverStates[server.id]
            let stateText = serverState == .authFailed ? "✗ Bad credentials"
                          : serverState == .online ? "Online"
                          : serverState == .unknown ? "Checking…"
                          : "Offline"
            Text("\(server.name) — \(stateText)")
            ForEach(config.mounts.filter { $0.serverId == server.id }) { spec in
                let d = detail(spec.id)
                Button(d.map { "\(label(spec.id)) \(spec.name) (\($0))" }
                        ?? "\(label(spec.id)) \(spec.name)") {
                    NSWorkspace.shared.open(
                        URL(fileURLWithPath: (spec.mountPoint as NSString).expandingTildeInPath))
                }
            }
            Divider()
        }
        Button("Fix Mounts") {
            Task {
                let result = await model.coordinator.reconcile(reason: .manual)
                if !result.failed.isEmpty {
                    let msg = result.failed.map { "\($0.name): \($0.reason)" }.joined(separator: "\n")
                    Notifier.postError("Fix Mounts:\n\(msg)")
                }
            }
        }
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
