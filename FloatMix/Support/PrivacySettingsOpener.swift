import AppKit
import Foundation

/// Deep-links into the correct Privacy & Security pane for the running macOS version.
enum PrivacySettingsOpener {
    /// Best-effort URLs for System Settings privacy panes related to process-tap audio capture.
    static func openAudioCapturePrivacy() {
        let candidates = preferredURLs()
        for url in candidates {
            if NSWorkspace.shared.open(url) {
                FMLog.info("Opened privacy settings via \(url.absoluteString)")
                return
            }
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security") {
            NSWorkspace.shared.open(url)
        }
    }

    static func preferredURLs() -> [URL] {
        // Order matters: Process Tap uses kTCCServiceAudioCapture on modern macOS.
        // Verified strings exist in SecurityPrivacyExtension on macOS 15.x:
        // Privacy_AudioCapture / Privacy_ScreenCapture / SCREENANDAUDIOCAPTURE
        let strings = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AudioCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension",
            "x-apple.systempreferences:com.apple.preference.security?Privacy",
            "x-apple.systempreferences:com.apple.preference.security"
        ]
        return strings.compactMap(URL.init(string:))
    }

    /// Reveal the running app bundle in Finder so the user can confirm installation.
    @discardableResult
    static func revealInstalledApp() -> URL? {
        let bundleURL = Bundle.main.bundleURL
        NSWorkspace.shared.activateFileViewerSelecting([bundleURL])
        return bundleURL
    }

    static var permissionHelpText: String {
        """
        FloatMix 通过 Core Audio Process Tap 在本机实时调节各应用音量（不录音、不上传）。

        授权位置（很重要，不是「麦克风」）：
        系统设置 → 隐私与安全性 →「音频录制」
        或「屏幕与系统音频录制」

        若列表里还没有 FloatMix：
        1. 确认已从 /Applications/FloatMix.app 启动
        2. 回到 FloatMix，对任意应用打开「控制」以触发系统授权弹窗
        3. 弹窗出现后点允许；再回设置里确认开关已打开
        """
    }

    static var shortPermissionHint: String {
        "需要「音频录制 / 屏幕与系统音频」权限。若列表没有 FloatMix，请先打开某个应用的控制以触发授权。"
    }
}
