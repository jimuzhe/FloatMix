import Foundation

/// Persists per-app volume preferences keyed by bundle identifier (or merge key).
final class VolumePreferencesStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix = "floatmix.volume."
    private let onboardingKey = "floatmix.hasCompletedOnboarding"
    private let showInactiveKey = "floatmix.showInactiveApps"
    private let masterVolumeKey = "floatmix.masterVolume"
    private let hideDockIconKey = "floatmix.hideDockIcon"
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load(bundleIdentifier: String) -> SavedVolumePreference {
        lock.lock()
        defer { lock.unlock() }
        let key = prefix + bundleIdentifier
        guard let data = defaults.data(forKey: key) else {
            return .default
        }
        if let decoded = try? JSONDecoder().decode(SavedVolumePreference.self, from: data) {
            return decoded
        }
        return .default
    }

    func save(
        bundleIdentifier: String,
        volume: Float,
        isMuted: Bool,
        isPinned: Bool = false,
        autoControl: Bool = false,
        sortIndex: Int? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        let value = SavedVolumePreference(
            volume: GainMath.clamp01(volume),
            isMuted: isMuted,
            isPinned: isPinned,
            autoControl: autoControl,
            sortIndex: sortIndex
        )
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: prefix + bundleIdentifier)
        }
    }

    func remove(bundleIdentifier: String) {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: prefix + bundleIdentifier)
    }

    var hasCompletedOnboarding: Bool {
        get {
            lock.lock(); defer { lock.unlock() }
            return defaults.bool(forKey: onboardingKey)
        }
        set {
            lock.lock(); defer { lock.unlock() }
            defaults.set(newValue, forKey: onboardingKey)
        }
    }

    var showInactiveApps: Bool {
        get {
            lock.lock(); defer { lock.unlock() }
            if defaults.object(forKey: showInactiveKey) == nil { return false }
            return defaults.bool(forKey: showInactiveKey)
        }
        set {
            lock.lock(); defer { lock.unlock() }
            defaults.set(newValue, forKey: showInactiveKey)
        }
    }

    var masterVolume: Float {
        get {
            lock.lock(); defer { lock.unlock() }
            if defaults.object(forKey: masterVolumeKey) == nil { return 1 }
            return GainMath.clamp01(defaults.float(forKey: masterVolumeKey))
        }
        set {
            lock.lock(); defer { lock.unlock() }
            defaults.set(GainMath.clamp01(newValue), forKey: masterVolumeKey)
        }
    }

    /// When true, app runs as menu-bar accessory (no Dock icon).
    var hideDockIcon: Bool {
        get {
            lock.lock(); defer { lock.unlock() }
            return defaults.bool(forKey: hideDockIconKey)
        }
        set {
            lock.lock(); defer { lock.unlock() }
            defaults.set(newValue, forKey: hideDockIconKey)
        }
    }
}
