import AppKit
import SwiftUI

/// Menu-bar popover styled like macOS Control Center (紧凑模块卡片 + 系统毛玻璃).
struct MenuBarControlCenterView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    /// When true, the AppKit status panel already provides the rounded glass shell.
    var usesExternalGlassShell: Bool = false

    private let panelWidth: CGFloat = 300
    /// Outer panel radius for optional in-view shell / hairline.
    private let outerPanelRadius: CGFloat = 20
    /// Inner module cards stay slightly tighter than the outer shell.
    private let moduleRadius: CGFloat = 14

    var body: some View {
        VStack(spacing: 10) {
            masterModule
            appsModule
            footerModule
        }
        .padding(12)
        .frame(width: panelWidth)
        .fixedSize(horizontal: true, vertical: true)
        .background {
            if usesExternalGlassShell {
                // AppKit `RoundedMenuBarGlassView` is the only opaque/glass plate.
                Color.clear
            } else {
                VisualEffectBackground(
                    material: .hudWindow,
                    blendingMode: .behindWindow,
                    state: .active,
                    cornerRadius: outerPanelRadius
                )
                .clipShape(RoundedRectangle(cornerRadius: outerPanelRadius, style: .continuous))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: outerPanelRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: outerPanelRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: outerPanelRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
        }
        .onAppear {
            AppRuntime.model = model
            model.refreshApps()
            model.refreshOutputDevice()
        }
    }

    // MARK: - Master (Control Center sound tile)

    private var masterModule: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    model.toggleSystemMute()
                } label: {
                    ccCircleIcon(
                        systemName: masterSymbol,
                        emphasized: !model.isSystemMuted && model.masterVolume > 0.001
                    )
                }
                .buttonStyle(.plain)
                .help(model.isSystemMuted ? "取消系统静音" : "系统静音")

                VStack(alignment: .leading, spacing: 1) {
                    Text("系统音量")
                        .font(.system(size: 12, weight: .semibold))
                    Text(model.outputDeviceName)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(model.isSystemMuted ? "静音" : "\(Int(model.masterVolume * 100))")
                    .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Slider(
                value: Binding(
                    get: { Double(model.masterVolume) },
                    set: { model.setMasterVolume(Float($0)) }
                ),
                in: 0...1
            )
            .controlSize(.small)
            .tint(.white.opacity(0.85))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(moduleBackground)
    }

    private var masterSymbol: String {
        if model.isSystemMuted || model.masterVolume <= 0.001 { return "speaker.slash.fill" }
        if model.masterVolume < 0.34 { return "speaker.wave.1.fill" }
        if model.masterVolume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    // MARK: - Apps module

    private var appsModule: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("应用音量")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if model.isRebuilding {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text(model.activeSessionCount > 0 ? "\(model.activeSessionCount) 控制中" : "待命")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)

            if model.apps.isEmpty {
                emptyApps
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
            } else {
                // Cap visible height so the popover stays Control Center sized.
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(Array(model.apps.enumerated()), id: \.element.id) { index, app in
                            ControlCenterAppRow(appID: app.id)
                            if index < model.apps.count - 1 {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.08))
                                    .frame(height: 1)
                                    .padding(.leading, 48)
                            }
                        }
                    }
                }
                // Denser rows: allow more sources without growing the popover too much.
                .frame(maxHeight: 240)
            }
        }
        .background(moduleBackground)
    }

    private var emptyApps: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.slash")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.tertiary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("暂无播放中的应用")
                        .font(.system(size: 12, weight: .medium))
                    Text(model.discoverySummary.isEmpty ? "开始播放后会出现在这里" : model.discoverySummary)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button {
                    model.refreshApps()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("刷新")
            }

            Button {
                model.setShowInactiveApps(true)
            } label: {
                Text("显示未活动应用")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Footer actions (CC-style chips)

    private var footerModule: some View {
        VStack(spacing: 8) {
            if let error = model.lastError {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }

            if model.permissionHint != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text(PrivacySettingsOpener.shortPermissionHint)
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        ccActionChip(title: "打开权限设置", systemImage: "lock.shield") {
                            model.openPrivacySettings()
                        }
                        ccActionChip(title: "显示 App", systemImage: "folder") {
                            _ = PrivacySettingsOpener.revealInstalledApp()
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(moduleBackground)
            }

            HStack(spacing: 8) {
                ccActionChip(
                    title: "刷新",
                    systemImage: "arrow.clockwise"
                ) {
                    model.refreshApps()
                    model.refreshOutputDevice()
                }

                if model.activeSessionCount > 0 {
                    ccActionChip(
                        title: "全部停止",
                        systemImage: "stop.fill",
                        destructive: true
                    ) {
                        model.stopAllControl()
                    }
                }

                Spacer(minLength: 0)

                ccIconButton(systemImage: "macwindow", help: "打开窗口") {
                    MainWindowController.shared.show()
                }
                ccIconButton(systemImage: "gearshape.fill", help: "设置") {
                    openSettings()
                }
            }
        }
    }

    // MARK: - Building blocks

    private var moduleBackground: some View {
        RoundedRectangle(cornerRadius: moduleRadius, style: .continuous)
            .fill(Color.primary.opacity(0.08))
            .overlay {
                RoundedRectangle(cornerRadius: moduleRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
    }

    private func ccCircleIcon(systemName: String, emphasized: Bool) -> some View {
        ZStack {
            Circle()
                .fill(emphasized ? Color.accentColor : Color.primary.opacity(0.12))
                .frame(width: 28, height: 28)
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(emphasized ? Color.white : Color.primary.opacity(0.85))
        }
    }

    private func ccActionChip(
        title: String,
        systemImage: String,
        destructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                Capsule(style: .continuous)
                    .fill(destructive ? Color.red.opacity(0.16) : Color.primary.opacity(0.08))
            )
            .foregroundStyle(destructive ? Color.red : Color.primary.opacity(0.9))
        }
        .buttonStyle(.plain)
    }

    private func ccIconButton(systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(0.08)))
                .foregroundStyle(.primary.opacity(0.85))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Per-app row (Control Center list style, dense)

private struct ControlCenterAppRow: View {
    @Environment(AppModel.self) private var model
    let appID: String

    private var app: MixerAppRow? {
        model.apps.first(where: { $0.id == appID })
    }

    var body: some View {
        if let app {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    appIcon(app)

                    HStack(spacing: 4) {
                        Text(app.displayName)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                        if app.isRunningOutput {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 4, height: 4)
                        }
                    }

                    Spacer(minLength: 4)

                    Text(statusLabel(app))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)

                    Toggle(
                        "",
                        isOn: Binding(
                            get: { app.isControlling },
                            set: { _ in model.toggleControl(for: app.id) }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.mini)
                    .tint(.accentColor)
                }

                HStack(spacing: 6) {
                    Button {
                        model.toggleMute(for: app.id)
                    } label: {
                        Image(systemName: muteSymbol(app))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(app.isMuted ? Color.orange : Color.secondary)
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.plain)
                    .disabled(!app.isControlling)
                    .opacity(app.isControlling ? 1 : 0.35)

                    VStack(spacing: 2) {
                        Slider(
                            value: Binding(
                                get: { Double(app.volume) },
                                set: { model.setVolume(for: app.id, value: Float($0)) }
                            ),
                            in: 0...1
                        )
                        .controlSize(.mini)
                        .disabled(!app.isControlling)
                        .opacity(app.isControlling ? 1 : 0.35)

                        if app.isControlling {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.08))
                                    Capsule()
                                        .fill(meterColor(app.peakLevel))
                                        .frame(
                                            width: max(
                                                2,
                                                geo.size.width * CGFloat(min(max(app.peakLevel, 0), 1))
                                            )
                                        )
                                }
                            }
                            .frame(height: 1.5)
                        }
                    }

                    Text("\(Int(app.volume * 100))")
                        .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 22, alignment: .trailing)
                }

                if let error = app.lastError {
                    Text(error)
                        .font(.system(size: 9))
                        .foregroundStyle(.red)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .opacity(app.isControlling || app.isRunningOutput ? 1 : 0.72)
            .contextMenu {
                Button(app.isControlling ? "停止控制" : "开始控制") {
                    model.toggleControl(for: app.id)
                }
                Button(app.isMuted ? "取消静音" : "静音") {
                    model.toggleMute(for: app.id)
                }
                .disabled(!app.isControlling)
                Button(app.isPinned ? "取消固定" : "固定") {
                    model.togglePin(for: app.id)
                }
                Button(app.autoControl ? "关闭自动" : "开启自动") {
                    model.setAutoControl(for: app.id, enabled: !app.autoControl)
                }
            }
        }
    }

    private func statusLabel(_ app: MixerAppRow) -> String {
        if app.isControlling { return "控制中" }
        if app.isRunningOutput { return "播放" }
        return ""
    }

    private func appIcon(_ app: MixerAppRow) -> some View {
        Image(nsImage: iconImage(for: app))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: 20, height: 20)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func iconImage(for app: MixerAppRow) -> NSImage {
        if let bundle = app.bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        if app.primaryPID > 0,
           let running = NSRunningApplication(processIdentifier: app.primaryPID),
           let icon = running.icon {
            return icon
        }
        return NSWorkspace.shared.icon(forFile: "/System/Applications/Utilities/Activity Monitor.app")
    }

    private func muteSymbol(_ app: MixerAppRow) -> String {
        if !app.isControlling { return "speaker.wave.2" }
        if app.isMuted || app.volume <= 0.001 { return "speaker.slash.fill" }
        if app.volume < 0.34 { return "speaker.wave.1.fill" }
        if app.volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func meterColor(_ peak: Float) -> Color {
        if peak > 0.85 { return .red.opacity(0.85) }
        if peak > 0.6 { return .orange.opacity(0.85) }
        return .accentColor.opacity(0.85)
    }
}
