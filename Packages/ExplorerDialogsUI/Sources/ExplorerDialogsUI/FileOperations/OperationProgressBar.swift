import AppKit
import ExplorerDesign
import Foundation
import QuartzCore

/// The progress bar of a job row: accent while running, orange when paused, red when the job
/// waits for a decision or failed (OPS-044, OPS-052), indeterminate while discovering.
///
/// It is a VoiceOver progress indicator (value 0–100) whose value description comes from the
/// row's throttled text (A11Y-G012); value-change notifications are posted only when that text
/// changes.
public final class OperationProgressBar: NSView {
    /// The fraction 0…1, `nil` = indeterminate.
    public var fraction: Double? {
        didSet {
            guard fraction != oldValue else { return }
            needsLayout = true
            updateIndeterminateAnimation()
        }
    }

    /// The colour.
    public var tint: FileOperationRow.Tint = .accent {
        didSet { if tint != oldValue { updateColors() } }
    }

    /// Stops the indeterminate animation (Reduce Motion).
    public var reducesMotion = false {
        didSet { updateIndeterminateAnimation() }
    }

    /// Draws a 1-pt border around the track (Increase Contrast, A11Y-G093).
    public var showsTrackBorder = false {
        didSet { if showsTrackBorder != oldValue { updateColors() } }
    }

    /// The value description VoiceOver reads ("45 percent, about 2 minutes remaining, …").
    public private(set) var valueDescription: String?

    /// The number of value-change notifications posted (tests: at most once per second).
    public private(set) var valueChangeNotificationCount = 0

    private let track = CALayer()
    private let fill = CALayer()
    private static let animationKey = "indeterminate"

    /// The bar's height.
    public static let height: CGFloat = 6

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.addSublayer(track)
        track.addSublayer(fill)
        track.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
        setAccessibilityMinValue(0)
        setAccessibilityMaxValue(100)
        updateColors()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.frame = bounds
        track.cornerRadius = bounds.height / 2
        fill.cornerRadius = bounds.height / 2
        if let fraction {
            fill.frame = NSRect(x: 0, y: 0, width: bounds.width * CGFloat(min(max(fraction, 0), 1)), height: bounds.height)
        } else {
            fill.frame = NSRect(x: 0, y: 0, width: bounds.width * 0.3, height: bounds.height)
        }
        CATransaction.commit()
        updateIndeterminateAnimation()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    /// Sets the value VoiceOver reads; posts a value-change notification when it changed.
    public func setValueDescription(_ text: String, percent: Int?) {
        guard text != valueDescription else { return }
        valueDescription = text
        setAccessibilityValue(percent.map { NSNumber(value: $0) } ?? nil)
        valueChangeNotificationCount += 1
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    public override func accessibilityValueDescription() -> String? { valueDescription }

    /// The fill colour of a tint (semantic system colours).
    public static func color(for tint: FileOperationRow.Tint) -> NSColor {
        switch tint {
        case .accent: .controlAccentColor
        case .paused, .uploadFailed: .systemOrange
        case .attention: .systemRed
        case .neutral: .secondaryLabelColor
        }
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            track.backgroundColor = Theme.capacityTrack.cgColor
            track.borderColor = Theme.capacityTrackBorder.cgColor
            track.borderWidth = showsTrackBorder ? 1 : 0
            fill.backgroundColor = Self.color(for: tint).cgColor
        }
    }

    private func updateIndeterminateAnimation() {
        guard fraction == nil, !reducesMotion, bounds.width > 0 else {
            fill.removeAnimation(forKey: Self.animationKey)
            return
        }
        guard fill.animation(forKey: Self.animationKey) == nil else { return }
        let animation = CABasicAnimation(keyPath: "position.x")
        animation.fromValue = -bounds.width * 0.15
        animation.toValue = bounds.width * 1.15
        animation.duration = 1.4
        animation.repeatCount = .infinity
        fill.add(animation, forKey: Self.animationKey)
    }

    /// Whether the indeterminate animation runs.
    public var isAnimating: Bool { fill.animation(forKey: Self.animationKey) != nil }
}
