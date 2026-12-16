import AppKit
import ExplorerCore
import Foundation

/// Whether a hover-only affordance is visible (A11Y-G046, WCAG 1.4.13): anything that appears on
/// hover also appears on keyboard or accessibility focus, and stays visible everywhere while
/// Switch Control or keyboard navigation is on (A11Y-G063).
///
/// Used for the tab close "×", navigation-pane disclosure triangles, Home card actions, the
/// chevron of the focused breadcrumb segment and the filter ▾ of the focused column header.
public struct HoverOrFocusState: Hashable, Sendable {
    /// The pointer is over the element (tracking area).
    public var isHovered: Bool
    /// The element or its container has keyboard focus.
    public var hasKeyboardFocus: Bool
    /// VoiceOver's cursor is on the element.
    public var hasAccessibilityFocus: Bool
    /// The element is the active one (the active tab always shows its "×").
    public var isActive: Bool
    /// Switch Control or keyboard navigation keeps hover affordances visible.
    public var showsPermanently: Bool

    /// A state; nothing hovered or focused by default.
    public init(isHovered: Bool = false, hasKeyboardFocus: Bool = false, hasAccessibilityFocus: Bool = false, isActive: Bool = false,
                showsPermanently: Bool = false) {
        self.isHovered = isHovered
        self.hasKeyboardFocus = hasKeyboardFocus
        self.hasAccessibilityFocus = hasAccessibilityFocus
        self.isActive = isActive
        self.showsPermanently = showsPermanently
    }

    /// Whether the affordance is visible.
    public var showsAffordance: Bool { isHovered || hasKeyboardFocus || hasAccessibilityFocus || isActive || showsPermanently }

    // MARK: Rules of A11Y-G046

    /// The tab close button: on the hovered, focused and active tab; on all tabs with Switch
    /// Control or keyboard navigation.
    public static func showsTabCloseButton(isActive: Bool, isHovered: Bool, isFocused: Bool, showsPermanently: Bool) -> Bool {
        HoverOrFocusState(isHovered: isHovered, hasKeyboardFocus: isFocused, isActive: isActive, showsPermanently: showsPermanently).showsAffordance
    }

    /// Navigation-pane disclosure triangles: always with the default setting; with `onHover`
    /// while the pointer is over the pane or the outline is first responder.
    public static func showsDisclosureTriangles(setting: AppSettings.DisclosureTriangleVisibility, isPaneHovered: Bool,
                                                outlineIsFirstResponder: Bool, showsPermanently: Bool) -> Bool {
        switch setting {
        case .always: true
        case .onHover: isPaneHovered || outlineIsFirstResponder || showsPermanently
        }
    }
}

/// When a keyboard infotip appears and disappears (A11Y-G046, VIEW-170): 1 s after keyboard focus
/// rests on an item while `accessibility.infoTipsForKeyboardFocus` and `view.showInfoTips` are
/// on; gone on ⎋, focus change or typing; it stays while the pointer is over it, never takes
/// focus and is not an accessibility element (VoiceOver gets the data through A11Y-G003).
public struct InfoTipPolicy: Hashable, Sendable {
    /// The delay after focus rests on an item.
    public static let keyboardDelay: Duration = .seconds(1)

    /// What may dismiss a shown infotip.
    public enum Event: Hashable, Sendable {
        /// ⎋ was pressed.
        case escape
        /// The keyboard focus moved to another element.
        case focusChanged
        /// The user typed (type-ahead).
        case typing
        /// The pointer left the tip.
        case pointerExited
        /// The pointer entered the tip.
        case pointerEntered
    }

    /// `accessibility.infoTipsForKeyboardFocus`.
    public var tipsForKeyboardFocus: Bool
    /// `view.showInfoTips`.
    public var showsInfoTips: Bool

    /// A policy.
    public init(tipsForKeyboardFocus: Bool = true, showsInfoTips: Bool = true) {
        self.tipsForKeyboardFocus = tipsForKeyboardFocus
        self.showsInfoTips = showsInfoTips
    }

    /// The policy of the settings.
    public init(settings: AppSettings) {
        self.init(tipsForKeyboardFocus: settings.accessibility.infoTipsForKeyboardFocus, showsInfoTips: settings.view.showInfoTips)
    }

    /// Whether a keyboard infotip is shown at all.
    public var showsKeyboardTips: Bool { tipsForKeyboardFocus && showsInfoTips }

    /// Whether the tip is due `elapsed` after focus came to rest.
    public func isDue(after elapsed: Duration) -> Bool { showsKeyboardTips && elapsed >= Self.keyboardDelay }

    /// Whether `event` hides a shown tip; `isPointerOverTip` keeps it (hoverable).
    public func hides(on event: Event, isPointerOverTip: Bool) -> Bool {
        switch event {
        case .escape, .focusChanged, .typing: true
        case .pointerExited: !isPointerOverTip
        case .pointerEntered: false
        }
    }
}

/// Tracks hover over a view with a tracking area and reports changes; combine it with focus into
/// a ``HoverOrFocusState``.
@MainActor
public final class HoverTracker: NSObject {
    /// Whether the pointer is inside the view.
    public private(set) var isHovered = false
    /// Called when ``isHovered`` changes.
    public var onChange: (@MainActor (Bool) -> Void)?

    private weak var view: NSView?
    private var trackingArea: NSTrackingArea?
    private let options: NSTrackingArea.Options

    /// A tracker for `view`; `activeInKeyWindowOnly` limits hover to the key window (VIEW-143).
    public init(view: NSView, activeInKeyWindowOnly: Bool = true) {
        self.view = view
        options = [.mouseEnteredAndExited, .inVisibleRect, activeInKeyWindowOnly ? .activeInKeyWindow : .activeAlways]
        super.init()
        install()
    }

    /// Re-installs the tracking area (call from the view's `updateTrackingAreas()`).
    public func install() {
        guard let view else { return }
        if let trackingArea { view.removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        view.addTrackingArea(area)
        trackingArea = area
    }

    /// Removes the tracking area.
    public func uninstall() {
        if let trackingArea { view?.removeTrackingArea(trackingArea) }
        trackingArea = nil
        setHovered(false)
    }

    /// Tracking-area callback (the tracker is the area's owner).
    @objc public func mouseEntered(with event: NSEvent) { setHovered(true) }

    /// Tracking-area callback.
    @objc public func mouseExited(with event: NSEvent) { setHovered(false) }

    /// Sets the hover state (tests and drags that suppress hover, VIEW-143).
    public func setHovered(_ hovered: Bool) {
        guard hovered != isHovered else { return }
        isHovered = hovered
        onChange?(hovered)
    }
}
