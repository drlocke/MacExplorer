import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The positional fallback of the digit-row bindings (MENUS-G7, VIEW-010, Appendix A §1.3 rule
/// 14): `⌘1`…`⌘9` (tabs), `⌃⇧1`…`⌃⇧8` (layouts), `⌃⌘0`…`⌃⌘7` (Group By) and `⌃⌥⌘1`…`⌃⌥⌘7`
/// (Sort By) fire on the physical number-row key on every layout, like Windows' VK_1…VK_9.
///
/// AppKit matches menu key equivalents by character, so on French AZERTY (where the number row
/// types `&`, `é`, `"` … and some modifier combinations produce control characters) a digit
/// binding can be unreachable. For exactly the bindings the reachability probe (MENUS-G3)
/// reports unreachable on the current layout, a key press with the binding's number-row key code
/// and its exact modifiers is dispatched as the binding's command before menu matching. Bindings
/// AppKit reaches itself (every digit binding on U.S. and German) are never touched, and nothing
/// happens while the first responder composes text (marked text).
enum DigitRowFallback {
    /// The virtual key codes of the number row: digit → key code (ANSI/ISO positions).
    static let keyCodes: [Character: UInt16] = [
        "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "5": 0x17, "6": 0x16, "7": 0x1A, "8": 0x1C, "9": 0x19, "0": 0x1D,
    ]

    /// The digit of a number-row key code.
    static func digit(forKeyCode keyCode: UInt16) -> Character? {
        keyCodes.first { $0.value == keyCode }?.key
    }

    /// The chord modifiers of event flags (⌃⌥⇧⌘ only; Caps Lock, fn and the numeric pad flag
    /// are ignored).
    static func modifiers(of flags: NSEvent.ModifierFlags) -> KeyChord.Modifiers {
        var modifiers: KeyChord.Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }

    /// The command of a key press that only the fallback can deliver: a number-row key whose
    /// digit binding with exactly these modifiers is unreachable on the current layout.
    static func command(forKeyCode keyCode: UInt16, modifiers: KeyChord.Modifiers, report: ShortcutReachabilityReport?) -> CommandID? {
        guard let digit = digit(forKeyCode: keyCode), !modifiers.isEmpty, let report else { return nil }
        return report.unreachable.first { entry in
            entry.shortcut.chord.key == .character(digit) && entry.shortcut.chord.modifiers == modifiers
        }?.command
    }

    /// The bindings that work only through the fallback on the current layout (Settings ▸
    /// Keyboard marks them "Works by key position").
    static func positionalBindings(in report: ShortcutReachabilityReport?) -> [ShortcutReachabilityReport.Entry] {
        (report?.unreachable ?? []).filter { entry in
            guard case .character(let character) = entry.shortcut.chord.key else { return false }
            return keyCodes[character] != nil && !entry.shortcut.chord.modifiers.isEmpty
        }
    }

    /// Whether the key window's first responder is composing text (an input method or a dead key).
    static func isComposingText(in window: NSWindow?) -> Bool {
        guard let client = window?.firstResponder as? any NSTextInputClient else { return false }
        return client.hasMarkedText()
    }
}

/// MacExplorer's application object: the digit-row fallback runs before AppKit's menu matching
/// (``DigitRowFallback``). Everything else is `NSApplication`'s.
@objc(ExplorerApplication)
final class ExplorerApplication: NSApplication {
    /// The commands the fallback dispatched (tests).
    private(set) var fallbackDispatches: [CommandID] = []

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handleDigitRowFallback(event) { return }
        super.sendEvent(event)
    }

    /// Dispatches a number-row key press as its unreachable digit binding; returns whether it did
    /// (the hosted tests' key presses run it as `sendEvent` would).
    func handleDigitRowFallback(_ event: NSEvent) -> Bool {
        guard let environment = (delegate as? AppDelegate)?.environment else { return false }
        let report = environment.app.keyBindings.reachability
        guard let command = DigitRowFallback.command(forKeyCode: event.keyCode, modifiers: DigitRowFallback.modifiers(of: event.modifierFlags), report: report),
              !DigitRowFallback.isComposingText(in: event.window ?? keyWindow) else { return false }
        fallbackDispatches.append(command)
        environment.menuTarget.perform(command)
        return true
    }
}
