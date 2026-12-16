import AppKit
import Foundation

/// A translucent surface with its accessibility fallbacks (§5.2, A11Y-G090, A11Y-G091).
///
/// The top chrome (tab strip, navigation bar, command bar) sits on Liquid Glass
/// (`NSGlassEffectView`, macOS 26); HUDs, infotips and floating panels use a HUD material. With
/// *Reduce transparency* — and with *Increase contrast*, where glass chrome becomes solid —
/// every surface is an opaque `windowBackgroundColor` / `controlBackgroundColor` fill instead.
/// The surface follows the ``AccessibilityEnvironment`` live.
///
/// Put the surface's content into ``contentView``; it is moved into the glass or the opaque
/// backing whenever the representation changes.
@MainActor
public final class GlassSurfaceView: NSView {
    /// The material of a surface.
    public enum Material: String, Hashable, Sendable, CaseIterable {
        /// The window chrome (Liquid Glass).
        case chrome
        /// HUDs, infotips, the drop description and the Gallery scrubber.
        case hud
        /// Menus and popover-like panels.
        case popover
    }

    /// How a surface is drawn.
    public enum Representation: Hashable, Sendable {
        /// Liquid Glass (`NSGlassEffectView`).
        case glass
        /// A vibrant `NSVisualEffectView` material.
        case vibrancy(NSVisualEffectView.Material)
        /// An opaque fill.
        case opaque
    }

    /// The representation of a material for the accessibility state.
    public static func representation(for material: Material, usesOpaqueSurfaces: Bool) -> Representation {
        guard !usesOpaqueSurfaces else { return .opaque }
        switch material {
        case .chrome: return .glass
        case .hud: return .vibrancy(.hudWindow)
        case .popover: return .vibrancy(.popover)
        }
    }

    /// The opaque fill of a material.
    public static func opaqueColor(for material: Material) -> NSColor {
        material == .chrome ? Theme.opaqueChrome : Theme.opaqueHUD
    }

    /// The material.
    public let material: Material

    /// The corner radius (HUDs and panels).
    public var cornerRadius: CGFloat = 0 {
        didSet { applyCornerRadius() }
    }

    /// The content drawn on the surface.
    public var contentView: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            attachContent()
        }
    }

    /// The accessibility environment; `nil` uses translucent surfaces.
    public var environment: AccessibilityEnvironment? {
        didSet { observeEnvironment() }
    }

    /// The current representation.
    public private(set) var representation: Representation = .opaque

    /// The view that currently draws the material (glass, visual effect or opaque).
    public private(set) var backingView: NSView?

    private var tracker: ObservationTracker?

    /// A surface of `material`.
    public init(material: Material, environment: AccessibilityEnvironment? = nil) {
        self.material = material
        self.environment = environment
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(false)
        observeEnvironment()
        if tracker == nil { apply(Self.representation(for: material, usesOpaqueSurfaces: false)) }
    }

    public required init?(coder: NSCoder) {
        material = .chrome
        super.init(coder: coder)
        apply(Self.representation(for: material, usesOpaqueSurfaces: false))
    }

    private func observeEnvironment() {
        tracker?.invalidate()
        tracker = nil
        guard let environment else { return }
        tracker = ObservationTracker.track { [weak self] in
            guard let self else { return }
            self.apply(Self.representation(for: self.material, usesOpaqueSurfaces: environment.usesOpaqueSurfaces))
        }
    }

    private func apply(_ newRepresentation: Representation) {
        guard newRepresentation != representation || backingView == nil else { return }
        representation = newRepresentation
        backingView?.removeFromSuperview()
        let backing: NSView
        switch newRepresentation {
        case .glass:
            let glass = NSGlassEffectView()
            glass.style = .regular
            backing = glass
        case .vibrancy(let material):
            let effect = NSVisualEffectView()
            effect.material = material
            effect.blendingMode = .behindWindow
            effect.state = .followsWindowActiveState
            backing = effect
        case .opaque:
            backing = OpaqueSurfaceView(color: Self.opaqueColor(for: material))
        }
        backing.frame = bounds
        backing.autoresizingMask = [.width, .height]
        addSubview(backing, positioned: .below, relativeTo: nil)
        backingView = backing
        attachContent()
        applyCornerRadius()
    }

    private func attachContent() {
        guard let contentView, let backingView else { return }
        contentView.removeFromSuperview()
        contentView.frame = bounds
        contentView.autoresizingMask = [.width, .height]
        if let glass = backingView as? NSGlassEffectView {
            glass.contentView = contentView
        } else {
            backingView.addSubview(contentView)
        }
    }

    private func applyCornerRadius() {
        if let glass = backingView as? NSGlassEffectView {
            glass.cornerRadius = cornerRadius
        } else {
            backingView?.wantsLayer = true
            backingView?.layer?.cornerRadius = cornerRadius
            backingView?.layer?.masksToBounds = cornerRadius > 0
        }
    }
}

/// An opaque surface that follows the appearance.
@MainActor
final class OpaqueSurfaceView: NSView {
    let color: NSColor

    init(color: NSColor) {
        self.color = color
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        color = Theme.opaqueChrome
        super.init(coder: coder)
    }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        dirtyRect.fill()
    }
}
