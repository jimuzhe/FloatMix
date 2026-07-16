import Foundation
import CoreAudio

enum OSStatusFormatting {
    /// Formats an OSStatus as decimal + FourCC when printable.
    static func describe(_ status: OSStatus) -> String {
        let fourCC = fourCCString(status)
        if fourCC.isEmpty {
            return "OSStatus(\(status))"
        }
        return "OSStatus(\(status) / '\(fourCC)')"
    }

    static func fourCCString(_ status: OSStatus) -> String {
        let value = UInt32(bitPattern: Int32(status))
        let chars: [UInt8] = [
            UInt8((value >> 24) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8(value & 0xff)
        ]
        // Only emit when all bytes are printable ASCII.
        guard chars.allSatisfy({ $0 >= 32 && $0 < 127 }) else {
            return ""
        }
        return String(bytes: chars, encoding: .ascii) ?? ""
    }
}

enum AudioError: Error, CustomStringConvertible, Equatable {
    case osStatus(OSStatus, context: String)
    case noDefaultOutputDevice
    case processNotFound(AudioObjectID)
    case invalidState(String)
    case permissionDenied(String)
    case unsupportedFormat(String)

    var description: String {
        switch self {
        case .osStatus(let status, let context):
            return "\(context): \(OSStatusFormatting.describe(status))"
        case .noDefaultOutputDevice:
            return "No default output device"
        case .processNotFound(let id):
            return "Audio process object not found: \(id)"
        case .invalidState(let message):
            return "Invalid state: \(message)"
        case .permissionDenied(let message):
            return "Permission denied: \(message)"
        case .unsupportedFormat(let message):
            return "Unsupported format: \(message)"
        }
    }
}

@inline(__always)
func checkOSStatus(_ status: OSStatus, _ context: String) throws {
    guard status == noErr else {
        if status == Int32(kAudioHardwareIllegalOperationError)
            || status == Int32(kAudioHardwareNotRunningError) {
            // Permission / TCC failures sometimes surface as illegal operation.
        }
        throw AudioError.osStatus(status, context: context)
    }
}

/// Lightweight logger — never call from real-time audio callbacks.
enum FMLog {
    static func info(_ message: String) {
        NSLog("[FloatMix] %@", message)
    }

    static func error(_ message: String) {
        NSLog("[FloatMix][ERROR] %@", message)
    }
}
