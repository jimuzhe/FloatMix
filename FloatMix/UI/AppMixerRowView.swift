import AppKit
import SwiftUI

struct AppMixerRowView: View {
    @Environment(AppModel.self) private var model
    let appID: String
    var compact: Bool = false

    private var app: MixerAppRow? {
        model.apps.first(where: { $0.id == appID })
    }

    var body: some View {
        if let app {
            Group {
                if compact {
                    compactBody(app)
                } else {
                    fullBody(app)
                }
            }
            .opacity(app.isControlling || app.isRunningOutput ? 1 : 0.72)
            .contextMenu { contextMenu(for: app) }
        }
    }

    // MARK: - Compact (menu bar / Control Center style)

    private func compactBody(_ app: MixerAppRow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                appIcon(for: app, size: 18, corner: 4)

                Text(app.displayName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                if app.isRunningOutput {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 5, height: 5)
                        .help("正在播放")
                }

                Spacer(minLength: 4)

                Toggle(
                    "控制",
                    isOn: Binding(
                        get: { app.isControlling },
                        set: { _ in model.toggleControl(for: app.id) }
                    )
                )
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.mini)
            }

            HStack(spacing: 6) {
                Button {
                    model.toggleMute(for: app.id)
                } label: {
                    Image(systemName: muteSymbol(for: app))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(app.isMuted ? Color.orange : Color.secondary)
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.borderless)
                .disabled(!app.isControlling)

                Slider(
                    value: Binding(
                        get: { Double(app.volume) },
                        set: { model.setVolume(for: app.id, value: Float($0)) }
                    ),
                    in: 0...1
                )
                .controlSize(.mini)
                .disabled(!app.isControlling)
                .opacity(app.isControlling ? 1 : 0.4)

                Text("\(Int(app.volume * 100))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 24, alignment: .trailing)
            }

            if app.isControlling {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(meterColor(app.peakLevel))
                            .frame(width: max(2, geo.size.width * CGFloat(min(max(app.peakLevel, 0), 1))))
                    }
                }
                .frame(height: 1.5)
                .padding(.leading, 18)
            }

            if let error = app.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 1)
    }

    // MARK: - Full window

    private func fullBody(_ app: MixerAppRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                appIcon(for: app, size: 28, corner: 7)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(app.displayName)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)

                        if app.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }

                        if app.autoControl {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.yellow.opacity(0.9))
                        }

                        if app.isRunningOutput {
                            Text("播放中")
                                .font(.system(size: 9, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.green)
                        }
                    }

                    Text(subtitle(for: app))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Toggle(
                    "控制",
                    isOn: Binding(
                        get: { app.isControlling },
                        set: { _ in model.toggleControl(for: app.id) }
                    )
                )
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .help(app.isControlling ? "停止控制" : "开始控制")
            }

            HStack(spacing: 8) {
                Button {
                    model.toggleMute(for: app.id)
                } label: {
                    Image(systemName: muteSymbol(for: app))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(app.isMuted ? Color.orange : Color.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .disabled(!app.isControlling)
                .help(app.isMuted ? "取消静音" : "静音")

                Slider(
                    value: Binding(
                        get: { Double(app.volume) },
                        set: { model.setVolume(for: app.id, value: Float($0)) }
                    ),
                    in: 0...1
                )
                .controlSize(.small)
                .disabled(!app.isControlling)
                .opacity(app.isControlling ? 1 : 0.45)

                Text("\(Int(app.volume * 100))%")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            }

            if app.isControlling {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(meterColor(app.peakLevel))
                            .frame(width: max(2, geo.size.width * CGFloat(min(max(app.peakLevel, 0), 1))))
                    }
                }
                .frame(height: 3)
            }

            if let error = app.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        // Pin / auto-control live in the context menu to keep cards clean.
    }

    // MARK: - Shared

    @ViewBuilder
    private func contextMenu(for app: MixerAppRow) -> some View {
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
        Button(app.autoControl ? "关闭自动控制" : "开启自动控制") {
            model.setAutoControl(for: app.id, enabled: !app.autoControl)
        }
        Divider()
        Button("复制 Bundle ID") {
            if let bundle = app.bundleIdentifier {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(bundle, forType: .string)
            }
        }
        .disabled(app.bundleIdentifier == nil)
        Button("在窗口中打开") {
            MainWindowController.shared.show()
        }
    }

    private func muteSymbol(for app: MixerAppRow) -> String {
        if !app.isControlling { return "speaker.wave.2" }
        if app.isMuted || app.volume <= 0.001 { return "speaker.slash.fill" }
        if app.volume < 0.34 { return "speaker.wave.1.fill" }
        if app.volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func subtitle(for app: MixerAppRow) -> String {
        var parts: [String] = []
        if app.isControlling {
            parts.append("控制中")
        } else if app.isRunningOutput {
            parts.append("正在播放")
        } else {
            parts.append("未活动")
        }
        if app.memberObjectIDs.count > 1 {
            parts.append("\(app.memberObjectIDs.count) 进程")
        }
        parts.append("PID \(app.primaryPID)")
        return parts.joined(separator: " · ")
    }

    private func appIcon(for app: MixerAppRow, size: CGFloat, corner: CGFloat) -> some View {
        Image(nsImage: iconImage(for: app))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    private func iconImage(for app: MixerAppRow) -> NSImage {
        if let bundle = app.bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        if let running = NSRunningApplication(processIdentifier: app.primaryPID),
           let icon = running.icon {
            return icon
        }
        return NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil)
            ?? NSImage(size: NSSize(width: 32, height: 32))
    }

    private func meterColor(_ peak: Float) -> Color {
        if peak > 0.9 { return .red.opacity(0.9) }
        if peak > 0.6 { return .orange.opacity(0.9) }
        return Color.accentColor.opacity(0.85)
    }
}
