import CoreFoundation
import Foundation

/// A preference domain of the user's defaults system (`CFPreferences`).
///
/// MacExplorer reads a few system preferences (text size, symbolic hot keys, UI sound effects,
/// Dock tiles) and writes exactly two things, and only after an explicit user action: the
/// global `NSFileViewer` key (DEV-193) and the Dock's persistent tiles (`tools.addToDock`, D-54).
public struct PreferenceDomain: Sendable, Hashable, CustomStringConvertible {
    /// The application identifier; `nil` = `kCFPreferencesAnyApplication` (the global domain).
    public var applicationID: String?
    /// Whether the value is looked up for any host (`kCFPreferencesAnyHost`) or the current host.
    public var isAnyHost: Bool

    public init(applicationID: String?, isAnyHost: Bool = true) {
        self.applicationID = applicationID
        self.isAnyHost = isAnyHost
    }

    /// The global domain of the current user, any host (`defaults write -g …`), where
    /// `NSFileViewer` lives.
    public static let global = PreferenceDomain(applicationID: nil)
    /// `com.apple.universalaccess` (text size, pointer size, Slow Keys; A11Y-G080).
    public static let universalAccess = PreferenceDomain(applicationID: "com.apple.universalaccess")
    /// `com.apple.symbolichotkeys` (MENUS-G15).
    public static let symbolicHotKeys = PreferenceDomain(applicationID: "com.apple.symbolichotkeys")
    /// `com.apple.systemsound` (UI sound effects switch, NAV-G030).
    public static let systemSound = PreferenceDomain(applicationID: "com.apple.systemsound")
    /// `com.apple.dock` (persistent tiles, D-54).
    public static let dock = PreferenceDomain(applicationID: "com.apple.dock")

    public var description: String { applicationID ?? "global" }
}

/// Reads and writes the user's preferences. Production code uses ``CFPreferencesStore``; tests
/// inject an in-memory store so that no real system preference is read or changed.
///
/// Values are property-list objects (`String`, `NSNumber`, `Data`, `Date`, arrays and
/// dictionaries of them).
public protocol SystemPreferencesStore: Sendable {
    /// The value of `key` in `domain`, `nil` when it is not set.
    func value(forKey key: String, in domain: PreferenceDomain) -> Any?
    /// Sets (`value` non-nil) or removes (`nil`) `key` in `domain` for the current user.
    func setValue(_ value: Any?, forKey key: String, in domain: PreferenceDomain)
    /// Writes pending changes of `domain` to disk; `false` when that failed.
    @discardableResult
    func synchronize(_ domain: PreferenceDomain) -> Bool
}

/// The production preference store on top of `CFPreferences` (current user).
public struct CFPreferencesStore: SystemPreferencesStore {
    public init() {}

    public func value(forKey key: String, in domain: PreferenceDomain) -> Any? {
        if let applicationID = domain.applicationID, domain.isAnyHost {
            // The app search list: current host, any host and the global domain, like `defaults read`.
            return CFPreferencesCopyAppValue(key as CFString, applicationID as CFString)
        }
        return CFPreferencesCopyValue(key as CFString, application(domain), kCFPreferencesCurrentUser, host(domain))
    }

    public func setValue(_ value: Any?, forKey key: String, in domain: PreferenceDomain) {
        CFPreferencesSetValue(key as CFString, value.map { $0 as CFPropertyList }, application(domain), kCFPreferencesCurrentUser, host(domain)) // lint:allow the one sanctioned writer (NSFileViewer, Dock tiles), never com.apple.finder
    }

    @discardableResult
    public func synchronize(_ domain: PreferenceDomain) -> Bool {
        CFPreferencesSynchronize(application(domain), kCFPreferencesCurrentUser, host(domain))
    }

    private func application(_ domain: PreferenceDomain) -> CFString {
        domain.applicationID.map { $0 as CFString } ?? kCFPreferencesAnyApplication
    }

    private func host(_ domain: PreferenceDomain) -> CFString {
        domain.isAnyHost ? kCFPreferencesAnyHost : kCFPreferencesCurrentHost
    }
}

/// Defensive conversions of property-list values read from undocumented preferences: a value of
/// an unexpected type yields `nil`, never a crash (A11Y-G080).
enum PreferenceValue {
    static func bool(_ value: Any?) -> Bool? {
        switch value {
        case let number as NSNumber: return number.boolValue
        case let string as String:
            switch string.lowercased() {
            case "1", "true", "yes": return true
            case "0", "false", "no": return false
            default: return nil
            }
        default: return nil
        }
    }

    static func double(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber:
            let result = number.doubleValue
            return result.isFinite ? result : nil
        case let string as String:
            guard let result = Double(string.trimmingCharacters(in: .whitespaces)), result.isFinite else { return nil }
            return result
        default: return nil
        }
    }

    static func int(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber:
            let double = number.doubleValue
            guard double.isFinite, double >= Double(Int.min), double <= Double(Int.max) else { return nil }
            return number.intValue
        case let string as String: return Int(string.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    static func string(_ value: Any?) -> String? {
        value as? String
    }

    static func dictionary(_ value: Any?) -> [String: Any]? {
        value as? [String: Any]
    }

    static func array(_ value: Any?) -> [Any]? {
        value as? [Any]
    }
}
