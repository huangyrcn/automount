import Testing
@testable import KeyMountKit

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
}
