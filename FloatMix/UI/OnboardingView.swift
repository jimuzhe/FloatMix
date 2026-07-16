import AppKit
import SwiftUI

struct OnboardingView: View {
    let onOpenPrivacy: () -> Void
    let onContinue: () -> Void

    var body: some View {
        ZStack {
            // Dim + blur over mixer without fully opaque sheet.
            VisualEffectBackground(material: .fullScreenUI, blendingMode: .withinWindow, state: .active)
                .opacity(0.88)
                .ignoresSafeArea()
            Color.black.opacity(0.16)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.accentColor.opacity(0.18))
                            .frame(width: 36, height: 36)
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("欢迎使用 FloatMix")
                            .font(.title3.weight(.semibold))
                        Text("真正的按应用音量控制")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Text("基于 macOS 公开 Core Audio Process Tap，不是系统主音量伪装，也不依赖私有 API 或虚拟声卡。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 10) {
                    bullet("发现正在播放声音的应用")
                    bullet("打开某一行的「控制」开关接管该应用")
                    bullet("拖动滑杆只改变该应用音量")
                    bullet("「全部停止」或退出即可恢复原始音频路径")
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("权限", systemImage: "hand.raised.fill")
                            .font(.subheadline.weight(.semibold))
                        Text(PrivacySettingsOpener.permissionHelpText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("打开「音频录制」权限…", action: onOpenPrivacy)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Text("音频仅在本机实时处理。FloatMix 不录制、不保存、不上传声音。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                HStack {
                    Spacer()
                    Button("开始使用", action: onContinue)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(22)
            .frame(maxWidth: 340)
            .background {
                ZStack {
                    VisualEffectBackground(material: .popover, blendingMode: .withinWindow)
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .shadow(color: .black.opacity(0.22), radius: 22, y: 10)
            .padding(20)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(Color.accentColor)
                .symbolRenderingMode(.hierarchical)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
