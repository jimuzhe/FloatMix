import Foundation
import CoreAudio

/// Owns multiple Process Tap sessions (one per logical app) and provides a UI-facing API.
/// Not real-time; all methods are called from the main/cooperative threads.
final class AudioEngineController: @unchecked Sendable {
    struct Snapshot: Equatable {
        let sessionID: String
        let processInfo: ActiveProcessInfo
        let peakLevel: Float
    }

    private let lock = NSLock()
    private var sessions: [String: ProcessTapSession] = [:]
    private var appGains: [String: Float] = [:]
    private var muted: [String: Bool] = [:]
    private var masterGain: Float = 1

    var activeSessionIDs: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(sessions.keys)
    }

    var activeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return sessions.count
    }

    var isAnyActive: Bool { activeCount > 0 }

    func isActive(sessionID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sessions[sessionID] != nil
    }

    func processInfo(sessionID: String) -> ActiveProcessInfo? {
        lock.lock()
        defer { lock.unlock() }
        return sessions[sessionID]?.processInfo
    }

    /// Start or replace a session for a logical app.
    func startSession(
        sessionID: String,
        processObjectIDs: [AudioObjectID],
        primaryPID: pid_t,
        displayName: String,
        bundleIdentifier: String?,
        appGain: Float,
        isMuted: Bool
    ) throws {
        guard !processObjectIDs.isEmpty else {
            throw AudioError.invalidState("No process objects for \(sessionID)")
        }

        lock.lock()
        let previous = sessions.removeValue(forKey: sessionID)
        let currentMaster = masterGain
        appGains[sessionID] = GainMath.clamp01(appGain)
        muted[sessionID] = isMuted
        lock.unlock()

        if let previous {
            try? previous.stop()
        }

        let info = ActiveProcessInfo(
            sessionID: sessionID,
            objectIDs: processObjectIDs,
            primaryPID: primaryPID,
            bundleIdentifier: bundleIdentifier,
            displayName: displayName
        )

        let effectiveApp = isMuted ? 0 : GainMath.clamp01(appGain)
        let newSession = ProcessTapSession(
            processInfo: info,
            appGain: effectiveApp,
            masterGain: currentMaster
        )
        try newSession.start()

        lock.lock()
        sessions[sessionID] = newSession
        lock.unlock()
    }

    func stopSession(sessionID: String) {
        lock.lock()
        let current = sessions.removeValue(forKey: sessionID)
        lock.unlock()

        guard let current else { return }
        do {
            try current.stop()
        } catch {
            FMLog.error("Error while stopping session \(sessionID): \(error)")
        }
    }

    func stopAllSessions() {
        lock.lock()
        let all = Array(sessions.values)
        sessions.removeAll()
        lock.unlock()

        for session in all {
            do {
                try session.stop()
            } catch {
                FMLog.error("Error while stopping session: \(error)")
            }
        }
    }

    /// Rebuild every active session (device change / wake). Returns failures by session ID.
    @discardableResult
    func rebuildAllSessions() -> [String: Error] {
        lock.lock()
        let snapshots: [(ActiveProcessInfo, Float, Bool)] = sessions.values.map { session in
            let id = session.processInfo.sessionID
            let gain = appGains[id] ?? 1
            let mute = muted[id] ?? false
            return (session.processInfo, gain, mute)
        }
        let currentMaster = masterGain
        let existing = Array(sessions.values)
        sessions.removeAll()
        lock.unlock()

        for session in existing {
            try? session.stop()
        }

        var failures: [String: Error] = [:]
        for (info, gain, mute) in snapshots {
            do {
                try startSession(
                    sessionID: info.sessionID,
                    processObjectIDs: info.objectIDs,
                    primaryPID: info.primaryPID,
                    displayName: info.displayName,
                    bundleIdentifier: info.bundleIdentifier,
                    appGain: gain,
                    isMuted: mute
                )
                setMasterGain(currentMaster)
            } catch {
                failures[info.sessionID] = error
                FMLog.error("Rebuild failed for \(info.sessionID): \(error)")
            }
        }
        return failures
    }

    func setAppGain(sessionID: String, value: Float, isMuted: Bool) {
        let clamped = GainMath.clamp01(value)
        let effective = isMuted ? 0 : clamped
        lock.lock()
        appGains[sessionID] = clamped
        muted[sessionID] = isMuted
        sessions[sessionID]?.setAppGain(effective)
        lock.unlock()
    }

    func setMasterGain(_ value: Float) {
        let clamped = GainMath.clamp01(value)
        lock.lock()
        masterGain = clamped
        for session in sessions.values {
            session.setMasterGain(clamped)
        }
        lock.unlock()
    }

    func currentPeakLevel(sessionID: String) -> Float {
        lock.lock()
        defer { lock.unlock() }
        return sessions[sessionID]?.peakLevel ?? 0
    }

    /// True if the session's IOProc has observed non-silent tap input at least once.
    func isReceivingAudio(sessionID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sessions[sessionID]?.isReceivingAudio ?? false
    }

    /// True if the aggregate IOProc is being invoked (device is pulling audio).
    func isIOProcRunning(sessionID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sessions[sessionID]?.isIOProcRunning ?? false
    }

    func allPeaks() -> [String: Float] {
        lock.lock()
        defer { lock.unlock() }
        var result: [String: Float] = [:]
        for (id, session) in sessions {
            result[id] = session.peakLevel
        }
        return result
    }

    func snapshots() -> [Snapshot] {
        lock.lock()
        defer { lock.unlock() }
        return sessions.map { id, session in
            Snapshot(sessionID: id, processInfo: session.processInfo, peakLevel: session.peakLevel)
        }
    }

    // MARK: - Phase 1 compatibility helpers

    func startSingleAppSession(
        processObjectID: AudioObjectID,
        pid: pid_t,
        displayName: String,
        bundleIdentifier: String?
    ) throws {
        let sessionID = bundleIdentifier ?? "pid:\(pid)"
        try startSession(
            sessionID: sessionID,
            processObjectIDs: [processObjectID],
            primaryPID: pid,
            displayName: displayName,
            bundleIdentifier: bundleIdentifier,
            appGain: 1,
            isMuted: false
        )
    }

    func stopSession() {
        stopAllSessions()
    }

    func setAppGain(_ value: Float) {
        lock.lock()
        let ids = Array(sessions.keys)
        lock.unlock()
        for id in ids {
            setAppGain(sessionID: id, value: value, isMuted: false)
        }
    }

    var activeProcessInfo: ActiveProcessInfo? {
        lock.lock()
        defer { lock.unlock() }
        return sessions.values.first?.processInfo
    }

    func currentPeakLevel() -> Float {
        lock.lock()
        defer { lock.unlock() }
        return sessions.values.map(\.peakLevel).max() ?? 0
    }
}
