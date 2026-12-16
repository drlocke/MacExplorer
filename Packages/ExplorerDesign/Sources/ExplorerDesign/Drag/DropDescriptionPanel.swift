import AppKit
import ExplorerCore
import Foundation

/// The drop-description HUD next to the pointer while a drag hovers a valid MacExplorer target
/// (OPS-024, A11Y-G110): "Move to “Docs”", "Copy to “Docs”", "Create Alias in “Docs”",
/// "Open with Preview", "Move to Trash".
///
/// A borderless, non-activating floating panel that ignores the mouse, drawn on a HUD
/// ``GlassSurfaceView`` (opaque with Reduce Transparency), positioned by
/// ``DropDescriptionHUDLayout`` (scaled with the pointer size) and updated from
/// `draggingUpdated`. Call ``hide()`` from `draggingExited`, `draggingEnded` and
/// `concludeDragOperation`; over an invalid target pass `nil` to ``update(_:at:)``. The HUD
/// fades in and out unless motion is reduced. macOS cannot attach text to the system drag
/// cursor, so over other apps only the system badge appears (partial by specification).
@MainActor
public final class DropDescriptionPanel {
    /// `files.drag.showDropDescription`; off suppresses the HUD.
    public var isEnabled = true {
        didSet { if !isEnabled { hide() } }
    }

    /// The accessibility environment (pointer size, drag label size, Reduce Motion and Reduce
    /// Transparency).
    public let environment: AccessibilityEnvironment

    /// The description shown, `nil` while hidden.
    public private(set) var description: DropDescription?

    /// The HUD's frame in screen coordinates while shown.
    public var frame: NSRect? { panel?.isVisible == true ? panel?.frame : nil }

    /// The current layout (scale and offset from the pointer size).
    public var layout: DropDescriptionHUDLayout {
        DropDescriptionHUDLayout(pointerFactor: environment.pointerSizeFactor, dragLabelSize: environment.dragLabelSize)
    }

    private var panel: NSPanel?
    /// The surface the HUD draws on (A11Y-G091: opaque with Reduce Transparency).
    var surfaceView: GlassSurfaceView? { panel?.contentView as? GlassSurfaceView }
    private let label = NSTextField(labelWithString: "")
    private let symbol = NSImageView()
    private let stack = NSStackView()

    /// A drop-description HUD.
    public init(environment: AccessibilityEnvironment) {
        self.environment = environment
    }

    /// Shows or updates the HUD for `description` at the pointer (`NSEvent.mouseLocation`);
    /// `nil` hides it (invalid target).
    public func update(_ description: DropDescription?, at mouseLocation: NSPoint = NSEvent.mouseLocation) {
        guard isEnabled, let description else {
            hide()
            return
        }
        let panel = panel ?? makePanel()
        let wasVisible = panel.isVisible
        if description != self.description || !wasVisible { configureContent(for: description) }
        self.description = description
        let size = stack.fittingSize
        let screen = NSScreen.screens.first { $0.frame.contains(mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(origin: .zero, size: CGSize(width: 10_000, height: 10_000))
        let frame = layout.frame(for: size, mouseLocation: mouseLocation, visibleFrame: visible)
        panel.setFrame(frame, display: true)
        if !wasVisible {
            let fades = Motion.animates(Motion.dropDescriptionHUD, level: Motion.level(in: environment))
            panel.alphaValue = fades ? 0 : 1
            panel.orderFrontRegardless()
            if fades {
                Motion.animate(Motion.dropDescriptionHUD, level: Motion.level(in: environment)) { _ in
                    panel.animator().alphaValue = 1
                }
            }
        }
    }

    /// Hides the HUD.
    public func hide() {
        description = nil
        panel?.orderOut(nil)
    }

    /// The label text of the current description in the current language (the status bar
    /// shows the same text).
    public var text: String? { description?.text }

    /// The text the HUD displays right now, `nil` while hidden.
    public var displayedText: String? { description == nil ? nil : label.stringValue }

    /// The label font size in use.
    public var fontSize: CGFloat { label.font?.pointSize ?? layout.fontSize }

    private func configureContent(for description: DropDescription) {
        let layout = layout
        label.stringValue = description.text
        label.font = NSFont.systemFont(ofSize: layout.fontSize, weight: .medium)
        label.textColor = .labelColor
        symbol.image = SymbolCatalog.image(description.symbolName, pointSize: layout.symbolSize, weight: .semibold)
        symbol.contentTintColor = .labelColor
        stack.edgeInsets = layout.padding
        stack.spacing = 4 * layout.scale
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 120, height: 24), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        let surface = GlassSurfaceView(material: .hud, environment: environment)
        surface.cornerRadius = Metrics.hudCornerRadius
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.setViews([symbol, label], in: .leading)
        symbol.setAccessibilityElement(false)
        label.setAccessibilityElement(false)
        surface.contentView = stack
        panel.contentView = surface
        self.panel = panel
        return panel
    }
}
