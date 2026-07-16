import XCTest
@testable import FloatMix

final class GainMathTests: XCTestCase {
    func testEffectiveGainMute() {
        XCTAssertEqual(GainMath.effectiveGain(appGain: 0.8, masterGain: 1, isMuted: true), 0)
    }

    func testEffectiveGainProduct() {
        XCTAssertEqual(
            GainMath.effectiveGain(appGain: 0.5, masterGain: 0.5, isMuted: false),
            0.25,
            accuracy: 0.0001
        )
    }

    func testClamp01() {
        XCTAssertEqual(GainMath.clamp01(-1), 0)
        XCTAssertEqual(GainMath.clamp01(0.3), 0.3)
        XCTAssertEqual(GainMath.clamp01(2), 1)
    }

    func testSoftClip() {
        XCTAssertEqual(GainMath.softClip(1.5), 1)
        XCTAssertEqual(GainMath.softClip(-2), -1)
        XCTAssertEqual(GainMath.softClip(0.25), 0.25)
    }

    func testApply() {
        XCTAssertEqual(GainMath.apply(sample: 0.8, gain: 0.5), 0.4, accuracy: 0.0001)
    }

    func testSmoothMovesTowardTarget() {
        let next = GainMath.smooth(current: 0, target: 1, coefficient: 0.5)
        XCTAssertEqual(next, 0.5, accuracy: 0.0001)
    }

    func testPeakLevel() {
        var samples: [Float] = [0.1, -0.5, 0.25]
        samples.withUnsafeBufferPointer { buf in
            let peak = GainMath.peakLevel(samples: buf.baseAddress!, count: samples.count)
            XCTAssertEqual(peak, 0.5, accuracy: 0.0001)
        }
    }
}
