import XCTest
@testable import FloatMix

final class MixerClipTests: XCTestCase {
    func testHardClipPreventsOverflow() {
        XCTAssertEqual(GainMath.softClip(1.2), 1)
        XCTAssertEqual(GainMath.softClip(-1.2), -1)
    }

    func testGainThenClip() {
        let raw = GainMath.apply(sample: 0.9, gain: 2) // would be 1.8 if gain > 1 allowed
        XCTAssertEqual(GainMath.softClip(raw), 1)
    }
}
