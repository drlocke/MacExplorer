import AppKit
import ExplorerCore
import Foundation
import Observation

/// Formats key bindings for tooltips, menus, the Keyboard Shortcuts window and Settings, and
/// applies them to `NSMenuItem`s (MENUS-G12, D-21).
///
/// F-keys read "fn F2" while *Use F1, F2, etc. keys as standard function keys*
/// (`com.apple.keyboard.fnState`, global domain) is off — what the user actually presses on a
/// Mac keyboard — and "F2" while it is on. The preference is read through
/// ``FunctionKeyPreference`` (re-read on app activation) and never written.
public struct KeyEquivalentFormatter: Hashable, Sendable {
    /// Whether the function keys act as standard F-keys (`com.apple.keyboard.fnState`).
    public var usesStandardFunctionKeys: Bool

    /// A formatter.
    public init(usesStandardFunctionKeys: Bool) {
        self.usesStandardFunctionKeys = usesStandardFunctionKeys
    }

    /// Whether F-keys get the "fn " prefix.
    public var showsFunctionKeyPrefix: Bool { !usesStandardFunctionKeys }

    /// The chord as shown to the user ("⇧⌘N", "fn F2", "⌘ Num+").
    public func string(for chord: KeyChord) -> String {
        chord.displayString(showsFunctionKeyPrefix: showsFunctionKeyPrefix)
    }

    /// The binding as shown to the user.
    public func string(for shortcut: KeyShortcut) -> String {
        string(for: shortcut.chord)
    }

    /// The tooltip "Title (shortcut)" ("Cut (⌘X)", "Rename (fn F2)"), or the title alone
    /// (CommandBarLayout's tooltip format).
    public func tooltip(title: String, shortcut: KeyShortcut?) -> String {
        CommandBarLayout.tooltip(title: title, shortcut: shortcut.map { string(for: $0) })
    }

    /// The tooltip of a command with its catalog title (ellipsis kept, as in menus).
    public func tooltip(for command: CommandID, title: String? = nil, shortcut: KeyShortcut?) -> String {
        tooltip(title: title ?? CommandCatalog.title(of: command), shortcut: shortcut)
    }

    /// The `NSMenuItem` key equivalent and modifier mask of a chord.
    public static func keyEquivalent(for chord: KeyChord) -> (key: String, modifiers: NSEvent.ModifierFlags) {
        (chord.keyEquivalent, NSEvent.ModifierFlags(rawValue: chord.keyEquivalentModifierMaskRawValue))
    }

    /// Sets the key equivalent of `item` from `shortcut` (clears it for `nil`), including
    /// `allowsAutomaticKeyEquivalentLocalization` for the hidden `=` alternates of `+` bindings.
    ///
    /// Responder-level keys (⌦, Space, ↩; D-21) may be shown in menus that are built for one
    /// presentation (context menus); the main menu sets them only while open.
    @MainActor
    public static func apply(_ shortcut: KeyShortcut?, to item: NSMenuItem) {
        guard let shortcut else {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
            return
        }
        let (key, modifiers) = keyEquivalent(for: shortcut.chord)
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = modifiers
        item.allowsAutomaticKeyEquivalentLocalization = shortcut.allowsAutomaticKeyEquivalentLocalization
    }
}

/// Reads *Use F1, F2, etc. keys as standard function keys* (MENUS-G12).
public protocol FunctionKeyPreferenceReading: Sendable {
    /// Whether the F-keys act as standard function keys.
    func usesStandardFunctionKeys() -> Bool
}

/// The system reader: `com.apple.keyboard.fnState` in the global preferences domain (missing = off).
public nonisolated struct SystemFunctionKeyPreferenceReader: FunctionKeyPreferenceReading {
    /// The preference key.
    public static let key = "com.apple.keyboard.fnState"

    /// The system reader.
    public init() {}

    public func usesStandardFunctionKeys() -> Bool {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        switch global?[Self.key] {
        case let value as Bool: return value
        case let value as NSNumber: return value.boolValue
        case let value as String: return (value as NSString).boolValue
        default: return false
        }
    }
}

/// The observable function-key preference; re-read when the app becomes active (the system posts
/// no change notification).
@Observable
@MainActor
public final class FunctionKeyPreference {
    /// Whether the F-keys act as standard function keys.
    public private(set) var usesStandardFunctionKeys: Bool

    private let reader: any FunctionKeyPreferenceReading
    @ObservationIgnored private var activationToken: (any NSObjectProtocol)?
    @ObservationIgnored private let notificationCenter: NotificationCenter

    /// Creates the preference and starts re-reading it on app activation.
    public init(reader: any FunctionKeyPreferenceReading = SystemFunctionKeyPreferenceReader(), notificationCenter: NotificationCenter = .default) {
        self.reader = reader
        self.notificationCenter = notificationCenter
        usesStandardFunctionKeys = reader.usesStandardFunctionKeys()
        let box = HandlerBox { [weak self] in self?.refresh() }
        activationToken = notificationCenter.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main, using: Self.delivery(box)
        )
    }

    isolated deinit {
        if let activationToken { notificationCenter.removeObserver(activationToken) }
    }

    /// Re-reads the preference.
    public func refresh() {
        let value = reader.usesStandardFunctionKeys()
        if value != usesStandardFunctionKeys { usesStandardFunctionKeys = value }
    }

    /// The formatter for the current value.
    public var formatter: KeyEquivalentFormatter { KeyEquivalentFormatter(usesStandardFunctionKeys: usesStandardFunctionKeys) }

    private nonisolated static func delivery(_ box: HandlerBox) -> @Sendable (Notification) -> Void {
        { _ in box.deliverOnMain() }
    }
}
