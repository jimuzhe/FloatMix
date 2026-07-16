import CoreAudio
import Foundation

/// Observes default-output device changes and invokes a callback on a queue.
final class OutputDeviceMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var isListening = false
    private var onChange: (() -> Void)?
    private var listenerBlock: AudioObjectPropertyListenerBlock?
    private let callbackQueue: DispatchQueue

    init(callbackQueue: DispatchQueue = .main) {
        self.callbackQueue = callbackQueue
    }

    deinit {
        stop()
    }

    func start(onChange: @escaping () -> Void) {
        lock.lock()
        self.onChange = onChange
        if isListening {
            lock.unlock()
            return
        }

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.handleChange()
        }
        listenerBlock = block
        isListening = true
        lock.unlock()

        var address = AudioObjectProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            callbackQueue,
            block
        )
        if status != noErr {
            FMLog.error("Failed to add default-output listener: \(OSStatusFormatting.describe(status))")
            lock.lock()
            isListening = false
            listenerBlock = nil
            lock.unlock()
        } else {
            FMLog.info("Listening for default output device changes")
        }
    }

    func stop() {
        lock.lock()
        let block = listenerBlock
        let wasListening = isListening
        listenerBlock = nil
        onChange = nil
        isListening = false
        lock.unlock()

        guard wasListening, let block else { return }
        var address = AudioObjectProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
        let status = AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            callbackQueue,
            block
        )
        if status != noErr {
            FMLog.error("Remove default-output listener: \(OSStatusFormatting.describe(status))")
        }
    }

    private func handleChange() {
        FMLog.info("Default output device changed")
        lock.lock()
        let callback = onChange
        lock.unlock()
        callback?()
    }

    func currentDeviceName() -> String {
        (try? AudioDevice.defaultOutput().name) ?? "Unavailable"
    }

    func currentDeviceUID() -> String? {
        try? AudioDevice.defaultOutput().uid
    }
}
