import ExplorerCore
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// Where the effective shortcut of a command comes from.
public nonisolated enum EffectiveShortcutSource: Hashable, Sendable {
    /// The key binding registry (preset, `KeyBindings.json` override or the VoiceOver remap).
    case binding(EffectiveShortcutResolver.Source)
    /// A user App Shortcut defined in System Settings (MENUS-G22, read-only).
    case appShortcut
}

/// The shortcut of a command as the user must press it on the current keyboard layout
/// (MENUS-G2): the canonical chord stored in the registry and its effective form.
public nonisolated struct EffectiveShortcut: Hashable, Sendable {
    /// The command.
    public var command: CommandID
    /// The canonical binding (US character or named key plus modifiers).
    public var shortcut: KeyShortcut
    /// The physical keys that trigger it on the current layout (empty when unreachable).
    public var physicalChords: [PhysicalChord]
    /// The effective display ("⌘Ö" for Back on German).
    public var displayString: String
    /// The canonical display ("⌘[", shown as "US: ⌘[" in Settings ▸ Keyboard).
    public var canonicalDisplayString: String
    /// Where it comes from.
    public var source: EffectiveShortcutSource

    /// An effective shortcut (the registry computes them; the Settings and Help windows' tests
    /// build their own).
    public init(command: CommandID, shortcut: KeyShortcut, physicalChords: [PhysicalChord], displayString: String, canonicalDisplayString: String,
                source: EffectiveShortcutSource) {
        self.command = command
        self.shortcut = shortcut
        self.physicalChords = physicalChords
        self.displayString = displayString
        self.canonicalDisplayString = canonicalDisplayString
        self.source = source
    }

    /// "US: ⌘[" / „US: ⌘[“ (the secondary column of Settings ▸ Keyboard).
    public var canonicalLabel: String { loc("shortcuts.canonical \(canonicalDisplayString)") }
}

/// The status of one binding in Shortcut Diagnostics (MENUS-G3).
public nonisolated enum ShortcutStatus: Hashable, Sendable {
    /// The binding works (✓).
    case ok
    /// No key of the layout produces it: "Not typeable on this keyboard".
    case notTypeable
    /// A menu binding without ⌘ or ⌃ that would swallow typed characters: "Types a character".
    case typesCharacter
    /// A system hot key takes the physical keys: "Taken by macOS" (with the hot key's name).
    case takenByMacOS(name: String?)
    /// VoiceOver takes the keys: "Taken by VoiceOver".
    case takenByVoiceOver
    /// Another command's binding fires on the same physical keys.
    case ambiguous(with: [CommandID])

    /// The localized status text ("" for ✓).
    public var text: String {
        switch self {
        case .ok: ""
        case .notTypeable: loc("shortcuts.status.notTypeable")
        case .typesCharacter: loc("shortcuts.status.typesCharacter")
        case .takenByMacOS(let name): name.map { loc("shortcuts.status.takenByMacOSNamed \($0)") } ?? loc("shortcuts.status.takenByMacOS")
        case .takenByVoiceOver: loc("shortcuts.status.takenByVoiceOver")
        case .ambiguous(let others):
            loc("shortcuts.status.ambiguous \(others.map { CommandCatalog.title(of: $0) }.joined(separator: ", "))")
        }
    }

    /// Whether the binding works.
    public var isOK: Bool { self == .ok }
}

/// One row of Help ▸ Shortcut Diagnostics… (MENUS-G3).
public nonisolated struct ShortcutDiagnosticsRow: Hashable, Sendable, Identifiable {
    /// `command` + binding grammar.
    public var id: String { command.rawValue + "|" + shortcut.grammar }
    /// The command.
    public var command: CommandID
    /// The command's title.
    public var title: String
    /// The canonical binding.
    public var shortcut: KeyShortcut
    /// The effective display on the current layout.
    public var effectiveDisplay: String
    /// The canonical (US) display.
    public var canonicalDisplay: String
    /// The physical keys ("⌘#41") that trigger it.
    public var physicalChords: [PhysicalChord]
    /// The status.
    public var status: ShortcutStatus
    /// Whether it comes from an App Shortcut.
    public var isAppShortcut: Bool

    /// A row (``KeyBindingRegistry/diagnostics()`` computes them).
    public init(command: CommandID, title: String, shortcut: KeyShortcut, effectiveDisplay: String, canonicalDisplay: String,
                physicalChords: [PhysicalChord], status: ShortcutStatus, isAppShortcut: Bool) {
        self.command = command
        self.title = title
        self.shortcut = shortcut
        self.effectiveDisplay = effectiveDisplay
        self.canonicalDisplay = canonicalDisplay
        self.physicalChords = physicalChords
        self.status = status
        self.isAppShortcut = isAppShortcut
    }
}

/// What the "Press a key" field of Shortcut Diagnostics reports for a key press.
public nonisolated struct KeyPressReport: Hashable, Sendable {
    /// The physical key.
    public var physicalChord: PhysicalChord
    /// `NSEvent.characters`.
    public var characters: String?
    /// `NSEvent.charactersIgnoringModifiers`.
    public var charactersIgnoringModifiers: String?
    /// The modifier glyphs ("⇧⌘").
    public var modifierGlyphs: String
    /// The command the key press fires, if any.
    public var matchedCommand: CommandID?
    /// The system owner that takes the key press ("Switch to Desktop 1"), if any.
    public var systemOwner: String?

    /// A report (``KeyBindingRegistry/keyPressReport(keyCode:modifiers:characters:charactersIgnoringModifiers:)``).
    public init(physicalChord: PhysicalChord, characters: String? = nil, charactersIgnoringModifiers: String? = nil, modifierGlyphs: String,
                matchedCommand: CommandID? = nil, systemOwner: String? = nil) {
        self.physicalChord = physicalChord
        self.characters = characters
        self.charactersIgnoringModifiers = charactersIgnoringModifiers
        self.modifierGlyphs = modifierGlyphs
        self.matchedCommand = matchedCommand
        self.systemOwner = systemOwner
    }
}

/// The key binding registry of the app (MENUS-G2, MENUS-G3, MENUS-G22): the canonical bindings
/// from `KeyBindings.json` through Core's `EffectiveShortcutResolver`, plus everything that
/// depends on the running system: the keyboard layout (effective chords and display strings),
/// the reachability probe, user App Shortcuts and the system's symbolic hot keys.
///
/// The effective table is recomputed with ``reload()`` at launch, on input-source changes
/// (``AppModel/inputSourceDidChange()``), on activation and whenever the bindings or the
/// `keyboard.*` settings change, without relaunch. Nothing read back from `NSMenuItem`s is ever
/// written into the registry or `KeyBindings.json`.
@Observable
public final class KeyBindingRegistry {
    /// The resolver of the canonical bindings.
    public private(set) var resolver: EffectiveShortcutResolver
    /// The active keyboard layout.
    public private(set) var layout: KeyboardLayoutInfo
    /// What the active layout types (MENUS-G14): where `=` needs ⇧ (German, Austrian, Swiss
    /// German), the hidden `=` alternates of `+` bindings are not installed, and the probe checks
    /// the bindings that are installed.
    public private(set) var layoutTraits: KeyboardLayoutTraits = .us
    /// The latest probe run (`nil` before the first run), without the hidden alternates the
    /// layout makes redundant (``layoutRedundantAlternates``).
    public private(set) var reachability: ShortcutReachabilityReport?
    /// Hidden menu alternates that the current layout puts on the same physical chord as a
    /// binding of another command while the command's shown binding works (MENUS-G14: on German
    /// the `=` alternates of Zoom In ⌘= and Bigger ⌃⌘= both lie on ⇧ plus the 0 key, and ⌘+ and
    /// ⌃⌘+ are keys of their own). They get no menu item on this layout, so no physical chord
    /// fires two commands.
    public private(set) var layoutRedundantAlternates: [CommandID: [KeyShortcut]] = [:]
    /// The system hot keys.
    public private(set) var systemShortcuts: SystemShortcutSnapshot
    /// The user's App Shortcuts by command.
    public private(set) var appShortcuts: [CommandID: KeyChord] = [:]
    /// Increments with every reload (surfaces rebuild their key equivalents and tooltips).
    public private(set) var revision = 0

    /// "Set by macOS (App Shortcuts)" / „Von macOS festgelegt (App-Kurzbefehle)“.
    public nonisolated static var appShortcutBadge: String { loc("shortcuts.appShortcutBadge") }
    /// "Press a key" / „Drücke eine Taste“ (the diagnostics field's placeholder).
    public nonisolated static var pressKeyPlaceholder: String { loc("shortcuts.pressKey") }

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var storeTask: Task<Void, Never>?

    init(app: AppModel) {
        self.app = app
        resolver = Self.makeResolver(store: app.stores.keyBindings, settings: app.settings)
        layout = app.services.keyboardLayouts.currentLayout
        systemShortcuts = app.services.systemShortcuts.snapshot()
        reload()
        let changes = app.stores.keyBindings.changes()
        storeTask = Task { [weak self] in
            for await _ in changes { self?.reload() }
        }
    }

    // MARK: Reloading

    /// Recomputes the effective table: resolver, layout, App Shortcuts, system hot keys and the
    /// reachability probe.
    public func reload() {
        resolver = Self.makeResolver(store: app.stores.keyBindings, settings: app.settings)
        layout = app.services.keyboardLayouts.currentLayout
        layoutTraits = Self.layoutTraits(of: app.services.keyboardLayouts)
        systemShortcuts = app.services.systemShortcuts.snapshot()
        appShortcuts = Self.appShortcuts(from: app.services.userKeyEquivalents.userKeyEquivalents())
        let probe = ShortcutReachabilityProbe(matcher: app.services.keyEquivalents)
        // The probe checks what is installed on this layout (no `=` alternates where `=` needs ⇧).
        let installed = ShortcutReachabilityProbe.bindings(of: resolver, layout: layoutTraits)
        let report = probe.run(bindings: installed, layout: layout)
        let redundant = Self.layoutRedundantAlternates(in: report, resolver: resolver, layout: layoutTraits)
        layoutRedundantAlternates = redundant
        if redundant.isEmpty {
            reachability = report
        } else {
            let kept = installed.filter { binding in
                !(redundant[binding.command]?.contains { $0.chord == binding.shortcut.chord } ?? false)
            }
            reachability = probe.run(bindings: kept, layout: layout)
        }
        revision += 1
    }

    /// The traits of the active layout: `=` is typed without ⇧ when a key of the main block
    /// produces it unshifted (`UCKeyTranslate`); a layout that translates nothing counts as the
    /// canonical U.S. layout.
    nonisolated static func layoutTraits(typing translate: (UInt16) -> KeyTranslation?) -> KeyboardLayoutTraits {
        var translatesKeys = false
        for keyCode in UInt16(0x00)...UInt16(0x32) where KeyChord.namedKey(forVirtualKeyCode: keyCode) == nil {
            guard let translation = translate(keyCode) else { continue }
            translatesKeys = true
            if translation.characters == "=" { return .us }
        }
        return translatesKeys ? .equalsNeedsShift : .us
    }

    private static func layoutTraits(of layouts: any KeyboardLayoutProviding) -> KeyboardLayoutTraits {
        layoutTraits { layouts.translate(keyCode: $0, modifiers: []) }
    }

    /// The hidden menu alternates of `report` that share a physical chord with another command
    /// while their command's shown binding is reachable without sharing (MENUS-G14).
    nonisolated static func layoutRedundantAlternates(in report: ShortcutReachabilityReport, resolver: EffectiveShortcutResolver,
                                                      layout: KeyboardLayoutTraits = .us) -> [CommandID: [KeyShortcut]] {
        var result: [CommandID: [KeyShortcut]] = [:]
        for entry in report.entries {
            guard case .ambiguous = entry.reachability else { continue }
            let alternates = resolver.hiddenMenuAlternates(for: entry.command, layout: layout)
                + resolver.hiddenMenuAlternates(for: entry.command, inTrash: true, layout: layout)
            guard alternates.contains(where: { $0.chord == entry.shortcut.chord }),
                  let shown = resolver.displayedShortcut(for: entry.command), shown.chord != entry.shortcut.chord,
                  case .reachable? = report.reachability(of: shown, for: entry.command) else { continue }
            if !(result[entry.command]?.contains { $0.chord == entry.shortcut.chord } ?? false) {
                result[entry.command, default: []].append(entry.shortcut)
            }
        }
        return result
    }

    /// The resolver of the stored bindings with the preset-linked keyboard settings applied
    /// (Appendix B §B.2.7, OPS-083): `keyboard.returnKeyRenames`, `keyboard.deleteKeyAction` and
    /// `keyboard.commandYAction` change the bindings of ↩, ⌫ and ⌘Y in either preset, so turning
    /// "Return renames" on in the Windows preset makes ↩ rename.
    nonisolated static func makeResolver(store: KeyBindingsStore, settings: AppSettings) -> EffectiveShortcutResolver {
        var options = store.options(avoidVoiceOverKeys: settings[AppSettings.Keys.keyboardAvoidVoiceOverKeys])
        options.overrides = options.preset.applying(KeyBindingPreset.LinkedSettings(settings: settings), to: options.overrides)
        return EffectiveShortcutResolver(options)
    }

    /// Maps App Shortcut titles to commands (localized standard titles and title variants).
    nonisolated static func appShortcuts(from equivalents: [String: String]) -> [CommandID: KeyChord] {
        guard !equivalents.isEmpty else { return [:] }
        var titles: [String: CommandID] = [:]
        for descriptor in CommandCatalog.descriptors where descriptor.isProvided {
            for variant in descriptor.titleVariants where titles[descriptor.title(variant)] == nil {
                titles[descriptor.title(variant)] = descriptor.id
            }
        }
        var result: [CommandID: KeyChord] = [:]
        for (title, code) in equivalents {
            guard let command = titles[title], let chord = UserKeyEquivalentCode.chord(from: code) else { continue }
            result[command] = chord
        }
        return result
    }

    // MARK: Canonical bindings

    /// The canonical bindings of a command (primary first).
    public func shortcuts(for command: CommandID) -> [KeyShortcut] { resolver.shortcuts(for: command) }

    /// The binding a menu, tooltip or help row shows (Appendix A §1.3; Trash bindings win in
    /// the Trash).
    public func displayedShortcut(for command: CommandID, inTrash: Bool = false) -> KeyShortcut? {
        resolver.displayedShortcut(for: command, inTrash: inTrash)
    }

    /// The canonical key equivalent the menu item carries (AppKit localizes it for the layout;
    /// App Shortcuts are applied by AppKit by title).
    public func menuKeyEquivalent(for command: CommandID, inTrash: Bool = false) -> KeyShortcut? {
        resolver.menuKeyEquivalent(for: command, inTrash: inTrash)
    }

    /// The hidden menu alternates of a command (`[H]` items), without the ones the current
    /// layout does not install or makes redundant (MENUS-G14).
    public func hiddenMenuAlternates(for command: CommandID, inTrash: Bool = false) -> [KeyShortcut] {
        let alternates = resolver.hiddenMenuAlternates(for: command, inTrash: inTrash, layout: layoutTraits)
        guard let redundant = layoutRedundantAlternates[CommandCatalog.canonicalID(for: command)] else { return alternates }
        return alternates.filter { alternate in !redundant.contains { $0.chord == alternate.chord } }
    }

    /// Whether an App Shortcut overrides the command (Settings ▸ Keyboard shows it read-only).
    public func isSetByAppShortcut(_ command: CommandID) -> Bool {
        appShortcuts[CommandCatalog.canonicalID(for: command)] != nil
    }

    /// The command a key press fires in a focus scope: App Shortcuts first (they replace the menu
    /// item's equivalent), then the dispatch order of Appendix A §1.4.
    public func command(for chord: KeyChord, focus: KeyShortcut.Scope, inTrash: Bool = false) -> CommandID? {
        if !focus.isSeparateInteraction, let command = appShortcuts.first(where: { $0.value == chord })?.key { return command }
        return resolver.command(for: chord, focus: focus, inTrash: inTrash)
    }

    // MARK: Effective chords (MENUS-G2)

    /// The effective shortcut of a command on the current layout.
    public func effectiveShortcut(for command: CommandID, inTrash: Bool = false) -> EffectiveShortcut? {
        let id = CommandCatalog.canonicalID(for: command)
        if let chord = appShortcuts[id] {
            let shortcut = KeyShortcut(chord)
            return EffectiveShortcut(command: id, shortcut: shortcut, physicalChords: Self.usPhysicalChord(of: chord).map { [$0] } ?? [],
                                     displayString: chord.displayString(), canonicalDisplayString: chord.displayString(), source: .appShortcut)
        }
        guard let shortcut = resolver.displayedShortcut(for: id, inTrash: inTrash) else { return nil }
        return effective(shortcut, for: id)
    }

    /// The effective form of one binding.
    public func effective(_ shortcut: KeyShortcut, for command: CommandID) -> EffectiveShortcut {
        let id = CommandCatalog.canonicalID(for: command)
        let physical = physicalChords(of: shortcut, for: id)
        let display = physical.first.map { displayString(physical: $0, canonical: shortcut.chord) } ?? shortcut.displayString()
        return EffectiveShortcut(command: id, shortcut: shortcut, physicalChords: physical, displayString: display,
                                 canonicalDisplayString: shortcut.displayString(), source: .binding(resolver.source(for: id)))
    }

    /// The effective display string of a command's shortcut ("⌘Ö"), `nil` when unbound.
    public func displayString(for command: CommandID, inTrash: Bool = false) -> String? {
        effectiveShortcut(for: command, inTrash: inTrash)?.displayString
    }

    /// A command-bar tooltip with the effective shortcut: "Back (⌘Ö)" (CommandBarLayout).
    public func toolTip(for command: CommandID, title: String? = nil, inTrash: Bool = false) -> String {
        CommandBarLayout.tooltip(title: title ?? CommandCatalog.title(of: command), shortcut: displayString(for: command, inTrash: inTrash))
    }

    /// The physical keys of a binding: the probe's result for menu bindings, the US key otherwise.
    public func physicalChords(of shortcut: KeyShortcut, for command: CommandID) -> [PhysicalChord] {
        if case .physical(let keyCode) = shortcut.kind { return [PhysicalChord(keyCode: keyCode, modifiers: shortcut.chord.modifiers)] }
        if shortcut.isMenuKeyEquivalent, let reachability = reachability?.reachability(of: shortcut, for: command) {
            return reachability.physicalChords
        }
        return Self.usPhysicalChord(of: shortcut.chord).map { [$0] } ?? []
    }

    /// The US physical key of a canonical chord (shifted characters include ⇧).
    public nonisolated static func usPhysicalChord(of chord: KeyChord) -> PhysicalChord? {
        let physical = chord.usPhysicalChord
        guard let code = physical.usVirtualKeyCode else { return nil }
        return PhysicalChord(keyCode: code, modifiers: physical.modifiers)
    }

    /// The display of a physical chord for a canonical chord on the current layout: the key cap
    /// of the layout with the canonical modifiers ("⌘Ö"); characters that imply ⇧ show the
    /// produced character ("⌘?").
    public func displayString(physical: PhysicalChord, canonical: KeyChord) -> String {
        guard case .character = canonical.key else { return canonical.displayString() }
        let layoutModifiers = physical.modifiers.intersection([.shift, .option])
        if physical.modifiers == canonical.modifiers {
            guard let cap = app.services.keyboardLayouts.translate(keyCode: physical.keyCode, modifiers: []), !cap.characters.isEmpty else {
                return canonical.displayString()
            }
            return canonical.modifiers.glyphs + Self.keyCap(cap.characters)
        }
        guard let produced = app.services.keyboardLayouts.translate(keyCode: physical.keyCode, modifiers: layoutModifiers),
              !produced.characters.isEmpty else { return canonical.displayString() }
        return canonical.modifiers.intersection([.control, .option, .command]).glyphs + Self.keyCap(produced.characters)
    }

    private nonisolated static func keyCap(_ characters: String) -> String {
        characters == "-" ? "−" : characters.uppercased()
    }

    // MARK: Diagnostics (MENUS-G3)

    /// The status of one binding.
    public func status(of shortcut: KeyShortcut, for command: CommandID) -> ShortcutStatus {
        let id = CommandCatalog.canonicalID(for: command)
        let physical = physicalChords(of: shortcut, for: id)
        for chord in physical {
            if let conflict = systemShortcuts.conflict(for: chord), conflict.blocksBinding {
                if case .hard(_, let name) = conflict { return .takenByMacOS(name: name) }
                return .takenByMacOS(name: nil)
            }
        }
        if let reserved = ReservedChords.violation(for: shortcut.chord, command: id), reserved.owner == .voiceOver {
            return .takenByVoiceOver
        }
        if shortcut.isMenuKeyEquivalent, let reachability = reachability?.reachability(of: shortcut, for: id) {
            switch reachability {
            case .unreachable: return .notTypeable
            case .ambiguous(_, let others): return .ambiguous(with: others)
            case .reachable: break
            }
        }
        if shortcut.isMenuKeyEquivalent, KeyBindingRules.isPrintableWithoutCommandOrControl(shortcut.chord) { return .typesCharacter }
        return .ok
    }

    /// Every binding of every provided command with its effective chord, physical keys and
    /// status, in catalog order (App Shortcuts included).
    public func diagnostics() -> [ShortcutDiagnosticsRow] {
        var rows: [ShortcutDiagnosticsRow] = []
        for descriptor in CommandCatalog.descriptors where descriptor.isProvided {
            if let chord = appShortcuts[descriptor.id] {
                let shortcut = KeyShortcut(chord)
                rows.append(ShortcutDiagnosticsRow(command: descriptor.id, title: descriptor.title, shortcut: shortcut,
                                                   effectiveDisplay: chord.displayString(), canonicalDisplay: chord.displayString(),
                                                   physicalChords: Self.usPhysicalChord(of: chord).map { [$0] } ?? [],
                                                   status: status(of: shortcut, for: descriptor.id), isAppShortcut: true))
            }
            for shortcut in resolver.shortcuts(for: descriptor.id) {
                let effective = effective(shortcut, for: descriptor.id)
                rows.append(ShortcutDiagnosticsRow(command: descriptor.id, title: descriptor.title, shortcut: shortcut,
                                                   effectiveDisplay: effective.displayString, canonicalDisplay: effective.canonicalDisplayString,
                                                   physicalChords: effective.physicalChords, status: status(of: shortcut, for: descriptor.id),
                                                   isAppShortcut: false))
            }
        }
        return rows
    }

    /// The bindings no key of the current layout reaches (Settings ▸ Keyboard lists them with
    /// "Choose Another Shortcut…").
    public var unreachableBindings: [ShortcutReachabilityReport.Entry] { reachability?.unreachable ?? [] }

    /// Describes a key press for the "Press a key" field.
    public func keyPressReport(keyCode: UInt16, modifiers: KeyChord.Modifiers, characters: String?, charactersIgnoringModifiers: String?) -> KeyPressReport {
        let physical = PhysicalChord(keyCode: keyCode, modifiers: modifiers.intersection([.control, .option, .shift, .command]))
        let matched = reachability?.commandsByPhysicalChord[physical]
        let owner: String? = switch systemShortcuts.conflict(for: physical) {
        case .hard(_, let name)?: name
        case .unknownOwner?: ReservedChords.Owner.unknown.title
        case .latent?, nil: nil
        }
        return KeyPressReport(physicalChord: physical, characters: characters, charactersIgnoringModifiers: charactersIgnoringModifiers,
                              modifierGlyphs: modifiers.glyphs, matchedCommand: matched, systemOwner: owner)
    }

    // MARK: Editing (Settings ▸ Keyboard)

    /// Assigns bindings to a command (the recorder's Set / Replace); App Shortcut commands are
    /// read-only here.
    public func assign(_ shortcuts: [KeyShortcut], to command: CommandID, replacing: [CommandID] = []) {
        guard !isSetByAppShortcut(command) else { return }
        app.stores.keyBindings.assign(shortcuts, to: command, replacing: replacing,
                                      avoidVoiceOverKeys: app.settings[AppSettings.Keys.keyboardAvoidVoiceOverKeys])
        reload()
    }

    /// Restores a command's preset bindings.
    public func removeOverride(for command: CommandID) {
        app.stores.keyBindings.removeOverride(for: command)
        reload()
    }
}
