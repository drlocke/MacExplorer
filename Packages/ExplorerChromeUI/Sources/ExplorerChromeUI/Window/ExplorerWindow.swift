import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// A browser window (§5.2, TAB-001): full-size content view, transparent title bar without a
/// title or separator, an empty compact toolbar that gives the title-bar row its macOS 26 height
/// with vertically centred traffic lights, no AppKit window tabbing, full screen as a primary
/// window. Mouse buttons 4 and 5 and three-finger swipes go Back and Forward (NAV-100, NAV-101).
@MainActor
public final class ExplorerWindow: NSWindow {
    /// Called for Back (`false`) and Forward (`true`) from the mouse buttons and swipes.
    public var onNavigationGesture: ((_ forward: Bool) -> Void)?

    /// The identifier of the empty title-bar toolbar.
    static let toolbarIdentifier = NSToolbar.Identifier("de.macexplorer.window.titlebar")

    /// A browser window.
    public init(contentRect: NSRect) {
        NSWindow.allowsAutomaticWindowTabbing = false
        super.init(contentRect: contentRect, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                   backing: .buffered, defer: true)
        tabbingMode = .disallowed
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        titlebarSeparatorStyle = .none
        collectionBehavior.insert(.fullScreenPrimary)
        collectionBehavior.insert(.primary)
        isReleasedWhenClosed = false
        animationBehavior = .documentWindow
        installTitleBarToolbar()
    }

    /// Installs the empty toolbar that sizes the title bar (removed in full screen, TAB-055).
    func installTitleBarToolbar() {
        guard toolbar == nil else { return }
        let toolbar = NSToolbar(identifier: Self.toolbarIdentifier)
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.displayMode = .iconOnly
        self.toolbar = toolbar
        toolbarStyle = .unifiedCompact
    }

    /// Removes the toolbar (full screen: the strip keeps its row, the title bar auto-hides).
    func removeTitleBarToolbar() {
        toolbar = nil
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }

    // MARK: Frame constraints (TABS-G7)

    /// The screens the window is placed on (the chrome's `ScreenProviding`).
    public var screenProvider: (any ScreenProviding)?

    /// A frame whose screen is gone (no screen, or no current screen intersects it) is clamped
    /// with `WindowPlacer.clamp` onto the current screens, so the window stays reachable
    /// (TABS-G2, TABS-G7); other frames keep AppKit's own constraint.
    public override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        guard !styleMask.contains(.fullScreen), let provider = screenProvider, case let screens = provider.screens, !screens.isEmpty else {
            return super.constrainFrameRect(frameRect, to: screen)
        }
        let isOnScreen = screen != nil && screens.contains { $0.frame.cgRect.intersects(frameRect) }
        guard !isOnScreen else { return super.constrainFrameRect(frameRect, to: screen) }
        let clamped = WindowPlacer.clamp(WindowPlacer.Rect(frameRect), screens: screens,
                                         minSize: WindowPlacer.Size(width: minSize.width, height: minSize.height),
                                         screensHaveSeparateSpaces: provider.screensHaveSeparateSpaces)
        return clamped.cgRect
    }

    // MARK: ⇥ / ⇧⇥ shortcuts (SRCH-005)

    /// The control ⇧⇥ returns to while the responder a ⇥ shortcut focused keeps focus.
    private weak var backtabTarget: NSView?
    /// The responder the ⇥ shortcut focused.
    private weak var backtabOrigin: NSResponder?

    /// Notes that ⇥ moved focus from `control` straight to the current first responder (the
    /// search field's ⇥ focuses the item list, SRCH-005), so that ⇧⇥ returns to `control`
    /// instead of the key view before the list; any other focus change forgets it.
    public func noteTabShortcut(from control: NSView) {
        guard let responder = firstResponder, responder !== control else { return }
        backtabTarget = control
        backtabOrigin = responder
    }

    /// The control ⇧⇥ returns to now (tests).
    var pendingBacktabTarget: NSView? { firstResponder === backtabOrigin ? backtabTarget : nil }

    // MARK: ⇥ order (A11Y-G047, A11Y-G133)

    /// Moves the keyboard focus to the next (`true`) or previous ⇥ stop of the window from a
    /// responder; returns whether it handled the key. The window's controller sets it, so every
    /// way ⇥ arrives (a view's `insertTab:`, the window's own key handling, a field editor that
    /// ends editing, the item list and the panes that forward ⇥) follows one order.
    public var tabNavigator: ((_ forward: Bool, _ from: NSResponder?) -> Bool)?

    public override func selectNextKeyView(_ sender: Any?) {
        if tabNavigator?(true, (sender as? NSView) ?? firstResponder) == true { return }
        super.selectNextKeyView(sender)
    }

    public override func selectPreviousKeyView(_ sender: Any?) {
        if let target = pendingBacktabTarget {
            forgetTabShortcut()
            if makeFirstResponder(target) { return }
        }
        if tabNavigator?(false, (sender as? NSView) ?? firstResponder) == true { return }
        super.selectPreviousKeyView(sender)
    }

    public override func selectKeyView(following view: NSView) {
        if tabNavigator?(true, view) == true { return }
        super.selectKeyView(following: view)
    }

    public override func selectKeyView(preceding view: NSView) {
        if let target = pendingBacktabTarget {
            forgetTabShortcut()
            if makeFirstResponder(target) { return }
        }
        if tabNavigator?(false, view) == true { return }
        super.selectKeyView(preceding: view)
    }

    public override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let accepted = super.makeFirstResponder(responder)
        if accepted, let view = firstResponder as? NSView { onFocusEntered?(view) }
        if accepted, backtabOrigin != nil, firstResponder !== backtabOrigin { forgetTabShortcut() }
        return accepted
    }

    private func forgetTabShortcut() {
        backtabTarget = nil
        backtabOrigin = nil
    }

    /// Whether the window takes a ⇥ / ⇧⇥ key-down for its ⇥ order before the first responder
    /// sees it (the controller decides: the browser views whose own bindings would treat ⇥ as
    /// F6; never a text view or a pane's own content).
    public var tabInterceptor: ((NSEvent) -> Bool)?

    /// Delivers a ⇥ / ⇧⇥ key-down to the ⇥ order when the controller takes it (also tests).
    func handlesTabKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.keyCode == ChromeKeyCode.tab, attachedSheet == nil else { return false }
        return tabInterceptor?(event) ?? false
    }

    /// Called before a mouse button goes down in the window, and after a view took the keyboard
    /// focus: both make their side of a tab with two folders the active one (TAB-083).
    var onMouseDown: ((_ locationInWindow: NSPoint) -> Void)?
    var onFocusEntered: ((NSView) -> Void)?

    public override func sendEvent(_ event: NSEvent) {
        if handlesTabKey(event) { return }
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type), attachedSheet == nil { onMouseDown?(event.locationInWindow) }
        if event.type == .otherMouseUp, attachedSheet == nil, event.buttonNumber == 3 || event.buttonNumber == 4 {
            onNavigationGesture?(event.buttonNumber == 4)
            return
        }
        if event.type == .otherMouseDown, event.buttonNumber == 3 || event.buttonNumber == 4 {
            return
        }
        super.sendEvent(event)
    }

    public override func swipe(with event: NSEvent) {
        guard attachedSheet == nil, event.deltaX != 0 else {
            super.swipe(with: event)
            return
        }
        onNavigationGesture?(event.deltaX < 0)
    }

    /// The traffic lights' horizontal extent in the content view (the tab strip's inset).
    var trafficLightExtent: ClosedRange<CGFloat>? {
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { standardWindowButton($0) }
        guard let contentView, !buttons.isEmpty, !styleMask.contains(.fullScreen) else { return nil }
        let frames = buttons.filter { !$0.isHidden }.map { contentView.convert($0.bounds, from: $0) }
        guard let first = frames.first else { return nil }
        let union = frames.dropFirst().reduce(first) { $0.union($1) }
        return union.minX ... union.maxX
    }

    /// The height of the title bar (the system's, including the compact toolbar).
    var titleBarHeight: CGFloat {
        let height = frame.height - contentLayoutRect.height
        return height > 0 ? height : 40
    }
}
