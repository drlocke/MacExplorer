import Foundation

/// A typed key of the settings catalog with its built-in default. The constants live in
/// `AppSettings.Keys` and map 1:1 to the **Key** column of Appendix B; the catalog descriptors
/// take their defaults from these keys, so the typed and the JSON defaults cannot disagree.
public struct SettingKey<Value: SettingValueConvertible>: Sendable, CustomStringConvertible {
    /// The dotted storage key.
    public let name: String
    /// The built-in default (Windows keyboard preset for preset-dependent rows).
    public let defaultValue: Value
    /// Defaults that depend on `keyboard.preset` (raw value → value), §B.2.7.
    public let presetDefaults: [String: Value]

    /// A key with its default (and preset-dependent defaults).
    public init(_ name: String, default defaultValue: Value, presetDefaults: [String: Value] = [:]) {
        self.name = name
        self.defaultValue = defaultValue
        self.presetDefaults = presetDefaults
    }

    /// The default under a keyboard preset.
    public func defaultValue(forPreset preset: String) -> Value {
        presetDefaults[preset] ?? defaultValue
    }

    public var description: String { name }
}

/// Keys are identified by their name, so they can index key paths
/// (`\AppSettings.[AppSettings.Keys.viewShowHiddenItems]`, for example for SwiftUI bindings).
extension SettingKey: Hashable {
    public static func == (lhs: SettingKey, rhs: SettingKey) -> Bool { lhs.name == rhs.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

/// Every setting of Appendix B (§B.2) and the global UI state (§B.3.1), as one value.
///
/// The model is the persisted document itself (§B.5.1): a schema version and a flat map of the
/// values the user (or onboarding, a migration or an import) **explicitly set**. An absent key
/// resolves to its current built-in default, so a default changed in a later version reaches
/// everyone who never touched the setting, and Restore Defaults simply removes keys. Unknown
/// keys (written by a newer version) are preserved verbatim; invalid values stay stored while
/// reads fall back to the default (§B.5.4).
///
/// Typed access goes through the tab views (`settings.view.showHiddenItems`, generated in
/// `AppSettings+Accessors.swift`) or the typed keys (`settings[AppSettings.Keys.viewShowHiddenItems]`).
/// Property names are the key without its tab prefix, camel-cased
/// (`general.tabs.alwaysShowTabBar` → `settings.general.tabsAlwaysShowTabBar`).
public struct AppSettings: Hashable, Sendable {
    /// The schema version of the document (§B.5.3).
    public var schemaVersion: Int
    /// The explicitly set values, keyed by dotted catalog key (including unknown keys).
    public private(set) var values: [String: SettingValue]

    /// The schema version this build writes.
    public static let currentSchemaVersion = SettingsMigration.currentSchemaVersion

    /// The value of `advanced.driveLetters` entries that stands for the startup volume
    /// (the default `{C: startup volume}`, NAV-053).
    public static let startupVolumeToken = "startup"

    /// Settings with every key at its default.
    public init() {
        schemaVersion = Self.currentSchemaVersion
        values = [:]
    }

    /// Settings from a stored document.
    public init(schemaVersion: Int, values: [String: SettingValue]) {
        self.schemaVersion = schemaVersion
        self.values = values
    }

    // MARK: Catalog

    /// Every descriptor, in Appendix B order.
    public static var catalog: [SettingDescriptor] { SettingsCatalog.descriptors }

    /// The rows the app stores that Appendix B does not list yet (`view.commandBarLabels`). They
    /// have descriptors (``descriptor(forKey:)``), so reads, writes, validation and exports treat
    /// them like catalog rows; they are not part of ``catalog`` and no Settings tab shows them.
    public static var supplementaryCatalog: [SettingDescriptor] { SettingsCatalog.supplementaryDescriptors }

    /// The descriptor of a key (catalog or supplementary row), or `nil` for unknown keys.
    public static func descriptor(forKey key: String) -> SettingDescriptor? {
        SettingsCatalog.byKey[key]
    }

    /// The descriptors of a Settings tab, in catalog order.
    public static func descriptors(for tab: SettingsTab) -> [SettingDescriptor] {
        SettingsCatalog.descriptors.filter { $0.tab == tab }
    }

    /// The UI state descriptors (§B.3.1).
    public static var uiStateDescriptors: [SettingDescriptor] {
        SettingsCatalog.descriptors.filter(\.isUIState)
    }

    // MARK: Raw access

    /// Whether the key has an explicitly stored value.
    public func isExplicitlySet(_ key: String) -> Bool { values[key] != nil }

    /// The stored raw value of a key (nil when it follows its default).
    public func storedValue(forKey key: String) -> SettingValue? { values[key] }

    /// The current keyboard preset raw value (preset-dependent defaults, §B.2.7).
    var presetRawValue: String {
        guard let stored = values[Keys.keyboardPreset.name]?.stringValue,
              KeyboardPreset(rawValue: stored) != nil else { return KeyboardPreset.windows.rawValue }
        return stored
    }

    /// The effective value of a key in JSON form: the validated stored value or the default.
    /// Returns `nil` for unknown keys and `System` rows.
    public func resolvedValue(forKey key: String) -> SettingValue? {
        guard let descriptor = Self.descriptor(forKey: key), !descriptor.isSystemBacked else { return nil }
        return descriptor.resolve(values[key], preset: presetRawValue)
    }

    /// The default of a key under the current keyboard preset.
    public func defaultValue(forKey key: String) -> SettingValue? {
        guard let descriptor = Self.descriptor(forKey: key), !descriptor.isSystemBacked else { return nil }
        return descriptor.defaultValue(forPreset: presetRawValue)
    }

    /// Stores a raw value. Known keys are validated first: values that cannot be used are
    /// rejected (`false`), values out of range are stored clamped. `System` rows are never
    /// stored. Unknown keys are stored verbatim (imports and migrations may write keys of newer
    /// versions).
    @discardableResult
    public mutating func setStoredValue(_ value: SettingValue, forKey key: String) -> Bool {
        guard let descriptor = Self.descriptor(forKey: key) else {
            values[key] = value
            return true
        }
        guard let usable = descriptor.validate(value).usableValue else { return false }
        values[key] = usable
        return true
    }

    /// Removes the explicit value of a key, so it follows its default again.
    public mutating func removeValue(forKey key: String) {
        values.removeValue(forKey: key)
    }

    // MARK: Typed access

    /// The effective typed value of a key: the validated stored value, or the key's default
    /// (under the current keyboard preset).
    public subscript<Value>(key: SettingKey<Value>) -> Value {
        get {
            if let stored = values[key.name], let descriptor = Self.descriptor(forKey: key.name),
               let usable = descriptor.validate(stored).usableValue, let value = Value(settingValue: usable) {
                return value
            }
            return key.defaultValue(forPreset: presetRawValue)
        }
        set {
            setStoredValue(newValue.settingValue, forKey: key.name)
        }
    }

    /// Resets a typed key to its default.
    public mutating func reset<Value>(_ key: SettingKey<Value>) {
        values.removeValue(forKey: key.name)
    }

    // MARK: Validation report

    /// A problem found in the stored values (logged by `SettingsStore`, §B.5.4).
    public struct Issue: Hashable, Sendable {
        /// What is wrong with the value.
        public enum Kind: Hashable, Sendable {
            /// The value has the wrong type or an unknown enum case; the default applies.
            case invalid
            /// The value was clamped or had unknown elements; the adjusted value applies.
            case adjusted
            /// The key is not in the catalog (written by a newer version); it is preserved.
            case unknownKey
            /// A `System` row or a key persisted elsewhere was found in the document.
            case misplaced
        }

        /// The affected key.
        public let key: String
        /// The kind of problem.
        public let kind: Kind

        /// An issue of `kind` for `key`.
        public init(key: String, kind: Kind) {
            self.key = key
            self.kind = kind
        }

        /// The English, technical log line of the issue (keys are catalog names, never user data).
        public var logMessage: String {
            switch kind {
            case .invalid: "Setting \(key) has an unusable value; the default applies"
            case .adjusted: "Setting \(key) was adjusted to a valid value"
            case .unknownKey: "Setting \(key) is not in the catalog (newer version?); it is preserved"
            case .misplaced: "Setting \(key) does not belong into settings.v1; it is ignored"
            }
        }
    }

    /// Checks every stored value against the catalog. The values themselves are not changed.
    /// ``logValidationIssues(category:)`` also writes them to the log.
    public func validationIssues() -> [Issue] {
        values.keys.sorted().compactMap { key in
            guard let descriptor = Self.descriptor(forKey: key), let value = values[key] else {
                return Issue(key: key, kind: .unknownKey)
            }
            if descriptor.isSystemBacked { return Issue(key: key, kind: .misplaced) }
            switch descriptor.validate(value) {
            case .valid: return nil
            case .adjusted: return Issue(key: key, kind: .adjusted)
            case .invalid: return Issue(key: key, kind: .invalid)
            }
        }
    }

    /// Checks every stored value against the catalog and logs each problem (§B.5.4): unusable
    /// and misplaced values as errors, adjusted values as notices, unknown keys as info (they are
    /// expected after a downgrade). Returns the issues, like ``validationIssues()``.
    @discardableResult
    public func logValidationIssues(category: Log.Category = .stores) -> [Issue] {
        let issues = validationIssues()
        let logger = Log.logger(category)
        for issue in issues {
            switch issue.kind {
            case .invalid, .misplaced: logger.error("\(issue.logMessage, privacy: .public)")
            case .adjusted: logger.notice("\(issue.logMessage, privacy: .public)")
            case .unknownKey: logger.info("\(issue.logMessage, privacy: .public)")
            }
        }
        return issues
    }

    /// The stored keys that are not in the catalog.
    public var unknownKeys: [String] {
        values.keys.filter { Self.descriptor(forKey: $0) == nil }.sorted()
    }

    // MARK: Restore Defaults (§B.5.6)

    /// The keys that Restore Defaults on `tab` would remove because their effective value differs
    /// from the default ("N settings will change"). Managed keys are excluded.
    public func keysChangedByRestoreDefaults(for tab: SettingsTab, managedKeys: Set<String> = []) -> [String] {
        let baseline = restoringDefaults(for: tab, managedKeys: managedKeys)
        return Self.descriptors(for: tab)
            .filter { $0.resetByRestoreDefaults && !managedKeys.contains($0.key) }
            .map(\.key)
            .filter { resolvedValue(forKey: $0) != baseline.resolvedValue(forKey: $0) }
    }

    /// Whether the tab's Restore Defaults button is enabled (some resettable key differs from its
    /// default).
    public func canRestoreDefaults(for tab: SettingsTab, managedKeys: Set<String> = []) -> Bool {
        !keysChangedByRestoreDefaults(for: tab, managedKeys: managedKeys).isEmpty
    }

    /// Removes the tab's resettable keys (never `System`, `†` or managed rows) and returns the
    /// removed key/value pairs, so the caller can undo the change once.
    @discardableResult
    public mutating func restoreDefaults(for tab: SettingsTab, managedKeys: Set<String> = []) -> [String: SettingValue] {
        var removed: [String: SettingValue] = [:]
        for descriptor in Self.descriptors(for: tab) where descriptor.resetByRestoreDefaults && !managedKeys.contains(descriptor.key) {
            if let value = values.removeValue(forKey: descriptor.key) { removed[descriptor.key] = value }
        }
        return removed
    }

    /// A copy with the tab's defaults restored.
    public func restoringDefaults(for tab: SettingsTab, managedKeys: Set<String> = []) -> AppSettings {
        var copy = self
        copy.restoreDefaults(for: tab, managedKeys: managedKeys)
        return copy
    }

    /// Writes back values removed by `restoreDefaults(for:)` (Edit ▸ Undo).
    public mutating func reapply(_ removed: [String: SettingValue]) {
        for (key, value) in removed { values[key] = value }
    }

    /// Removes every stored value, including UI state (Reset All Settings, §B.5.8). Unknown keys
    /// are removed too. Keys persisted outside `settings.v1` are cleared as well; their stores
    /// reset their own files.
    public mutating func resetAll() {
        values.removeAll()
        schemaVersion = Self.currentSchemaVersion
    }

    // MARK: Overrides (§B.5.5)

    /// The settings with `overrides` (managed values or launch arguments) applied on top. The
    /// overrides are validated; unusable ones are ignored. Nothing is persisted.
    public func applying(overrides: [String: SettingValue]) -> AppSettings {
        var copy = self
        for (key, value) in overrides {
            guard let descriptor = Self.descriptor(forKey: key), !descriptor.isSystemBacked,
                  let usable = descriptor.validate(value).usableValue else { continue }
            copy.values[key] = usable
        }
        return copy
    }

    /// The values of the keys that are persisted in the `settings.v1` document (keyboard binding
    /// rows and the command bar layout have their own stores, §B.5.1). Unknown keys are kept.
    public var settingsDocumentValues: [String: SettingValue] {
        values.filter { key, _ in Self.descriptor(forKey: key)?.isStoredInSettingsDocument ?? true }
    }

    /// The explicitly set values of the keys owned by another store.
    public func storedValues(for storage: SettingStorage) -> [String: SettingValue] {
        values.filter { key, _ in Self.descriptor(forKey: key)?.storage == storage }
    }

    /// The values that an export includes (§B.5.8): no `System` rows and no UI state.
    public var exportableValues: [String: SettingValue] {
        values.filter { key, _ in
            guard let descriptor = Self.descriptor(forKey: key) else { return false }
            return !descriptor.isUIState && !descriptor.isSystemBacked
        }
    }
}

// MARK: - Codable document

extension AppSettings: Codable {
    private enum CodingKeys: String, CodingKey { case schemaVersion, values }

    /// Decodes the document tolerantly: a missing `values` map means "all defaults"; values are
    /// validated lazily on read.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        values = try container.decodeIfPresent([String: SettingValue].self, forKey: .values) ?? [:]
    }

    /// Encodes only the values that belong into `settings.v1` (plus unknown keys, which every
    /// write re-emits).
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(settingsDocumentValues, forKey: .values)
    }

    /// The JSON document (`settings.v1`), with sorted keys for stable output.
    public func encodedDocument() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// Decodes a stored document. Returns `nil` when the data is not a settings document
    /// (the store then moves it to `Backups/settings-corrupt-<date>.json`, §B.5.4).
    public static func decodeDocument(_ data: Data) -> AppSettings? {
        guard let object = try? JSONSerialization.jsonObject(with: data), object is [String: Any] else {
            Log.stores.error("The settings document is not a JSON object (\(data.count, privacy: .public) bytes)")
            return nil
        }
        do {
            return try JSONDecoder().decode(AppSettings.self, from: data)
        } catch {
            Log.stores.error("The settings document cannot be decoded: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return nil
        }
    }
}
