import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// One row of the shortcut editor of Settings ▸ Keyboard ▸ Customize shortcuts (CMD-000,
/// Appendix A §1.6): a command with its effective chords, the canonical (US) form, the Windows
/// chord and the badges.
public struct ShortcutEditorRow: Hashable, Sendable, Identifiable {
    /// The command.
    public var command: CommandID
    /// The command title.
    public var title: String
    /// The category title.
    public var category: String
    /// The effective chords on the current layout ("⌘Ö").
    public var shortcuts: [String]
    /// The canonical chords ("US: ⌘[") where they differ from the effective display.
    public var canonical: [String]
    /// The Windows chords (documentation column).
    public var windows: String
    /// Badges: "Custom", "App Shortcut", "Taken by macOS …", "Not typeable on this keyboard" …
    public var badges: [String]
    /// Whether the user changed the command's bindings.
    public var isCustomized: Bool
    /// Whether an App Shortcut of System Settings sets the command (read-only here).
    public var isAppShortcut: Bool
    /// Whether one of the bindings does not work (status other than ✓).
    public var hasProblem: Bool

    public var id: String { command.rawValue }
}

/// What the recorder did with a recorded chord.
public enum ShortcutAssignmentOutcome: Hashable, Sendable {
    /// The shortcut was assigned.
    case assigned
    /// The user cancelled a confirmation (Replace, a warning).
    case cancelled
    /// The recorder refused the chord; the message explains why.
    case refused(String)
}

/// The Keyboard tab (CMD-000, MENUS-G2, MENUS-G3, MENUS-G15, MENUS-G16, D-19, D-60): the preset
/// switch with the list of changed bindings, the searchable shortcut editor with the recorder,
/// conflict detection with Replace, Reset to Preset and the unreachable bindings.
@MainActor
@Observable
public final class KeyboardSettingsModel {
    /// The settings model (alerts, undo).
    @ObservationIgnored public let settings: SettingsModel
    /// The search text of the editor.
    public var searchText = ""
    /// The command selected in the editor.
    public var selectedCommand: CommandID?
    /// The command whose recorder is active.
    public var recordingCommand: CommandID?
    /// The message of the last refused or warned chord.
    public private(set) var recorderMessage: String?

    /// A model.
    public init(settings: SettingsModel) {
        self.settings = settings
    }

    private var app: AppModel { settings.app }
    private var registry: KeyBindingRegistry { app.keyBindings }

    // MARK: Preset (CMD-000)

    /// The current preset.
    public var preset: KeyBindingPreset { settings.settings[AppSettings.Keys.keyboardPreset] }

    /// The bindings that change when switching to `preset`, as "Title: ⌘R → F5" lines.
    public func changeLines(switchingTo preset: KeyBindingPreset) -> [String] {
        let changes = app.stores.keyBindings.changes(switchingTo: preset, avoidVoiceOverKeys: settings.settings[AppSettings.Keys.keyboardAvoidVoiceOverKeys])
        return changes.map { change in
            let old = change.old.isEmpty ? loc("settings.keyboard.none") : change.old.map { $0.displayString() }.joined(separator: ", ")
            let new = change.new.isEmpty ? loc("settings.keyboard.none") : change.new.map { $0.displayString() }.joined(separator: ", ")
            return loc("settings.keyboard.changeLine \(CommandCatalog.title(of: change.command)) \(old) \(new)")
        }
    }

    /// Switches the preset after a confirmation that lists the changed bindings; the overrides are
    /// cleared and the preset-linked settings follow the new preset (undoable once).
    @discardableResult
    public func switchPreset(to newPreset: KeyBindingPreset) async -> Bool {
        guard newPreset != preset else { return false }
        let lines = changeLines(switchingTo: newPreset)
        let shown = lines.prefix(12).map { "• " + $0 }.joined(separator: "\n")
        var detail = shown
        if lines.count > 12 { detail += "\n" + loc("settings.keyboard.moreChanges \(lines.count - 12)") } // lint:allow a separate line after the list of changes
        if !app.stores.keyBindings.state.bindings.isEmpty { detail += "\n\n" + loc("settings.keyboard.overridesCleared") } // lint:allow a separate paragraph
        let content = AlertContent(message: loc("settings.keyboard.switchQuestion \(Self.presetTitle(newPreset))"), informativeText: detail,
                                   buttons: [DialogButtonSpec(id: "switch", title: loc("settings.keyboard.switchButton"), role: .default),
                                             DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
        guard await settings.environment.presentAlert(content).buttonID == "switch" else {
            settings.refresh()
            return false
        }
        let snapshot = app.stores.keyBindings.switchPreset(to: newPreset)
        registerUndo(snapshot, actionName: SettingsStrings.label(for: AppSettings.Keys.keyboardPreset.name))
        registry.reload()
        settings.refresh()
        return true
    }

    /// The title of a preset ("Windows", "Finder-compatible").
    public static func presetTitle(_ preset: KeyBindingPreset) -> String {
        SettingsStrings.valueTitle(key: AppSettings.Keys.keyboardPreset.name, value: preset.rawValue)
    }

    /// *Reset to Preset*: clears every override (the preset stays), undoable once.
    public func resetToPreset() async {
        let content = AlertContent(message: loc("settings.keyboard.resetQuestion \(Self.presetTitle(preset))"),
                                   informativeText: loc("settings.keyboard.resetDetail"), style: .warning,
                                   buttons: [DialogButtonSpec(id: "reset", title: loc("settings.keyboard.resetButton"), role: .default),
                                             DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
        guard await settings.environment.presentAlert(content).buttonID == "reset" else { return }
        let snapshot = app.stores.keyBindings.resetToPreset()
        registerUndo(snapshot, actionName: loc("settings.keyboard.resetButton"))
        registry.reload()
        settings.refresh()
    }

    /// Whether any override exists.
    public var hasOverrides: Bool { !app.stores.keyBindings.state.bindings.isEmpty }

    private func registerUndo(_ snapshot: KeyBindingsStore.Snapshot, actionName: String) {
        registerUndo(state: snapshot.state, actionName: actionName)
    }

    /// Registers the undo of a bindings change: undo puts `state` back and registers the redo.
    private func registerUndo(state: KeyBindingsStore.State, actionName: String) {
        settings.registerUndoStep(actionName) { model in
            Self.restore(state, actionName: actionName, in: model)
        }
    }

    private static func restore(_ state: KeyBindingsStore.State, actionName: String, in model: SettingsModel) {
        let current = model.app.stores.keyBindings.state
        model.app.stores.keyBindings.replace(with: state)
        model.app.keyBindings.reload()
        model.refresh()
        model.registerUndoStep(actionName) { again in restore(current, actionName: actionName, in: again) }
    }

    // MARK: Rows

    /// The rows matching the search, in catalog order.
    public var rows: [ShortcutEditorRow] {
        _ = settings.revision
        _ = registry.revision
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return CommandCatalog.descriptors.filter(\.isProvided).compactMap { descriptor in
            let row = makeRow(descriptor)
            guard query.isEmpty || Self.matches(row, query: query) else { return nil }
            return row
        }
    }

    private func makeRow(_ descriptor: CommandDescriptor) -> ShortcutEditorRow {
        let command = descriptor.id
        let shortcuts = registry.shortcuts(for: command)
        var effective: [String] = []
        var canonical: [String] = []
        var badges: [String] = []
        var hasProblem = false
        let positional = Set(positionalBindings.filter { $0.command == command }.map(\.shortcut))
        for shortcut in shortcuts {
            let resolved = registry.effective(shortcut, for: command)
            effective.append(resolved.displayString)
            if resolved.displayString != resolved.canonicalDisplayString { canonical.append(resolved.canonicalLabel) }
            if positional.contains(shortcut) {
                // MENUS-G7: no character reaches it, but the number-row key does.
                badges.append(positionalBadge)
                continue
            }
            let status = registry.status(of: shortcut, for: command)
            if !status.isOK {
                hasProblem = true
                badges.append(status.text)
            }
            for physical in resolved.physicalChords {
                if let conflict = registry.systemShortcuts.conflict(for: physical), !conflict.blocksBinding { badges.append(conflict.badge) }
            }
            if shortcut.chord.modifiers.isSuperset(of: [.control, .option]) { badges.append(loc("settings.keyboard.voiceOverBadge")) }
        }
        let isAppShortcut = registry.isSetByAppShortcut(command)
        if isAppShortcut { badges.insert(KeyBindingRegistry.appShortcutBadge, at: 0) }
        let isCustomized = registry.resolver.source(for: command) == .override
        if isCustomized { badges.insert(loc("settings.keyboard.customBadge"), at: 0) }
        var unique: [String] = []
        for badge in badges where !unique.contains(badge) { unique.append(badge) }
        return ShortcutEditorRow(command: command, title: descriptor.title, category: descriptor.category?.title ?? "", shortcuts: effective,
                                 canonical: canonical, windows: descriptor.windowsShortcuts.map(\.displayString).joined(separator: ", "),
                                 badges: unique, isCustomized: isCustomized, isAppShortcut: isAppShortcut, hasProblem: hasProblem)
    }

    static func matches(_ row: ShortcutEditorRow, query: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return row.title.range(of: query, options: options) != nil || row.category.range(of: query, options: options) != nil
            || row.shortcuts.contains { $0.range(of: query, options: options) != nil } || row.command.rawValue.range(of: query, options: options) != nil
    }

    /// The bindings no key of the current layout reaches (MENUS-G3), with "Choose Another
    /// Shortcut…"; the digit bindings the number-row keys deliver by position are not among them
    /// (MENUS-G7).
    public var unreachable: [(command: CommandID, title: String, shortcut: String)] {
        _ = registry.revision
        return registry.unreachableBindings.filter { !Self.isPositional($0) }.map { entry in
            (entry.command, CommandCatalog.title(of: entry.command), registry.effective(entry.shortcut, for: entry.command).canonicalDisplayString)
        }
    }

    // MARK: Digit row by key position (MENUS-G7)

    /// The bindings that only the app's digit-row fallback delivers on the current layout: the
    /// number-row bindings with modifiers that no character of the layout reaches (French
    /// AZERTY types `&`, `é`, `"` … on that row). The fallback fires them by key position.
    public var positionalBindings: [ShortcutReachabilityReport.Entry] {
        _ = registry.revision
        return registry.unreachableBindings.filter(Self.isPositional)
    }

    /// Whether an unreachable binding is a number-row binding with modifiers (the bindings of
    /// the App's `DigitRowFallback`: ⌘1…⌘9, ⌃⇧1…⌃⇧8, ⌃⌘0…⌃⌘7, ⌃⌥⌘1…⌃⌥⌘7).
    public nonisolated static func isPositional(_ entry: ShortcutReachabilityReport.Entry) -> Bool {
        guard entry.reachability == .unreachable, case .character(let character) = entry.shortcut.chord.key else { return false }
        return ("0"..."9").contains(character) && !entry.shortcut.chord.modifiers.isEmpty
    }

    /// The badge of such a binding: "Works by key position (AZERTY)" / „Funktioniert über die
    /// Tastenposition (AZERTY)“; other layouts are named by their own name.
    public var positionalBadge: String {
        loc("settings.keyboard.positionalBadge \(Self.layoutFamilyName(of: registry.layout))")
    }

    /// "AZERTY" for the French and Belgian layouts, else the layout's name ("Czech").
    public nonisolated static func layoutFamilyName(of layout: KeyboardLayoutInfo) -> String {
        let identifier = layout.identifier.lowercased()
        let azerty = ["french", "belgian", "azerty"].contains { identifier.contains($0) }
        return azerty ? "AZERTY" : layout.localizedName
    }

    /// "Choose Another Shortcut…": selects the command and starts the recorder.
    public func chooseAnotherShortcut(for command: CommandID) {
        searchText = ""
        selectedCommand = command
        recordingCommand = command
    }

    // MARK: Recorder

    /// The chord the recorder pre-fills for a command without a shortcut: the catalog's
    /// suggestion (⌃⇧⌘T Open in Terminal, ⌃⇧⌘M Move To, ⌃⇧⌘C Copy To, ⌃⇧⌘N New Text Document,
    /// MENUS-G23). Nothing is assigned until the user confirms it with Return.
    public func suggestedRecording(for command: CommandID) -> RecordedKey? {
        guard registry.shortcuts(for: command).isEmpty, let suggestion = CommandCatalog.descriptor(for: command)?.suggestedShortcut else { return nil }
        guard case .character(let character) = suggestion.chord.key, let keyCode = RecordedKey.keyCode(ofUSCharacter: character) else { return nil }
        return RecordedKey(keyCode: keyCode, modifiers: suggestion.chord.modifiers)
    }

    /// The display of ``suggestedRecording(for:)`` on the current keyboard ("⌃⇧⌘T").
    public func suggestionTitle(for command: CommandID) -> String? {
        guard let key = suggestedRecording(for: command) else { return nil }
        return registry.displayString(physical: key.physical, canonical: key.chord)
    }

    /// The binding a recorded chord becomes for a command: the scope and kind of the command's
    /// preset binding (menu key equivalents by default).
    public func shortcut(for key: RecordedKey, command: CommandID) -> KeyShortcut {
        let defaults = registry.resolver.defaultBindings(for: command)
        let scope = defaults.first?.scope ?? .window
        let location = defaults.first?.location ?? .anywhere
        return KeyShortcut(key.chord, scope: scope, kind: scope.defaultKind(for: key.chord), location: location)
    }

    /// Checks a recorded chord and assigns it: refused chords show why; a chord another command
    /// uses asks "Replace"; warnings (latent system chords, ⌃⌥, ⌃-digit) ask before assigning.
    @discardableResult
    public func record(_ key: RecordedKey, for command: CommandID, adding: Bool = false) async -> ShortcutAssignmentOutcome {
        recordingCommand = nil
        let binding = shortcut(for: key, command: command)
        let resolver = registry.resolver
        let findings = KeyBindingRules.evaluateAssignment(binding, to: command, in: resolver, replacingExisting: !adding)
        if let refused = findings.first(where: { $0.severity == .refused }) {
            recorderMessage = refused.message
            return .refused(refused.message)
        }
        if let conflict = registry.systemShortcuts.conflict(for: key.physical), conflict.blocksBinding {
            let message: String = if case .hard(_, let name) = conflict { loc("settings.globalShortcut.takenByMacOSNamed \(name)") }
                else { loc("settings.globalShortcut.takenByMacOS") }
            recorderMessage = message
            return .refused(message)
        }
        let duplicates = findings.filter { $0.rule == .duplicateInScope }.compactMap(\.otherCommand)
        if !duplicates.isEmpty {
            let names = duplicates.map { "“" + CommandCatalog.title(of: $0) + "”" }.joined(separator: ", ")
            let content = AlertContent(message: loc("settings.keyboard.inUseQuestion \(binding.displayString()) \(names)"),
                                       informativeText: loc("settings.keyboard.inUseDetail"),
                                       buttons: [DialogButtonSpec(id: "replace", title: loc("settings.keyboard.replaceButton"), role: .default),
                                                 DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
            guard await settings.environment.presentAlert(content).buttonID == "replace" else { return .cancelled }
        }
        let warnings = findings.filter { $0.severity == .warning && $0.rule != .duplicateInScope }
        let latent = registry.systemShortcuts.conflict(for: key.physical).map { $0.badge }
        let warningLines = warnings.map(\.message) + [latent].compactMap { $0 }
        if !warningLines.isEmpty, duplicates.isEmpty {
            let content = AlertContent(message: loc("settings.keyboard.warningQuestion \(binding.displayString())"),
                                       informativeText: warningLines.joined(separator: "\n"), style: .warning,
                                       buttons: [DialogButtonSpec(id: "use", title: loc("settings.keyboard.useAnyway"), role: .default),
                                                 DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
            guard await settings.environment.presentAlert(content).buttonID == "use" else { return .cancelled }
        }
        let previous = app.stores.keyBindings.state
        let list = adding ? registry.shortcuts(for: command).filter { $0 != binding } + [binding] : [binding]
        registry.assign(list, to: command, replacing: duplicates)
        registerUndo(state: previous, actionName: loc("settings.keyboard.changeShortcut"))
        recorderMessage = nil
        settings.refresh()
        return .assigned
    }

    /// Removes every binding of a command (the command stays in the menus without a key).
    public func removeShortcuts(of command: CommandID) {
        let previous = app.stores.keyBindings.state
        registry.assign([], to: command)
        registerUndo(state: previous, actionName: loc("settings.keyboard.removeShortcut"))
        settings.refresh()
    }

    /// Restores a command's preset bindings.
    public func restoreDefault(of command: CommandID) {
        let previous = app.stores.keyBindings.state
        registry.removeOverride(for: command)
        registerUndo(state: previous, actionName: loc("settings.keyboard.restoreShortcut"))
        settings.refresh()
    }

    // MARK: VoiceOver (D-60, MENUS-G17)

    /// Whether the inline suggestion to avoid ⌃⌥ is shown (VoiceOver runs, the setting is off).
    public var showsVoiceOverSuggestion: Bool {
        settings.isVoiceOverRunning && !settings.settings[AppSettings.Keys.keyboardAvoidVoiceOverKeys]
    }

    /// Turns on *Avoid VoiceOver keys*.
    public func acceptVoiceOverSuggestion() {
        settings.set(true, for: AppSettings.Keys.keyboardAvoidVoiceOverKeys)
    }
}
