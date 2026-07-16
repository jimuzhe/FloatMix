import SwiftUI

@main
struct FloatMixApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appModel: AppModel
    @State private var terminationObserver: AppTerminationObserver?

    init() {
        let model = AppModel()
        _appModel = State(initialValue: model)
        // So Dock reopen / status item work even before any scene content appears.
        AppRuntime.model = model
    }

    var body: some Scene {
        // Menu bar UI is an AppKit status-item panel (true rounded outer shell).
        // Keep Settings as the SwiftUI scene host for app lifecycle + preferences.
        Settings {
            SettingsView()
                .environment(appModel)
                .frame(width: 420, height: 360)
                .onAppear {
                    ensureTerminationObserver()
                    MenuBarPanelController.shared.install(model: appModel)
                }
                .background(ModelRegistrar(model: appModel))
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("显示混音窗口") {
                    AppRuntime.model = appModel
                    MainWindowController.shared.show()
                }
                .keyboardShortcut("1", modifiers: [.command])

                Button("显示菜单栏面板") {
                    AppRuntime.model = appModel
                    MenuBarPanelController.shared.install(model: appModel)
                    MenuBarPanelController.shared.show()
                }
                .keyboardShortcut("m", modifiers: [.command])

                Button("停止全部音频控制") {
                    appModel.stopAllControl()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])
            }
        }
    }

    private func ensureTerminationObserver() {
        if terminationObserver == nil {
            terminationObserver = AppTerminationObserver(model: appModel)
        }
    }
}

private struct ModelRegistrar: View {
    let model: AppModel
    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onAppear { AppRuntime.model = model }
            .task { AppRuntime.model = model }
    }
}
