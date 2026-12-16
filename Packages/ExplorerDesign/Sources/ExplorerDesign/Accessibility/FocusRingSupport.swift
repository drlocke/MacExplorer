import AppKit
import Foundation

/// Visible focus rings on custom-drawn elements (A11Y-G048, VIEW-144).
///
/// - The ring is the standard accent-coloured system ring (`focusRingType = .exterior`), shaped
///   like the element: the icon and label rectangles of an item, the pill of a segment or tab.
/// - It appears only for keyboard focus, never after a mouse click (``FocusOrigin``).
/// - A focused item that is also selected keeps its fill and ring; the ⌥-arrow
///   focus-without-selection state is a ring without fill.
/// - With Increase Contrast, custom elements get an extra 2-pt `labelColor` outline (the system
///   ring measured 1.66 : 1 on white).
/// - A focused element under the glass chrome or the status bar is scrolled fully into view
///   (``revealOffset(for:visibleRect:obscuringInsets:)``, WCAG 2.4.11).
public enum FocusRingSupport {
    /// How the element came to have focus.
    public enum FocusOrigin: String, Hashable, Sendable {
        /// Tab, arrow keys, F6, Full Keyboard Access or an accessibility focus change.
        case keyboard
        /// A mouse or trackpad click.
        case pointer

        /// The origin of the current event: a mouse-down means pointer, everything else keyboard.
        public static func current(event: NSEvent? = NSApp?.currentEvent) -> FocusOrigin {
            guard let event else { return .keyboard }
            switch event.type {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp, .pressure: return .pointer
            default: return .keyboard
            }
        }
    }

    /// The width of the Increase Contrast outline.
    public static let contrastOutlineWidth = Metrics.focusOutlineWidth

    /// The focus-ring mask of an item: its icon rectangle and label rectangle as rounded shapes.
    public static func itemMask(iconRect: CGRect?, labelRect: CGRect?, cornerRadius: CGFloat = Metrics.iconSelectionCornerRadius) -> NSBezierPath {
        let path = NSBezierPath()
        if let iconRect, !iconRect.isEmpty {
            path.append(NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius))
        }
        if let labelRect, !labelRect.isEmpty {
            let radius = min(labelRect.height / 2, cornerRadius * 2)
            path.append(NSBezierPath(roundedRect: labelRect, xRadius: radius, yRadius: radius))
        }
        return path
    }

    /// The mask of a pill-shaped element (breadcrumb segment, tab, command-bar button).
    public static func pillMask(_ rect: CGRect, cornerRadius: CGFloat? = nil) -> NSBezierPath {
        let radius = cornerRadius ?? min(rect.height / 2, 8)
        return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    }

    /// Draws the Increase Contrast outline around `path` (call after the content, while focused).
    @MainActor
    public static func drawContrastOutline(_ path: NSBezierPath) {
        guard let copy = path.copy() as? NSBezierPath else { return }
        copy.lineWidth = contrastOutlineWidth
        Theme.focusOutline.setStroke()
        copy.stroke()
    }

    /// The scroll offset that brings `rect` fully into `visibleRect` minus the areas covered by
    /// chrome (`obscuringInsets`, flipped coordinates: top = glass chrome, bottom = status bar);
    /// `nil` when it is already fully visible.
    public static func revealOffset(for rect: CGRect, visibleRect: CGRect, obscuringInsets: NSEdgeInsets) -> CGPoint? {
        let usable = CGRect(
            x: visibleRect.minX + obscuringInsets.left,
            y: visibleRect.minY + obscuringInsets.top,
            width: max(0, visibleRect.width - obscuringInsets.left - obscuringInsets.right),
            height: max(0, visibleRect.height - obscuringInsets.top - obscuringInsets.bottom)
        )
        var dx: CGFloat = 0, dy: CGFloat = 0
        if rect.minY < usable.minY {
            dy = rect.minY - usable.minY
        } else if rect.maxY > usable.maxY {
            dy = min(rect.maxY - usable.maxY, rect.minY - usable.minY)
        }
        if rect.minX < usable.minX {
            dx = rect.minX - usable.minX
        } else if rect.maxX > usable.maxX {
            dx = min(rect.maxX - usable.maxX, rect.minX - usable.minX)
        }
        guard dx != 0 || dy != 0 else { return nil }
        return CGPoint(x: visibleRect.minX + dx, y: visibleRect.minY + dy)
    }
}

/// A base class for custom focusable views: draws the system focus ring shaped by
/// ``focusRingShape`` only while focus came from the keyboard, and the Increase Contrast outline.
///
/// Subclasses set ``focusRingShape`` (bounds-relative) and call ``focusShapeDidChange()`` when
/// it changes; ``increasesContrast`` comes from the ``AccessibilityEnvironment``.
@MainActor
open class FocusRingView: NSView {
    /// The shape of the ring; the bounds by default.
    open var focusRingShape: NSBezierPath { NSBezierPath(rect: bounds) }

    /// Draw the 2-pt outline (Increase Contrast).
    public var increasesContrast = false {
        didSet { if increasesContrast != oldValue { needsDisplay = true } }
    }

    /// Whether the element accepts keyboard focus.
    open var acceptsKeyboardFocus = true

    /// How the current focus was obtained.
    public private(set) var focusOrigin: FocusRingSupport.FocusOrigin?

    /// Whether the element is first responder.
    public var hasFocus: Bool { window?.firstResponder === self }

    /// Whether the ring is visible (keyboard focus only).
    public var showsFocusRing: Bool { hasFocus && focusOrigin == .keyboard }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        focusRingType = .exterior
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        focusRingType = .exterior
    }

    open override var acceptsFirstResponder: Bool { acceptsKeyboardFocus }

    open override var canBecomeKeyView: Bool { acceptsKeyboardFocus }

    open override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            focusOrigin = FocusRingSupport.FocusOrigin.current()
            focusShapeDidChange()
        }
        return accepted
    }

    open override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            focusOrigin = nil
            focusShapeDidChange()
        }
        return resigned
    }

    /// Marks focus as keyboard focus (after a key press moved the logical focus inside the view).
    public func noteKeyboardInteraction() {
        guard hasFocus, focusOrigin != .keyboard else { return }
        focusOrigin = .keyboard
        focusShapeDidChange()
    }

    /// Call when ``focusRingShape`` changed (frame, zoom, content).
    public func focusShapeDidChange() {
        noteFocusRingMaskChanged()
        needsDisplay = true
    }

    open override var focusRingMaskBounds: NSRect { showsFocusRing ? focusRingShape.bounds : .zero }

    open override func drawFocusRingMask() {
        guard showsFocusRing else { return }
        focusRingShape.fill()
    }

    open override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        focusShapeDidChange()
    }

    /// Draws the Increase Contrast outline; subclasses call it at the end of `draw(_:)`.
    public func drawContrastOutlineIfNeeded() {
        guard showsFocusRing, increasesContrast else { return }
        FocusRingSupport.drawContrastOutline(focusRingShape)
    }
}
