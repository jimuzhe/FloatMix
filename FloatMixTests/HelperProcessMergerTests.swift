import XCTest
@testable import FloatMix

final class HelperProcessMergerTests: XCTestCase {
    func testChromeHelperMapsToChrome() {
        let identity = HelperProcessMerger.canonicalIdentity(
            bundleIdentifier: "com.google.Chrome.helper",
            processDisplayName: "Google Chrome Helper"
        )
        XCTAssertEqual(identity?.canonicalBundleIdentifier, "com.google.Chrome")
        XCTAssertEqual(identity?.displayNameHint, "Google Chrome")
    }

    func testEdgeHelperMapsToEdge() {
        let identity = HelperProcessMerger.canonicalIdentity(
            bundleIdentifier: "com.microsoft.edgemac.helper",
            processDisplayName: "Microsoft Edge Helper"
        )
        XCTAssertEqual(identity?.canonicalBundleIdentifier, "com.microsoft.edgemac")
    }

    func testMergeKeyGroupsHelpers() {
        let a = HelperProcessMerger.mergeKey(
            bundleIdentifier: "com.google.Chrome.helper",
            displayName: "Helper",
            pid: 1
        )
        let b = HelperProcessMerger.mergeKey(
            bundleIdentifier: "com.google.Chrome.helper.GPU",
            displayName: "Helper (GPU)",
            pid: 2
        )
        XCTAssertEqual(a, b)
        XCTAssertEqual(a, "com.google.Chrome")
    }

    func testUnknownWithoutBundleUsesPID() {
        let key = HelperProcessMerger.mergeKey(
            bundleIdentifier: nil,
            displayName: "mystery",
            pid: 42
        )
        XCTAssertEqual(key, "pid:42")
    }

    func testNormalAppUnchanged() {
        let identity = HelperProcessMerger.canonicalIdentity(
            bundleIdentifier: "com.spotify.client",
            processDisplayName: "Spotify"
        )
        XCTAssertEqual(identity?.canonicalBundleIdentifier, "com.spotify.client")
    }

    func testMergeCollapsesHelpersIntoOneLogicalApp() {
        let processes = [
            DiscoveredAudioProcess(
                objectID: 1,
                pid: 100,
                bundleIdentifier: "com.google.Chrome",
                displayName: "Google Chrome",
                isRunningOutput: false
            ),
            DiscoveredAudioProcess(
                objectID: 2,
                pid: 101,
                bundleIdentifier: "com.google.Chrome.helper",
                displayName: "Google Chrome Helper",
                isRunningOutput: true
            ),
            DiscoveredAudioProcess(
                objectID: 3,
                pid: 200,
                bundleIdentifier: "com.spotify.client",
                displayName: "Spotify",
                isRunningOutput: true
            )
        ]

        let merged = HelperProcessMerger.merge(processes: processes)
        XCTAssertEqual(merged.count, 2)

        let chrome = merged.first { $0.id == "com.google.Chrome" }
        XCTAssertNotNil(chrome)
        XCTAssertEqual(chrome?.members.count, 2)
        XCTAssertTrue(chrome?.isRunningOutput == true)
        XCTAssertEqual(chrome?.displayName, "Google Chrome")
    }

    func testHiddenBundles() {
        XCTAssertTrue(HelperProcessMerger.isHiddenBundleIdentifier("com.floatmix.app"))
        XCTAssertTrue(HelperProcessMerger.isHiddenBundleIdentifier("com.apple.audio.Core-Audio-Driver-Service"))
        XCTAssertFalse(HelperProcessMerger.isHiddenBundleIdentifier("com.apple.Music"))
    }
}
