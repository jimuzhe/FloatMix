import AppKit
import SwiftUI

/// Presentation density for shared mixer chrome.
enum MixerPanelStyle {
    /// Compact Control Center–like popover under the menu bar.
    case menuBar
    /// Larger independent mixer window.
    case window
}

/// Product mixer UI used by the menubar panel and the AppKit main window.
struct MixerPanelView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var style: MixerPanelStyle = .window
    /// Main window already hosts an `NSVisualEffectView` root; avoid double opaque layers there.
    var usesExternalGlassRoot: Bool = false

    private var isCompact: Bool { style == .menuBar }
    /// Room for traffic lights under transparent titlebar (main window only).
    private var titlebarClearance: CGFloat {
        (!isCompact && usesExternalGlassRoot) ? 30 : 0
    }

    var body: some View {
        ZStack {
            if !isCompact {
                WindowDragRegion()
                    .ignoresSafeArea()
            }

            VStack(spacing: 0) {
                if titlebarClearance > 0 {
                    // Keep content out of the system close/miniaturize/zoom buttons.
                    Color.clear
                        .frame(height: titlebarClearance)
                        .frame(maxWidth: .infinity)
                        .background { WindowDragRegion() }
                }

                header
                masterCard
                    .padding(.horizontal, isCompact ? 10 : 16)
                    .padding(.bottom, isCompact ? 6 : 10)

                sectionHeader
                    .padding(.horizontal, isCompact ? 12 : 18)
                    .padding(.bottom, isCompact ? 4 : 6)

                appList

                footerBar
            }

            if model.showOnboarding {
                OnboardingView(
                    onOpenPrivacy: { model.openPrivacySettings() },
                    onContinue: { model.completeOnboarding() }
                )
                .transition(.opacity)
            }
        }
        .floatMixGlassBackground(
            material: isCompact ? .popover : .sidebar,
            installEffect: !usesExternalGlassRoot
        )
        .onAppear {
            AppRuntime.model = model
            model.refreshApps()
            model.refreshOutputDevice()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(isCompact ? "音量" : "混音器")
                    .font(isCompact ? .subheadline.weight(.semibold) : .title3.weight(.semibold))
                Text(model.outputDeviceName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if model.isRebuilding {
                ProgressView()
                    .controlSize(.small)
            }

            statusChip
        }
        .padding(.horizontal, isCompact ? 12 : 18)
        .padding(.top, isCompact ? 10 : 4)
        .padding(.bottom, isCompact ? 8 : 12)
        .background {
            if !isCompact { WindowDragRegion() }
        }
    }

    private var statusChip: some View {
        let active = model.activeSessionCount
        return HStack(spacing: 5) {
            Circle()
                .fill(active > 0 ? Color.green.opacity(0.9) : Color.secondary.opacity(0.4))
                .frame(width: 6, height: 6)
            Text(active > 0 ? "\(active) 控制中" : "待命")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }

    // MARK: - Master

    private var masterCard: some View {
        VStack(alignment: .leading, spacing: isCompact ? 6 : 10) {
            HStack(spacing: 10) {
                Button {
                    model.toggleSystemMute()
                } label: {
                    ZStack {
                        Circle()
                            .fill(model.isSystemMuted ? Color.orange.opacity(0.18) : Color.accentColor.opacity(0.16))
                            .frame(width: isCompact ? 28 : 34, height: isCompact ? 28 : 34)
                        Image(systemName: masterSymbol)
                            .font(.system(size: isCompact ? 12 : 14, weight: .semibold))
                            .foregroundStyle(model.isSystemMuted ? Color.orange : Color.accentColor)
                    }
                }
                .buttonStyle(.plain)
                .help(model.isSystemMuted ? "取消系统静音" : "系统静音")

                VStack(alignment: .leading, spacing: 2) {
                    Text("系统音量")
                        .font(isCompact ? .caption.weight(.semibold) : .headline.weight(.semibold))
                    Text(model.isSystemMuted ? "已静音" : "输出到当前默认设备")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Text(model.isSystemMuted ? "静音" : "\(Int(model.masterVolume * 100))%")
                    .font(.system(isCompact ? .body : .title3, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary.opacity(0.85))
                    .frame(minWidth: isCompact ? 36 : 48, alignment: .trailing)
            }

            Slider(
                value: Binding(
                    get: { Double(model.masterVolume) },
                    set: { model.setMasterVolume(Float($0)) }
                ),
                in: 0...1
            )
            .controlSize(isCompact ? .small : .regular)
        }
        .padding(.horizontal, isCompact ? 12 : 14)
        .padding(.vertical, isCompact ? 10 : 14)
        .background {
            RoundedRectangle(cornerRadius: isCompact ? 12 : 16, style: .continuous)
                .fill(Color.primary.opacity(isCompact ? 0.06 : 0.07))
                .overlay {
                    RoundedRectangle(cornerRadius: isCompact ? 12 : 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                }
        }
    }

    private var masterSymbol: String {
        if model.isSystemMuted || model.masterVolume <= 0.001 { return "speaker.slash.fill" }
        if model.masterVolume < 0.34 { return "speaker.wave.1.fill" }
        if model.masterVolume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    // MARK: - Apps

    private var sectionHeader: some View {
        HStack(spacing: 8) {
            Text("应用音量")
                .font(isCompact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            if !model.apps.isEmpty {
                Text("\(model.apps.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var appList: some View {
        Group {
            if model.apps.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: isCompact ? 0 : 8) {
                        ForEach(model.apps) { app in
                            AppMixerRowView(appID: app.id, compact: isCompact)
                                .padding(.horizontal, isCompact ? 8 : 0)
                                .padding(.vertical, isCompact ? 2 : 0)
                                .background {
                                    if !isCompact {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(Color.primary.opacity(0.055))
                                    }
                                }
                                .padding(.horizontal, isCompact ? 4 : 16)
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 8)
            Image(systemName: "waveform")
                .font(.system(size: isCompact ? 22 : 28, weight: .light))
                .foregroundStyle(.tertiary)
            Text("暂无正在播放的应用")
                .font(isCompact ? .caption.weight(.medium) : .callout.weight(.medium))
            Text(
                isCompact
                    ? "开始播放后会出现在这里"
                    : "在 Music、Safari、浏览器等应用开始播放后，这里会出现对应音量控制。"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 280)

            HStack(spacing: 8) {
                Button {
                    model.refreshApps()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if !model.showInactiveApps {
                    Button {
                        model.setShowInactiveApps(true)
                    } label: {
                        Label("显示全部", systemImage: "eye")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 16)
    }

    // MARK: - Footer

    private var footerBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = model.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }

            if let hint = model.permissionHint {
                HStack(alignment: .top, spacing: 8) {
                    Text(hint)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button("隐私设置") {
                        model.openPrivacySettings()
                    }
                    .font(.caption2)
                    .buttonStyle(.link)
                }
            }

            Divider().opacity(0.35)

            HStack(spacing: 10) {
                Button {
                    model.refreshApps()
                    model.refreshOutputDevice()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .labelStyle(.iconOnly)
                .help("刷新应用列表")

                if !isCompact {
                    Toggle(isOn: Binding(
                        get: { model.showInactiveApps },
                        set: { model.setShowInactiveApps($0) }
                    )) {
                        Text("显示未活动")
                            .font(.caption)
                    }
                    .toggleStyle(.checkbox)
                    .help("列出当前未输出音频的应用")
                }

                Spacer(minLength: 8)

                if model.activeSessionCount > 0 {
                    Button(isCompact ? "停止" : "全部停止", role: .destructive) {
                        model.stopAllControl()
                    }
                    .controlSize(.small)
                }

                if isCompact {
                    Button {
                        MainWindowController.shared.show()
                    } label: {
                        Image(systemName: "macwindow")
                    }
                    .help("打开主窗口")
                }

                Button {
                    openSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .help("设置")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)

            if !isCompact {
                HStack {
                    Text(model.statusMessage)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text("本机实时 · 不录制")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.top, 8)
        .padding(.bottom, isCompact ? 10 : 14)
    }
}
