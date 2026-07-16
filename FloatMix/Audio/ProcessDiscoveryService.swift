import AppKit
import CoreAudio
import Foundation

/// Snapshot counters for diagnostics / empty-state UX.
struct ProcessDiscoveryStats: Equatable, Sendable {
    var rawProcessCount: Int = 0
    var readableProcessCount: Int = 0
    var runningOutputCount: Int = 0
    var afterFilterCount: Int = 0
    var logicalCount: Int = 0
    var sampleRunningNames: [String] = []
    var lastErrorDescription: String?
}

/// Enumerates Core Audio process objects and merges helpers into logical apps.
final class ProcessDiscoveryService: @unchecked Sendable {
    private let systemObject = AudioObjectID(kAudioObjectSystemObject)
    private(set) var lastStats = ProcessDiscoveryStats()

    /// Returns logical apps currently (or recently) producing output, with helper merge applied.
    func listLogicalApps(
        excludingBundleIDs: Set<String> = [],
        includeInactive: Bool = false
    ) throws -> [LogicalAudioApp] {
        var stats = ProcessDiscoveryStats()
        defer { lastStats = stats }

        let raw: [DiscoveredAudioProcess]
        do {
            raw = try listRawProcesses(stats: &stats)
        } catch {
            stats.lastErrorDescription = String(describing: error)
            throw error
        }

        let filtered = raw.filter { process in
            if HelperProcessMerger.isHiddenBundleIdentifier(process.bundleIdentifier) {
                return false
            }
            if let bundle = process.bundleIdentifier, excludingBundleIDs.contains(bundle) {
                return false
            }
            if let selfID = Bundle.main.bundleIdentifier,
               process.bundleIdentifier == selfID {
                return false
            }
            // Hide faceless system speech daemon from the mixer list.
            if process.bundleIdentifier == "com.apple.CoreSpeech" {
                return false
            }
            if !includeInactive && !process.isRunningOutput {
                return false
            }
            return true
        }
        stats.afterFilterCount = filtered.count
        stats.sampleRunningNames = filtered
            .filter(\.isRunningOutput)
            .prefix(6)
            .map(\.displayName)

        var merged = HelperProcessMerger.merge(processes: filtered)
        if !includeInactive {
            merged = merged.filter(\.isRunningOutput)
        }
        stats.logicalCount = merged.count

        NSLog(
            "[FloatMix] discovery raw=%d readable=%d runningOut=%d filtered=%d logical=%d samples=%@",
            stats.rawProcessCount,
            stats.readableProcessCount,
            stats.runningOutputCount,
            stats.afterFilterCount,
            stats.logicalCount,
            stats.sampleRunningNames.joined(separator: ",") as NSString
        )

        return merged
    }

    /// Back-compat raw list used by smoke tests.
    func listOutputtingProcesses(excludingBundleIDs: Set<String>) throws -> [DiscoveredAudioProcess] {
        try listRawProcesses().filter { process in
            if let bundle = process.bundleIdentifier, excludingBundleIDs.contains(bundle) {
                return false
            }
            if process.bundleIdentifier == "com.apple.CoreSpeech" {
                return false
            }
            return process.isRunningOutput
        }.sorted {
            if $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedSame {
                return $0.pid < $1.pid
            }
            return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    func process(for objectID: AudioObjectID) throws -> DiscoveredAudioProcess {
        try makeProcess(objectID: objectID)
    }

    func translatePIDToProcessObject(_ pid: pid_t) throws -> AudioObjectID {
        var address = AudioObjectProperty.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pidCopy = pid
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var processObject: AudioObjectID = kAudioObjectUnknown
        let status = AudioObjectGetPropertyData(
            systemObject,
            &address,
            UInt32(MemoryLayout<pid_t>.size),
            &pidCopy,
            &size,
            &processObject
        )
        try checkOSStatus(status, "TranslatePIDToProcessObject(\(pid))")
        guard processObject != kAudioObjectUnknown else {
            throw AudioError.processNotFound(0)
        }
        return processObject
    }

    // MARK: - Private

    private func listRawProcesses(stats: inout ProcessDiscoveryStats) throws -> [DiscoveredAudioProcess] {
        let objectIDs = try processObjectIDs()
        stats.rawProcessCount = objectIDs.count
        var result: [DiscoveredAudioProcess] = []
        result.reserveCapacity(objectIDs.count)
        for objectID in objectIDs {
            do {
                let process = try makeProcess(objectID: objectID)
                result.append(process)
                if process.isRunningOutput {
                    stats.runningOutputCount += 1
                }
            } catch {
                continue
            }
        }
        stats.readableProcessCount = result.count
        return result
    }

    private func listRawProcesses() throws -> [DiscoveredAudioProcess] {
        var stats = ProcessDiscoveryStats()
        return try listRawProcesses(stats: &stats)
    }

    private func processObjectIDs() throws -> [AudioObjectID] {
        var address = AudioObjectProperty.address(kAudioHardwarePropertyProcessObjectList)
        return try AudioObjectProperty.getArray(
            objectID: systemObject,
            address: &address,
            type: AudioObjectID.self
        )
    }

    private func makeProcess(objectID: AudioObjectID) throws -> DiscoveredAudioProcess {
        var pidAddress = AudioObjectProperty.address(kAudioProcessPropertyPID)
        let pid: pid_t = try AudioObjectProperty.get(objectID: objectID, address: &pidAddress)

        let isRunningOutput = readBoolProperty(
            objectID: objectID,
            selector: kAudioProcessPropertyIsRunningOutput
        )

        let bundle = readBundleIdentifier(objectID: objectID)
        let displayName = resolveDisplayName(pid: pid, bundleIdentifier: bundle)
        return DiscoveredAudioProcess(
            objectID: objectID,
            pid: pid,
            bundleIdentifier: bundle,
            displayName: displayName,
            isRunningOutput: isRunningOutput
        )
    }

    private func readBoolProperty(objectID: AudioObjectID, selector: AudioObjectPropertySelector) -> Bool {
        var address = AudioObjectProperty.address(selector)
        // Prefer fixed UInt32 read used by HAL.
        if let raw: UInt32 = try? AudioObjectProperty.get(objectID: objectID, address: &address) {
            return raw != 0
        }
        // Fallback: some builds report unexpected sizes; read raw bytes.
        guard let size = try? AudioObjectProperty.dataSize(objectID: objectID, address: &address),
              size > 0 else {
            return false
        }
        var bytes = [UInt8](repeating: 0, count: Int(size))
        var mutableSize = size
        let status = bytes.withUnsafeMutableBytes { rawBuffer -> OSStatus in
            guard let base = rawBuffer.baseAddress else { return kAudioHardwareUnspecifiedError }
            return AudioObjectGetPropertyData(objectID, &address, 0, nil, &mutableSize, base)
        }
        guard status == noErr else { return false }
        return bytes.contains { $0 != 0 }
    }

    private func readBundleIdentifier(objectID: AudioObjectID) -> String? {
        var address = AudioObjectProperty.address(kAudioProcessPropertyBundleID)

        // Path 1: generic CF helper.
        if let cf: CFString = try? AudioObjectProperty.getCFProperty(
            objectID: objectID,
            address: &address
        ) {
            let value = cf as String
            if !value.isEmpty { return value }
        }

        // Path 2: explicit CFString pointer read (more reliable on some SDKs).
        do {
            var size = try AudioObjectProperty.dataSize(objectID: objectID, address: &address)
            guard size >= MemoryLayout<UnsafeRawPointer?>.size else { return nil }
            var cfString: CFString?
            let status = withUnsafeMutablePointer(to: &cfString) { ptr -> OSStatus in
                AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, ptr)
            }
            if status == noErr, let cfString {
                let value = cfString as String
                if !value.isEmpty { return value }
            }
        } catch {
            return nil
        }
        return nil
    }

    private func resolveDisplayName(pid: pid_t, bundleIdentifier: String?) -> String {
        if let running = NSRunningApplication(processIdentifier: pid) {
            if let name = running.localizedName, !name.isEmpty {
                return name
            }
        }

        if let bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier),
           let bundle = Bundle(url: url) {
            if let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
               !name.isEmpty {
                return name
            }
            if let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
               !name.isEmpty {
                return name
            }
        }

        if let bundleIdentifier, !bundleIdentifier.isEmpty {
            return bundleIdentifier
        }

        return "Process \(pid)"
    }
}
