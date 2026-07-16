import AudioToolbox
import CoreAudio
import Foundation

/// Controls and observes the **system** default-output volume (macOS master volume),
/// using public Core Audio properties — not per-app Process Tap gain.
final class SystemVolumeController: @unchecked Sendable {
    private let lock = NSLock()
    private let callbackQueue: DispatchQueue
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var observedDeviceID: AudioObjectID = kAudioObjectUnknown
    private var onChange: ((Float, Bool) -> Void)?
    private var isListening = false
    /// Suppress echo while we ourselves write volume.
    private var isSetting = false

    init(callbackQueue: DispatchQueue = .main) {
        self.callbackQueue = callbackQueue
    }

    deinit {
        stop()
    }

    // MARK: - Public API

    func start(onChange: @escaping (Float, Bool) -> Void) {
        lock.lock()
        self.onChange = onChange
        let already = isListening
        isListening = true
        lock.unlock()

        if !already {
            attachDefaultDeviceListener()
        }
        reattachToDefaultOutput()
        emitCurrent()
    }

    func stop() {
        lock.lock()
        isListening = false
        onChange = nil
        lock.unlock()
        detachDeviceListeners()
        detachDefaultDeviceListener()
    }

    /// Scalar 0...1 system output volume.
    func currentVolume() -> Float {
        guard let deviceID = try? defaultOutputID() else { return 0 }
        return (try? readVolume(deviceID: deviceID)) ?? 0
    }

    func isMuted() -> Bool {
        guard let deviceID = try? defaultOutputID() else { return false }
        return (try? readMute(deviceID: deviceID)) ?? false
    }

    func setVolume(_ value: Float) throws {
        let clamped = GainMath.clamp01(value)
        let deviceID = try defaultOutputID()
        lock.lock()
        isSetting = true
        lock.unlock()
        defer {
            lock.lock()
            isSetting = false
            lock.unlock()
        }
        try writeVolume(deviceID: deviceID, value: clamped)
        // Raising volume above 0 should clear hardware mute when possible.
        if clamped > 0.001, let muted = try? readMute(deviceID: deviceID), muted {
            try? writeMute(deviceID: deviceID, muted: false)
        }
        FMLog.info("System volume set to \(clamped) on device \(deviceID)")
    }

    func setMuted(_ muted: Bool) throws {
        let deviceID = try defaultOutputID()
        lock.lock()
        isSetting = true
        lock.unlock()
        defer {
            lock.lock()
            isSetting = false
            lock.unlock()
        }
        try writeMute(deviceID: deviceID, muted: muted)
    }

    // MARK: - Read / write

    private func defaultOutputID() throws -> AudioObjectID {
        var address = AudioObjectProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
        let id: AudioObjectID = try AudioObjectProperty.get(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            address: &address
        )
        guard id != kAudioObjectUnknown else {
            throw AudioError.noDefaultOutputDevice
        }
        return id
    }

    private func readVolume(deviceID: AudioObjectID) throws -> Float {
        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddress) {
            var size = UInt32(MemoryLayout<Float32>.size)
            var value: Float32 = 0
            let status = AudioObjectGetPropertyData(deviceID, &virtualAddress, 0, nil, &size, &value)
            if status == noErr {
                return GainMath.clamp01(value)
            }
        }

        let channels = try volumeChannels(deviceID: deviceID)
        guard !channels.isEmpty else {
            throw AudioError.invalidState("No volume controls on output device")
        }
        var sum: Float = 0
        var count = 0
        for ch in channels {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: ch
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var size = UInt32(MemoryLayout<Float32>.size)
            var value: Float32 = 0
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr {
                sum += value
                count += 1
            }
        }
        guard count > 0 else {
            throw AudioError.invalidState("Unable to read channel volumes")
        }
        return GainMath.clamp01(sum / Float(count))
    }

    private func writeVolume(deviceID: AudioObjectID, value: Float) throws {
        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddress) {
            var settable: DarwinBoolean = false
            if AudioObjectIsPropertySettable(deviceID, &virtualAddress, &settable) == noErr, settable.boolValue {
                var v = Float32(value)
                let size = UInt32(MemoryLayout<Float32>.size)
                let status = AudioObjectSetPropertyData(deviceID, &virtualAddress, 0, nil, size, &v)
                try checkOSStatus(status, "Set VirtualMainVolume")
                return
            }
        }

        let channels = try volumeChannels(deviceID: deviceID)
        guard !channels.isEmpty else {
            throw AudioError.invalidState("No settable volume on output device")
        }

        var current: [UInt32: Float] = [:]
        var maxCurrent: Float = 0
        for ch in channels {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: ch
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var size = UInt32(MemoryLayout<Float32>.size)
            var v: Float32 = 0
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &v) == noErr {
                current[ch] = v
                if v > maxCurrent { maxCurrent = v }
            }
        }

        var wrote = false
        for ch in channels {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: ch
            )
            var settable: DarwinBoolean = false
            guard AudioObjectHasProperty(deviceID, &address),
                  AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr,
                  settable.boolValue else { continue }

            let next: Float32
            if maxCurrent > 1e-5, let c = current[ch] {
                next = Float32(GainMath.clamp01(value * (c / maxCurrent)))
            } else {
                next = Float32(value)
            }
            var out = next
            let size = UInt32(MemoryLayout<Float32>.size)
            let status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &out)
            try checkOSStatus(status, "Set channel volume \(ch)")
            wrote = true
        }
        if !wrote {
            throw AudioError.invalidState("Unable to set any channel volume")
        }
    }

    private func readMute(deviceID: AudioObjectID) throws -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address) {
            var size = UInt32(MemoryLayout<UInt32>.size)
            var value: UInt32 = 0
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr {
                return value != 0
            }
        }
        let channels = try volumeChannels(deviceID: deviceID)
        for ch in channels {
            var chAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: ch
            )
            guard AudioObjectHasProperty(deviceID, &chAddress) else { continue }
            var size = UInt32(MemoryLayout<UInt32>.size)
            var value: UInt32 = 0
            if AudioObjectGetPropertyData(deviceID, &chAddress, 0, nil, &size, &value) == noErr,
               value != 0 {
                return true
            }
        }
        return false
    }

    private func writeMute(deviceID: AudioObjectID, muted: Bool) throws {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectHasProperty(deviceID, &address) {
            var settable: DarwinBoolean = false
            if AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr, settable.boolValue {
                let status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value)
                try checkOSStatus(status, "Set device mute")
                return
            }
        }
        let channels = try volumeChannels(deviceID: deviceID)
        var wrote = false
        for ch in channels {
            var chAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: ch
            )
            var settable: DarwinBoolean = false
            guard AudioObjectHasProperty(deviceID, &chAddress),
                  AudioObjectIsPropertySettable(deviceID, &chAddress, &settable) == noErr,
                  settable.boolValue else { continue }
            var v = value
            if AudioObjectSetPropertyData(deviceID, &chAddress, 0, nil, size, &v) == noErr {
                wrote = true
            }
        }
        if !wrote {
            throw AudioError.invalidState("Mute not settable on output device")
        }
    }

    private func volumeChannels(deviceID: AudioObjectID) throws -> [UInt32] {
        var preferred = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyPreferredChannelsForStereo,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &preferred) {
            var size: UInt32 = 0
            if AudioObjectGetPropertyDataSize(deviceID, &preferred, 0, nil, &size) == noErr, size > 0 {
                let count = Int(size) / MemoryLayout<UInt32>.size
                var channels = [UInt32](repeating: 0, count: count)
                let status = channels.withUnsafeMutableBufferPointer { buf -> OSStatus in
                    guard let base = buf.baseAddress else { return kAudioHardwareUnspecifiedError }
                    return AudioObjectGetPropertyData(deviceID, &preferred, 0, nil, &size, base)
                }
                if status == noErr {
                    let filtered = channels.filter { $0 > 0 }
                    if !filtered.isEmpty { return filtered }
                }
            }
        }
        return [1, 2]
    }

    // MARK: - Listeners

    private func attachDefaultDeviceListener() {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.handleDefaultDeviceChanged()
        }
        lock.lock()
        deviceListener = block
        lock.unlock()
        var address = AudioObjectProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            callbackQueue,
            block
        )
        if status != noErr {
            FMLog.error("SystemVolume: default device listener failed: \(OSStatusFormatting.describe(status))")
        }
    }

    private func detachDefaultDeviceListener() {
        lock.lock()
        let block = deviceListener
        deviceListener = nil
        lock.unlock()
        guard let block else { return }
        var address = AudioObjectProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
        _ = AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            callbackQueue,
            block
        )
    }

    private func handleDefaultDeviceChanged() {
        reattachToDefaultOutput()
        emitCurrent()
    }

    private func reattachToDefaultOutput() {
        detachDeviceListeners()
        guard let deviceID = try? defaultOutputID() else { return }

        let volumeBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.handleVolumePropertyChanged()
        }
        let muteBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.handleVolumePropertyChanged()
        }

        lock.lock()
        observedDeviceID = deviceID
        volumeListener = volumeBlock
        muteListener = muteBlock
        lock.unlock()

        var volumeAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &volumeAddress) {
            _ = AudioObjectAddPropertyListenerBlock(deviceID, &volumeAddress, callbackQueue, volumeBlock)
        } else {
            for ch: UInt32 in [1, 2] {
                var chAddress = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyVolumeScalar,
                    mScope: kAudioObjectPropertyScopeOutput,
                    mElement: ch
                )
                if AudioObjectHasProperty(deviceID, &chAddress) {
                    _ = AudioObjectAddPropertyListenerBlock(deviceID, &chAddress, callbackQueue, volumeBlock)
                }
            }
        }

        var muteAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &muteAddress) {
            _ = AudioObjectAddPropertyListenerBlock(deviceID, &muteAddress, callbackQueue, muteBlock)
        }

        FMLog.info("SystemVolume: observing device \(deviceID)")
    }

    private func detachDeviceListeners() {
        lock.lock()
        let deviceID = observedDeviceID
        let volumeBlock = volumeListener
        let muteBlock = muteListener
        volumeListener = nil
        muteListener = nil
        observedDeviceID = kAudioObjectUnknown
        lock.unlock()

        guard deviceID != kAudioObjectUnknown else { return }

        if let volumeBlock {
            var volumeAddress = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectRemovePropertyListenerBlock(deviceID, &volumeAddress, callbackQueue, volumeBlock)
            for ch: UInt32 in [1, 2] {
                var chAddress = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyVolumeScalar,
                    mScope: kAudioObjectPropertyScopeOutput,
                    mElement: ch
                )
                _ = AudioObjectRemovePropertyListenerBlock(deviceID, &chAddress, callbackQueue, volumeBlock)
            }
        }
        if let muteBlock {
            var muteAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectRemovePropertyListenerBlock(deviceID, &muteAddress, callbackQueue, muteBlock)
        }
    }

    private func handleVolumePropertyChanged() {
        lock.lock()
        let setting = isSetting
        lock.unlock()
        if setting { return }
        emitCurrent()
    }

    private func emitCurrent() {
        lock.lock()
        let callback = onChange
        lock.unlock()
        guard let callback else { return }
        let volume = currentVolume()
        let muted = isMuted()
        callback(volume, muted)
    }
}
