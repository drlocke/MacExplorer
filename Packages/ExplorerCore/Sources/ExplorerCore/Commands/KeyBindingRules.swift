import Foundation

/// The binding rules of Appendix A §1.3 as checks, used by the catalog integrity tests (every
/// default binding of both presets) and by the key recorder of *Settings ▸ Keyboard* (a user
/// assignment). Layout-dependent checks (does a chord type a character on the current layout,
/// MENUS-G8) need `UCKeyTranslate` and run in ExplorerModel; their message is
/// ``typesCharacterMessage(chord:character:layoutName:)``.
public enum KeyBindingRules {
    /// A rule of §1.3 (numbers in the case documentation).
    public enum Rule: String, Hashable, Sendable, CaseIterable {
        /// 1: a hard-reserved system chord (never bound; the recorder refuses it).
        case reservedChord
        /// 1: a latent system chord (never bound by default; the recorder warns).
        case latentChord
        /// CMD-377: the chord of a standard system item, or a change of a standard item.
        case standardItem
        /// 5: `⌃` and `⌥` together (VoiceOver); the only default exception is Sort By `⌃⌥⌘1`…`⌃⌥⌘7`.
        case controlOption
        /// 6: `⇧⌘`+digit or `⌃⇧⌘`+digit (screenshots).
        case screenshotDigit
        /// 6: plain `⌃`+digit (Switch to Desktop *n*, D-19).
        case controlDigit
        /// 7: a menu key equivalent that is unmodified, ⇧-only, ⌥-only or ⇧⌥-only on a printable key.
        case printableMenuEquivalent
        /// 8: an F-key-only command must be in the menu bar.
        case functionKeyOnly
        /// 9: text-editing keys are responder-level, never menu key equivalents.
        case textEditingKey
        /// 11: non-canonical encoding (braces, uppercase letters, control characters).
        case encoding
        /// 12: a `+` binding needs a hidden `=` alternate with the same modifiers.
        case plusWithoutEqualsAlternate
        /// 13: the chord is already used in a colliding scope.
        case duplicateInScope
        /// 13: a global hotkey without `⌘` or `⌃`.
        case globalNeedsCommandOrControl
        /// 13 and MENUS-G18: a global hotkey with `⌃⌥`.
        case globalUsesVoiceOverKeys
        /// 13: a global hotkey equal to an in-app binding.
        case globalEqualsInAppBinding
        /// D-20: `⌥⌘⇥` / `⌥⇧⌘⇥` (next to the system app switcher).
        case focusCyclingAlternative
    }

    /// How a finding blocks an assignment.
    public enum Severity: String, Hashable, Sendable {
        /// The recorder refuses the chord; a default binding with it fails the catalog tests.
        case refused
        /// The recorder assigns it after showing the message (and "Replace" for duplicates).
        case warning
    }

    /// One rule violation.
    public struct Finding: Hashable, Sendable {
        /// The violated rule.
        public let rule: Rule
        /// Whether the violation is an error or a warning.
        public let severity: Severity
        /// The command of the offending binding.
        public let command: CommandID
        /// The offending binding.
        public let shortcut: KeyShortcut
        /// The other command for ``Rule/duplicateInScope`` and ``Rule/globalEqualsInAppBinding``.
        public let otherCommand: CommandID?
        /// The system owner for reserved chords.
        public let reservedOwner: ReservedChords.Owner?

        /// The localized explanation shown by the recorder.
        public var message: String {
            switch rule {
            case .reservedChord: return loc("shortcut.rule.reserved \(reservedOwner?.title ?? ReservedChords.Owner.unknown.title)")
            case .latentChord: return loc("shortcut.rule.latent \(reservedOwner?.title ?? ReservedChords.Owner.unknown.title)")
            case .standardItem: return loc("shortcut.rule.standardItem")
            case .controlOption: return loc("shortcut.rule.controlOption")
            case .screenshotDigit: return loc("shortcut.rule.screenshotDigit")
            case .controlDigit: return loc("shortcut.rule.controlDigit")
            case .printableMenuEquivalent: return loc("shortcut.rule.printable")
            case .functionKeyOnly: return loc("shortcut.rule.functionKeyOnly")
            case .textEditingKey: return loc("shortcut.rule.textEditing")
            case .encoding: return loc("shortcut.rule.encoding")
            case .plusWithoutEqualsAlternate: return loc("shortcut.rule.plusAlternate")
            case .duplicateInScope: return loc("shortcut.rule.duplicate \(otherCommand.map(CommandCatalog.title(of:)) ?? "")")
            case .globalNeedsCommandOrControl: return loc("shortcut.rule.globalModifier")
            case .globalUsesVoiceOverKeys: return loc("shortcut.rule.globalVoiceOver")
            case .globalEqualsInAppBinding: return loc("shortcut.rule.globalInApp \(otherCommand.map(CommandCatalog.title(of:)) ?? "")")
            case .focusCyclingAlternative: return loc("shortcut.rule.focusCycling")
            }
        }
    }

    /// The recorder message for a chord that types a character on the current layout (MENUS-G8):
    /// "⌥L types @ on your German keyboard; the file list will treat it as typing."
    public static func typesCharacterMessage(chord: KeyChord, character: String, layoutName: String) -> String {
        loc("shortcut.rule.typesCharacter \(chord.displayString()) \(character) \(layoutName)")
    }

    // MARK: Chord classification

    /// True for chords that edit text and therefore must be responder-level (§1.3 rule 9): `↩`,
    /// `⌅`, `⇥`, `⌫`, `⌦`, `⎋` and Space with at most ⇧/⌥, `⌘.`, arrows without `⌃`, and
    /// Home/End/PgUp/PgDn without `⌃`/`⌘`.
    public static func isTextEditingChord(_ chord: KeyChord) -> Bool {
        let modifiers = chord.modifiers
        switch chord.key {
        case .return, .enter, .tab, .delete, .forwardDelete, .escape, .space:
            return modifiers.isSubset(of: [.shift, .option])
        case .character("."):
            return modifiers == [.command]
        case .upArrow, .downArrow, .leftArrow, .rightArrow:
            return !modifiers.contains(.control)
        case .home, .end, .pageUp, .pageDown:
            return modifiers.isDisjoint(with: [.control, .command])
        default:
            return false
        }
    }

    /// True for a menu key equivalent that would swallow typed characters (§1.3 rule 7).
    public static func isPrintableWithoutCommandOrControl(_ chord: KeyChord) -> Bool {
        chord.key.isPrintable && chord.modifiers.isSubset(of: [.shift, .option])
    }

    /// True for the Sort By chords that keep `⌃⌥` for Finder parity (VoiceOver-annotated).
    static func isAnnotatedSortChord(_ shortcut: KeyShortcut, command: CommandID) -> Bool {
        CommandCatalog.descriptor(for: command)?.radioGroup == .sortKey
            && shortcut.chord.modifiers == [.control, .option, .command]
            && shortcut.chord.key.isDigitRowKey
    }

    // MARK: Checks

    /// Checks one binding of `command` against the rules that concern a single chord. `strict`
    /// applies the rules for default bindings (every violation refused); otherwise the recorder's
    /// severities apply (latent chords, ⌃⌥ and ⌃+digit only warn).
    public static func check(_ shortcut: KeyShortcut, for command: CommandID, strict: Bool) -> [Finding] {
        let id = CommandCatalog.canonicalID(for: command)
        var findings: [Finding] = []
        func add(_ rule: Rule, _ severity: Severity, other: CommandID? = nil, owner: ReservedChords.Owner? = nil) {
            findings.append(Finding(rule: rule, severity: strict ? .refused : severity, command: id, shortcut: shortcut, otherCommand: other, reservedOwner: owner))
        }
        let chord = shortcut.chord
        let modifiers = chord.modifiers
        if chord.encodingIssue != nil { add(.encoding, .refused) }
        if let entry = ReservedChords.violation(for: chord, command: id) {
            switch entry.severity {
            case .hard: add(.reservedChord, .refused, owner: entry.owner)
            case .latent: add(.latentChord, .warning, owner: entry.owner)
            }
        }
        if let owner = ReservedChords.standardItems.first(where: { $0.value == chord && $0.key != id })?.key {
            add(.standardItem, .refused, other: owner)
        }
        if let standard = ReservedChords.standardItems[id], standard != chord, !strict {
            add(.standardItem, .refused)
        }
        if modifiers.isSuperset(of: [.control, .option]), !(strict && isAnnotatedSortChord(shortcut, command: id)) {
            add(.controlOption, .warning)
        }
        if chord.key.isDigitRowKey, modifiers == [.shift, .command] || modifiers == [.control, .shift, .command] {
            add(.screenshotDigit, .warning)
        }
        if chord.key.isDigitRowKey, modifiers == [.control] { add(.controlDigit, .warning) }
        if shortcut.isMenuKeyEquivalent, isPrintableWithoutCommandOrControl(chord) { add(.printableMenuEquivalent, .refused) }
        if shortcut.isMenuKeyEquivalent, isTextEditingChord(chord) { add(.textEditingKey, .refused) }
        if chord.key == .tab, modifiers == [.option, .command] || modifiers == [.option, .shift, .command] {
            add(.focusCyclingAlternative, .warning)
        }
        if shortcut.isGlobal {
            if modifiers.isDisjoint(with: [.command, .control]) { add(.globalNeedsCommandOrControl, .refused) }
            if modifiers.isSuperset(of: [.control, .option]) { add(.globalUsesVoiceOverKeys, .refused) }
        }
        return findings
    }

    /// Checks the complete binding list of `command` in the context of the other effective
    /// bindings of `resolver`: every single-chord rule plus rule 8 (F-key only), rule 12 (`+` needs
    /// a hidden `=`) and rule 13 (duplicates in a colliding scope, global hotkeys equal to in-app
    /// bindings).
    public static func check(_ shortcuts: [KeyShortcut], for command: CommandID, in resolver: EffectiveShortcutResolver, strict: Bool) -> [Finding] {
        let id = CommandCatalog.canonicalID(for: command)
        var findings = shortcuts.flatMap { check($0, for: id, strict: strict) }
        let menuBindings = shortcuts.filter(\.isMenuKeyEquivalent)
        if !shortcuts.isEmpty, shortcuts.allSatisfy({ $0.chord.key.isFunctionKey }), !MenuLayout.menuBarContains(id), let first = shortcuts.first {
            findings.append(Finding(rule: .functionKeyOnly, severity: .refused, command: id, shortcut: first, otherCommand: nil, reservedOwner: nil))
        }
        for plus in menuBindings where plus.chord.key == .character("+") {
            let equals = KeyShortcut(KeyChord("=", plus.chord.modifiers), scope: plus.scope, kind: plus.kind, location: plus.location)
            if strict, !shortcuts.contains(equals) {
                findings.append(Finding(rule: .plusWithoutEqualsAlternate, severity: .refused, command: id, shortcut: plus, otherCommand: nil, reservedOwner: nil))
            }
        }
        for shortcut in shortcuts {
            for other in resolver.commandsConflicting(with: shortcut, assignedTo: id) {
                let rule: Rule = shortcut.isGlobal ? .globalEqualsInAppBinding : .duplicateInScope
                findings.append(Finding(rule: rule, severity: strict || shortcut.isGlobal ? .refused : .warning, command: id, shortcut: shortcut, otherCommand: other, reservedOwner: nil))
            }
            if shortcut.isGlobal {
                for (otherID, otherShortcuts) in resolver.table where otherID != id {
                    if otherShortcuts.contains(where: { $0.chord == shortcut.chord && !$0.isGlobal }) {
                        findings.append(Finding(rule: .globalEqualsInAppBinding, severity: .refused, command: id, shortcut: shortcut, otherCommand: otherID, reservedOwner: nil))
                    }
                }
            }
        }
        var unique: [Finding] = []
        for finding in findings where !unique.contains(finding) { unique.append(finding) }
        return unique
    }

    /// The recorder's verdict for assigning `shortcut` to `command` in addition to (or, with
    /// `replacingExisting`, instead of) its current bindings.
    public static func evaluateAssignment(_ shortcut: KeyShortcut, to command: CommandID, in resolver: EffectiveShortcutResolver, replacingExisting: Bool = true) -> [Finding] {
        let existing = replacingExisting ? [] : resolver.shortcuts(for: command).filter { $0 != shortcut }
        let findings = check(existing + [shortcut], for: command, in: resolver, strict: false)
        return findings.filter { $0.shortcut == shortcut || $0.rule == .functionKeyOnly }
    }

    /// Every rule violation of the default bindings of `preset` (empty for a valid preset).
    public static func violations(in preset: KeyBindingPreset, avoidVoiceOverKeys: Bool = false) -> [Finding] {
        let resolver = EffectiveShortcutResolver(preset: preset, avoidVoiceOverKeys: avoidVoiceOverKeys)
        return CommandCatalog.ids.flatMap { check(resolver.shortcuts(for: $0), for: $0, in: resolver, strict: true) }
    }
}
