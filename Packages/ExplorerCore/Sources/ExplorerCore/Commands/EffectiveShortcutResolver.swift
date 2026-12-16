import Foundation

/// Resolves the effective canonical bindings of every command: preset → user overrides from
/// `KeyBindings.json` → the *Avoid VoiceOver keys* remap (Appendix A §1.1, §1.3 rule 5, B.2.7).
///
/// This is the layout-independent part of MENUS-G2. ExplorerModel's `KeyBindingRegistry` adds
/// macOS App Shortcuts and the keyboard-layout localization on top and never writes localized
/// characters back. The resolver also answers which command a key press triggers in a focus
/// scope (the dispatch order of §1.4) and reports chords used twice in one scope (rule 13).
public struct EffectiveShortcutResolver: Sendable {
    /// The inputs of the resolution.
    public struct Options: Hashable, Sendable {
        /// `keyboard.preset`: the preset whose bindings apply where nothing overrides them.
        public var preset: KeyBindingPreset
        /// Per command, the bindings that replace **all** preset bindings (`[]` unbinds).
        public var overrides: [CommandID: [KeyShortcut]]
        /// `keyboard.avoidVoiceOverKeys`: Sort By `⌃⌥⌘1`…`⌃⌥⌘7` become `⌥⌘1`…`⌥⌘7` (user
        /// overrides of those commands still win).
        public var avoidVoiceOverKeys: Bool

        /// Resolution inputs; the defaults are the Windows preset without overrides.
        public init(preset: KeyBindingPreset = .windows, overrides: [CommandID: [KeyShortcut]] = [:], avoidVoiceOverKeys: Bool = false) {
            self.preset = preset
            self.overrides = overrides
            self.avoidVoiceOverKeys = avoidVoiceOverKeys
        }
    }

    /// Where the effective bindings of a command come from.
    public enum Source: String, Hashable, Sendable {
        /// The preset's bindings.
        case preset
        /// The user's bindings from `KeyBindings.json`.
        case override
        /// The preset's bindings remapped by *Avoid VoiceOver keys*.
        case voiceOverRemap
    }

    /// Two or more commands whose bindings fire on the same key press.
    public struct Conflict: Hashable, Sendable {
        /// The chord that several commands use.
        public let chord: KeyChord
        /// The colliding bindings, in catalog order.
        public let bindings: [Binding]
    }

    /// A command together with one of its bindings.
    public struct Binding: Hashable, Sendable {
        /// The command.
        public let command: CommandID
        /// The binding.
        public let shortcut: KeyShortcut
    }

    /// A command whose effective bindings differ between two resolvers (preset switch confirmation).
    public struct Change: Hashable, Sendable {
        /// The command.
        public let command: CommandID
        /// The bindings before the change.
        public let old: [KeyShortcut]
        /// The bindings after the change.
        public let new: [KeyShortcut]
    }

    /// The inputs this resolver was built from.
    public let options: Options
    /// The effective bindings of every catalog command (primary first; `[]` = unbound).
    public let table: [CommandID: [KeyShortcut]]
    private let sources: [CommandID: Source]
    private let chordIndex: [KeyChord: [Binding]]

    /// Resolves the bindings of every catalog command.
    public init(_ options: Options = Options()) {
        self.options = options
        var table: [CommandID: [KeyShortcut]] = [:]
        var sources: [CommandID: Source] = [:]
        table.reserveCapacity(CommandCatalog.descriptors.count)
        for descriptor in CommandCatalog.descriptors {
            let id = descriptor.id
            if let override = options.overrides[id] {
                table[id] = override
                sources[id] = .override
                continue
            }
            let defaults = options.preset.bindings(for: id)
            if options.avoidVoiceOverKeys, descriptor.radioGroup == .sortKey {
                let remapped = defaults.map(Self.voiceOverSafe)
                table[id] = remapped
                sources[id] = remapped == defaults ? .preset : .voiceOverRemap
            } else {
                table[id] = defaults
                sources[id] = .preset
            }
        }
        var chordIndex: [KeyChord: [Binding]] = [:]
        for descriptor in CommandCatalog.descriptors {
            for shortcut in table[descriptor.id] ?? [] {
                chordIndex[shortcut.chord, default: []].append(Binding(command: descriptor.id, shortcut: shortcut))
            }
        }
        self.table = table
        self.sources = sources
        self.chordIndex = chordIndex
    }

    /// Resolves the bindings of `preset` with `overrides` and the VoiceOver remap.
    public init(preset: KeyBindingPreset, overrides: [CommandID: [KeyShortcut]] = [:], avoidVoiceOverKeys: Bool = false) {
        self.init(Options(preset: preset, overrides: overrides, avoidVoiceOverKeys: avoidVoiceOverKeys))
    }

    /// The *Avoid VoiceOver keys* form of a binding: `⌃⌥⌘`+digit becomes `⌥⌘`+digit; every other
    /// binding is returned unchanged.
    public static func voiceOverSafe(_ shortcut: KeyShortcut) -> KeyShortcut {
        guard shortcut.chord.modifiers == [.control, .option, .command], shortcut.chord.key.isDigitRowKey else { return shortcut }
        var result = shortcut
        result.chord.modifiers = [.option, .command]
        return result
    }

    /// The bindings `id` has without user overrides (preset plus the VoiceOver remap).
    public func defaultBindings(for id: CommandID) -> [KeyShortcut] {
        let canonical = CommandCatalog.canonicalID(for: id)
        let defaults = options.preset.bindings(for: canonical)
        guard options.avoidVoiceOverKeys, CommandCatalog.descriptor(for: canonical)?.radioGroup == .sortKey else { return defaults }
        return defaults.map(Self.voiceOverSafe)
    }

    // MARK: Lookups

    /// The effective bindings of `id` (aliases resolved).
    public func shortcuts(for id: CommandID) -> [KeyShortcut] {
        table[CommandCatalog.canonicalID(for: id)] ?? []
    }

    /// Where the bindings of `id` come from.
    public func source(for id: CommandID) -> Source {
        sources[CommandCatalog.canonicalID(for: id)] ?? .preset
    }

    /// The binding a menu item, tooltip or help row shows for `id`: the first binding (in catalog
    /// order) that is a menu binding (scope W, or a field scope such as Paste and Match Style) or a
    /// responder binding of the window or the browser views, active in the location; inside the
    /// Trash a Trash menu binding wins. Responder bindings are shown only while the menu is open
    /// (D-21). Falls back to a global hotkey.
    public func displayedShortcut(for id: CommandID, inTrash: Bool = false) -> KeyShortcut? {
        let candidates = shortcuts(for: id).filter { shortcut in
            guard shortcut.location.isActive(inTrash: inTrash) else { return false }
            if shortcut.isMenuKeyEquivalent { return true }
            return shortcut.kind == .responder && (shortcut.scope == .window || shortcut.scope.isBrowserView)
        }
        if inTrash, let trash = candidates.first(where: { $0.location == .trash && $0.isMenuKeyEquivalent }) { return trash }
        return candidates.first ?? globalShortcut(for: id)
    }

    /// The key equivalent the menu item of `id` carries at keystroke time: the displayed binding
    /// when it is a menu binding, otherwise `nil` (responder keys are set only while the menu is
    /// open, D-21).
    public func menuKeyEquivalent(for id: CommandID, inTrash: Bool = false) -> KeyShortcut? {
        guard let displayed = displayedShortcut(for: id, inTrash: inTrash), displayed.isMenuKeyEquivalent else { return nil }
        return displayed
    }

    /// The further menu bindings of `id` with other chords, registered as hidden menu items (`[H]`).
    /// On layouts where `=` needs ⇧, the hidden `=` alternates are left out (MENUS-G14,
    /// ``KeyboardLayoutTraits/installsHiddenAlternate(_:)``).
    public func hiddenMenuAlternates(for id: CommandID, inTrash: Bool = false, layout: KeyboardLayoutTraits = .us) -> [KeyShortcut] {
        let displayedChord = displayedShortcut(for: id, inTrash: inTrash)?.chord
        var chords: Set<KeyChord> = displayedChord.map { [$0] } ?? []
        return shortcuts(for: id).filter { shortcut in
            guard shortcut.isMenuKeyEquivalent, shortcut.location.isActive(inTrash: inTrash), !chords.contains(shortcut.chord) else { return false }
            guard layout.installsHiddenAlternate(shortcut) else { return false }
            chords.insert(shortcut.chord)
            return true
        }
    }

    /// The bindings of `id` that are active as key equivalents or responder keys on a layout:
    /// ``shortcuts(for:)`` without the hidden alternates the layout does not install (the input
    /// of the reachability probe and of per-layout uniqueness checks, MENUS-G14). The displayed
    /// binding is always kept, also when the user chose `=` for it.
    public func installedShortcuts(for id: CommandID, layout: KeyboardLayoutTraits) -> [KeyShortcut] {
        guard !layout.typesEqualsWithoutShift else { return shortcuts(for: id) }
        let displayed = Set([false, true].compactMap { displayedShortcut(for: id, inTrash: $0) })
        return shortcuts(for: id).filter { displayed.contains($0) || layout.installsHiddenAlternate($0) }
    }

    /// The responder-level bindings of `id` (handled by the views; shown in menus only while open).
    public func responderShortcuts(for id: CommandID) -> [KeyShortcut] {
        shortcuts(for: id).filter { $0.kind == .responder }
    }

    /// The system-wide hotkey of `id`, if any.
    public func globalShortcut(for id: CommandID) -> KeyShortcut? {
        shortcuts(for: id).first(where: \.isGlobal)
    }

    /// The command a key press triggers, following the dispatch order of Appendix A §1.4: global
    /// hotkeys, then the key window's own scope (P, QL, D, OP, SS, MP, DR), then the main menu
    /// (W bindings, field-scoped menu bindings only while that field edits; a Trash binding
    /// wins inside the Trash), then the responder bindings of the focused view and its container
    /// scopes (the item list also runs the L bindings).
    public func command(for chord: KeyChord, focus: KeyShortcut.Scope, inTrash: Bool = false) -> CommandID? {
        let candidates = (chordIndex[chord] ?? []).filter { $0.shortcut.location.isActive(inTrash: inTrash) }
        guard !candidates.isEmpty else { return nil }
        func preferringTrash(_ list: [Binding]) -> CommandID? {
            if inTrash, let trash = list.first(where: { $0.shortcut.location == .trash }) { return trash.command }
            return list.first?.command
        }
        if let global = candidates.first(where: { $0.shortcut.isGlobal }) { return global.command }
        if focus.isSeparateInteraction, let own = preferringTrash(candidates.filter({ $0.shortcut.scope == focus })) {
            return own
        }
        let menu = candidates.filter {
            $0.shortcut.isMenuKeyEquivalent && ($0.shortcut.scope == .window || $0.shortcut.scope == focus)
        }
        if let command = preferringTrash(menu) { return command }
        for scope in focus.responderChain {
            let responders = candidates.filter { $0.shortcut.kind == .responder && $0.shortcut.scope == scope }
            if let command = preferringTrash(responders) { return command }
        }
        return nil
    }

    // MARK: Conflicts

    /// Every chord that two different commands use in colliding scopes (``KeyShortcut/collides(with:)``).
    public func conflicts() -> [Conflict] {
        var result: [Conflict] = []
        for (chord, bindings) in chordIndex where bindings.count > 1 {
            var involved: [Binding] = []
            for (index, lhs) in bindings.enumerated() {
                for rhs in bindings[(index + 1)...] where lhs.command != rhs.command && lhs.shortcut.collides(with: rhs.shortcut) {
                    if !involved.contains(lhs) { involved.append(lhs) }
                    if !involved.contains(rhs) { involved.append(rhs) }
                }
            }
            if !involved.isEmpty { result.append(Conflict(chord: chord, bindings: involved)) }
        }
        return result.sorted { $0.chord.grammar < $1.chord.grammar }
    }

    /// The other commands whose effective bindings collide with `shortcut` if it is assigned to
    /// `id` (the recorder shows their names and reassigns only after "Replace").
    public func commandsConflicting(with shortcut: KeyShortcut, assignedTo id: CommandID) -> [CommandID] {
        let canonical = CommandCatalog.canonicalID(for: id)
        var result: [CommandID] = []
        for binding in chordIndex[shortcut.chord] ?? [] where binding.command != canonical && binding.shortcut.collides(with: shortcut) {
            if !result.contains(binding.command) { result.append(binding.command) }
        }
        return result
    }

    /// The commands whose effective bindings differ in `other` (for example after a preset switch).
    public func changes(to other: EffectiveShortcutResolver) -> [Change] {
        CommandCatalog.ids.compactMap { id in
            let old = shortcuts(for: id)
            let new = other.shortcuts(for: id)
            return old == new ? nil : Change(command: id, old: old, new: new)
        }
    }

    /// Overrides that assign `shortcuts` to `id` and remove the colliding bindings from the
    /// commands in `replacing` (the recorder's "Replace" / „Ersetzen“). Overrides equal to the
    /// preset are dropped.
    public func overrides(assigning shortcuts: [KeyShortcut], to id: CommandID, replacing: [CommandID] = []) -> [CommandID: [KeyShortcut]] {
        var result = options.overrides
        let canonical = CommandCatalog.canonicalID(for: id)
        func store(_ list: [KeyShortcut], for command: CommandID) {
            result[command] = list == defaultBindings(for: command) ? nil : list
        }
        store(shortcuts, for: canonical)
        for other in replacing.map(CommandCatalog.canonicalID(for:)) where other != canonical {
            let remaining = self.shortcuts(for: other).filter { existing in !shortcuts.contains(where: { $0.collides(with: existing) }) }
            store(remaining, for: other)
        }
        return result
    }
}

// MARK: - KeyBindings.json

public extension EffectiveShortcutResolver {
    /// The `KeyBindings.json` document (schema version 1, Appendix A §1.1). `KeyBindingsStore`
    /// (ExplorerStores) reads and writes the file; this type defines its content and meaning.
    struct OverrideDocument: Codable, Hashable, Sendable {
        /// The schema version this build writes.
        public static let currentVersion = 1

        /// The schema version of the document.
        public var version: Int
        /// The preset name (`windows`, `finder`); an unknown value falls back to `windows`.
        public var preset: String
        /// Command ID → bindings in the chord grammar; a value replaces all bindings, `[]` unbinds.
        public var bindings: [String: [String]]

        /// A document; the defaults are an empty Windows-preset document of the current version.
        public init(version: Int = OverrideDocument.currentVersion, preset: String = KeyBindingPreset.windows.rawValue, bindings: [String: [String]] = [:]) {
            self.version = version
            self.preset = preset
            self.bindings = bindings
        }
    }

    /// Why an entry of `KeyBindings.json` was ignored. The store logs it (category `stores`) and
    /// never rewrites the file on its own.
    struct OverrideDiagnostic: Hashable, Sendable {
        /// What was wrong with the entry.
        public enum Reason: Hashable, Sendable {
            /// The key is not a Command ID of the catalog.
            case unknownCommand
            /// A binding does not follow the grammar (the text is attached).
            case malformedBinding(String)
            /// A binding equals a hard-reserved system chord (the text is attached).
            case reservedChord(String)
            /// The command is a standard system item whose chord cannot be changed (CMD-377).
            case standardItem
            /// The preset name is unknown; the Windows preset is used.
            case unknownPreset(String)
            /// The file was written by a newer version; it is read best-effort.
            case newerVersion(Int)
        }

        /// The command key (or `"preset"` / `"version"`).
        public let key: String
        /// Why the entry was ignored.
        public let reason: Reason
    }

    /// Reads the overrides of a `KeyBindings.json` document. Unknown commands, malformed bindings,
    /// hard-reserved chords and changes of standard items are skipped and reported; a command
    /// whose every binding was skipped keeps its preset bindings. Aliased IDs are canonicalized.
    static func options(from document: OverrideDocument, avoidVoiceOverKeys: Bool = false) -> (options: Options, diagnostics: [OverrideDiagnostic]) {
        var diagnostics: [OverrideDiagnostic] = []
        if document.version > OverrideDocument.currentVersion {
            diagnostics.append(OverrideDiagnostic(key: "version", reason: .newerVersion(document.version)))
        }
        let preset: KeyBindingPreset
        if let parsed = KeyBindingPreset(rawValue: document.preset) {
            preset = parsed
        } else {
            preset = .windows
            diagnostics.append(OverrideDiagnostic(key: "preset", reason: .unknownPreset(document.preset)))
        }
        var overrides: [CommandID: [KeyShortcut]] = [:]
        for key in document.bindings.keys.sorted() {
            let texts = document.bindings[key] ?? []
            let id = CommandCatalog.canonicalID(for: CommandID(key))
            guard CommandCatalog.contains(id) else {
                diagnostics.append(OverrideDiagnostic(key: key, reason: .unknownCommand))
                continue
            }
            if ReservedChords.standardItems[id] != nil {
                // Standard items keep their preset bindings; restating them is harmless.
                if texts.map({ KeyShortcut(grammar: $0) }) != preset.bindings(for: id).map(Optional.some) {
                    diagnostics.append(OverrideDiagnostic(key: key, reason: .standardItem))
                }
                continue
            }
            var shortcuts: [KeyShortcut] = []
            var skipped = false
            for text in texts {
                guard let shortcut = KeyShortcut(grammar: text) else {
                    diagnostics.append(OverrideDiagnostic(key: key, reason: .malformedBinding(text)))
                    skipped = true
                    continue
                }
                if let entry = ReservedChords.violation(for: shortcut.chord, command: id), entry.severity == .hard {
                    diagnostics.append(OverrideDiagnostic(key: key, reason: .reservedChord(text)))
                    skipped = true
                    continue
                }
                if ReservedChords.standardItems.contains(where: { $0.value == shortcut.chord && $0.key != id }) {
                    diagnostics.append(OverrideDiagnostic(key: key, reason: .reservedChord(text)))
                    skipped = true
                    continue
                }
                if !shortcuts.contains(shortcut) { shortcuts.append(shortcut) }
            }
            if skipped && shortcuts.isEmpty && !texts.isEmpty { continue }
            overrides[id] = shortcuts
        }
        return (Options(preset: preset, overrides: overrides, avoidVoiceOverKeys: avoidVoiceOverKeys), diagnostics)
    }

    /// The `KeyBindings.json` document that stores `options` (only the differences to the preset).
    static func document(for options: Options) -> OverrideDocument {
        var bindings: [String: [String]] = [:]
        for (id, shortcuts) in options.overrides where shortcuts != options.preset.bindings(for: id) {
            bindings[id.rawValue] = shortcuts.map(\.grammar)
        }
        return OverrideDocument(preset: options.preset.rawValue, bindings: bindings)
    }
}
