import AppKit
import SwiftUI

/// NSHostingView is opaque by default on some macOS versions; force clear so glass shows.
final class ClearHostingView<Content: View>: NSHostingView<Content> {
    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { true }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false
        window?.isOpaque = false
        window?.backgroundColor = .clear
        window?.isMovableByWindowBackground = true
    }
}

/// Owns a real translucent `NSWindow` with system frosted glass + Dock reopen support.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    static let shared = MainWindowController()

    private var window: NSWindow?

    var isVisible: Bool {
        guard let window else { return false }
        return window.isVisible && !window.isMiniaturized
    }

    func show() {
        guard let model = AppRuntime.model else {
            NSLog("[FloatMix] MainWindowController.show() — AppModel missing, will retry")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.show()
            }
            return
        }

        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let window, !isGlassConfigured(window) {
            NSLog("[FloatMix] Rebuilding non-glass window")
            window.orderOut(nil)
            window.delegate = nil
            self.window = nil
        }

        if let window {
            ensureTrafficLights(on: window)
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.collectionBehavior.insert(.moveToActiveSpace)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let root = MixerPanelView(style: .window, usesExternalGlassRoot: true)
            .environment(model)
            .frame(minWidth: 380, minHeight: 520)

        let hosting = ClearHostingView(rootView: root)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.autoresizingMask = [.width, .height]

        // Keep the stock contentView hierarchy so the titlebar + traffic lights stay intact.
        // Embed glass + SwiftUI as subviews instead of replacing the window chrome root.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        applyGlassChrome(to: window)

        let effect = NSVisualEffectView(frame: window.contentView?.bounds ?? .zero)
        effect.material = .sidebar
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.isEmphasized = true
        effect.wantsLayer = true
        effect.autoresizingMask = [.width, .height]

        hosting.frame = effect.bounds
        effect.addSubview(hosting)

        if let contentView = window.contentView {
            effect.frame = contentView.bounds
            contentView.wantsLayer = true
            contentView.layer?.backgroundColor = NSColor.clear.cgColor
            contentView.addSubview(effect)
        } else {
            window.contentView = effect
        }

        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 420, height: 600))
        window.collectionBehavior = [.moveToActiveSpace]
        window.setFrameAutosaveName("FloatMix.MainMixerWindow.glass3")
        window.center()
        ensureTrafficLights(on: window)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        NSLog("[FloatMix] Main glass window created with traffic lights")
    }

    private func isGlassConfigured(_ window: NSWindow) -> Bool {
        guard !window.isOpaque else { return false }
        guard window.backgroundColor == .clear || window.backgroundColor?.alphaComponent == 0 else {
            return false
        }
        // Closable titled chrome must remain available.
        guard window.styleMask.contains(.titled), window.styleMask.contains(.closable) else {
            return false
        }
        return window.isMovableByWindowBackground
    }

    private func applyGlassChrome(to window: NSWindow) {
        window.title = "FloatMix"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        if !window.styleMask.contains(.fullSizeContentView) {
            window.styleMask.insert(.fullSizeContentView)
        }
        // Ensure close / miniaturize / zoom are part of the style mask.
        window.styleMask.insert([.titled, .closable, .miniaturizable, .resizable])
        window.appearance = nil
    }

    private func ensureTrafficLights(on window: NSWindow) {
        window.styleMask.insert([.titled, .closable, .miniaturizable, .resizable])
        let types: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for type in types {
            if let button = window.standardWindowButton(type) {
                button.isHidden = false
                button.alphaValue = 1
                button.isEnabled = true
                // Keep above glass content.
                button.superview?.wantsLayer = true
            }
        }
        // Transparent titlebar still needs a usable drag/title region height.
        window.toolbar = nil
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
    }

    func windowWillClose(_ notification: Notification) {
        NSLog("[FloatMix] Main mixer window will close (retained for reopen)")
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if let window {
            ensureTrafficLights(on: window)
        }
    }
}
