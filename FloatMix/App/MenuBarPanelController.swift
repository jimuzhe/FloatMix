import AppKit
import SwiftUI

/// Custom status-item panel with a real Control Center–like outer shell.
///
/// SwiftUI `MenuBarExtra(.window)` always keeps a system square chrome plate;
/// this AppKit panel is borderless + fully transparent, so only our continuous
/// rounded glass is visible (no opaque square corners).
@MainActor
final class MenuBarPanelController: NSObject {
    static let shared = MenuBarPanelController()

    private let panelWidth: CGFloat = 300
    private let outerRadius: CGFloat = 20

    private var statusItem: NSStatusItem?
    private var panel: NSPanel?
    private var hosting: NSHostingView<AnyView>?
    private var glassContainer: RoundedMenuBarGlassView?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private weak var model: AppModel?

    func install(model: AppModel) {
        self.model = model
        AppRuntime.model = model

        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            if let button = item.button {
                let image = NSImage(
                    systemSymbolName: "speaker.wave.2.fill",
                    accessibilityDescription: "FloatMix"
                )
                image?.isTemplate = true
                button.image = image
                button.toolTip = "FloatMix"
                button.target = self
                button.action = #selector(statusItemClicked(_:))
            }
            statusItem = item
        }

        ensurePanel(model: model)
    }

    var isVisible: Bool {
        panel?.isVisible == true
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        guard let model else { return }
        ensurePanel(model: model)
        guard let panel, let button = statusItem?.button else { return }

        model.refreshApps()
        model.refreshOutputDevice()
        relayoutContent()

        // Position under the status item.
        button.window?.layoutIfNeeded()
        let buttonBounds = button.convert(button.bounds, to: nil)
        let screenRect = button.window?.convertToScreen(buttonBounds)
            ?? NSRect(origin: NSEvent.mouseLocation, size: .zero)

        let size = panel.frame.size
        var origin = NSPoint(
            x: screenRect.midX - size.width / 2,
            y: screenRect.minY - size.height - 8
        )

        if let screen = button.window?.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            // If not enough room below, flip above menu bar item area.
            if origin.y < visible.minY + 8 {
                origin.y = screenRect.maxY + 8
            }
            origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        }

        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
        installDismissMonitors()
    }

    func hide() {
        panel?.orderOut(nil)
        removeDismissMonitors()
    }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    // MARK: - Panel construction

    private func ensurePanel(model: AppModel) {
        if panel != nil {
            // Keep environment current if hosting already exists.
            if let hosting {
                hosting.rootView = AnyView(panelRootView(model: model))
            }
            return
        }

        let glass = RoundedMenuBarGlassView(cornerRadius: outerRadius)
        let root = panelRootView(model: model)
        let host = NSHostingView(rootView: AnyView(root))
        host.translatesAutoresizingMaskIntoConstraints = false
        // Transparent host so only glass + rounded mask paint pixels.
        if #available(macOS 13.0, *) {
            // NSHostingView is clear by default when root draws no opaque fill.
        }
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor

        glass.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            host.topAnchor.constraint(equalTo: glass.topAnchor),
            host.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
            host.widthAnchor.constraint(equalToConstant: panelWidth)
        ])

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: 420),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        // No system window chrome at all.
        panel.contentView = glass

        self.glassContainer = glass
        self.hosting = host
        self.panel = panel
        relayoutContent()
    }

    private func panelRootView(model: AppModel) -> some View {
        MenuBarControlCenterView(usesExternalGlassShell: true)
            .environment(model)
            .frame(width: panelWidth)
            .fixedSize(horizontal: true, vertical: true)
    }

    private func relayoutContent() {
        guard let panel, let hosting, let glass = glassContainer else { return }
        hosting.layoutSubtreeIfNeeded()
        var size = hosting.fittingSize
        if size.width < 10 { size.width = panelWidth }
        if size.height < 10 { size.height = 200 }
        size.width = panelWidth
        // Slight padding for continuous corner anti-aliasing so the mask isn't clipped.
        glass.frame = NSRect(origin: .zero, size: size)
        panel.setContentSize(size)
        glass.applyMask()
    }

    // MARK: - Dismiss

    private func installDismissMonitors() {
        removeDismissMonitors()

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handleMouseDown(event)
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handleMouseDown(event)
        }
    }

    private func removeDismissMonitors() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
    }

    private func handleMouseDown(_ event: NSEvent) {
        guard let panel, panel.isVisible else { return }
        let location = NSEvent.mouseLocation
        if panel.frame.contains(location) { return }
        if let button = statusItem?.button,
           let buttonWindow = button.window
        {
            let buttonRect = button.convert(button.bounds, to: nil)
            let screenRect = buttonWindow.convertToScreen(buttonRect)
            if screenRect.contains(location) { return }
        }
        hide()
    }
}

// MARK: - Rounded glass shell

/// Borderless continuous-rounded frosted shell for the menu-bar panel.
final class RoundedMenuBarGlassView: NSView {
    var cornerRadius: CGFloat
    private let effectView = NSVisualEffectView()

    init(cornerRadius: CGFloat) {
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false

        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.isEmphasized = true
        effectView.wantsLayer = true
        effectView.layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(effectView, positioned: .below, relativeTo: nil)
        applyMask()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        effectView.frame = bounds
        applyMask()
    }

    func applyMask() {
        wantsLayer = true
        guard let layer else { return }
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        layer.backgroundColor = NSColor.clear.cgColor
        layer.borderWidth = 0
        layer.borderColor = NSColor.clear.cgColor
        layer.isOpaque = false

        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = cornerRadius
        effectView.layer?.cornerCurve = .continuous
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 0
        effectView.layer?.borderColor = NSColor.clear.cgColor
        effectView.layer?.backgroundColor = NSColor.clear.cgColor
    }

    override var mouseDownCanMoveWindow: Bool { false }
}
