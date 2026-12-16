import ExplorerCore
import Foundation

/// Read-only access to other apps' preference domains (`com.apple.finder`, the global domain).
///
/// MacExplorer reads Finder's preferences for seeding and mirroring (MAC-G040, VIEW-212,
/// SEARCH-G006, MAC-G022, PANE-042) and **never writes** them; this protocol has no write
/// method on purpose. Tests inject ``StaticPreferenceDomains``.
public protocol PreferenceDomainReading: Sendable {
    /// The property-list value of `key` in `domain` (for example `com.apple.finder`), or in the
    /// global domain (`NSGlobalDomain`) when `domain` is `nil`.
    func value(forKey key: String, inDomain domain: String?) -> Any?
}

/// Reads preference domains through `CFPreferencesCopyAppValue` (production).
public struct SystemPreferenceDomains: PreferenceDomainReading {
    public init() {}

    public func value(forKey key: String, inDomain domain: String?) -> Any? {
        let application: CFString = domain.map { $0 as CFString } ?? kCFPreferencesAnyApplication
        return CFPreferencesCopyAppValue(key as CFString, application)
    }
}

/// Fixed preference values (tests, previews). Values are given as ``SettingValue`` and returned
/// as property-list objects (`NSNumber`, `String`, `Array`, `Dictionary`); strings prefixed with
/// `base64:` are returned as `Data`.
public struct StaticPreferenceDomains: PreferenceDomainReading {
    /// The domain name used for the global domain.
    public static let globalDomain = "NSGlobalDomain"

    private let domains: [String: [String: SettingValue]]

    /// Values keyed by domain (`com.apple.finder`, ``globalDomain``) and key.
    public init(_ domains: [String: [String: SettingValue]]) {
        self.domains = domains
    }

    public func value(forKey key: String, inDomain domain: String?) -> Any? {
        guard let value = domains[domain ?? Self.globalDomain]?[key] else { return nil }
        return Self.propertyList(value)
    }

    static func propertyList(_ value: SettingValue) -> Any? {
        switch value {
        case .null: return nil
        case .bool(let bool): return NSNumber(value: bool)
        case .int(let int): return NSNumber(value: int)
        case .double(let double): return NSNumber(value: double)
        case .string(let string):
            if string.hasPrefix("base64:"), let data = Data(base64Encoded: String(string.dropFirst("base64:".count))) { return data }
            return string
        case .array(let array): return array.compactMap(propertyList)
        case .object(let object): return object.compactMapValues(propertyList)
        }
    }
}

/// Configuration-profile values of the app's own domain (Appendix B §B.5.5): a key is managed
/// when an administrator forces it; the forced value overrides the stored one.
public protocol ManagedPreferencesReading: Sendable {
    /// The forced value of `key`, or `nil` when the key is not managed.
    func forcedValue(forKey key: String) -> Any?
}

/// Managed values from `UserDefaults.objectIsForced(forKey:)` (production: `UserDefaults.standard`).
public struct UserDefaultsManagedPreferences: ManagedPreferencesReading {
    private let suiteName: String?

    /// Managed values of the standard defaults (`suiteName == nil`) or of a named suite.
    public init(suiteName: String? = nil) {
        self.suiteName = suiteName
    }

    public func forcedValue(forKey key: String) -> Any? {
        let defaults = suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        guard defaults.objectIsForced(forKey: key) else { return nil }
        return defaults.object(forKey: key)
    }
}

/// Fixed managed values (tests).
public struct StaticManagedPreferences: ManagedPreferencesReading {
    private let values: [String: SettingValue]

    public init(_ values: [String: SettingValue] = [:]) {
        self.values = values
    }

    public func forcedValue(forKey key: String) -> Any? {
        values[key].flatMap(StaticPreferenceDomains.propertyList)
    }
}
