import AppKit
import SwiftUI

/// True macOS frosted-glass backdrop (Gaussian blur via `NSVisualEffectView`).
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active
    var emphasized: Bool = true
    /// Optional continuous corner mask for MenuBarExtra outer shell.
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        configure(view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        configure(nsView)
    }

    private func configure(_ view: NSVisualEffectView) {
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.isEmphasized = emphasized
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.layer?.isOpaque = false
        if cornerRadius > 0 {
            view.layer?.cornerRadius = cornerRadius
            view.layer?.cornerCurve = .continuous
            view.layer?.masksToBounds = true
        }
        // Allow dragging when this view is used as a panel background.
        // (Window still needs isMovableByWindowBackground = true.)
        view.autoresizingMask = [.width, .height]
    }
}

/// Transparent container that lets mouse drags move the window (for empty chrome).
final class WindowDragNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
}

struct WindowDragRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragNSView {
        let v = WindowDragNSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.clear.cgColor
        return v
    }

    func updateNSView(_ nsView: WindowDragNSView, context: Context) {}
}

struct GlassPanelModifier: ViewModifier {
    var material: NSVisualEffectView.Material = .hudWindow
    /// When true, also install an in-SwiftUI visual effect layer.
    /// Main AppKit window already has effect as contentView root, so can be false there.
    var installEffect: Bool = true

    func body(content: Content) -> some View {
        content
            .background {
                if installEffect {
                    VisualEffectBackground(material: material)
                        .ignoresSafeArea()
                } else {
                    Color.clear
                }
            }
    }
}

extension View {
    func floatMixGlassBackground(
        material: NSVisualEffectView.Material = .hudWindow,
        installEffect: Bool = true
    ) -> some View {
        modifier(GlassPanelModifier(material: material, installEffect: installEffect))
    }
}
