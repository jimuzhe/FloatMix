import CoreAudio
import AppKit
import Foundation
import Observation

@Observable
@MainActor
final class AppModel {
    let audioEngine = AudioEngineController()
    let processDiscovery = ProcessDiscoveryService()
    let preferences = VolumePreferencesStore()

    var apps: [MixerAppRow] = []
    /// System (hardware) output volume 0...1 — mirrors macOS master volume.
    var masterVolume: Float = 1.0
    /// System output mute flag.
    var isSystemMuted: Bool = false
    var statusMessage: String = "Ready"
    var lastError: String?
    var outputDeviceName: String = "—"
    var permissionHint: String?
    var showInactiveApps: Bool = false
    /// Hide Dock icon and run as a menu-bar accessory app.
    var hideDockIcon: Bool = false
    var showOnboarding: Bool = false
    var isRebuilding: Bool = false
    var activeSessionCount: Int = 0
    /// Human-readable discovery diagnostics for empty-state UX.
    var discoverySummary: String = ""
    var lastDiscoveryStats: ProcessDiscoveryStats = ProcessDiscoveryStats()

    private var levelTimer: Timer?
    private var discoveryTimer: Timer?
    private var deviceMonitor: OutputDeviceMonitor?
    private var systemMonitor: SystemEventMonitor?
    private var systemVolume: SystemVolumeController?
    private var lastOutputUID: String?
    private var rebuildWorkItem: DispatchWorkItem?
    /// When control was started for a session — used to detect silent/broken tap path.
    private var controlStartedAt: [String: Date] = [:]
    /// Keep recently-playing apps visible for a short grace window.
    private var recentlyRunningUntil: [String: Date] = [:]
    private let recentRunningGrace: TimeInterval = 45
    private var lastDiscoveryLogAt: Date = .distantPast
    /// Prevent refreshApps ↔ startControl recursion (was crashing on launch).
    private var isRefreshingApps = false
    private var isStartingControl = false

    init() {
        showInactiveApps = preferences.showInactiveApps
        hideDockIcon = preferences.hideDockIcon
        showOnboarding = !preferences.hasCompletedOnboarding
        // Per-app Process Tap gain is independent of system volume.
        audioEngine.setMasterGain(1)
        refreshOutputDevice()
        refreshSystemVolume()
        refreshApps()
        startPolling()
        startMonitors()
    }

    func startPolling() {
        discoveryTimer?.invalidate()
        discoveryTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshApps()
            }
        }

        levelTimer?.invalidate()
        levelTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollLevels()
            }
        }
    }

    func stopPolling() {
        discoveryTimer?.invalidate()
        discoveryTimer = nil
        levelTimer?.invalidate()
        levelTimer = nil
    }

    func startMonitors() {
        let device = OutputDeviceMonitor()
        lastOutputUID = device.currentDeviceUID()
        device.start { [weak self] in
            Task { @MainActor in
                self?.handleDefaultOutputChanged()
            }
        }
        deviceMonitor = device

        let system = SystemEventMonitor(
            onSleep: { [weak self] in
                Task { @MainActor in
                    self?.statusMessage = "系统休眠 — 唤醒后会重建音频会话"
                }
            },
            onWake: { [weak self] in
                Task { @MainActor in
                    self?.handleSystemWake()
                }
            }
        )
        system.start()
        systemMonitor = system

        let volume = SystemVolumeController()
        volume.start { [weak self] scalar, muted in
            Task { @MainActor in
                self?.applyExternalSystemVolume(scalar, muted: muted)
            }
        }
        systemVolume = volume
    }

    func shutdown() {
        stopAllControl()
        stopPolling()
        deviceMonitor?.stop()
        systemMonitor?.stop()
        systemVolume?.stop()
        rebuildWorkItem?.cancel()
    }

    func refreshOutputDevice() {
        do {
            let device = try AudioDevice.defaultOutput()
            outputDeviceName = device.name
            lastOutputUID = device.uid
        } catch {
            outputDeviceName = "不可用"
            lastError = String(describing: error)
        }
        refreshSystemVolume()
    }

    func refreshSystemVolume() {
        if let volume = systemVolume {
            masterVolume = volume.currentVolume()
            isSystemMuted = volume.isMuted()
        } else {
            // Before monitor starts (init path).
            let temp = SystemVolumeController()
            masterVolume = temp.currentVolume()
            isSystemMuted = temp.isMuted()
        }
    }

    private func applyExternalSystemVolume(_ scalar: Float, muted: Bool) {
        let next = GainMath.clamp01(scalar)
        if abs(masterVolume - next) > 0.0005 || isSystemMuted != muted {
            masterVolume = next
            isSystemMuted = muted
        }
    }

    func refreshApps() {
        guard !isRefreshingApps else { return }
        isRefreshingApps = true
        defer { isRefreshingApps = false }

        do {
            let excluding: Set<String> = [
                Bundle.main.bundleIdentifier ?? "com.floatmix.app"
            ]

            // Always pull the full logical set so pinned / sticky rows can survive
            // brief isRunningOutput dropouts (common with Music / browsers).
            let allLogical = try processDiscovery.listLogicalApps(
                excludingBundleIDs: excluding,
                includeInactive: true
            )
            lastDiscoveryStats = processDiscovery.lastStats

            let now = Date()
            for app in allLogical where app.isRunningOutput {
                recentlyRunningUntil[app.id] = now.addingTimeInterval(recentRunningGrace)
            }
            // Drop expired sticky entries.
            recentlyRunningUntil = recentlyRunningUntil.filter { $0.value > now }

            let peaks = audioEngine.allPeaks()
            let activeIDs = audioEngine.activeSessionIDs
            var previousByID: [String: MixerAppRow] = [:]
            previousByID.reserveCapacity(apps.count)
            for row in apps {
                previousByID[row.id] = row
            }

            var next: [MixerAppRow] = []
            next.reserveCapacity(allLogical.count)

            var actuallyRunningIDs = Set<String>()
            for app in allLogical where app.isRunningOutput {
                actuallyRunningIDs.insert(app.id)
            }

            for app in allLogical {
                let prefsKey = app.canonicalBundleIdentifier ?? app.id
                let saved = preferences.load(bundleIdentifier: prefsKey)
                let previous = previousByID[app.id]
                let isControlling = activeIDs.contains(app.id)
                let isPinned = previous?.isPinned ?? saved.isPinned
                let isSticky = (recentlyRunningUntil[app.id] ?? .distantPast) > now
                let showAsRunning = app.isRunningOutput || isControlling || isSticky

                // Default list: running/sticky/controlling/pinned.
                // Optional: everything when "显示未活动应用" is on.
                if !showInactiveApps && !showAsRunning && !isPinned {
                    continue
                }

                var row = MixerAppRow(
                    id: app.id,
                    displayName: app.displayName,
                    bundleIdentifier: app.canonicalBundleIdentifier,
                    memberObjectIDs: app.processObjectIDs,
                    primaryPID: app.primaryPID,
                    isRunningOutput: showAsRunning,
                    volume: previous?.volume ?? saved.volume,
                    isMuted: previous?.isMuted ?? saved.isMuted,
                    isControlling: isControlling,
                    autoControl: previous?.autoControl ?? saved.autoControl,
                    isPinned: isPinned,
                    peakLevel: peaks[app.id] ?? 0,
                    lastError: previous?.lastError
                )
                next.append(row)
            }

            // Preserve rows for active sessions that disappeared from discovery this tick.
            for sessionID in activeIDs where !next.contains(where: { $0.id == sessionID }) {
                if let previous = previousByID[sessionID] {
                    var kept = previous
                    kept.isControlling = true
                    kept.isRunningOutput = true
                    kept.peakLevel = peaks[sessionID] ?? 0
                    next.append(kept)
                }
            }

            next.sort { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                if lhs.isControlling != rhs.isControlling { return lhs.isControlling && !rhs.isControlling }
                if lhs.isRunningOutput != rhs.isRunningOutput { return lhs.isRunningOutput && !rhs.isRunningOutput }
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }

            apps = next
            activeSessionCount = activeIDs.count
            lastError = nil

            let runningNow = allLogical.filter(\.isRunningOutput).map(\.displayName)
            if next.isEmpty {
                if lastDiscoveryStats.rawProcessCount == 0 {
                    discoverySummary = "未枚举到任何 Core Audio 进程对象"
                } else if lastDiscoveryStats.runningOutputCount == 0 {
                    discoverySummary = "系统进程 \(lastDiscoveryStats.rawProcessCount) 个，当前没有应用在输出音频"
                } else {
                    let samples = runningNow.prefix(3).joined(separator: "、")
                    discoverySummary = "检测到输出：\(samples.isEmpty ? "未知" : samples)，但列表被过滤为空（可打开“显示未活动应用”）"
                }
            } else {
                let live = next.filter(\.isRunningOutput).count
                discoverySummary = "应用 \(next.count) 个（播放中 \(live)）"
            }

            // Lightweight diagnostics (throttled) for empty-list support.
            if next.isEmpty || now.timeIntervalSince(lastDiscoveryLogAt) > 5 {
                lastDiscoveryLogAt = now
                let namesJoined = runningNow.joined(separator: ",")
                let debugLine = String(
                    format: "%@ apps=%d raw=%d running=%d names=%@\n",
                    Date().description as NSString,
                    next.count,
                    lastDiscoveryStats.rawProcessCount,
                    lastDiscoveryStats.runningOutputCount,
                    namesJoined as NSString
                )
                if let data = debugLine.data(using: .utf8) {
                    let url = URL(fileURLWithPath: "/tmp/floatmix-discovery.log")
                    if FileManager.default.fileExists(atPath: url.path),
                       let handle = try? FileHandle(forWritingTo: url) {
                        defer { try? handle.close() }
                        _ = try? handle.seekToEnd()
                        try? handle.write(contentsOf: data)
                    } else {
                        try? data.write(to: url, options: .atomic)
                    }
                }
            }

            // Auto-control only when HAL reports real output (not sticky grace).
            // IMPORTANT: defer so we never recurse refreshApps → startControl → refreshApps.
            let autoStartIDs = next.compactMap { row -> String? in
                guard row.autoControl,
                      actuallyRunningIDs.contains(row.id),
                      !row.isControlling else { return nil }
                return row.id
            }
            let membershipRestarts = next.compactMap { row -> String? in
                guard row.isControlling,
                      let info = audioEngine.processInfo(sessionID: row.id),
                      Set(info.objectIDs) != Set(row.memberObjectIDs),
                      !row.memberObjectIDs.isEmpty else { return nil }
                return row.id
            }

            if !autoStartIDs.isEmpty || !membershipRestarts.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    for id in autoStartIDs {
                        self.startControl(for: id, userInitiated: false)
                    }
                    for id in membershipRestarts {
                        self.restartControl(for: id)
                    }
                }
            }
        } catch {
            lastError = String(describing: error)
            discoverySummary = "枚举失败：\(error)"
            NSLog("[FloatMix] refreshApps failed: %@", String(describing: error))
        }
    }

    func setShowInactiveApps(_ value: Bool) {
        showInactiveApps = value
        preferences.showInactiveApps = value
        refreshApps()
    }

    func setHideDockIcon(_ value: Bool) {
        hideDockIcon = value
        preferences.hideDockIcon = value
        Self.applyDockVisibility(hideDockIcon: value)
        statusMessage = value ? "已隐藏 Dock 图标 · 请从菜单栏使用" : "已显示 Dock 图标"
    }

    /// Apply Dock / activation policy. Safe to call from any isolation domain hop to main.
    static func applyDockVisibility(hideDockIcon: Bool) {
        let apply = {
            let policy: NSApplication.ActivationPolicy = hideDockIcon ? .accessory : .regular
            let ok = NSApp.setActivationPolicy(policy)
            if !ok {
                NSLog("[FloatMix] setActivationPolicy(%@) failed", hideDockIcon ? "accessory" : "regular")
            }
            // Returning to regular often needs a nudge so the Dock icon reappears promptly.
            if !hideDockIcon {
                NSApp.activate(ignoringOtherApps: false)
            }
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    func setMasterVolume(_ value: Float) {
        let clamped = GainMath.clamp01(value)
        masterVolume = clamped
        do {
            if let systemVolume {
                try systemVolume.setVolume(clamped)
            } else {
                try SystemVolumeController().setVolume(clamped)
            }
            if clamped > 0.001 {
                isSystemMuted = false
            } else {
                isSystemMuted = systemVolume?.isMuted() ?? isSystemMuted
            }
            statusMessage = "系统音量 \(Int(clamped * 100))% · \(outputDeviceName)"
            lastError = nil
        } catch {
            lastError = "无法设置系统音量：\(error)"
            statusMessage = "系统音量设置失败"
            // Re-sync from hardware after failure.
            refreshSystemVolume()
        }
    }

    func toggleSystemMute() {
        let next = !isSystemMuted
        do {
            if let systemVolume {
                try systemVolume.setMuted(next)
            } else {
                try SystemVolumeController().setMuted(next)
            }
            isSystemMuted = next
            statusMessage = next ? "系统已静音" : "系统取消静音 · \(Int(masterVolume * 100))%"
            lastError = nil
        } catch {
            lastError = "无法切换系统静音：\(error)"
            refreshSystemVolume()
        }
    }

    func setVolume(for id: String, value: Float) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].volume = GainMath.clamp01(value)
        persist(apps[index])
        if apps[index].isControlling {
            audioEngine.setAppGain(
                sessionID: id,
                value: apps[index].volume,
                isMuted: apps[index].isMuted
            )
            let effective = GainMath.effectiveGain(
                appGain: apps[index].volume,
                masterGain: 1,
                isMuted: apps[index].isMuted
            )
            statusMessage = "\(apps[index].displayName) 应用音量 \(Int(effective * 100))%（系统 \(Int(masterVolume * 100))%）"
        } else {
            statusMessage = "请先打开「控制」再调节 \(apps[index].displayName) 音量"
        }
    }

    func toggleMute(for id: String) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].isMuted.toggle()
        persist(apps[index])
        if apps[index].isControlling {
            audioEngine.setAppGain(
                sessionID: id,
                value: apps[index].volume,
                isMuted: apps[index].isMuted
            )
        }
    }

    func togglePin(for id: String) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].isPinned.toggle()
        persist(apps[index])
        refreshApps()
    }

    func toggleControl(for id: String) {
        guard let row = apps.first(where: { $0.id == id }) else { return }
        if row.isControlling {
            stopControl(for: id)
        } else {
            startControl(for: id, userInitiated: true)
        }
    }

    func setAutoControl(for id: String, enabled: Bool) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].autoControl = enabled
        persist(apps[index])
        if enabled, apps[index].isRunningOutput, !apps[index].isControlling {
            startControl(for: id, userInitiated: true)
        }
    }

    func startControl(for id: String, userInitiated: Bool) {
        // Avoid re-entrant start while a previous attempt is in progress.
        guard !isStartingControl else { return }
        isStartingControl = true
        defer { isStartingControl = false }

        guard let freshIndex = apps.firstIndex(where: { $0.id == id }) else {
            if userInitiated {
                lastError = "应用已不可用。"
            }
            return
        }
        var row = apps[freshIndex]
        // Prefer live process objects from discovery for this logical app.
        if let live = try? processDiscovery.listLogicalApps(
            excludingBundleIDs: [Bundle.main.bundleIdentifier ?? "com.floatmix.app"],
            includeInactive: true
        ).first(where: { $0.id == id }) {
            row.memberObjectIDs = live.processObjectIDs
            row.primaryPID = live.primaryPID
            row.isRunningOutput = live.isRunningOutput
            apps[freshIndex].memberObjectIDs = live.processObjectIDs
            apps[freshIndex].primaryPID = live.primaryPID
            apps[freshIndex].isRunningOutput = live.isRunningOutput
        }

        guard !row.memberObjectIDs.isEmpty else {
            apps[freshIndex].lastError = "找不到该应用的 Core Audio 进程对象。"
            if userInitiated { lastError = apps[freshIndex].lastError }
            return
        }

        do {
            refreshOutputDevice()
            try audioEngine.startSession(
                sessionID: row.id,
                processObjectIDs: row.memberObjectIDs,
                primaryPID: row.primaryPID,
                displayName: row.displayName,
                bundleIdentifier: row.bundleIdentifier,
                appGain: row.volume,
                isMuted: row.isMuted
            )
            audioEngine.setMasterGain(1)
            apps[freshIndex].isControlling = true
            apps[freshIndex].autoControl = true
            apps[freshIndex].lastError = nil
            persist(apps[freshIndex])
            controlStartedAt[row.id] = Date()
            activeSessionCount = audioEngine.activeCount
            let gainPct = Int((row.isMuted ? 0 : row.volume) * 100)
            statusMessage = "已控制 \(row.displayName) · 应用音量 \(gainPct)%（系统 \(Int(masterVolume * 100))%）"
            lastError = nil
            permissionHint = nil
        } catch {
            apps[freshIndex].isControlling = false
            apps[freshIndex].lastError = String(describing: error)
            controlStartedAt.removeValue(forKey: id)
            if userInitiated {
                lastError = String(describing: error)
                statusMessage = "无法控制 \(row.displayName)"
            }
            if let audioError = error as? AudioError, case .permissionDenied = audioError {
                permissionHint = PrivacySettingsOpener.shortPermissionHint
            } else if String(describing: error).localizedCaseInsensitiveContains("permission")
                        || String(describing: error).localizedCaseInsensitiveContains("not permitted")
                        || String(describing: error).contains("560227702") {
                // 560227702 ~= kAudioHardwareIllegalOperationError often seen without TCC grant
                permissionHint = PrivacySettingsOpener.shortPermissionHint
            }
        }
    }

    func stopControl(for id: String) {
        audioEngine.stopSession(sessionID: id)
        controlStartedAt.removeValue(forKey: id)
        if let index = apps.firstIndex(where: { $0.id == id }) {
            apps[index].isControlling = false
            apps[index].autoControl = false
            apps[index].peakLevel = 0
            apps[index].lastError = nil
            persist(apps[index])
        }
        activeSessionCount = audioEngine.activeCount
        statusMessage = audioEngine.isAnyActive
            ? "控制中 \(audioEngine.activeCount) 个应用"
            : "已停止全部控制 — 原声路径已恢复"
    }

    func stopAllControl() {
        // Persist current gains before teardown.
        for row in apps where row.isControlling {
            persist(row)
        }
        audioEngine.stopAllSessions()
        controlStartedAt.removeAll()
        for index in apps.indices {
            apps[index].isControlling = false
            apps[index].peakLevel = 0
            apps[index].lastError = nil
        }
        activeSessionCount = 0
        statusMessage = "已停止全部控制 — 原声路径已恢复"
    }

    func completeOnboarding() {
        preferences.hasCompletedOnboarding = true
        showOnboarding = false
    }

    func openPrivacySettings() {
        PrivacySettingsOpener.openAudioCapturePrivacy()
    }

    // MARK: - Recovery

    private func handleDefaultOutputChanged() {
        let newUID = deviceMonitor?.currentDeviceUID()
        guard newUID != lastOutputUID else {
            refreshOutputDevice()
            return
        }
        lastOutputUID = newUID
        refreshOutputDevice()
        scheduleRebuild(reason: "Output device changed to \(outputDeviceName)")
    }

    private func handleSystemWake() {
        scheduleRebuild(reason: "System woke — rebuilding audio sessions")
    }

    private func scheduleRebuild(reason: String) {
        rebuildWorkItem?.cancel()
        statusMessage = reason
        // Debounce rapid device flips (AirPods connect storms).
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.rebuildActiveSessions()
            }
        }
        rebuildWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func rebuildActiveSessions() {
        guard audioEngine.isAnyActive else {
            refreshApps()
            return
        }
        isRebuilding = true
        statusMessage = "Rebuilding sessions on \(outputDeviceName)…"
        let failures = audioEngine.rebuildAllSessions()
        audioEngine.setMasterGain(1)

        for (sessionID, error) in failures {
            if let index = apps.firstIndex(where: { $0.id == sessionID }) {
                apps[index].isControlling = false
                apps[index].lastError = String(describing: error)
            }
        }

        // Re-apply gains to rebuilt sessions.
        for row in apps where audioEngine.isActive(sessionID: row.id) {
            audioEngine.setAppGain(sessionID: row.id, value: row.volume, isMuted: row.isMuted)
        }

        activeSessionCount = audioEngine.activeCount
        isRebuilding = false
        if failures.isEmpty {
            statusMessage = "Sessions rebuilt on \(outputDeviceName)"
            lastError = nil
        } else {
            lastError = "Some sessions failed to rebuild (\(failures.count)). Try toggling control."
            statusMessage = "Partial rebuild on \(outputDeviceName)"
        }
        refreshApps()
    }

    private func restartControl(for id: String) {
        guard let row = apps.first(where: { $0.id == id }) else { return }
        do {
            try audioEngine.startSession(
                sessionID: row.id,
                processObjectIDs: row.memberObjectIDs,
                primaryPID: row.primaryPID,
                displayName: row.displayName,
                bundleIdentifier: row.bundleIdentifier,
                appGain: row.volume,
                isMuted: row.isMuted
            )
            audioEngine.setMasterGain(1)
        } catch {
            if let index = apps.firstIndex(where: { $0.id == id }) {
                apps[index].lastError = String(describing: error)
                apps[index].isControlling = false
            }
        }
    }

    private func persist(_ row: MixerAppRow) {
        let key = row.bundleIdentifier ?? row.id
        preferences.save(
            bundleIdentifier: key,
            volume: row.volume,
            isMuted: row.isMuted,
            isPinned: row.isPinned,
            autoControl: row.autoControl
        )
    }

    private func pollLevels() {
        let peaks = audioEngine.allPeaks()
        let now = Date()
        for index in apps.indices {
            let id = apps[index].id
            if apps[index].isControlling {
                apps[index].peakLevel = peaks[id] ?? 0

                // After ~1.2s of control, surface tap/mute health if still silent while app plays.
                if apps[index].isRunningOutput,
                   let started = controlStartedAt[id],
                   now.timeIntervalSince(started) > 1.2 {
                    let receiving = audioEngine.isReceivingAudio(sessionID: id)
                    let ioRunning = audioEngine.isIOProcRunning(sessionID: id)
                    let effectiveZero = apps[index].isMuted || apps[index].volume <= 0.001
                    if !ioRunning {
                        apps[index].lastError = "音频回调未运行 — 尝试关闭再打开「控制」"
                    } else if !receiving && !effectiveZero {
                        // IO is running but no energy observed while slider is not zero.
                        // Could be quiet content OR wrong process membership.
                        if apps[index].lastError == nil {
                            apps[index].lastError = "未捕获到该应用音频流 — 可能点错进程，或需重开控制"
                        }
                    } else if receiving {
                        // Clear transient health warning once audio flows.
                        if let err = apps[index].lastError,
                           err.contains("未捕获") || err.contains("回调未运行") {
                            apps[index].lastError = nil
                        }
                    }
                }
            } else if apps[index].peakLevel != 0 {
                apps[index].peakLevel = 0
            }
        }
        activeSessionCount = audioEngine.activeCount
    }
}
