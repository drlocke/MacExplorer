import Foundation

/// The facts of the active keyboard layout that decide which canonical bindings are installed as
/// key equivalents (MENUS-G4, MENUS-G14). ExplorerModel's `KeyBindingRegistry` derives them from
/// the current input source; Core stays layout-independent otherwise.
public struct KeyboardLayoutTraits: Hashable, Sendable {
    /// `=` is typed without ⇧ (U.S., ABC, British, French AZERTY …). Where it needs ⇧ (German,
    /// Austrian, Swiss German: ⇧0), the hidden `=` alternates of `+` bindings are not installed:
    /// they exist so that `⌘=` works without ⇧, and on those layouts they would only add a second
    /// command to the `0` key with ⇧ (Zoom In `⌘=` and Bigger `⌃⌘=` were both reachable on
    /// `⌃⇧⌘0` on German, MENUS-G14). The visible `+` binding is unaffected.
    public var typesEqualsWithoutShift: Bool

    /// Layout traits.
    public init(typesEqualsWithoutShift: Bool) {
        self.typesEqualsWithoutShift = typesEqualsWithoutShift
    }

    /// U.S. / ABC, the layout of the canonical bindings (and the default where nothing is known).
    public static let us = KeyboardLayoutTraits(typesEqualsWithoutShift: true)
    /// German, Austrian and Swiss German: `=` is ⇧0.
    public static let equalsNeedsShift = KeyboardLayoutTraits(typesEqualsWithoutShift: false)

    /// Whether a hidden menu alternate is installed as a key equivalent on this layout: every
    /// alternate except the `=` alternates where `=` needs ⇧.
    public func installsHiddenAlternate(_ shortcut: KeyShortcut) -> Bool {
        typesEqualsWithoutShift || !shortcut.isEqualsKeyEquivalent
    }
}

public extension KeyShortcut {
    /// Whether the binding is a menu binding on `=` that opts out of key-equivalent localization:
    /// the hidden `=` alternate of a `+` binding (Appendix A §1.3 rule 12, MENUS-G4).
    var isEqualsKeyEquivalent: Bool {
        isMenuKeyEquivalent && !allowsAutomaticKeyEquivalentLocalization
    }
}
