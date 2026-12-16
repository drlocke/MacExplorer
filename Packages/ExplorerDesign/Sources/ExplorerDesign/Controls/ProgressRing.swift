import AppKit
import ExplorerCore
import Foundation
import QuartzCore

/// A small circular progress indicator (the status-bar background-activity item, PANE-104;
/// Home and tile activity).
///
/// Determinate: the accent-coloured arc grows clockwise from 12 o'clock over a quaternary track.
/// Indeterminate: a rotating quarter arc; with Reduce Motion the arc stands still (no rotation,
/// A11Y-G100) and the ring stays readable as "in progress". The view is a progress-indicator
/// accessibility element with the value "45 percent" / „45 Prozent“ or "In progress".
@MainActor
public final class ProgressRing: NSView {
    /// The progress 0…1; `nil` is indeterminate.
    public var fraction: Double? {
        didSet {
            if fraction != oldValue { update() }
        }
    }

    /// Motion is reduced (no rotation).
    public var reducesMotion = false {
        didSet { if reducesMotion != oldValue { update() } }
    }

    /// The ring width.
    public var lineWidth: CGFloat = 2 {
        didSet { needsLayout = true }
    }

    private let trackLayer = CAShapeLayer()
    private let arcLayer = CAShapeLayer()
    private static let rotationKey = "progressRing.rotation"

    /// A progress ring.
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        wantsLayer = true
        trackLayer.fillColor = nil
        arcLayer.fillColor = nil
        arcLayer.lineCap = .round
        layer?.addSublayer(trackLayer)
        layer?.addSublayer(arcLayer)
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
        setAccessibilityMinValue(0)
        setAccessibilityMaxValue(100)
        update()
    }

    public override var intrinsicContentSize: NSSize { NSSize(width: 16, height: 16) }

    /// Whether the indeterminate arc rotates right now.
    public var isRotating: Bool { arcLayer.animation(forKey: Self.rotationKey) != nil }

    /// The accessibility value.
    public var accessibilityValueText: String {
        guard let fraction else { return loc("design.progress.indeterminate") }
        let percent = Int((min(max(fraction, 0), 1) * 100).rounded())
        return loc("design.progress.percent \(percent.formatted(.number.locale(LocalizationOverride.formattingLocale).grouping(.never)))")
    }

    public override func layout() {
        super.layout()
        let inset = lineWidth / 2 + 0.5
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let side = min(rect.width, rect.height)
        let square = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        let path = CGPath(ellipseIn: square, transform: nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackLayer.frame = bounds
        arcLayer.frame = bounds
        trackLayer.path = path
        // Start at 12 o'clock and run clockwise in the non-flipped layer.
        var transform = CGAffineTransform(translationX: bounds.midX, y: bounds.midY).rotated(by: .pi / 2).scaledBy(x: 1, y: -1)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        arcLayer.path = path.copy(using: &transform)
        trackLayer.lineWidth = lineWidth
        arcLayer.lineWidth = lineWidth
        CATransaction.commit()
        updateColors()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            trackLayer.strokeColor = NSColor.quaternaryLabelColor.cgColor
            arcLayer.strokeColor = NSColor.controlAccentColor.cgColor
        }
    }

    private func update() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let fraction {
            arcLayer.removeAnimation(forKey: Self.rotationKey)
            arcLayer.strokeStart = 0
            arcLayer.strokeEnd = CGFloat(min(max(fraction, 0), 1))
        } else {
            arcLayer.strokeStart = 0
            arcLayer.strokeEnd = 0.25
            if reducesMotion {
                arcLayer.removeAnimation(forKey: Self.rotationKey)
            } else if arcLayer.animation(forKey: Self.rotationKey) == nil {
                let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
                rotation.fromValue = 0
                rotation.toValue = -2 * Double.pi
                rotation.duration = 1
                rotation.repeatCount = .infinity
                arcLayer.add(rotation, forKey: Self.rotationKey)
            }
        }
        CATransaction.commit()
        setAccessibilityValue(accessibilityValueText)
    }
}
