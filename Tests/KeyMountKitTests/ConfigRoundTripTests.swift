import Testing
@testable import KeyMountKit

@Suite struct ConfigRoundTripTests {
    @Test func versionIsSet() {
        #expect(!KeyMount.version.isEmpty)
    }
}
