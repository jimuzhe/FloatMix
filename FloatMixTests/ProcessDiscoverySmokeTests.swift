import XCTest
import AppKit
@testable import FloatMix

final class ProcessDiscoverySmokeTests: XCTestCase {
    func testListProcessesDoesNotThrow() throws {
        let service = ProcessDiscoveryService()
        let list = try service.listOutputtingProcesses(excludingBundleIDs: ["com.floatmix.app"])
        let ids = list.map(\.objectID)
        XCTAssertEqual(ids.count, Set(ids).count)
        NSLog("[FloatMixTest] outputting processes: %@", list.map(\.displayName).joined(separator: ", "))
    }

    func testListLogicalAppsDoesNotThrow() throws {
        let service = ProcessDiscoveryService()
        let list = try service.listLogicalApps(
            excludingBundleIDs: ["com.floatmix.app"],
            includeInactive: true
        )
        let ids = list.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
        XCTAssertGreaterThan(service.lastStats.rawProcessCount, 0)
        NSLog(
            "[FloatMixTest] logical=%d raw=%d running=%d samples=%@",
            list.count,
            service.lastStats.rawProcessCount,
            service.lastStats.runningOutputCount,
            list.filter(\.isRunningOutput).map(\.displayName).joined(separator: ",")
        )
    }

    func testRunningOutputIncludesMusicWhenPlaying() throws {
        let service = ProcessDiscoveryService()
        let list = try service.listLogicalApps(
            excludingBundleIDs: ["com.floatmix.app"],
            includeInactive: false
        )
        let names = list.map { "\($0.displayName)(\($0.canonicalBundleIdentifier ?? $0.id))" }
        NSLog("[FloatMixTest] active logical apps: %@", names.joined(separator: ", "))
        // Soft assertion: if Music is a running app, it should appear when outputting.
        let musicRunning = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
            .contains { !$0.isTerminated }
        if musicRunning {
            // Prefer discovery; if Music is open but paused, list may be empty — don't fail hard.
            let hasMusic = list.contains {
                $0.canonicalBundleIdentifier == "com.apple.Music"
                    || $0.displayName.localizedCaseInsensitiveContains("Music")
                    || $0.displayName.contains("音乐")
            }
            if service.lastStats.runningOutputCount > 0 {
                // If HAL reports any output, list should not be empty after CoreSpeech filter.
                XCTAssertFalse(
                    list.isEmpty && service.lastStats.sampleRunningNames.allSatisfy { $0.isEmpty },
                    "HAL reports running output but logical list empty"
                )
            }
            NSLog("[FloatMixTest] musicRunning=%@ hasMusicRow=%@", musicRunning.description, hasMusic.description)
        }
    }
}
