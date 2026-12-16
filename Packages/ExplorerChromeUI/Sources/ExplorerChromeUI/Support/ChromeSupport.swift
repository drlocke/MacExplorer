import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

// Small internal helpers shared by the chrome components.

extension URL {
    /// The standardized POSIX path without a trailing slash (the model's comparison form).
    nonisolated var chromePath: String {
        Location.normalizedPath(standardizedFileURL.path(percentEncoded: false))
    }
}

extension Location {
    /// A folder location for a URL in the model's canonical form.
    nonisolated static func chromeFolder(_ url: URL) -> Location {
        .folder(URL(filePath: url.chromePath, directoryHint: .isDirectory))
    }

    /// Whether the location is a file-system folder, a volume or the Applications union (drops
    /// and file references are possible).
    nonisolated var fileReferenceURL: URL? {
        switch self {
        case .folder(let url): url
        default: nil
        }
    }
}

extension NSEvent.ModifierFlags {
    /// The device-independent modifier flags.
    var chromeRelevant: NSEvent.ModifierFlags { intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]) }
}

/// Virtual key codes the chrome handles itself.
enum ChromeKeyCode {
    static let returnKey: UInt16 = 0x24
    static let enter: UInt16 = 0x4C
    static let tab: UInt16 = 0x30
    static let space: UInt16 = 0x31
    static let delete: UInt16 = 0x33
    static let forwardDelete: UInt16 = 0x75
    static let escape: UInt16 = 0x35
    static let leftArrow: UInt16 = 0x7B
    static let rightArrow: UInt16 = 0x7C
    static let downArrow: UInt16 = 0x7D
    static let upArrow: UInt16 = 0x7E
    static let home: UInt16 = 0x73
    static let end: UInt16 = 0x77
    static let f4: UInt16 = 0x76
    static let f6: UInt16 = 0x61
    static let f10: UInt16 = 0x6D
    static let menu: UInt16 = 0x6E

    /// Whether a key opens the focused element's context menu from the keyboard: ⇧F10, the PC
    /// Menu key or ⌃↩ (CMD-336, CMD-366, A11Y-G045; ⇧⌘M goes through key equivalents).
    static func opensContextMenu(_ event: NSEvent) -> Bool {
        // ⌥ may be held: it opens the full style (CMD-191).
        let flags = event.modifierFlags.chromeRelevant.subtracting(.option)
        switch event.keyCode {
        case f10: return flags == .shift
        case menu: return flags.isEmpty
        case returnKey: return flags == .control
        default: return false
        }
    }
}

extension NSView {
    /// Whether the view lays out right to left.
    var isRightToLeft: Bool { userInterfaceLayoutDirection == .rightToLeft }

    /// Mirrors a rectangle horizontally inside the view's bounds when the layout is right to left.
    func mirroredIfNeeded(_ rect: NSRect) -> NSRect {
        guard isRightToLeft else { return rect }
        return NSRect(x: bounds.width - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)
    }

    /// Sets the frame only when it differs: an unchanged frame must not redraw a view whose
    /// `setFrameSize` marks it for display (focus-ring views), which every layout pass of a tab
    /// switch would otherwise do (TABS-G16).
    func setFrameIfChanged(_ frame: NSRect) {
        if self.frame != frame { self.frame = frame }
    }

    /// The first ancestor of a type.
    func ancestor<T: NSView>(of type: T.Type) -> T? {
        var current = superview
        while let view = current {
            if let match = view as? T { return match }
            current = view.superview
        }
        return nil
    }
}

extension NSImage {
    /// A filled circle in a colour (tag dots of tab icons and suggestion rows).
    static func chromeDot(color: NSColor, diameter: CGFloat, canvas: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: canvas, height: canvas), flipped: false) { rect in
            let dot = NSRect(x: (rect.width - diameter) / 2, y: (rect.height - diameter) / 2, width: diameter, height: diameter)
            color.setFill()
            NSBezierPath(ovalIn: dot).fill()
            NSColor.black.withAlphaComponent(0.15).setStroke()
            let outline = NSBezierPath(ovalIn: dot.insetBy(dx: 0.25, dy: 0.25))
            outline.lineWidth = 0.5
            outline.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }
}

extension NSTextField {
    /// The width the field needs to draw its whole text on one line. `intrinsicContentSize`
    /// rounds the text width to whole points and is up to 4 pt too narrow for fields that
    /// truncate (measured: "5 Objekte" at 11 pt reports 51 pt but truncates below 55 pt); the
    /// cell's size includes the padding the cell draws with.
    var fittingTextWidth: CGFloat {
        let unbounded = NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        return ceil(cell?.cellSize(forBounds: unbounded).width ?? intrinsicContentSize.width)
    }
}

extension CommandModifiers {
    /// The modifiers of the current AppKit event (menu item actions read them).
    @MainActor static var ofCurrentEvent: CommandModifiers {
        CommandModifiers(NSApp.currentEvent?.modifierFlags ?? [])
    }
}

/// Keyboard focus rules shared by the chrome's controls.
enum ChromeFocus {
    /// Whether an event is a pointer click (chrome buttons then leave focus where it is).
    static func isPointerEvent(_ event: NSEvent?) -> Bool {
        guard let event else { return false }
        switch event.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .leftMouseDragged: return true
        default: return false
        }
    }

    /// Whether ⇥ visits buttons and other non-text controls: Keyboard navigation (System
    /// Settings ▸ Keyboard) or Full Keyboard Access is on (A11Y-G047). Text fields, the tree and
    /// the item list are always key views.
    static func tabReachesControls(_ environment: AccessibilityEnvironment?) -> Bool {
        environment?.snapshot.fullKeyboardAccessEnabled ?? NSApp?.isFullKeyboardAccessEnabled ?? false
    }
}
