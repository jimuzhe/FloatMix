import AppKit
import Foundation

/// Ensures Process Tap / Aggregate cleanup on quit paths we can observe.
@MainActor
final class AppTerminationObserver {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillTerminate),
            name: NSApplication.willTerminateNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleWillTerminate() {
        model.shutdown()
    }
}
