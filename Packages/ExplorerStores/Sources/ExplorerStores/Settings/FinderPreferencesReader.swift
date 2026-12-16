import ExplorerCore
import Foundation

/// Reads the Finder preferences MacExplorer offers or mirrors, read-only (SEARCH-G006, MAC-G040,
/// VIEW-212, MAC-G022, PANE-042). MacExplorer never writes the `com.apple.finder` domain.
public struct FinderPreferencesReader: Sendable {
    /// Finder's preference domain.
    public static let finderDomain = "com.apple.finder"

    /// Finder's default search scope (`FXDefaultSearchScope`, SEARCH-G006).
    public enum SearchScope: String, Hashable, Sendable, CaseIterable {
        /// `SCev` or unset: Search This Mac.
        case thisMac
        /// `SCcf`: Search the Current Folder.
        case currentFolder
        /// `SCsp`: Use the Previous Search Scope.
        case previous

        /// The matching `search.defaultScope` value.
        public var settingValue: AppSettings.SearchDefaultScope {
            switch self {
            case .thisMac: .thisMac
            case .currentFolder: .currentFolder
            case .previous: .previous
            }
        }
    }

    /// One entry of Finder's Go ▸ Recent Folders (`FXRecentFolders`).
    public struct RecentFolder: Hashable, Sendable {
        /// The display name Finder stored.
        public var name: String
        /// The bookmark data (`file-bookmark`), if present.
        public var bookmark: Data?
    }

    private let domains: any PreferenceDomainReading

    /// A reader over `domains` (production: ``SystemPreferenceDomains``).
    public init(domains: any PreferenceDomainReading = SystemPreferenceDomains()) {
        self.domains = domains
    }

    private func finder(_ key: String) -> Any? { domains.value(forKey: key, inDomain: Self.finderDomain) }

    private static func bool(_ value: Any?) -> Bool? {
        switch value {
        case let number as NSNumber: return number.boolValue
        case let string as String:
            switch string.lowercased() {
            case "1", "yes", "true": return true
            case "0", "no", "false": return false
            default: return nil
            }
        default: return nil
        }
    }

    // MARK: Search scope (SEARCH-G006)

    /// The raw `FXDefaultSearchScope` code (`SCev`, `SCcf`, `SCsp`), `nil` when unset.
    public var defaultSearchScopeCode: String? { finder("FXDefaultSearchScope") as? String }

    /// Finder's default search scope: unset and `SCev` mean This Mac; unknown codes give `nil`
    /// (no offer).
    public var defaultSearchScope: SearchScope? {
        switch defaultSearchScopeCode {
        case nil, "SCev": .thisMac
        case "SCcf": .currentFolder
        case "SCsp": .previous
        default: nil
        }
    }

    /// Whether Settings ▸ Search [Use Finder’s Setting] is enabled: Finder's scope is known,
    /// differs from MacExplorer's `search.defaultScope` and the key is not managed by a
    /// configuration profile (SEARCH-G006).
    public func canAdoptSearchScope(current: AppSettings.SearchDefaultScope, isManaged: Bool) -> Bool {
        guard !isManaged, let finder = defaultSearchScope else { return false }
        return finder.settingValue != current
    }

    // MARK: iCloud Drive warning (MAC-G040)

    /// `FXEnableRemoveFromICloudDriveWarning` (unset = true).
    public var warnsBeforeRemovingFromICloudDrive: Bool {
        Self.bool(finder("FXEnableRemoveFromICloudDriveWarning")) ?? true
    }

    // MARK: Visibility (VIEW-212)

    /// Finder's `AppleShowAllFiles` (unset = false).
    public var showsAllFiles: Bool {
        Self.bool(finder("AppleShowAllFiles")) ?? false
    }

    /// `AppleShowAllExtensions` of the global domain (Finder's "Show all filename extensions";
    /// Finder's own domain is consulted when the global key is unset).
    public var showsAllFilenameExtensions: Bool {
        Self.bool(domains.value(forKey: "AppleShowAllExtensions", inDomain: nil)) ?? Self.bool(finder("AppleShowAllExtensions")) ?? false
    }

    // MARK: Tags (MAC-G022)

    /// Finder's favourite tags in order (`FavoriteTagNames`); empty placeholder elements (Finder
    /// stores an empty first element) are skipped.
    public var favoriteTagNames: [String] {
        guard let names = finder("FavoriteTagNames") as? [Any] else { return [] }
        return names.compactMap { $0 as? String }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    // MARK: Recent folders (PANE-042 seeding)

    /// Finder's recent folders (`FXRecentFolders`), newest first.
    public var recentFolders: [RecentFolder] {
        guard let entries = finder("FXRecentFolders") as? [Any] else { return [] }
        return entries.compactMap { entry in
            guard let dictionary = entry as? [String: Any] else { return nil }
            let bookmark = dictionary["file-bookmark"] as? Data
            let name = dictionary["name"] as? String ?? ""
            guard bookmark != nil || !name.isEmpty else { return nil }
            return RecentFolder(name: name, bookmark: bookmark)
        }
    }
}
