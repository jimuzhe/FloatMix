import AppKit
import Foundation

extension Notification.Name {
    static let floatMixOpenMainWindow = Notification.Name("FloatMixOpenMainWindow")
}

/// Handles Dock clicks and launch activation for a menubar + window hybrid app.
///
/// Note: not marked @MainActor on the class itself so AppKit always delivers
/// delegate callbacks reliably; UI work is hopped to the main queue.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var becomeActiveWorkItem: DispatchWorkItem?
    private var terminationObserver: AppTerminationObserver?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Default visible Dock; preference may switch to accessory after model loads.
        NSApp.setActivationPolicy(.regular)

        DispatchQueue.main.async {
            if let model = AppRuntime.model {
                self.terminationObserver = AppTerminationObserver(model: model)
                MenuBarPanelController.shared.install(model: model)
                AppModel.applyDockVisibility(hideDockIcon: model.hideDockIcon)
                // Menu-bar-first: skip forcing main window when Dock is hidden,
                // unless first-run onboarding still needs to appear.
                if model.hideDockIcon && !model.showOnboarding {
                    NSApp.activate(ignoringOtherApps: true)
                } else {
                    NSApp.activate(ignoringOtherApps: true)
                    MainWindowController.shared.show()
                }
            } else {
                NSApp.activate(ignoringOtherApps: true)
                MainWindowController.shared.show()
            }
        }
        // Retry once in case model registration races first paint.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if let model = AppRuntime.model {
                MenuBarPanelController.shared.install(model: model)
                AppModel.applyDockVisibility(hideDockIcon: model.hideDockIcon)
                if model.hideDockIcon && !model.showOnboarding {
                    return
                }
            }
            MainWindowController.shared.show()
        }
    }

    /// Dock icon click while already running.
    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        NSLog("[FloatMix] applicationShouldHandleReopen hasVisibleWindows=%@", flag ? "true" : "false")
        DispatchQueue.main.async {
            MainWindowController.shared.show()
        }
        return true
    }

    /// Some Dock activations only send become-active without reopen when
    /// AppKit thinks a status-item related window counts as visible.
    func applicationDidBecomeActive(_ notification: Notification) {
        becomeActiveWorkItem?.cancel()
        let work = DispatchWorkItem {
            // Don't steal focus from the menu-bar panel.
            if MenuBarPanelController.shared.isVisible { return }
            if MainWindowController.shared.isVisible { return }
            // Accessory / menu-bar-only mode: never auto-pop main window on activate.
            if NSApp.activationPolicy() == .accessory { return }
            if AppRuntime.model?.hideDockIcon == true { return }
            let hasTitledKey = NSApp.windows.contains { window in
                window.isVisible
                    && window.styleMask.contains(.titled)
                    && !window.styleMask.contains(.nonactivatingPanel)
                    && window.isKeyWindow
            }
            if hasTitledKey { return }
            MainWindowController.shared.show()
        }
        becomeActiveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    static func bringMainWindowForward(createIfNeeded: Bool = true) {
        DispatchQueue.main.async {
            MainWindowController.shared.show()
        }
    }
}
