import SwiftUI
import KeyMountKit
import Network
import Combine

@MainActor
final class AppModel: ObservableObject {
    let coordinator: MountCoordinator
    private let store = ConfigStore()
    private let settings = AppSettings()
    private let monitor = NWPathMonitor()
    private var ticker: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init() {
        let config = (try? store.load()) ?? Config()
        coordinator = MountCoordinator(
            config: config, mounter: NetFSMounter(),
            reachability: NetworkReachability(),
            credentials: KeychainCredentialStore(), settings: settings)
        coordinator.onError = { Notifier.postError($0) }
        coordinator.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        Notifier.requestAuthorization()
        start()
    }

    private func start() {
        Task { _ = await coordinator.reconcile() }                 // launch trigger
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            if path.status == .satisfied {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds:
                        UInt64(self.settings.networkSettle * 1_000_000_000))   // settle
                    _ = await self.coordinator.reconcile()
                }
            } else {
                // Network became unavailable. Reconcile now so offline servers
                // start the watchdog debounce immediately instead of waiting up
                // to a full tick (~30s) to be noticed. This is NOT an instant
                // unmount: reconcile()/handleOffline only marks the share
                // deadPending on this first offline pass and force-unmounts only
                // once the debounce window has elapsed — so a brief Wi-Fi blip is
                // still absorbed, but a real disconnect is cleaned up sooner.
                Task { @MainActor in _ = await self.coordinator.reconcile() }
            }
        }
        monitor.start(queue: .global())
        NotificationCenter.default.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil,
            queue: .main) { [weak self] _ in                    // wake trigger
                Task { @MainActor in _ = await self?.coordinator.reconcile() }
            }
        ticker = Task { [weak self] in                          // periodic tick
            while !Task.isCancelled {
                guard let self else { return }
                try? await Task.sleep(nanoseconds:
                    UInt64(self.settings.tickInterval * 1_000_000_000))
                _ = await self.coordinator.reconcile()
            }
        }
    }

    func reloadConfig() {
        if let c = try? store.load() { coordinator.update(config: c) }
        Task { _ = await coordinator.reconcile() }
    }

    var menuBarIcon: String {
        let mountValues = coordinator.mountStates.values
        let serverValues = coordinator.serverStates.values
        let hasAbnormal = mountValues.contains { state in
            switch state {
            case .mounting, .deadPending, .stale, .mountError: return true
            case .unmounted: return false  // unmounted with server offline is normal
            case .mounted: return false
            }
        } || serverValues.contains { $0 == .authFailed }
        // Also abnormal: unmounted shares while their server is online (should be mounted)
        let hasUnmountedButOnline = coordinator.config.mounts.contains { spec in
            spec.enabled
            && coordinator.mountStates[spec.id] == .unmounted
            && coordinator.serverStates[spec.serverId] == .online
        }

        if hasAbnormal || hasUnmountedButOnline { return "externaldrive.badge.exclamationmark" }
        if mountValues.allSatisfy({ $0 == .mounted }) && !mountValues.isEmpty {
            return "externaldrive.connected.to.line.below"
        }
        return "externaldrive"
    }
}

struct KeyMountApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        MenuBarExtra("KeyMount", systemImage: model.menuBarIcon) {
            MenuContentView().environmentObject(model)
        }
        .menuBarExtraStyle(.menu)

        Window("KeyMount Preferences", id: "preferences") {
            PreferencesView().environmentObject(model)
        }
        .windowResizability(.contentSize)
    }
}
