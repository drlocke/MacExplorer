import ExplorerCore
import Foundation
import Synchronization

/// The keyboard preset and the user's shortcut overrides in `KeyBindings.json` (Appendix A §1.1,
/// Appendix B §B.2.7, CMD-000, D-30).
///
/// The file content is Core's `EffectiveShortcutResolver.OverrideDocument` (`version`, `preset`,
/// `bindings`: Command ID → chords in the binding grammar, `[]` unbinds) plus a `settings` object
/// with the explicit values of the other preset-linked keys whose storage is `keyBindings`
/// (`keyboard.returnKeyRenames`, `keyboard.deleteKeyAction`, `keyboard.commandYAction`,
/// `keyboard.optionDoubleClick`, `keyboard.commandNineSelectsLastTab`).
///
/// Reading is tolerant: unknown commands, malformed chords and reserved chords are ignored with a
/// log entry (category `stores`) and the file is **never rewritten on its own**: only a change the
/// user makes writes it, and entries this build ignores are kept verbatim in that write.
public final class KeyBindingsStore: PersistentStore {
    /// The stored overrides (what the file says, before validation).
    public struct State: Hashable, Codable, Sendable {
        /// The preset name as stored (`windows`, `finder`; unknown names resolve to Windows).
        public var presetName: String
        /// Command ID → bindings in the chord grammar.
        public var bindings: [String: [String]]
        /// The explicit values of the other preset-linked keys.
        public var linkedSettings: [String: SettingValue]

        /// The preset in effect.
        public var preset: KeyBindingPreset { KeyBindingPreset(rawValue: presetName) ?? .windows }

        /// Core's document form of the state.
        public var overrideDocument: EffectiveShortcutResolver.OverrideDocument {
            EffectiveShortcutResolver.OverrideDocument(preset: presetName, bindings: bindings)
        }
    }

    /// The state before a change, for Edit ▸ Undo (preset switch, Reset to Preset, Restore
    /// Defaults of the Keyboard tab).
    public struct Snapshot: Hashable, Sendable {
        public var state: State
    }

    /// The setting keys this store persists besides the preset and the overrides.
    public static var linkedKeys: [String] {
        AppSettings.catalog.filter { $0.storage == .keyBindings }.map(\.key)
            .filter { $0 != AppSettings.Keys.keyboardPreset.name && $0 != AppSettings.Keys.keyboardBindingOverrides.name }
    }

    struct Document: StoreDocument {
        static let currentVersion = EffectiveShortcutResolver.OverrideDocument.currentVersion
        static let knownKeys: Set<String> = ["preset", "bindings", "settings"]
        var preset: String = KeyBindingPreset.windows.rawValue
        var bindings: [String: [String]] = [:]
        var settings: [String: SettingValue] = [:]

        init() {}
        init(state: State) {
            preset = state.presetName
            bindings = state.bindings
            settings = state.linkedSettings
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            preset = (try? c.decodeIfPresent(String.self, forKey: .preset)) ?? KeyBindingPreset.windows.rawValue
            // Bindings are read per command so that one malformed entry never costs the others.
            let raw = (try? c.decodeIfPresent([String: SettingValue].self, forKey: .bindings)) ?? [:]
            var bindings: [String: [String]] = [:]
            for (command, value) in raw {
                guard let list = value.arrayValue else {
                    Log.stores.error("KeyBindings.json: the bindings of \(command, privacy: .public) are not a list; ignored")
                    continue
                }
                bindings[command] = list.compactMap(\.stringValue)
            }
            self.bindings = bindings
            settings = (try? c.decodeIfPresent([String: SettingValue].self, forKey: .settings)) ?? [:]
        }

        var state: State { State(presetName: preset, bindings: bindings, linkedSettings: settings) }
    }

    private let store: DocumentStore<Document>
    private let broadcaster = ChangeBroadcaster<State>()
    private let observers = Mutex<[@Sendable () -> Void]>([])
    private let lastDiagnostics = Mutex<[EffectiveShortcutResolver.OverrideDiagnostic]>([])

    private init(store: DocumentStore<Document>) {
        self.store = store
        logDiagnostics(for: store.document.state)
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> KeyBindingsStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.keyBindings)
        return KeyBindingsStore(store: await DocumentStore.open(configuration) { Document() })
    }

    /// Opens the store, blocking the caller while the file is read (launch, before the menu bar
    /// is built).
    public static func openSynchronously(_ environment: StoreEnvironment) -> KeyBindingsStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.keyBindings)
        return KeyBindingsStore(store: DocumentStore.openSynchronously(configuration) { Document() })
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// The stored state.
    public var state: State { store.read(\.state) }

    /// The preset in effect (`keyboard.preset`).
    public var preset: KeyBindingPreset { state.preset }

    /// Core's document form of the file.
    public var overrideDocument: EffectiveShortcutResolver.OverrideDocument { state.overrideDocument }

    /// Why entries of the file are ignored (logged at load and after every change).
    public var diagnostics: [EffectiveShortcutResolver.OverrideDiagnostic] { lastDiagnostics.withLock { $0 } }

    /// The validated resolver options (preset, usable overrides, the VoiceOver remap).
    public func options(avoidVoiceOverKeys: Bool) -> EffectiveShortcutResolver.Options {
        EffectiveShortcutResolver.options(from: overrideDocument, avoidVoiceOverKeys: avoidVoiceOverKeys).options
    }

    /// The effective binding table (preset → overrides → VoiceOver remap).
    public func resolver(avoidVoiceOverKeys: Bool) -> EffectiveShortcutResolver {
        EffectiveShortcutResolver(options(avoidVoiceOverKeys: avoidVoiceOverKeys))
    }

    /// Changes of the stored state (the current state first).
    public func changes() -> AsyncStream<State> {
        broadcaster.stream(initial: state)
    }

    /// Registers a synchronous observer (the `SettingsStore` re-publishes merged settings).
    func addObserver(_ observer: @escaping @Sendable () -> Void) {
        observers.withLock { $0.append(observer) }
    }

    private func logDiagnostics(for state: State) {
        let diagnostics = EffectiveShortcutResolver.options(from: state.overrideDocument).diagnostics
        lastDiagnostics.withLock { $0 = diagnostics }
        for diagnostic in diagnostics {
            Log.stores.notice("KeyBindings.json: ignoring \(diagnostic.key, privacy: .public) (\(String(describing: diagnostic.reason), privacy: .public))")
        }
    }

    @discardableResult
    private func mutate(_ body: (inout State) -> Void) -> Bool {
        let outcome = store.mutateReturningDocument { document in
            var state = document.state
            body(&state)
            document = Document(state: state)
        }
        guard outcome.changed else { return false }
        let state = outcome.document.state
        logDiagnostics(for: state)
        broadcaster.yield(state)
        for observer in observers.withLock({ $0 }) { observer() }
        return true
    }

    // MARK: Overrides

    /// Replaces all bindings of `command` (`[]` unbinds it). A list equal to the preset's
    /// bindings removes the override.
    public func setBindings(_ shortcuts: [KeyShortcut], for command: CommandID) {
        let id = CommandCatalog.canonicalID(for: command)
        mutate { state in
            if shortcuts == state.preset.bindings(for: id) {
                state.bindings.removeValue(forKey: id.rawValue)
            } else {
                state.bindings[id.rawValue] = shortcuts.map(\.grammar)
            }
        }
    }

    /// Removes the override of `command` (it follows the preset again).
    public func removeOverride(for command: CommandID) {
        let id = CommandCatalog.canonicalID(for: command)
        mutate { state in
            state.bindings.removeValue(forKey: id.rawValue)
            if id != command { state.bindings.removeValue(forKey: command.rawValue) }
        }
    }

    /// Stores the overrides of `options` (only the differences to its preset; the preset is
    /// stored too). Entries this build ignores are dropped by this explicit replacement.
    public func setOverrides(from options: EffectiveShortcutResolver.Options) {
        let document = EffectiveShortcutResolver.document(for: options)
        mutate { state in
            state.presetName = document.preset
            state.bindings = document.bindings
        }
    }

    /// Assigns `shortcuts` to `command` and removes colliding chords from `replacing` (the
    /// recorder's "Replace" confirmation).
    public func assign(_ shortcuts: [KeyShortcut], to command: CommandID, replacing: [CommandID] = [], avoidVoiceOverKeys: Bool = false) {
        let resolver = resolver(avoidVoiceOverKeys: avoidVoiceOverKeys)
        let overrides = resolver.overrides(assigning: shortcuts, to: command, replacing: replacing)
        var options = resolver.options
        options.overrides = overrides
        let document = EffectiveShortcutResolver.document(for: options)
        mutate { state in
            // Keep entries this build does not understand; replace the understood ones.
            let understood = Set(EffectiveShortcutResolver.options(from: state.overrideDocument).options.overrides.keys.map(\.rawValue))
            for key in understood { state.bindings.removeValue(forKey: key) }
            for (key, value) in document.bindings { state.bindings[key] = value }
        }
    }

    /// *Reset to Preset*: clears the overrides only (the preset stays).
    @discardableResult
    public func resetToPreset() -> Snapshot {
        let snapshot = Snapshot(state: state)
        mutate { $0.bindings.removeAll() }
        return snapshot
    }

    /// Switches the preset (after the confirmation listing the changed bindings): the overrides
    /// are cleared and the preset-linked settings follow the new preset's defaults again.
    @discardableResult
    public func switchPreset(to preset: KeyBindingPreset) -> Snapshot {
        let snapshot = Snapshot(state: state)
        mutate { state in
            state.presetName = preset.rawValue
            state.bindings.removeAll()
            state.linkedSettings.removeAll()
        }
        return snapshot
    }

    /// The bindings that change when switching to `preset` (the confirmation's list).
    public func changes(switchingTo preset: KeyBindingPreset, avoidVoiceOverKeys: Bool) -> [EffectiveShortcutResolver.Change] {
        resolver(avoidVoiceOverKeys: avoidVoiceOverKeys)
            .changes(to: EffectiveShortcutResolver(EffectiveShortcutResolver.Options(preset: preset, avoidVoiceOverKeys: avoidVoiceOverKeys)))
    }

    /// Restore Defaults of the Keyboard tab (B.5.6): Windows preset, no overrides, no linked
    /// values.
    @discardableResult
    public func restoreDefaults() -> Snapshot {
        let snapshot = Snapshot(state: state)
        mutate { state in
            state.presetName = KeyBindingPreset.windows.rawValue
            state.bindings.removeAll()
            state.linkedSettings.removeAll()
        }
        return snapshot
    }

    /// Returns to a snapshot (Edit ▸ Undo).
    public func restore(_ snapshot: Snapshot) {
        mutate { $0 = snapshot.state }
    }

    // MARK: Settings bridge

    /// The explicitly set values of every key with storage `keyBindings`, in the settings form
    /// (`keyboard.preset` when the preset is not Windows, `keyboard.bindingOverrides` when
    /// overrides exist, and the linked keys).
    public var settingValues: [String: SettingValue] {
        let state = state
        var values = state.linkedSettings
        if state.presetName != KeyBindingPreset.windows.rawValue {
            values[AppSettings.Keys.keyboardPreset.name] = .string(state.presetName)
        }
        if !state.bindings.isEmpty {
            values[AppSettings.Keys.keyboardBindingOverrides.name] = .object(state.bindings.mapValues { .array($0.map(SettingValue.string)) })
        }
        return values
    }

    /// Stores (or with `nil` removes) the value of a key with storage `keyBindings`. Returns
    /// `false` for other keys and for values the key's validator rejects.
    @discardableResult
    public func setSettingValue(_ value: SettingValue?, forKey key: String) -> Bool {
        guard let descriptor = AppSettings.descriptor(forKey: key), descriptor.storage == .keyBindings else { return false }
        let usable: SettingValue?
        if let value {
            guard let validated = descriptor.validate(value).usableValue else { return false }
            usable = validated
        } else {
            usable = nil
        }
        mutate { state in
            switch key {
            case AppSettings.Keys.keyboardPreset.name:
                state.presetName = usable?.stringValue ?? KeyBindingPreset.windows.rawValue
            case AppSettings.Keys.keyboardBindingOverrides.name:
                var bindings: [String: [String]] = [:]
                for (command, list) in usable?.objectValue ?? [:] {
                    bindings[command] = (list.arrayValue ?? []).compactMap(\.stringValue)
                }
                state.bindings = bindings
            default:
                if let usable { state.linkedSettings[key] = usable } else { state.linkedSettings.removeValue(forKey: key) }
            }
        }
        return true
    }

    /// Replaces the whole state (Import Settings).
    public func replace(with state: State) {
        mutate { $0 = state }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        let state = state
        logDiagnostics(for: state)
        broadcaster.yield(state)
        for observer in observers.withLock({ $0 }) { observer() }
    }
}
