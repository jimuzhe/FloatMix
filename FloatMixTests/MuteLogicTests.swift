import XCTest
@testable import FloatMix

final class MuteLogicTests: XCTestCase {
    func testMutedOverridesAppGain() {
        let g = GainMath.effectiveGain(appGain: 1, masterGain: 1, isMuted: true)
        XCTAssertEqual(g, 0)
    }

    func testUnmutedUsesGains() {
        let g = GainMath.effectiveGain(appGain: 0.3, masterGain: 1, isMuted: false)
        XCTAssertEqual(g, 0.3, accuracy: 0.0001)
    }

    func testMasterZeroSilences() {
        let g = GainMath.effectiveGain(appGain: 1, masterGain: 0, isMuted: false)
        XCTAssertEqual(g, 0)
    }
}
