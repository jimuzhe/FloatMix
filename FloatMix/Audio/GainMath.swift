import Foundation

/// Pure gain / mute / clip utilities (safe for unit tests; no Core Audio dependency).
enum GainMath {
    /// effectiveSample = inputSample × appGain × masterGain
    @inline(__always)
    static func effectiveGain(appGain: Float, masterGain: Float, isMuted: Bool) -> Float {
        if isMuted { return 0 }
        return clamp01(appGain) * clamp01(masterGain)
    }

    @inline(__always)
    static func apply(sample: Float, gain: Float) -> Float {
        sample * gain
    }

    @inline(__always)
    static func clamp01(_ value: Float) -> Float {
        min(max(value, 0), 1)
    }

    @inline(__always)
    static func softClip(_ sample: Float) -> Float {
        min(max(sample, -1), 1)
    }

    @inline(__always)
    static func smooth(current: Float, target: Float, coefficient: Float) -> Float {
        current + (target - current) * coefficient
    }

    static func peakLevel(samples: UnsafePointer<Float>, count: Int) -> Float {
        var peak: Float = 0
        var i = 0
        while i < count {
            let a = abs(samples[i])
            if a > peak { peak = a }
            i += 1
        }
        return peak
    }
}
