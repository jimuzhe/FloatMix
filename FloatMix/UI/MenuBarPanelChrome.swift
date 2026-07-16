import AppKit
import SwiftUI

/// Rounds the *outer* MenuBarExtra panel and removes the system square plate /
/// opaque border stroke that otherwise peeks under custom rounded glass.
struct MenuBarPanelChrome: NSViewRepresentable {
    var cornerRadius: CGFloat = 30

    func makeCoordinator() -> Coordinator {
        Coordinator(cornerRadius: cornerRadius)
    }

    func makeNSView(context: Context) -> NSView {
        let view = ChromeHostView()
        view.coordinator = context.coordinator
        context.coordinator.cornerRadius = cornerRadius
        context.coordinator.hostView = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.cornerRadius = cornerRadius
        context.coordinator.hostView = nsView as? ChromeHostView
        context.coordinator.scheduleApply(force: true)
    }

    @MainActor
    final class Coordinator {
        var cornerRadius: CGFloat
        weak var hostView: ChromeHostView?
        private var lastToken: UInt = 0
        private var pendingWork: DispatchWorkItem?

        init(cornerRadius: CGFloat) {
            self.cornerRadius = cornerRadius
        }

        func scheduleApply(force: Bool) {
            apply(force: force)
            pendingWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.apply(force: true)
            }
            pendingWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.apply(force: true)
            }
        }

        func apply(force: Bool) {
            guard let window = hostView?.window else { return }

            let token =
                UInt(window.frame.width.rounded()) &<< 16
                ^ UInt(window.frame.height.rounded())
                ^ UInt(cornerRadius.rounded())
            if !force, token == lastToken { return }
            lastToken = token

            // Transparent host window — no stock fill / square stroke plate.
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }

            guard let contentView = window.contentView else {
                window.invalidateShadow()
                return
            }

            // Shell rounding + kill opaque borders on the outer containers.
            styleShell(contentView)
            if let frameView = contentView.superview {
                styleShell(frameView)

                for sibling in frameView.subviews where sibling !== contentView {
                    let typeName = String(describing: type(of: sibling))
                    if isSystemChromeName(typeName) {
                        sibling.isHidden = true
                        sibling.alphaValue = 0
                        clearBorders(on: sibling, depth: 0)
                        continue
                    }
                    if isFullBleed(sibling, of: frameView) {
                        styleShell(sibling)
                        hideEmptyBackdrop(sibling)
                    }
                }
            }

            // Walk full-bleed plates under content, and strip *all* layer borders.
            clearFullBleedPlates(in: contentView, root: contentView, depth: 0)
            clearBorders(on: contentView, depth: 0)
            if let frameView = contentView.superview {
                clearBorders(on: frameView, depth: 0)
            }

            window.invalidateShadow()
        }

        private func styleShell(_ view: NSView) {
            view.wantsLayer = true
            guard let layer = view.layer else { return }
            layer.cornerRadius = cornerRadius
            layer.cornerCurve = .continuous
            layer.masksToBounds = true
            layer.backgroundColor = NSColor.clear.cgColor
            layer.isOpaque = false
            // Critical: stock MenuBarExtra often draws a 0.5–1pt opaque square stroke.
            layer.borderWidth = 0
            layer.borderColor = NSColor.clear.cgColor
            layer.shadowOpacity = 0

            if let effect = view as? NSVisualEffectView {
                effect.wantsLayer = true
                effect.layer?.masksToBounds = true
                effect.layer?.cornerRadius = cornerRadius
                effect.layer?.cornerCurve = .continuous
                effect.layer?.backgroundColor = NSColor.clear.cgColor
                effect.layer?.borderWidth = 0
                effect.layer?.borderColor = NSColor.clear.cgColor
            }
        }

        private func clearBorders(on view: NSView, depth: Int) {
            guard depth < 10 else { return }
            view.wantsLayer = true
            if let layer = view.layer {
                stripBorder(on: layer)
                if let sublayers = layer.sublayers {
                    for sub in sublayers {
                        stripBorder(on: sub)
                    }
                }
            }

            let typeName = String(describing: type(of: view))
            if isSystemChromeName(typeName) {
                view.isHidden = true
                view.alphaValue = 0
            }

            for child in view.subviews {
                clearBorders(on: child, depth: depth + 1)
            }
        }

        private func stripBorder(on layer: CALayer) {
            layer.borderWidth = 0
            layer.borderColor = NSColor.clear.cgColor
            // Some AppKit chrome uses shape layers as hairline borders.
            if let shape = layer as? CAShapeLayer {
                let pathBounds = shape.path?.boundingBoxOfPath
                let isHairlineLike =
                    shape.lineWidth > 0
                    && shape.lineWidth <= 2.0
                    && (shape.fillColor == nil || (shape.fillColor?.alpha ?? 0) < 0.05)
                if isHairlineLike {
                    shape.strokeColor = NSColor.clear.cgColor
                    shape.lineWidth = 0
                    shape.opacity = 0
                }
                // If a shape is essentially the full square outline, neutralize it.
                if let pathBounds,
                   pathBounds.width > 10,
                   pathBounds.height > 10,
                   shape.lineWidth > 0
                {
                    shape.strokeColor = NSColor.clear.cgColor
                    shape.lineWidth = 0
                }
            }
        }

        private func isSystemChromeName(_ typeName: String) -> Bool {
            typeName.contains("Titlebar")
                || typeName.contains("Border")
                || typeName.contains("NSThemeFrame") == false && typeName.contains("Frame") && typeName.contains("Border")
                || typeName.contains("Separator")
                || typeName.contains("Backdrop")
                || typeName.contains("Shadow")
        }

        private func clearFullBleedPlates(in view: NSView, root: NSView, depth: Int) {
            guard depth < 6 else { return }
            for child in view.subviews {
                if isFullBleed(child, of: root) || isFullBleed(child, of: view) {
                    styleShell(child)
                    if isFullBleed(child, of: root) {
                        hideEmptyBackdrop(child)
                    }
                }
                clearFullBleedPlates(in: child, root: root, depth: depth + 1)
            }
        }

        private func hideEmptyBackdrop(_ view: NSView) {
            if view is NSVisualEffectView, view.subviews.isEmpty {
                styleShell(view)
                return
            }
            let typeName = String(describing: type(of: view))
            if view.subviews.isEmpty,
               !(view is NSControl),
               !(view is NSTextField),
               typeName.contains("Background")
                || typeName.contains("Backdrop")
                || typeName.contains("Material")
                || typeName.contains("Border")
            {
                view.isHidden = true
                view.alphaValue = 0
            }
        }

        private func isFullBleed(_ view: NSView, of parent: NSView) -> Bool {
            guard parent.bounds.width > 1, parent.bounds.height > 1 else { return false }
            let dw = abs(view.bounds.width - parent.bounds.width)
            let dh = abs(view.bounds.height - parent.bounds.height)
            return dw < 4 && dh < 4 && view.bounds.width > parent.bounds.width * 0.9
        }
    }
}

@MainActor
final class ChromeHostView: NSView {
    weak var coordinator: MenuBarPanelChrome.Coordinator?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        coordinator?.hostView = self
        coordinator?.scheduleApply(force: true)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        coordinator?.scheduleApply(force: true)
    }

    override func layout() {
        super.layout()
        coordinator?.apply(force: false)
    }
}

extension View {
    func floatMixMenuBarOuterChrome(cornerRadius: CGFloat = 30) -> some View {
        background(MenuBarPanelChrome(cornerRadius: cornerRadius))
    }
}
