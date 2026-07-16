import Foundation
import CoreAudio
import AudioToolbox

enum AudioObjectProperty {
    static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element
        )
    }

    static func dataSize(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress
    ) throws -> UInt32 {
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &size)
        try checkOSStatus(status, "AudioObjectGetPropertyDataSize(\(fourCC(address.mSelector)))")
        return size
    }

    static func get<T>(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress,
        type: T.Type = T.self
    ) throws -> T {
        var size = try dataSize(objectID: objectID, address: &address)
        let expected = UInt32(MemoryLayout<T>.size)
        // Some properties return variable sizes; for fixed types require at least expected.
        if size < expected {
            throw AudioError.invalidState(
                "Property \(fourCC(address.mSelector)) size \(size) < \(expected)"
            )
        }
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, value)
        try checkOSStatus(status, "AudioObjectGetPropertyData(\(fourCC(address.mSelector)))")
        return value.move()
    }

    static func getArray<T>(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress,
        type: T.Type = T.self
    ) throws -> [T] {
        let size = try dataSize(objectID: objectID, address: &address)
        let count = Int(size) / MemoryLayout<T>.size
        guard count > 0 else { return [] }
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: count)
        defer { pointer.deallocate() }
        var mutableSize = size
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &mutableSize, pointer)
        try checkOSStatus(status, "AudioObjectGetPropertyData(array \(fourCC(address.mSelector)))")
        return Array(UnsafeBufferPointer(start: pointer, count: count))
    }

    static func getCFProperty<T: AnyObject>(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress,
        type: T.Type = T.self
    ) throws -> T {
        var size = try dataSize(objectID: objectID, address: &address)
        // HAL CF properties are returned as a pointer-sized CFTypeRef.
        var raw: CFTypeRef?
        let status = withUnsafeMutablePointer(to: &raw) { ptr -> OSStatus in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, ptr)
        }
        try checkOSStatus(status, "AudioObjectGetPropertyData(CF \(fourCC(address.mSelector)))")
        guard let any = raw else {
            throw AudioError.invalidState("Nil CF property for \(fourCC(address.mSelector))")
        }
        guard let typed = any as? T else {
            throw AudioError.invalidState(
                "CF property \(fourCC(address.mSelector)) type mismatch: \(any)"
            )
        }
        return typed
    }

    static func set<T>(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress,
        value: T
    ) throws {
        var copy = value
        let size = UInt32(MemoryLayout<T>.size)
        let status = AudioObjectSetPropertyData(objectID, &address, 0, nil, size, &copy)
        try checkOSStatus(status, "AudioObjectSetPropertyData(\(fourCC(address.mSelector)))")
    }

    private static func fourCC(_ selector: AudioObjectPropertySelector) -> String {
        OSStatusFormatting.fourCCString(OSStatus(bitPattern: selector))
    }
}

struct AudioDevice: Equatable {
    let objectID: AudioObjectID
    let uid: String
    let name: String

    static func defaultOutput() throws -> AudioDevice {
        var address = AudioObjectProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
        let id: AudioObjectID = try AudioObjectProperty.get(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            address: &address
        )
        guard id != kAudioObjectUnknown else {
            throw AudioError.noDefaultOutputDevice
        }
        return try AudioDevice(objectID: id)
    }

    init(objectID: AudioObjectID) throws {
        self.objectID = objectID
        var uidAddress = AudioObjectProperty.address(kAudioDevicePropertyDeviceUID)
        let uidCF: CFString = try AudioObjectProperty.getCFProperty(
            objectID: objectID,
            address: &uidAddress
        )
        self.uid = uidCF as String

        var nameAddress = AudioObjectProperty.address(kAudioObjectPropertyName)
        let nameCF: CFString = try AudioObjectProperty.getCFProperty(
            objectID: objectID,
            address: &nameAddress
        )
        self.name = nameCF as String
    }

    func streamFormat(scope: AudioObjectPropertyScope) throws -> AudioStreamBasicDescription {
        var address = AudioObjectProperty.address(
            kAudioDevicePropertyStreamFormat,
            scope: scope
        )
        return try AudioObjectProperty.get(objectID: objectID, address: &address)
    }
}
