import AppKit
import Foundation

/// The keys dialogs react to (Appendix A §3.3, CMD-458): ↩/⌅ = default button, ⎋ and ⌘. =
/// Cancel, ⌘ + letter = the button with that key equivalent, Space = pause/resume or toggle.
public nonisolated enum DialogKey: Hashable, Sendable {
    /// Return or Enter without modifiers.
    case defaultAction
    /// Escape without modifiers, or ⌘. (the Mac cancel chord).
    case cancel
    /// ⌘ plus a character (lower case, from `charactersIgnoringModifiers`).
    case command(Character)
    /// Space without modifiers.
    case space

    /// The key of a key-down event, `nil` for keys dialogs do not handle.
    public init?(_ event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let characters = event.charactersIgnoringModifiers ?? ""
        switch (modifiers, characters) {
        case ([], "\r"), ([], "\u{3}"):
            self = .defaultAction
        case ([], "\u{1b}"), ([.command], "."):
            self = .cancel
        case ([], " "):
            self = .space
        case ([.command], let text) where text.count == 1:
            guard let character = text.lowercased().first else { return nil }
            self = .command(character)
        default:
            return nil
        }
    }
}

/// A button's key equivalent in a dialog.
public nonisolated enum DialogKeyEquivalent: Hashable, Sendable {
    /// No key equivalent.
    case none
    /// ↩ (the default button).
    case defaultAction
    /// ⎋ and ⌘. (the cancel button).
    case cancel
    /// ⌘ plus a letter (⌘R Replace, ⌘S Skip, ⌘L Let me decide, ⌘T Try Again).
    case command(Character)

    /// Applies the equivalent to an `NSButton` (the ⌘. part of ``cancel`` is handled by the
    /// window, which AppKit's buttons do not match).
    @MainActor
    public func apply(to button: NSButton) {
        switch self {
        case .none:
            button.keyEquivalent = ""
            button.keyEquivalentModifierMask = []
        case .defaultAction:
            button.keyEquivalent = "\r"
            button.keyEquivalentModifierMask = []
        case .cancel:
            button.keyEquivalent = "\u{1b}"
            button.keyEquivalentModifierMask = []
        case .command(let character):
            button.keyEquivalent = String(character)
            button.keyEquivalentModifierMask = .command
        }
    }

    /// Whether `key` triggers this equivalent.
    public func matches(_ key: DialogKey) -> Bool {
        switch (self, key) {
        case (.defaultAction, .defaultAction), (.cancel, .cancel): true
        case (.command(let a), .command(let b)): a == b
        default: false
        }
    }
}
