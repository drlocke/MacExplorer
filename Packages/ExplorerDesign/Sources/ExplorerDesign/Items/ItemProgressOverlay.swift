import AppKit
import ExplorerCore
import Foundation
import QuartzCore

/// Progress drawn over an item's icon (MAC-G051, OPS-G005).
///
/// - ``Style/bar``: another app's progress for the file (a browser download, a copy by another
///   app): a thin bar over the lower part of the icon and, when the publisher can cancel, an (x)
///   button at the icon's top-left corner (Finder style).
/// - ``Style/ring``: a file MacExplorer's own transfer is still writing: a small determinate
///   ring in the icon's centre.
///
/// A `nil` ``fraction`` is indeterminate.
public struct ItemProgressOverlay: Hashable, Sendable {
    /// How the progress is drawn.
    public enum Style: Hashable, Sendable {
        /// A bar over the lower part of the icon (other apps' progress).
        case bar
        /// A ring in the icon's centre (an item a transfer is writing).
        case ring
    }

    /// The style.
    public var style: Style
    /// 0…1; `nil` while indeterminate.
    public var fraction: Double?
    /// The (x) button is shown (the publisher can cancel).
    public var isCancellable: Bool

    /// An overlay.
    public init(style: Style, fraction: Double?, isCancellable: Bool = false) {
        self.style = style
        self.fraction = fraction.map { min(max($0, 0), 1) }
        self.isCancellable = isCancellable
    }

    /// The bar's frame for an icon rectangle (non-flipped coordinates): 80 % of the icon's width,
    /// 8 % of its height (2–6 pt), 12 % above its bottom edge.
    public static func barFrame(in iconRect: CGRect) -> CGRect {
        let height = min(6, max(2, (iconRect.height * 0.08).rounded()))
        let width = (iconRect.width * 0.8).rounded()
        return CGRect(x: (iconRect.midX - width / 2).rounded(), y: (iconRect.minY + iconRect.height * 0.12).rounded(), width: width, height: height)
    }

    /// The (x) button's frame: a quarter of the icon's edge (12–24 pt) at its top-left corner.
    public static func cancelFrame(in iconRect: CGRect) -> CGRect {
        let side = min(24, max(12, (min(iconRect.width, iconRect.height) * 0.25).rounded()))
        return CGRect(x: iconRect.minX - side * 0.25, y: iconRect.maxY - side * 0.75, width: side, height: side)
    }

    /// The ring's frame: 40 % of the icon's edge (10–32 pt) in its centre.
    public static func ringFrame(in iconRect: CGRect) -> CGRect {
        let side = min(32, max(10, (min(iconRect.width, iconRect.height) * 0.4).rounded()))
        return CGRect(x: iconRect.midX - side / 2, y: iconRect.midY - side / 2, width: side, height: side)
    }

    /// "Cancel" / „Abbrechen“: the (x) button's label.
    public static var cancelTitle: String { loc("design.progress.cancel") }
}

/// The thin progress bar of ``ItemProgressOverlay/Style/bar``: an accent-coloured fill over a
/// track; indeterminate, a third of the bar slides along it (standing still with Reduce Motion).
/// Not an accessibility element: the item's description speaks the progress.
@MainActor
public final class ItemProgressBarView: NSView {
    private let trackLayer = CALayer()
    private let fillLayer = CALayer()
    private static let slideKey = "itemProgressBar.slide"

    /// 0…1; `nil` is indeterminate.
    public var fraction: Double? {
        didSet { if fraction != oldValue { needsLayout = true } }
    }

    /// The fill colour; `nil` is the accent colour.
    public var fillColor: NSColor? {
        didSet { if fillColor != oldValue { updateColors() } }
    }

    /// Motion is reduced (the indeterminate segment stands still).
    public var reducesMotion = false {
        didSet { if reducesMotion != oldValue { needsLayout = true } }
    }

    /// A bar.
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.addSublayer(trackLayer)
        layer?.addSublayer(fillLayer)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    /// Whether the indeterminate segment slides now.
    public var isSliding: Bool { fillLayer.animation(forKey: Self.slideKey) != nil }

    /// The filled width of the bar (tests).
    public var fillWidth: CGFloat { fillLayer.frame.width }

    /// A new size lays the fill out again (the icon's rectangle changed).
    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    public override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let radius = bounds.height / 2
        trackLayer.frame = bounds
        trackLayer.cornerRadius = radius
        fillLayer.cornerRadius = radius
        if let fraction {
            fillLayer.removeAnimation(forKey: Self.slideKey)
            fillLayer.frame = CGRect(x: 0, y: 0, width: (bounds.width * CGFloat(fraction)).rounded(), height: bounds.height)
        } else {
            let segment = (bounds.width / 3).rounded()
            fillLayer.frame = CGRect(x: reducesMotion ? (bounds.width - segment) / 2 : 0, y: 0, width: segment, height: bounds.height)
            if reducesMotion {
                fillLayer.removeAnimation(forKey: Self.slideKey)
            } else if fillLayer.animation(forKey: Self.slideKey) == nil {
                let slide = CABasicAnimation(keyPath: "position.x")
                slide.fromValue = segment / 2
                slide.toValue = bounds.width - segment / 2
                slide.duration = 1.2
                slide.autoreverses = true
                slide.repeatCount = .infinity
                fillLayer.add(slide, forKey: Self.slideKey)
            }
        }
        CATransaction.commit()
        updateColors()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            trackLayer.backgroundColor = NSColor.quaternaryLabelColor.cgColor
            trackLayer.borderColor = NSColor.separatorColor.cgColor
            trackLayer.borderWidth = 0.5
            fillLayer.backgroundColor = (fillColor ?? .controlAccentColor).cgColor
        }
    }
}
