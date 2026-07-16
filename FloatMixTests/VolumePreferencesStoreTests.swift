import XCTest
@testable import FloatMix

final class VolumePreferencesStoreTests: XCTestCase {
    func testSaveAndLoadByBundleID() {
        let suiteName = "floatmix.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = VolumePreferencesStore(defaults: defaults)
        store.save(
            bundleIdentifier: "com.example.music",
            volume: 0.33,
            isMuted: true,
            isPinned: true,
            autoControl: true
        )

        let loaded = store.load(bundleIdentifier: "com.example.music")
        XCTAssertEqual(loaded.volume, 0.33, accuracy: 0.0001)
        XCTAssertTrue(loaded.isMuted)
        XCTAssertTrue(loaded.isPinned)
        XCTAssertTrue(loaded.autoControl)
    }

    func testDefaultWhenMissing() {
        let suiteName = "floatmix.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = VolumePreferencesStore(defaults: defaults)
        let loaded = store.load(bundleIdentifier: "com.example.missing")
        XCTAssertEqual(loaded, .default)
    }

    func testVolumeClampedOnSave() {
        let suiteName = "floatmix.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = VolumePreferencesStore(defaults: defaults)
        store.save(bundleIdentifier: "com.example.clamp", volume: 2.5, isMuted: false)
        XCTAssertEqual(store.load(bundleIdentifier: "com.example.clamp").volume, 1.0)
    }

    func testLegacyPayloadWithoutAutoControlDecodes() throws {
        let suiteName = "floatmix.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let legacy = """
        {"volume":0.4,"isMuted":false,"isPinned":false}
        """.data(using: .utf8)!
        defaults.set(legacy, forKey: "floatmix.volume.com.example.legacy")

        let store = VolumePreferencesStore(defaults: defaults)
        let loaded = store.load(bundleIdentifier: "com.example.legacy")
        XCTAssertEqual(loaded.volume, 0.4, accuracy: 0.0001)
        XCTAssertFalse(loaded.autoControl)
    }

    func testMasterAndOnboardingFlags() {
        let suiteName = "floatmix.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = VolumePreferencesStore(defaults: defaults)
        XCTAssertFalse(store.hasCompletedOnboarding)
        store.hasCompletedOnboarding = true
        XCTAssertTrue(store.hasCompletedOnboarding)

        store.masterVolume = 0.55
        XCTAssertEqual(store.masterVolume, 0.55, accuracy: 0.0001)

        store.showInactiveApps = true
        XCTAssertTrue(store.showInactiveApps)

        XCTAssertFalse(store.hideDockIcon)
        store.hideDockIcon = true
        XCTAssertTrue(store.hideDockIcon)
    }
}
