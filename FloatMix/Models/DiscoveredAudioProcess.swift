import AppKit
import CoreAudio
import Foundation

/// A single Core Audio process object.
struct DiscoveredAudioProcess: Identifiable, Equatable, Sendable {
    var id: AudioObjectID { objectID }

    let objectID: AudioObjectID
    let pid: pid_t
    let bundleIdentifier: String?
    let displayName: String
    let isRunningOutput: Bool
}

/// Logical app after helper-process merging (UI / mixer row identity).
struct LogicalAudioApp: Identifiable, Equatable, Sendable {
    /// Stable merge key (canonical bundle ID or `pid:<n>`).
    let id: String
    let displayName: String
    let canonicalBundleIdentifier: String?
    let members: [DiscoveredAudioProcess]
    let isRunningOutput: Bool

    var primaryPID: pid_t {
        members.first(where: { $0.isRunningOutput })?.pid ?? members.first?.pid ?? 0
    }

    var processObjectIDs: [AudioObjectID] {
        members.map(\.objectID)
    }
}

struct ActiveProcessInfo: Sendable, Equatable {
    /// Logical session / merge key.
    let sessionID: String
    let objectIDs: [AudioObjectID]
    let primaryPID: pid_t
    let bundleIdentifier: String?
    let displayName: String
}

struct SavedVolumePreference: Equatable, Sendable {
    var volume: Float
    var isMuted: Bool
    var isPinned: Bool
    /// When true, FloatMix auto-starts control when this app is producing audio.
    var autoControl: Bool
    var sortIndex: Int?

    static let `default` = SavedVolumePreference(
        volume: 1.0,
        isMuted: false,
        isPinned: false,
        autoControl: false,
        sortIndex: nil
    )
}

extension SavedVolumePreference: Codable {
    enum CodingKeys: String, CodingKey {
        case volume, isMuted, isPinned, autoControl, sortIndex
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        volume = try container.decode(Float.self, forKey: .volume)
        isMuted = try container.decode(Bool.self, forKey: .isMuted)
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        autoControl = try container.decodeIfPresent(Bool.self, forKey: .autoControl) ?? false
        sortIndex = try container.decodeIfPresent(Int.self, forKey: .sortIndex)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(volume, forKey: .volume)
        try container.encode(isMuted, forKey: .isMuted)
        try container.encode(isPinned, forKey: .isPinned)
        try container.encode(autoControl, forKey: .autoControl)
        try container.encodeIfPresent(sortIndex, forKey: .sortIndex)
    }
}

/// UI row state for the mixer.
struct MixerAppRow: Identifiable, Equatable {
    let id: String
    var displayName: String
    var bundleIdentifier: String?
    var memberObjectIDs: [AudioObjectID]
    var primaryPID: pid_t
    var isRunningOutput: Bool
    var volume: Float
    var isMuted: Bool
    var isControlling: Bool
    var autoControl: Bool
    var isPinned: Bool
    var peakLevel: Float
    var lastError: String?
}
