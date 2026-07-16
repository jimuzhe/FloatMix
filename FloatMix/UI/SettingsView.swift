import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        Form {
            Section {
                Toggle("显示未活动应用", isOn: Binding(
                    get: { model.showInactiveApps },
                    set: { model.setShowInactiveApps($0) }
                ))
                Toggle("隐藏 Dock 图标", isOn: Binding(
                    get: { model.hideDockIcon },
                    set: { model.setHideDockIcon($0) }
                ))
                Text("隐藏后仅保留菜单栏图标；主窗口可从菜单栏打开。关闭后 Dock 图标会重新出现。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("主音量")
                    Slider(
                        value: Binding(
                            get: { Double(model.masterVolume) },
                            set: { model.setMasterVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .controlSize(.small)
                    Text("\(Int(model.masterVolume * 100))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
                LabeledContent("输出设备", value: model.outputDeviceName)
                LabeledContent("活动会话", value: "\(model.activeSessionCount)")
                LabeledContent("安装位置", value: Bundle.main.bundlePath)
            } header: {
                Text("混音器")
            }

            Section {
                Text(PrivacySettingsOpener.permissionHelpText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("打开「音频录制」权限设置…") {
                    model.openPrivacySettings()
                }
                Button("在 Finder 中显示 FloatMix") {
                    _ = PrivacySettingsOpener.revealInstalledApp()
                }
                Button("再次显示引导") {
                    model.showOnboarding = true
                }
            } header: {
                Text("隐私与安装")
            } footer: {
                Text("列表里没有 App 时，通常是因为还没触发过授权：请对任意播放中的应用打开「控制」。请找「音频录制」或「屏幕与系统音频录制」，不是「麦克风」。")
            }

            Section {
                Button("停止全部音频控制", role: .destructive) {
                    model.stopAllControl()
                }
                Text("销毁全部 Process Tap 与私有聚合设备，恢复各应用原始音频路径。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("安全")
            }

            Section {
                LabeledContent("版本", value: Self.appVersionLabel)
                LabeledContent("最低系统", value: "macOS 14.2")
                LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "—")
                Text("FloatMix 使用公开 Core Audio Process Tap API，不安装虚拟声卡，也不把系统主音量伪装成按应用控制。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("关于")
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private static var appVersionLabel: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }
}
