import AppKit
import ExplorerCore
import Foundation

/// Shows context menus for mouse and keyboard invocations (CMD-190, CMD-191, CMD-336, A11Y-G045).
///
/// - A secondary click (right-click, ⌃-click, two-finger click) shows the menu at the pointer
///   with `NSMenu.popUpContextMenu(_:with:for:)`. With ⌥ or ⇧ held the full (classic) style opens
///   once (CMD-191).
/// - A keyboard invocation — ⇧⌘M (`window.showContextMenu`), ⇧F10, the PC Menu key, ⌃↩ via
///   `accessibilityPerformShowMenu()`, VO-⇧-M — shows the menu at the focused element's
///   rectangle (its bottom-left corner), never at the pointer, with the first item highlighted so
///   the arrow keys work at once. ⌥ held opens the full style.
///
/// The icon row (CMD-246) moves to the bottom when the menu opens upwards. The views stay
/// responsible for the target (a secondary click on an unselected item selects it first,
/// VIEW-192) and implement `accessibilityPerformShowMenu()` by calling ``present(_:in:)`` with a
/// keyboard invocation.
@MainActor
public final class ContextMenuPresenter {
    /// How the menu was asked for.
    public enum Invocation {
        /// A secondary mouse click.
        case mouse(NSEvent)
        /// A keyboard or accessibility invocation for the element at `anchorRect` (in the
        /// view's coordinates); `modifierFlags` are the keys held (⌥ = full style).
        case keyboard(anchorRect: NSRect, modifierFlags: NSEvent.ModifierFlags)
    }

    /// One presentation request.
    public struct Request {
        /// The clicked or focused target.
        public var target: ContextMenuTarget
        /// The handler states and actions for the target.
        public var commands: any MenuCommandSource
        /// The dynamic sections.
        public var sections: ContextMenuDynamicSections
        /// How the menu was invoked.
        public var invocation: Invocation

        /// A request.
        public init(target: ContextMenuTarget, commands: any MenuCommandSource, sections: ContextMenuDynamicSections = .init(), invocation: Invocation) {
            self.target = target
            self.commands = commands
            self.sections = sections
            self.invocation = invocation
        }
    }

    /// Shows menus. Production uses ``SystemMenuPopper``; tests record the calls.
    @MainActor
    public protocol MenuPopping {
        /// Shows `menu` for a mouse event.
        func popUpContextMenu(_ menu: NSMenu, with event: NSEvent, for view: NSView)
        /// Shows `menu` with its top-left corner at `location` in `view`, first item highlighted.
        func popUp(_ menu: NSMenu, at location: NSPoint, in view: NSView, highlightsFirstItem: Bool)
    }

    /// The builder of the menus.
    public let builder: ContextMenuBuilder
    private let popper: any MenuPopping

    /// A presenter.
    public init(builder: ContextMenuBuilder, popper: (any MenuPopping)? = nil) {
        self.builder = builder
        self.popper = popper ?? SystemMenuPopper()
    }

    /// Builds and shows the menu of a request in `view`. Returns the menu that was shown.
    @discardableResult
    public func present(_ request: Request, in view: NSView) -> NSMenu {
        let style = Self.styleOverride(for: request.invocation)
        let menu = builder.makeMenu(for: request.target, commands: request.commands, sections: request.sections, style: style)
        let anchor = Self.anchorOnScreen(for: request.invocation, in: view)
        if let anchor, let screen = view.window?.screen ?? NSScreen.main {
            let upward = Self.opensUpward(anchorOnScreen: anchor, menuHeight: menu.size.height, visibleFrame: screen.visibleFrame)
            ContextMenuBuilder.moveIconRow(in: menu, toBottom: upward)
        }
        switch request.invocation {
        case .mouse(let event):
            popper.popUpContextMenu(menu, with: event, for: view)
        case .keyboard(let rect, _):
            popper.popUp(menu, at: Self.keyboardAnchor(for: rect, in: view), in: view, highlightsFirstItem: true)
        }
        return menu
    }

    // MARK: Rules

    /// The style of one invocation: ⌥ or ⇧ with a secondary click, and ⌥ with a keyboard
    /// invocation, open the full style once (CMD-191); otherwise the setting applies (`nil`).
    public static func styleOverride(for invocation: Invocation) -> ContextMenuLayout.Options.Style? {
        switch invocation {
        case .mouse(let event):
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            return flags.contains(.option) || flags.contains(.shift) ? .full : nil
        case .keyboard(_, let flags):
            return flags.contains(.option) ? .full : nil
        }
    }

    /// The point a keyboard-invoked menu opens at: the bottom-left corner of the element
    /// rectangle in the view's coordinate system (flipped or not).
    public static func keyboardAnchor(for elementRect: NSRect, in view: NSView) -> NSPoint {
        NSPoint(x: elementRect.minX, y: view.isFlipped ? elementRect.maxY : elementRect.minY)
    }

    /// The anchor of an invocation in screen coordinates.
    public static func anchorOnScreen(for invocation: Invocation, in view: NSView) -> NSPoint? {
        guard let window = view.window else { return nil }
        switch invocation {
        case .mouse(let event):
            return window.convertPoint(toScreen: event.locationInWindow)
        case .keyboard(let rect, _):
            let point = view.convert(keyboardAnchor(for: rect, in: view), to: nil)
            return window.convertPoint(toScreen: point)
        }
    }

    /// Whether a menu of `menuHeight` points opened at `anchorOnScreen` opens upwards: AppKit
    /// flips a menu that does not fit below the anchor (the icon row then goes to the bottom).
    public static func opensUpward(anchorOnScreen: NSPoint, menuHeight: CGFloat, visibleFrame: NSRect) -> Bool {
        let spaceBelow = anchorOnScreen.y - visibleFrame.minY
        let spaceAbove = visibleFrame.maxY - anchorOnScreen.y
        return menuHeight > spaceBelow && spaceAbove > spaceBelow
    }
}

/// Shows menus with AppKit.
@MainActor
public struct SystemMenuPopper: ContextMenuPresenter.MenuPopping {
    /// The AppKit popper.
    public init() {}

    public func popUpContextMenu(_ menu: NSMenu, with event: NSEvent, for view: NSView) {
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    public func popUp(_ menu: NSMenu, at location: NSPoint, in view: NSView, highlightsFirstItem: Bool) {
        if highlightsFirstItem, let window = view.window {
            // Menu tracking handles this queued ↓ first, which highlights the first item.
            let down = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: String(Character(Unicode.Scalar(0xF701) ?? " ")),
                charactersIgnoringModifiers: String(Character(Unicode.Scalar(0xF701) ?? " ")), isARepeat: false, keyCode: 0x7D
            )
            if let down { NSApp.postEvent(down, atStart: false) }
        }
        menu.popUp(positioning: nil, at: location, in: view)
    }
}
