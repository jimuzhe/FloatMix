import Foundation

/// Shared realtime parameters for one Process Tap session.
///
/// Aligned 32-bit Float loads/stores are atomic on Apple Silicon and Intel macOS.
/// UI thread writes targets; audio thread reads targets and updates smoothed values & peak.
final class RealtimeState: @unchecked Sendable {
    private let appGainPtr = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let masterGainPtr = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let peakLevelPtr = UnsafeMutablePointer<Float>.allocate(capacity: 1)

    /// Owned exclusively by the audio thread (stored here for session lifecycle).
    var smoothedGain: Float = 1
    let smoothingCoefficient: Float

    init(appGain: Float = 1, masterGain: Float = 1, smoothingCoefficient: Float = 0.05) {
        appGainPtr.initialize(to: appGain)
        masterGainPtr.initialize(to: masterGain)
        peakLevelPtr.initialize(to: 0)
        self.smoothedGain = appGain * masterGain
        self.smoothingCoefficient = smoothingCoefficient
    }

    deinit {
        appGainPtr.deinitialize(count: 1)
        appGainPtr.deallocate()
        masterGainPtr.deinitialize(count: 1)
        masterGainPtr.deallocate()
        peakLevelPtr.deinitialize(count: 1)
        peakLevelPtr.deallocate()
    }

    func setAppGain(_ value: Float) {
        appGainPtr.pointee = GainMath.clamp01(value)
    }

    func setMasterGain(_ value: Float) {
        masterGainPtr.pointee = GainMath.clamp01(value)
    }

    @inline(__always)
    func targetGain() -> Float {
        appGainPtr.pointee * masterGainPtr.pointee
    }

    @inline(__always)
    func storePeak(_ value: Float) {
        peakLevelPtr.pointee = value
    }

    func loadPeak() -> Float {
        peakLevelPtr.pointee
    }
}
