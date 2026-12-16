import AppKit
import Foundation

/// An accessibility element for a part of a custom-drawn view — a tab, a breadcrumb segment, a
/// command-bar button, a Home card, a capacity tile, a drop HUD (A11Y-G001, A11Y-G029).
///
/// - The frame is computed on every query from ``frameInHost`` in the host view's coordinates,
///   so it is exact in screen coordinates after scrolling, icon-size zoom and window moves
///   (Zoom's "Follow keyboard focus", Hover Text and the Full Keyboard Access highlight).
/// - ``activationPoint`` (default: the centre, items: the icon centre) is where Voice Control
///   clicks (A11Y-G061).
/// - Press and Show Menu run the ``onPress`` and ``onShowMenu`` closures; custom actions come
///   from ``AXItemActions``.
/// - ``postFocusChanged()`` reports a logical focus move inside the host (A11Y-G029); the host
///   returns the element from `accessibilityFocusedUIElement`.
///
/// Elements are cached per model identity with ``AccessibilityElementCache`` so the same file
/// keeps the same element object across reloads, sorting and live updates.
nonisolated open class VirtualAccessibilityElement: NSAccessibilityElement, @unchecked Sendable {
    // `NSAccessibilityElement` is not main-actor isolated. AppKit queries accessibility on the
    // main thread and every property is only touched there, so the overrides assume the main
    // actor for the host-view geometry (hence the unchecked Sendable conformance).

    /// The view that draws the element.
    public weak var hostView: NSView?
    /// The element's frame in the host view's coordinates, read on every accessibility query.
    public var frameInHost: @MainActor () -> NSRect = { .zero }
    /// The point Voice Control clicks, in the host view's coordinates; `nil` = the frame centre.
    public var activationPointInHost: (@MainActor () -> NSPoint)?
    /// AXPress (open, activate).
    public var onPress: (@MainActor () -> Bool)?
    /// AXShowMenu (the element's context menu at its frame).
    public var onShowMenu: (@MainActor () -> Bool)?
    /// Whether the element is focused (the host's logical focus).
    public var isFocusedElement = false
    /// The language of the label (A11Y-G019): the UI language for a localized system name,
    /// `nil` for file names (the voice's own language). Answered as `NSAccessibilityLanguageAttribute`.
    open var accessibilityLanguageCode: String?

    // The role, parent and element flag are kept in properties instead of AppKit's attribute
    // storage: a folder's item list creates one element per item (100 000 in the largest
    // folders), and the three stores per element were a large part of the first
    // `accessibilityChildren()` (GATE-R1).
    private var storedRole: NSAccessibility.Role?
    private weak var storedParent: AnyObject?
    private var storedIsElement = true

    /// An element in `host` with a role.
    @MainActor
    public init(host: NSView, role: NSAccessibility.Role, frame: @escaping @MainActor () -> NSRect) {
        hostView = host
        frameInHost = frame
        storedRole = role
        storedParent = host
        super.init()
    }

    open override func accessibilityRole() -> NSAccessibility.Role? { storedRole }

    open override func setAccessibilityRole(_ accessibilityRole: NSAccessibility.Role?) { storedRole = accessibilityRole }

    open override func accessibilityParent() -> Any? { storedParent }

    open override func setAccessibilityParent(_ accessibilityParent: Any?) { storedParent = accessibilityParent as AnyObject? }

    open override func isAccessibilityElement() -> Bool { storedIsElement }

    open override func setAccessibilityElement(_ accessibilityElement: Bool) { storedIsElement = accessibilityElement }

    /// The frame in screen coordinates.
    open override func accessibilityFrame() -> NSRect {
        let host = hostView, frame = frameInHost
        return MainActor.assumeIsolated {
            guard let host else { return .zero }
            return NSAccessibility.screenRect(fromView: host, rect: frame())
        }
    }

    open override func accessibilityActivationPoint() -> NSPoint {
        let host = hostView, frame = frameInHost, activation = activationPointInHost
        return MainActor.assumeIsolated {
            guard let host, let window = host.window else { return .zero }
            let rect = frame()
            let point = activation?() ?? NSPoint(x: rect.midX, y: rect.midY)
            return window.convertPoint(toScreen: host.convert(point, to: nil))
        }
    }

    open override func accessibilityPerformPress() -> Bool {
        let press = onPress
        return MainActor.assumeIsolated { press?() ?? false }
    }

    open override func accessibilityPerformShowMenu() -> Bool {
        let showMenu = onShowMenu
        return MainActor.assumeIsolated { showMenu?() ?? false }
    }

    open override func isAccessibilityFocused() -> Bool { isFocusedElement }

    /// `NSAccessibilityLanguageAttribute` has no protocol method (macOS 26), so the attribute is
    /// answered here (A11Y-G019).
    @available(macOS, deprecated: 10.10)
    open override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == AccessibilityLanguage.attribute { return accessibilityLanguageCode }
        return super.accessibilityAttributeValue(attribute)
    }

    @available(macOS, deprecated: 10.10)
    open override func accessibilityAttributeNames() -> [NSAccessibility.Attribute] {
        let names = super.accessibilityAttributeNames()
        guard accessibilityLanguageCode != nil, !names.contains(AccessibilityLanguage.attribute) else { return names }
        return names + [AccessibilityLanguage.attribute]
    }

    /// Marks the element focused and posts `.focusedUIElementChanged` (A11Y-G029). Call it in the
    /// same run-loop turn that draws the new focus.
    @MainActor
    public func postFocusChanged() {
        isFocusedElement = true
        NSAccessibility.post(element: self, notification: .focusedUIElementChanged)
    }

    /// Applies an item descriptor: label, help, input labels, identifier and custom content.
    @MainActor
    public func apply(_ descriptor: AXItemDescriptor) {
        descriptor.apply(to: self)
    }
}

/// Keeps one accessibility element per model identity (file ID, tab ID, segment index) so
/// VoiceOver's cursor stays on an unchanged item across reloads, re-sorts and live updates
/// (A11Y-G001). Invalidate removed identities with ``retainOnly(_:)`` or ``remove(_:)`` when a
/// change set arrives.
@MainActor
public final class AccessibilityElementCache<Key: Hashable, Element: NSAccessibilityElement> {
    private var elements: [Key: Element] = [:]

    /// An empty cache.
    public init() {}

    /// Makes room for `count` elements (a container that is about to hand out every item).
    public func reserveCapacity(_ count: Int) {
        elements.reserveCapacity(count)
    }

    /// The element of `key`, created on first use.
    ///
    /// One hash lookup per call: the dictionary's defaulting subscript finds or inserts the
    /// element in place. The first accessibility children of a 100 000-item folder ask for every
    /// element, and hashing the path keys twice was a large part of that call (A11Y-G005).
    public func element(for key: Key, create: () -> Element) -> Element {
        Self.stored(&elements[key, default: create()])
    }

    /// The element an in-place dictionary access found or inserted.
    private static func stored(_ element: inout Element) -> Element { element }

    /// The cached element of `key`, if any.
    public func cachedElement(for key: Key) -> Element? { elements[key] }

    /// Drops the elements whose keys are not in `keys` (after a reload or a change set).
    public func retainOnly(_ keys: some Sequence<Key>) {
        let keep = Set(keys)
        elements = elements.filter { keep.contains($0.key) }
    }

    /// Drops the elements of removed items.
    public func remove(_ keys: some Sequence<Key>) {
        for key in keys { elements[key] = nil }
    }

    /// Drops every element.
    public func removeAll() { elements.removeAll() }

    /// The number of cached elements.
    public var count: Int { elements.count }
}
