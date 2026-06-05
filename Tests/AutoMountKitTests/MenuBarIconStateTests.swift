import Testing
import Foundation
@testable import AutoMountKit

@Suite struct MenuBarIconStateTests {
    private let mounts = [
        MountSpec(id: "m", serverId: "s", name: "M", share: "sh", mountPoint: "~/m")
    ]

    @Test func healthyWhenAllMounted() {
        let state = MenuBarIconState.resolve(
            mounts: mounts, mountStates: ["m": .mounted], serverStates: ["s": .online])
        #expect(state == .healthy)
        #expect(state.systemImageName == "externaldrive.connected.to.line.below")
    }

    @Test func attentionWhenMounting() {
        #expect(MenuBarIconState.resolve(
            mounts: mounts, mountStates: ["m": .mounting], serverStates: ["s": .online]) == .attention)
    }

    @Test func attentionWhenDeadPending() {
        #expect(MenuBarIconState.resolve(
            mounts: mounts, mountStates: ["m": .deadPending(since: 0)], serverStates: ["s": .online]) == .attention)
    }

    @Test func attentionWhenStale() {
        #expect(MenuBarIconState.resolve(
            mounts: mounts, mountStates: ["m": .stale], serverStates: ["s": .online]) == .attention)
    }

    @Test func attentionWhenMountError() {
        #expect(MenuBarIconState.resolve(
            mounts: mounts, mountStates: ["m": .mountError(.accessDenied)], serverStates: ["s": .online]) == .attention)
    }

    @Test func attentionWhenAuthFailed() {
        let state = MenuBarIconState.resolve(
            mounts: mounts, mountStates: ["m": .unmounted], serverStates: ["s": .authFailed])
        #expect(state == .attention)
        #expect(state.systemImageName == "externaldrive.badge.exclamationmark")
    }

    @Test func attentionWhenUnmountedButServerOnline() {
        #expect(MenuBarIconState.resolve(
            mounts: mounts, mountStates: ["m": .unmounted], serverStates: ["s": .online]) == .attention)
    }

    @Test func idleWhenUnmountedAndOffline() {
        let state = MenuBarIconState.resolve(
            mounts: mounts, mountStates: ["m": .unmounted], serverStates: ["s": .offline])
        #expect(state == .idle)
        #expect(state.systemImageName == "externaldrive")
    }

    @Test func idleWhenUnmountedAndServerUnknownAtStartup() {
        // At launch nothing is mounted and the server hasn't been probed yet.
        // This is normal startup, not an error → idle, not attention.
        #expect(MenuBarIconState.resolve(
            mounts: mounts, mountStates: ["m": .unmounted], serverStates: ["s": .unknown]) == .idle)
    }

    @Test func idleWhenNoState() {
        #expect(MenuBarIconState.resolve(
            mounts: mounts, mountStates: [:], serverStates: [:]) == .idle)
    }

    @Test func idleWhenNoMountsConfigured() {
        #expect(MenuBarIconState.resolve(
            mounts: [], mountStates: [:], serverStates: [:]) == .idle)
    }

    @Test func attentionWhenMixedMountedAndErrored() {
        let two = [
            MountSpec(id: "m1", serverId: "s", name: "M1", share: "a", mountPoint: "~/a"),
            MountSpec(id: "m2", serverId: "s", name: "M2", share: "b", mountPoint: "~/b"),
        ]
        #expect(MenuBarIconState.resolve(
            mounts: two,
            mountStates: ["m1": .mounted, "m2": .mountError(.mountFailed)],
            serverStates: ["s": .online]) == .attention)
    }
}
