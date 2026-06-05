import Testing
import Foundation
@testable import AutoMountKit

@Suite struct StateTransitionTests {
    @Test func mountStateEquatableWithReason() {
        #expect(MountState.mountError(.accessDenied) == .mountError(.accessDenied))
        #expect(MountState.mountError(.accessDenied) != .mountError(.shareNotFound))
    }

    @Test func isActiveReflectsMountedness() {
        #expect(MountState.mounted.isMounted)
        #expect(MountState.deadPending(since: 0).isMounted)
        #expect(!MountState.unmounted.isMounted)
        #expect(!MountState.mountError(.mountFailed).isMounted)
    }

    @Test func serverBlocksMountsWhenAuthFailed() {
        #expect(ServerState.authFailed.blocksMounts)
        #expect(!ServerState.online.blocksMounts)
    }

    @Test func appSettingsDefaults() {
        let s = AppSettings(defaults: UserDefaults(suiteName: "test-\(UUID())")!)
        #expect(s.tickInterval == 30)
        #expect(s.watchdogDebounce == 20)
        #expect(s.networkSettle == 3)
    }

    @Test func appSettingsPersistsOverride() {
        let d = UserDefaults(suiteName: "test-\(UUID())")!
        let s = AppSettings(defaults: d)
        s.tickInterval = 60
        #expect(AppSettings(defaults: d).tickInterval == 60)
    }
}
