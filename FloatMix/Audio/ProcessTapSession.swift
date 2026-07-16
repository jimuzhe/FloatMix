import AudioToolbox
import CoreAudio
import Foundation

/// Context passed to the Core Audio IOProc. Must outlive AudioDeviceStart.
final class ProcessTapIOContext {
    let realtime: RealtimeState
    /// Frames * channels processed last callback (for health checks).
    var lastFrameCount: Int = 0
    var inputChannels: Int = 2
    var outputChannels: Int = 2
    /// True after we observed non-silent input from the tap at least once.
    private let sawInputPtr = UnsafeMutablePointer<UInt32>.allocate(capacity: 1)
    /// Callback counter (wraps). Useful to confirm IOProc is running.
    private let callbackCountPtr = UnsafeMutablePointer<UInt64>.allocate(capacity: 1)

    init(realtime: RealtimeState) {
        self.realtime = realtime
        sawInputPtr.initialize(to: 0)
        callbackCountPtr.initialize(to: 0)
    }

    deinit {
        sawInputPtr.deinitialize(count: 1)
        sawInputPtr.deallocate()
        callbackCountPtr.deinitialize(count: 1)
        callbackCountPtr.deallocate()
    }

    @inline(__always)
    func markSawInput() {
        sawInputPtr.pointee = 1
    }

    @inline(__always)
    func bumpCallback() {
        callbackCountPtr.pointee &+= 1
    }

    var sawInput: Bool { sawInputPtr.pointee != 0 }
    var callbackCount: UInt64 { callbackCountPtr.pointee }
}

/// One logical-app volume session:
/// App audio → Process Tap (muted) → Aggregate Device IOProc → gain → system output.
///
/// Mute notes (from CATapDescription.h):
/// - `.unmuted`: dry+wet double audio (useless for volume control)
/// - `.mutedWhenTapped`: original mutes only while another client *reads* the tap
/// - `.muted`: original is always muted for the tapped processes while the tap exists
///
/// We use `.muted` so volume 0 truly silences even if the read path is briefly flaky,
/// and so the only audible path is our gain-controlled wet path.
final class ProcessTapSession {
    private(set) var tapID: AudioObjectID = kAudioObjectUnknown
    private(set) var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private(set) var processInfo: ActiveProcessInfo
    private let instanceUUID: UUID
    private let tapUUID: UUID
    private let aggregateUID: String

    private var ioProcID: AudioDeviceIOProcID?
    private var ioContext: ProcessTapIOContext?
    private let realtime: RealtimeState
    private var isRunning = false

    var peakLevel: Float { realtime.loadPeak() }
    var isActive: Bool { isRunning }
    /// Whether the IOProc has observed non-zero tap input (wet path alive).
    var isReceivingAudio: Bool { ioContext?.sawInput ?? false }
    /// Whether the aggregate IOProc is being called.
    var isIOProcRunning: Bool { (ioContext?.callbackCount ?? 0) > 0 }

    init(
        processInfo: ActiveProcessInfo,
        appGain: Float,
        masterGain: Float
    ) {
        self.processInfo = processInfo
        self.instanceUUID = UUID()
        self.tapUUID = UUID()
        self.aggregateUID = "com.floatmix.aggregate.\(instanceUUID.uuidString.lowercased())"
        self.realtime = RealtimeState(appGain: appGain, masterGain: masterGain)
    }

    deinit {
        if isRunning || tapID != kAudioObjectUnknown || aggregateDeviceID != kAudioObjectUnknown {
            FMLog.error("ProcessTapSession deinit without full cleanup — forcing stop")
            try? stop()
        }
    }

    func setAppGain(_ value: Float) {
        realtime.setAppGain(value)
    }

    func setMasterGain(_ value: Float) {
        realtime.setMasterGain(value)
    }

    func start() throws {
        guard !isRunning else {
            throw AudioError.invalidState("Session already running")
        }
        guard !processInfo.objectIDs.isEmpty else {
            throw AudioError.invalidState("No process object IDs for session \(processInfo.sessionID)")
        }

        let outputDevice = try AudioDevice.defaultOutput()
        FMLog.info(
            "Starting session \(processInfo.sessionID) for \(processInfo.displayName) " +
            "pid=\(processInfo.primaryPID) objects=\(processInfo.objectIDs) " +
            "output=\(outputDevice.name) uid=\(outputDevice.uid)"
        )

        try createTap()
        do {
            try createAggregateDevice(outputDevice: outputDevice)
            try configureAggregateSampleRate(matching: outputDevice)
            try installIOProcAndStart()
            isRunning = true
            FMLog.info(
                "Session running: id=\(processInfo.sessionID) tap=\(tapID) " +
                "aggregate=\(aggregateDeviceID) uid=\(aggregateUID) " +
                "targetGain=\(realtime.targetGain()) mute=.muted"
            )
        } catch {
            FMLog.error("Session start failed, cleaning up: \(error)")
            try? stop()
            throw error
        }
    }

    func stop() throws {
        var firstError: Error?

        if let ioProcID, aggregateDeviceID != kAudioObjectUnknown {
            let stopStatus = AudioDeviceStop(aggregateDeviceID, ioProcID)
            if stopStatus != noErr {
                firstError = AudioError.osStatus(stopStatus, context: "AudioDeviceStop")
                FMLog.error("AudioDeviceStop failed: \(OSStatusFormatting.describe(stopStatus))")
            }
            let destroyProc = AudioDeviceDestroyIOProcID(aggregateDeviceID, ioProcID)
            if destroyProc != noErr {
                firstError = firstError ?? AudioError.osStatus(
                    destroyProc,
                    context: "AudioDeviceDestroyIOProcID"
                )
                FMLog.error("DestroyIOProcID failed: \(OSStatusFormatting.describe(destroyProc))")
            }
        }
        self.ioProcID = nil
        self.ioContext = nil

        if aggregateDeviceID != kAudioObjectUnknown {
            let status = AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            if status != noErr {
                firstError = firstError ?? AudioError.osStatus(
                    status,
                    context: "AudioHardwareDestroyAggregateDevice"
                )
                FMLog.error("DestroyAggregateDevice failed: \(OSStatusFormatting.describe(status))")
            } else {
                FMLog.info("Destroyed aggregate \(aggregateDeviceID)")
            }
            aggregateDeviceID = kAudioObjectUnknown
        }

        if tapID != kAudioObjectUnknown {
            let status = AudioHardwareDestroyProcessTap(tapID)
            if status != noErr {
                firstError = firstError ?? AudioError.osStatus(
                    status,
                    context: "AudioHardwareDestroyProcessTap"
                )
                FMLog.error("DestroyProcessTap failed: \(OSStatusFormatting.describe(status))")
            } else {
                FMLog.info("Destroyed process tap \(tapID)")
            }
            tapID = kAudioObjectUnknown
        }

        isRunning = false
        realtime.storePeak(0)

        if let firstError {
            throw firstError
        }
    }

    // MARK: - Setup

    private func createTap() throws {
        // Prefer only valid unique object IDs.
        let uniqueIDs = Array(Set(processInfo.objectIDs)).sorted()
        guard !uniqueIDs.isEmpty else {
            throw AudioError.invalidState("Empty process object list")
        }

        // Filter out unknown / zero IDs that would make CreateProcessTap fail silently-ish.
        let validIDs = uniqueIDs.filter { $0 != kAudioObjectUnknown && $0 != 0 }
        guard !validIDs.isEmpty else {
            throw AudioError.invalidState("No valid process object IDs")
        }

        let description = CATapDescription(stereoMixdownOfProcesses: validIDs)
        description.name = "FloatMix \(processInfo.displayName)"
        description.uuid = tapUUID
        // Keep private so we don't pollute system device lists.
        description.isPrivate = true
        // Critical: mute original hardware path for tapped processes.
        // `.muted` is stronger than `.mutedWhenTapped` (which only mutes while read).
        // Without this, lowering gain only attenuates the wet path while dry keeps playing.
        description.muteBehavior = .muted

        // Belt-and-suspenders: re-read and assert before create.
        guard description.muteBehavior == .muted else {
            throw AudioError.invalidState("Failed to set CATapDescription.muteBehavior = .muted")
        }

        var newTapID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &newTapID)
        if status != noErr {
            if status == Int32(kAudioHardwareIllegalOperationError)
                || status == Int32(kAudioHardwareNotRunningError)
                || status == Int32(kAudioHardwareBadDeviceError)
                || status == Int32(kAudioHardwareBadObjectError) {
                throw AudioError.permissionDenied(
                    "AudioHardwareCreateProcessTap failed: \(OSStatusFormatting.describe(status)). " +
                    "请在「系统设置 → 隐私与安全性 → 音频录制」允许 FloatMix。"
                )
            }
            try checkOSStatus(status, "AudioHardwareCreateProcessTap")
        }
        guard newTapID != kAudioObjectUnknown else {
            throw AudioError.invalidState("CreateProcessTap returned unknown ID")
        }
        tapID = newTapID

        // Re-apply mute via property after create (some OS builds only honor it this way).
        reassertMuteBehavior(using: description)

        // Confirm format as health signal.
        do {
            var formatAddress = AudioObjectProperty.address(kAudioTapPropertyFormat)
            let format: AudioStreamBasicDescription = try AudioObjectProperty.get(
                objectID: tapID,
                address: &formatAddress
            )
            FMLog.info(
                "Tap ready id=\(tapID) uuid=\(tapUUID.uuidString) " +
                "sr=\(format.mSampleRate) ch=\(format.mChannelsPerFrame) " +
                "bits=\(format.mBitsPerChannel) flags=\(format.mFormatFlags) " +
                "mute=.muted processes=\(validIDs)"
            )
        } catch {
            FMLog.error("Unable to read tap format: \(error)")
        }
    }

    private func reassertMuteBehavior(using description: CATapDescription) {
        description.muteBehavior = .muted
        var address = AudioObjectProperty.address(kAudioTapPropertyDescription)
        var ref: CFTypeRef = description
        let size = UInt32(MemoryLayout<CFTypeRef>.size)
        let status = withUnsafeMutablePointer(to: &ref) { ptr -> OSStatus in
            AudioObjectSetPropertyData(tapID, &address, 0, nil, size, ptr)
        }
        if status != noErr {
            // Non-fatal: create-time mute is the primary path.
            FMLog.error(
                "Could not reassert tap mute via kAudioTapPropertyDescription: " +
                OSStatusFormatting.describe(status)
            )
        } else {
            FMLog.info("Reasserted muteBehavior=.muted on tap \(tapID)")
        }

        // Read back if possible.
        do {
            var getAddress = AudioObjectProperty.address(kAudioTapPropertyDescription)
            let current: CATapDescription = try AudioObjectProperty.getCFProperty(
                objectID: tapID,
                address: &getAddress
            )
            FMLog.info(
                "Tap description muteBehavior raw=\(current.muteBehavior.rawValue) " +
                "(1=muted, 2=mutedWhenTapped, 0=unmuted) uuid=\(current.uuid.uuidString)"
            )
        } catch {
            FMLog.error("Unable to read back tap description: \(error)")
        }
    }

    private func createAggregateDevice(outputDevice: AudioDevice) throws {
        // UID string must match CATapDescription.uuid exactly (canonical UUID string).
        let tapUIDString = tapUUID.uuidString

        let subDevice: [String: Any] = [
            kAudioSubDeviceUIDKey: outputDevice.uid,
            kAudioSubDeviceDriftCompensationKey: true,
            kAudioSubDeviceDriftCompensationQualityKey: kAudioAggregateDriftCompensationMaxQuality
        ]

        let tapEntry: [String: Any] = [
            kAudioSubTapUIDKey: tapUIDString,
            kAudioSubTapDriftCompensationKey: true,
            kAudioSubTapDriftCompensationQualityKey: kAudioAggregateDriftCompensationMaxQuality
        ]

        // Build aggregate: real output as main/clock + process tap as input source.
        var description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "FloatMix \(processInfo.displayName) \(instanceUUID.uuidString.prefix(8))",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceMainSubDeviceKey: outputDevice.uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [subDevice],
            kAudioAggregateDeviceTapListKey: [tapEntry]
        ]

        // Clock from physical output — important for stable IO + tap read.
        description[kAudioAggregateDeviceClockDeviceKey] = outputDevice.uid

        var newAggregate = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &newAggregate)
        try checkOSStatus(status, "AudioHardwareCreateAggregateDevice")
        guard newAggregate != kAudioObjectUnknown else {
            throw AudioError.invalidState("CreateAggregateDevice returned unknown ID")
        }
        aggregateDeviceID = newAggregate
        FMLog.info(
            "Created aggregate \(newAggregate) output=\(outputDevice.uid) tapUID=\(tapUIDString)"
        )
    }

    private func configureAggregateSampleRate(matching outputDevice: AudioDevice) throws {
        // Align aggregate nominal sample rate with the physical output.
        let outFormat = try outputDevice.streamFormat(scope: kAudioObjectPropertyScopeOutput)
        var sampleRate = outFormat.mSampleRate
        var address = AudioObjectProperty.address(kAudioDevicePropertyNominalSampleRate)
        do {
            try AudioObjectProperty.set(
                objectID: aggregateDeviceID,
                address: &address,
                value: sampleRate
            )
            FMLog.info("Set aggregate sample rate to \(sampleRate)")
        } catch {
            // Non-fatal on some devices.
            FMLog.error("Could not set aggregate sample rate: \(error)")
        }
    }

    private func installIOProcAndStart() throws {
        let context = ProcessTapIOContext(realtime: realtime)

        do {
            var inAddress = AudioObjectProperty.address(
                kAudioDevicePropertyStreamFormat,
                scope: kAudioObjectPropertyScopeInput
            )
            if let inFormat: AudioStreamBasicDescription = try? AudioObjectProperty.get(
                objectID: aggregateDeviceID,
                address: &inAddress
            ) {
                context.inputChannels = max(1, Int(inFormat.mChannelsPerFrame))
                FMLog.info(
                    "Aggregate input: \(inFormat.mSampleRate) Hz ch=\(inFormat.mChannelsPerFrame) " +
                    "bits=\(inFormat.mBitsPerChannel) flags=\(inFormat.mFormatFlags)"
                )
            }

            var outAddress = AudioObjectProperty.address(
                kAudioDevicePropertyStreamFormat,
                scope: kAudioObjectPropertyScopeOutput
            )
            if let outFormat: AudioStreamBasicDescription = try? AudioObjectProperty.get(
                objectID: aggregateDeviceID,
                address: &outAddress
            ) {
                context.outputChannels = max(1, Int(outFormat.mChannelsPerFrame))
                FMLog.info(
                    "Aggregate output: \(outFormat.mSampleRate) Hz ch=\(outFormat.mChannelsPerFrame) " +
                    "bits=\(outFormat.mBitsPerChannel) flags=\(outFormat.mFormatFlags)"
                )
            }
        }

        ioContext = context
        let unmanaged = Unmanaged.passUnretained(context)

        var procID: AudioDeviceIOProcID?
        let createStatus = AudioDeviceCreateIOProcID(
            aggregateDeviceID,
            processTapIOProc,
            unmanaged.toOpaque(),
            &procID
        )
        try checkOSStatus(createStatus, "AudioDeviceCreateIOProcID")
        guard let procID else {
            throw AudioError.invalidState("IOProcID was nil after create")
        }
        ioProcID = procID

        let startStatus = AudioDeviceStart(aggregateDeviceID, procID)
        try checkOSStatus(startStatus, "AudioDeviceStart(aggregate)")
        FMLog.info("AudioDeviceStart OK for aggregate \(aggregateDeviceID)")
    }
}

// MARK: - Real-time IOProc

/// Real-time constraints: no allocations, no locks, no logging, no disk, no SwiftUI.
private func processTapIOProc(
    inDevice: AudioObjectID,
    inNow: UnsafePointer<AudioTimeStamp>,
    inInputData: UnsafePointer<AudioBufferList>,
    inInputTime: UnsafePointer<AudioTimeStamp>,
    outOutputData: UnsafeMutablePointer<AudioBufferList>,
    inOutputTime: UnsafePointer<AudioTimeStamp>,
    inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let inClientData else { return noErr }
    let context = Unmanaged<ProcessTapIOContext>.fromOpaque(inClientData).takeUnretainedValue()
    let realtime = context.realtime
    context.bumpCallback()

    let inputBuffers = UnsafeMutableAudioBufferListPointer(
        UnsafeMutablePointer(mutating: inInputData)
    )
    let outputBuffers = UnsafeMutableAudioBufferListPointer(outOutputData)

    // Default: silence all outputs if anything is wrong.
    guard !outputBuffers.isEmpty else { return noErr }

    let target = realtime.targetGain()
    var gain = realtime.smoothedGain
    let coeff = realtime.smoothingCoefficient
    var peak: Float = 0
    var sawEnergy = false
    var processed = 0

    // Fast path: single interleaved buffer in + out (typical stereo mixdown tap).
    if inputBuffers.count >= 1,
       outputBuffers.count >= 1,
       let inRaw = inputBuffers[0].mData,
       let outRaw = outputBuffers[0].mData,
       inputBuffers[0].mDataByteSize > 0,
       outputBuffers[0].mDataByteSize > 0 {
        let inFloatCount = Int(inputBuffers[0].mDataByteSize) / MemoryLayout<Float>.size
        let outFloatCount = Int(outputBuffers[0].mDataByteSize) / MemoryLayout<Float>.size
        let count = min(inFloatCount, outFloatCount)
        let input = inRaw.assumingMemoryBound(to: Float.self)
        let output = outRaw.assumingMemoryBound(to: Float.self)

        // If multi-buffer non-interleaved (one channel per buffer), mix/gain each pair.
        if inputBuffers.count > 1, outputBuffers.count > 1 {
            let bufferPairs = min(inputBuffers.count, outputBuffers.count)
            var b = 0
            while b < bufferPairs {
                guard let iRaw = inputBuffers[b].mData, let oRaw = outputBuffers[b].mData else {
                    b += 1
                    continue
                }
                let iCount = Int(inputBuffers[b].mDataByteSize) / MemoryLayout<Float>.size
                let oCount = Int(outputBuffers[b].mDataByteSize) / MemoryLayout<Float>.size
                let n = min(iCount, oCount)
                let iPtr = iRaw.assumingMemoryBound(to: Float.self)
                let oPtr = oRaw.assumingMemoryBound(to: Float.self)
                var i = 0
                while i < n {
                    gain += (target - gain) * coeff
                    let s = iPtr[i]
                    if s > 1e-5 || s < -1e-5 { sawEnergy = true }
                    var sample = s * gain
                    if sample > 1 { sample = 1 }
                    if sample < -1 { sample = -1 }
                    oPtr[i] = sample
                    let a = sample >= 0 ? sample : -sample
                    if a > peak { peak = a }
                    i += 1
                }
                if oCount > n {
                    var j = n
                    while j < oCount {
                        oPtr[j] = 0
                        j += 1
                    }
                }
                processed += n
                b += 1
            }
        } else {
            var i = 0
            while i < count {
                gain += (target - gain) * coeff
                let s = input[i]
                if s > 1e-5 || s < -1e-5 { sawEnergy = true }
                var sample = s * gain
                if sample > 1 { sample = 1 }
                if sample < -1 { sample = -1 }
                output[i] = sample
                let a = sample >= 0 ? sample : -sample
                if a > peak { peak = a }
                i += 1
            }
            if outFloatCount > count {
                var j = count
                while j < outFloatCount {
                    output[j] = 0
                    j += 1
                }
            }
            processed = count

            // Silence remaining output buffers (extra channels / devices).
            if outputBuffers.count > 1 {
                var b = 1
                while b < outputBuffers.count {
                    if let data = outputBuffers[b].mData {
                        memset(data, 0, Int(outputBuffers[b].mDataByteSize))
                    }
                    b += 1
                }
            }
        }
    } else {
        // No usable input — write silence so we don't play garbage.
        // Original process path should already be muted via CATapMuteBehavior.muted.
        silenceABL(outOutputData)
        processed = 0
    }

    if sawEnergy {
        context.markSawInput()
    }

    context.lastFrameCount = processed
    realtime.smoothedGain = gain
    realtime.storePeak(peak)
    return noErr
}

@inline(__always)
private func silenceABL(_ outputList: UnsafeMutablePointer<AudioBufferList>) {
    let buffers = UnsafeMutableAudioBufferListPointer(outputList)
    for buffer in buffers {
        if let data = buffer.mData {
            memset(data, 0, Int(buffer.mDataByteSize))
        }
    }
}
