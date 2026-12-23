import AppKit

/// The small rounded square that ties a row to its segment in the disk space chart (DEV-206).
@MainActor
final class ColorDotView: NSView {
    /// The colour; `nil` draws nothing.
    var color: NSColor? {
        didSet { if color != oldValue { needsDisplay = true } }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isHidden = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let color else { return }
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 2.5, yRadius: 2.5).fill()
    }
}
