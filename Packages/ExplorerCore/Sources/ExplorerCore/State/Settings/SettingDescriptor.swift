import Foundation

/// The tabs of the Settings window, in toolbar order (Appendix B §B.1.3, D-06). The first segment
/// of every setting key names its tab; `ui.*` keys belong to no tab (UI state, §B.3).
public enum SettingsTab: String, SettingEnum, Sendable {
    /// General.
    case general
    /// View.
    case view
    /// Search.
    case search
    /// Privacy.
    case privacy
    /// Navigation.
    case navigation
    /// Files.
    case files
    /// Keyboard.
    case keyboard
    /// Accessibility.
    case accessibility
    /// Integrations.
    case integrations
    /// Advanced (includes the default file manager section, D-06).
    case advanced

    /// The localized tab title ("General" / „Allgemein“).
    public var title: String { locDynamic(titleKey) }

    /// The String Catalog key of the title.
    public var titleKey: String {
        switch self {
        case .general: locKey("settings.tab.general.title")
        case .view: locKey("settings.tab.view.title")
        case .search: locKey("settings.tab.search.title")
        case .privacy: locKey("settings.tab.privacy.title")
        case .navigation: locKey("settings.tab.navigation.title")
        case .files: locKey("settings.tab.files.title")
        case .keyboard: locKey("settings.tab.keyboard.title")
        case .accessibility: locKey("settings.tab.accessibility.title")
        case .integrations: locKey("settings.tab.integrations.title")
        case .advanced: locKey("settings.tab.advanced.title")
        }
    }

    /// The SF Symbol of the toolbar tab (§B.1.3).
    public var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .view: "eye"
        case .search: "magnifyingglass"
        case .privacy: "hand.raised"
        case .navigation: "sidebar.left"
        case .files: "doc.on.doc"
        case .keyboard: "keyboard"
        case .accessibility: "accessibility"
        case .integrations: "puzzlepiece.extension"
        case .advanced: "gearshape.2"
        }
    }

    /// The tab that owns `key` (its first segment), or `nil` for UI state and unknown prefixes.
    public init?(key: String) {
        guard let prefix = key.split(separator: ".", maxSplits: 1).first else { return nil }
        self.init(rawValue: String(prefix))
    }
}

/// Where a setting is persisted (Appendix B §B.5.1).
public enum SettingStorage: String, Hashable, Sendable {
    /// The `settings.v1` document in `UserDefaults` (every ordinary key and all `ui.*` state).
    case settingsDocument
    /// `KeyBindings.json`, owned by `KeyBindingsStore` (the keyboard binding rows, §B.2.7).
    case keyBindings
    /// The file of `CommandBarLayoutStore` (`ui.commandBar.items`).
    case commandBarLayout
    /// Read from and written to macOS; never stored (`System` rows, §B.0.2).
    case system
}

/// The unit shown next to a numeric setting.
public enum SettingUnit: String, Hashable, Sendable {
    /// MB.
    case megabytes
    /// GB.
    case gigabytes
    /// pt.
    case points
    /// Seconds.
    case seconds
    /// Items.
    case items
    /// Folders.
    case folders
    /// A factor (1.0 = 100 %).
    case factor
}

/// What a string setting contains (drives validation).
public enum SettingStringKind: String, Hashable, Sendable {
    /// Free text.
    case text
    /// A sound identifier (`general.sounds.navigationClickSound`).
    case soundIdentifier
    /// A URL template containing `%@` for the search terms (`search.webSearchURL`).
    case urlTemplate
    /// An application bundle identifier.
    case bundleIdentifier
    /// A `CommandID` raw value.
    case commandID
    /// A volume UUID string.
    case volumeUUID
    /// A Uniform Type Identifier.
    case typeIdentifier
    /// A drive letter (`A`–`Z`).
    case driveLetter
    /// A `PropertyKey` raw value of the property catalog.
    case propertyKey
}

/// The keys a dictionary setting accepts.
public enum SettingKeyDomain: Hashable, Sendable {
    /// Any string of the given kind.
    case strings(SettingStringKind)
    /// A closed set of keys (for example the layout families of `view.textSizePerLayout`).
    case enumeration([String])
}

/// Structured settings whose shape is a Codable record.
public enum SettingRecordKind: String, Hashable, Sendable {
    /// `AppSettings.HomeSection` (`navigation.home.sections`).
    case homeSection
    /// `AppSettings.CreateArchiveOptions` (`ui.createArchive.lastOptions`).
    case createArchiveOptions
    /// A Batch Rename rule (`ui.batchRename.lastRules`). The rule type belongs to `RenamePlan`;
    /// the settings model keeps it as an opaque JSON object.
    case renameRule
    /// `AppSettings.GlobalShortcut`.
    case globalShortcut
    /// `StoredBookmark`.
    case bookmark
}

/// The type of a setting value (Appendix B §B.0.2).
public indirect enum SettingValueType: Hashable, Sendable {
    /// A Boolean.
    case bool
    /// A `String`-backed enum; the stored value is the case name.
    case enumeration([String])
    /// An integer clamped to the range.
    case integer(ClosedRange<Int>)
    /// A floating-point number clamped to the range.
    case number(ClosedRange<Double>)
    /// A string of the given kind.
    case string(SettingStringKind)
    /// The wrapped type or `null`.
    case optional(SettingValueType)
    /// An ordered list.
    case list(SettingValueType)
    /// A JSON object.
    case dictionary(keys: SettingKeyDomain, values: SettingValueType)
    /// A structured record.
    case record(SettingRecordKind)
    /// A `System` row: live macOS state, never stored.
    case system
}

/// The outcome of validating a stored value against its descriptor (Appendix B §B.5.4).
public enum SettingValidation: Hashable, Sendable {
    /// The value is valid; the payload is its normalized form.
    case valid(SettingValue)
    /// The value was adjusted (clamped into range, unknown list elements dropped); the payload is
    /// the value to use for this session. The stored value is left untouched.
    case adjusted(SettingValue)
    /// The value cannot be used (wrong type, unknown enum case); the default applies.
    case invalid

    /// The value to use, if any.
    public var usableValue: SettingValue? {
        switch self {
        case .valid(let value), .adjusted(let value): value
        case .invalid: nil
        }
    }
}

/// One row of the settings catalog (Appendix B §B.5.2): the key, its type, default, validator,
/// owning tab, Restore Defaults behaviour and feature IDs. The Settings window builds its forms
/// from these descriptors, so the table, the store and the UI cannot drift.
public struct SettingDescriptor: Hashable, Sendable, Identifiable {
    /// The dotted storage key (`view.showHiddenItems`). Never renamed without a migration.
    public let key: String
    /// The value type.
    public let valueType: SettingValueType
    /// The built-in default (JSON form). `null` for `System` rows and optionals without a value.
    public let defaultValue: SettingValue
    /// Preset-dependent defaults of the keyboard binding rows (§B.2.7), keyed by the raw value of
    /// `keyboard.preset`. The Windows preset uses `defaultValue`.
    public let presetDefaults: [String: SettingValue]
    /// Whether per-tab Restore Defaults resets the key (`false` for `†` rows and `System` rows).
    public let resetByRestoreDefaults: Bool
    /// Where the value lives.
    public let storage: SettingStorage
    /// For dictionaries over a closed key set: missing keys fall back to the default's members.
    public let mergesWithDefault: Bool
    /// The unit of numeric values.
    public let unit: SettingUnit?
    /// The research feature IDs that define the behaviour.
    public let featureIDs: [String]

    /// A descriptor; the settings catalog builds one per row of Appendix B.
    public init(
        key: String,
        valueType: SettingValueType,
        defaultValue: SettingValue,
        presetDefaults: [String: SettingValue] = [:],
        resetByRestoreDefaults: Bool = true,
        storage: SettingStorage = .settingsDocument,
        mergesWithDefault: Bool = false,
        unit: SettingUnit? = nil,
        featureIDs: [String]
    ) {
        self.key = key
        self.valueType = valueType
        self.defaultValue = defaultValue
        self.presetDefaults = presetDefaults
        self.resetByRestoreDefaults = resetByRestoreDefaults && valueType != .system
        self.storage = valueType == .system ? .system : storage
        self.mergesWithDefault = mergesWithDefault
        self.unit = unit
        self.featureIDs = featureIDs
    }

    public var id: String { key }

    /// The Settings tab that owns the key, or `nil` for UI state (`ui.*`).
    public var tab: SettingsTab? { SettingsTab(key: key) }

    /// Whether the key is UI state (§B.3.1), which Restore Defaults never touches.
    public var isUIState: Bool { key.hasPrefix("ui.") }

    /// Whether the row is live macOS state that is never stored (§B.0.2 `System`).
    public var isSystemBacked: Bool { valueType == .system }

    /// Whether the value is written to the `settings.v1` document.
    public var isStoredInSettingsDocument: Bool { storage == .settingsDocument }

    /// The default under the given keyboard preset (raw value of `keyboard.preset`).
    public func defaultValue(forPreset preset: String) -> SettingValue {
        presetDefaults[preset] ?? defaultValue
    }

    /// Validates and normalizes a stored value (Appendix B §B.5.4).
    public func validate(_ value: SettingValue) -> SettingValidation {
        let result = Self.validate(value, as: valueType)
        guard mergesWithDefault, case .object(let defaults) = defaultValue, let usable = result.usableValue,
              case .object(let members) = usable else { return result }
        let merged = defaults.merging(members) { _, stored in stored }
        switch result {
        case .valid: return .valid(.object(merged))
        case .adjusted: return .adjusted(.object(merged))
        case .invalid: return .invalid
        }
    }

    /// The effective value for a stored value: its validated form, or the default.
    public func resolve(_ stored: SettingValue?, preset: String = "windows") -> SettingValue {
        let fallback = defaultValue(forPreset: preset)
        guard let stored else { return fallback }
        return validate(stored).usableValue ?? fallback
    }

    // MARK: Validation by type

    static func validate(_ value: SettingValue, as type: SettingValueType) -> SettingValidation {
        switch type {
        case .system:
            return .invalid
        case .bool:
            return value.boolValue != nil ? .valid(value) : .invalid
        case .enumeration(let cases):
            guard let raw = value.stringValue, cases.contains(raw) else { return .invalid }
            return .valid(value)
        case .integer(let range):
            guard let number = value.intValue else { return .invalid }
            let clamped = min(max(number, range.lowerBound), range.upperBound)
            return clamped == number ? .valid(.int(number)) : .adjusted(.int(clamped))
        case .number(let range):
            guard let number = value.doubleValue else { return .invalid }
            let clamped = min(max(number, range.lowerBound), range.upperBound)
            return clamped == number ? .valid(.double(number)) : .adjusted(.double(clamped))
        case .string(let kind):
            guard let string = value.stringValue, Self.isValid(string, kind: kind) else { return .invalid }
            return .valid(value)
        case .optional(let wrapped):
            if value.isNull { return .valid(.null) }
            return validate(value, as: wrapped)
        case .list(let element):
            guard let elements = value.arrayValue else { return .invalid }
            var normalized: [SettingValue] = []
            var adjusted = false
            for item in elements {
                switch validate(item, as: element) {
                case .valid(let valid): normalized.append(valid)
                case .adjusted(let valid): normalized.append(valid); adjusted = true
                case .invalid: adjusted = true
                }
            }
            return adjusted ? .adjusted(.array(normalized)) : .valid(.array(normalized))
        case .dictionary(let keys, let values):
            guard let members = value.objectValue else { return .invalid }
            var normalized: [String: SettingValue] = [:]
            var adjusted = false
            for (key, member) in members {
                guard Self.isValid(key: key, domain: keys) else { adjusted = true; continue }
                switch validate(member, as: values) {
                case .valid(let valid): normalized[key] = valid
                case .adjusted(let valid): normalized[key] = valid; adjusted = true
                case .invalid: adjusted = true
                }
            }
            return adjusted ? .adjusted(.object(normalized)) : .valid(.object(normalized))
        case .record(let kind):
            return Self.validateRecord(value, kind: kind)
        }
    }

    private static func validateRecord(_ value: SettingValue, kind: SettingRecordKind) -> SettingValidation {
        switch kind {
        case .renameRule:
            return value.objectValue != nil ? .valid(value) : .invalid
        case .homeSection:
            guard let section = AppSettings.HomeSection(settingValue: value) else { return .invalid }
            return .valid(section.settingValue)
        case .createArchiveOptions:
            guard let options = AppSettings.CreateArchiveOptions(settingValue: value) else { return .invalid }
            let normalized = options.normalized()
            return normalized == options ? .valid(normalized.settingValue) : .adjusted(normalized.settingValue)
        case .globalShortcut:
            guard let shortcut = AppSettings.GlobalShortcut(settingValue: value), shortcut.isValidGlobalShortcut else {
                return .invalid
            }
            return .valid(shortcut.settingValue)
        case .bookmark:
            guard let bookmark = StoredBookmark(settingValue: value), !bookmark.path.isEmpty else { return .invalid }
            return .valid(bookmark.settingValue)
        }
    }

    private static func isValid(key: String, domain: SettingKeyDomain) -> Bool {
        switch domain {
        case .strings(let kind): isValid(key, kind: kind)
        case .enumeration(let keys): keys.contains(key)
        }
    }

    static func isValid(_ string: String, kind: SettingStringKind) -> Bool {
        switch kind {
        case .text:
            return true
        case .soundIdentifier, .commandID, .typeIdentifier:
            return !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .bundleIdentifier:
            return !string.isEmpty && string.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
        case .volumeUUID:
            return UUID(uuidString: string) != nil || string == AppSettings.startupVolumeToken
        case .propertyKey:
            return PropertyCatalog.contains(PropertyKey(rawValue: string))
        case .driveLetter:
            return string.count == 1 && string.unicodeScalars.allSatisfy { ("A"..."Z").contains($0) }
        case .urlTemplate:
            guard string.contains("%@"),
                  let url = URL(string: string.replacingOccurrences(of: "%@", with: "x")),
                  let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
                  url.host() != nil else { return false }
            return true
        }
    }
}
