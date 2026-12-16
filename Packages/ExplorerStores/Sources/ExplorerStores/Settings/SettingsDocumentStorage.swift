import ExplorerCore
import Foundation
import Synchronization

/// Where `SettingsStore` keeps the `settings.v1` document (Appendix B §B.5.1).
///
/// Production uses ``UserDefaultsSettingsStorage`` on `UserDefaults.standard`; tests use a
/// private suite or ``InMemorySettingsStorage``, so no test touches the user's real settings.
public protocol SettingsDocumentStorage: Sendable {
    /// The stored document bytes of `key` (a `Data` value, or a JSON string written by hand with
    /// `defaults write`), `nil` when nothing is stored.
    func documentData(forKey key: String) -> Data?
    /// Stores the document bytes.
    func setDocumentData(_ data: Data, forKey key: String)
    /// Removes the document.
    func removeDocument(forKey key: String)
}

/// The `settings.v1` document in a `UserDefaults` suite.
///
/// `UserDefaults` is documented as thread-safe; this wrapper only forwards calls, which is why it
/// can be shared between threads although `UserDefaults` itself is not marked `Sendable`.
public final class UserDefaultsSettingsStorage: SettingsDocumentStorage, @unchecked Sendable {
    private let defaults: UserDefaults
    /// The suite name (`nil` = `UserDefaults.standard`).
    public let suiteName: String?

    /// The standard defaults (`suiteName == nil`) or a named suite (tests use a private suite).
    public init(suiteName: String? = nil) {
        self.suiteName = suiteName
        defaults = suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    public func documentData(forKey key: String) -> Data? {
        switch defaults.object(forKey: key) {
        case let data as Data: return data
        case let text as String: return Data(text.utf8)
        case nil: return nil
        case let other?:
            // A value of another type (for example a dictionary written by hand) is handed over as
            // JSON when possible so that the store can decide whether it is a settings document.
            if JSONSerialization.isValidJSONObject(other), let data = try? JSONSerialization.data(withJSONObject: other) { return data }
            return Data("\(other)".utf8)
        }
    }

    public func setDocumentData(_ data: Data, forKey key: String) {
        defaults.set(data, forKey: key)
    }

    public func removeDocument(forKey key: String) {
        defaults.removeObject(forKey: key)
    }

    /// Removes the whole suite (tests clean up their private suite with it). Does nothing for the
    /// standard defaults.
    public func removeSuite() {
        guard let suiteName else { return }
        defaults.removePersistentDomain(forName: suiteName)
    }
}

/// A settings document kept in memory (tests, previews).
public final class InMemorySettingsStorage: SettingsDocumentStorage {
    private let documents = Mutex<[String: Data]>([:])
    private let writes = Mutex(0)

    /// An empty storage, or one that already holds `documents`.
    public init(_ documents: [String: Data] = [:]) {
        self.documents.withLock { $0 = documents }
    }

    public func documentData(forKey key: String) -> Data? {
        documents.withLock { $0[key] }
    }

    public func setDocumentData(_ data: Data, forKey key: String) {
        documents.withLock { $0[key] = data }
        writes.withLock { $0 += 1 }
    }

    public func removeDocument(forKey key: String) {
        _ = documents.withLock { $0.removeValue(forKey: key) }
    }

    /// The number of writes (tests of the coalescing).
    public var writeCount: Int { writes.withLock { $0 } }
}

/// The `-<dotted key> <value>` launch arguments (Appendix B §B.5.5, argument domain): they
/// override a key for that launch only and are never persisted.
public enum LaunchArgumentOverrides {
    /// The overrides in `arguments` (`ProcessInfo.processInfo.arguments`): every `-key value` pair
    /// whose key is a catalog key, converted with the key's descriptor (`YES`/`NO`, numbers and
    /// JSON text are accepted). Unknown keys, `System` rows and unusable values are ignored.
    public static func parse(_ arguments: [String]) -> [String: SettingValue] {
        var result: [String: SettingValue] = [:]
        var index = arguments.startIndex
        while index < arguments.endIndex {
            let argument = arguments[index]
            let next = arguments.index(after: index)
            guard argument.hasPrefix("-"), !argument.hasPrefix("--"), argument.count > 1 else {
                index = next
                continue
            }
            let key = String(argument.dropFirst())
            guard let descriptor = AppSettings.descriptor(forKey: key), next < arguments.endIndex else {
                index = next
                continue
            }
            if let value = descriptor.value(fromPropertyList: arguments[next]) {
                result[key] = value
            } else {
                Log.stores.error("Ignoring launch argument -\(key, privacy: .public): the value cannot be used")
            }
            index = arguments.index(after: next)
        }
        return result
    }

    /// Whether `--reset-settings` was passed (MAC-G074: reset the default selection without UI).
    public static func requestsSettingsReset(_ arguments: [String]) -> Bool {
        arguments.contains("--reset-settings")
    }
}
