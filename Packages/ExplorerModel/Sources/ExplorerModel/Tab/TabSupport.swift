import ExplorerCore
import ExplorerStores
import Foundation

/// Who started a navigation; decides the navigation click (NAV-G030), recent-folder recording
/// (NAV-141, D-36) and announcements.
public nonisolated enum NavigationOrigin: Hashable, Sendable {
    /// The user navigated (click, keyboard, menu, address bar).
    case user
    /// A restored session or a reopened tab.
    case restoration
    /// An external request (Dock, Terminal `open`, Services, Apple Events, TAB-034).
    case external
    /// A spring-loaded hop during a drag (NAV-G010).
    case springHop
    /// The app itself (a deleted folder's fallback, an unmounted volume).
    case programmatic

    /// The store's origin.
    public var visitOrigin: RecentItemsStore.VisitOrigin {
        switch self {
        case .user: .user
        case .restoration: .restoration
        case .external: .external
        case .springHop: .springHop
        case .programmatic: .programmatic
        }
    }
}

/// The outcome of a navigation.
public nonisolated enum NavigationOutcome: Hashable, Sendable {
    /// The location is shown.
    case committed
    /// The location was already shown; it was refreshed.
    case refreshed
    /// The location failed and the tab stayed where it was (NAV-150, NAV-151).
    case rolledBack(LocationFailure)
    /// The location is shown with a placeholder (privacy, access denied, unavailable in a new tab).
    case failed(LocationFailure)
    /// A later navigation replaced this one.
    case superseded
    /// Nothing happened (no history in that direction, no parent).
    case ignored
}

/// A non-blocking banner under the address bar: informational banners (NAV-084, NAV-152) close
/// after 5 s; banners with actions (the TAB-072 crash recovery offer) stay until the user
/// chooses an action or closes them (A11Y-G065: no time limit for anything that needs a choice).
public nonisolated struct NavigationBanner: Hashable, Sendable, Identifiable {
    /// A button of the banner.
    public struct Action: Hashable, Sendable, Identifiable {
        /// The identity passed to ``TabModel/performBannerAction(_:)``.
        public var id: String
        /// The localized title ("Reopen Windows").
        public var title: String
        /// Whether it is the default button (↩).
        public var isDefault: Bool

        /// An action.
        public init(id: String, title: String, isDefault: Bool = false) {
            self.id = id
            self.title = title
            self.isDefault = isDefault
        }
    }

    /// The identity.
    public var id = UUID()
    /// The text ("“A” no longer exists.", "“X” was deleted.").
    public var text: String
    /// The buttons in reading order (empty for informational banners).
    public var actions: [Action]
    /// Whether the banner stays until it is answered or dismissed (every banner with actions).
    public var isPersistent: Bool

    /// An informational banner (closes after ``TabModel/bannerDuration``).
    public init(text: String) {
        self.text = text
        actions = []
        isPersistent = false
    }

    /// A banner with buttons; it stays until an action is chosen or it is dismissed.
    public init(text: String, actions: [Action]) {
        self.text = text
        self.actions = actions
        isPersistent = true
    }
}

/// What the content area shows instead of items.
public nonisolated enum TabPlaceholder: Hashable, Sendable {
    /// Privacy protection (NAV-151): "MacExplorer needs permission to show this folder." with
    /// [Open Privacy Settings].
    case privacyDenied(message: String, buttonTitle: String)
    /// POSIX denial of the folder itself (NAV-G023 placeholder of BrowserUI).
    case accessDenied(message: String)
    /// "Location is not available" as an empty state (NAV-150; a new tab opened at a missing
    /// location or a network location that stopped responding): the same texts, Try Again and
    /// optionally Reconnect.
    case unavailable(title: String, message: String, offersReconnect: Bool)
    /// A restored tab on a volume that is not mounted (TAB-070): "Not connected" with [Connect].
    case notConnected(title: String, buttonTitle: String, volumeName: String?)
    /// Search results were cleared under memory pressure (VIEWS-G281) with [Search Again].
    case searchResultsCleared(message: String, buttonTitle: String)
    /// Another failure.
    case failed(message: String)

    /// Whether the placeholder reports a failed load (Refresh loads the location again; a
    /// successful load of the shared model removes it).
    public var isFailure: Bool {
        switch self {
        case .privacyDenied, .accessDenied, .unavailable, .failed: true
        case .notConnected, .searchResultsCleared: false
        }
    }
}

/// The localized texts of the navigation states. The keys live in ExplorerModel's catalog
/// because the sheet (DialogsUI) and the empty state (BrowserUI) both show them (NAV-150).
public nonisolated enum NavigationTexts {
    /// "Location is not available" / „Speicherort nicht verfügbar“.
    public static var unavailableTitle: String { loc("location.unavailable.title") }

    /// The Windows-derived text with the path as edit mode shows it.
    public static func unavailableMessage(path: String) -> String { loc("location.unavailable.message \(path)") }

    /// "Try Again" / „Erneut versuchen“.
    public static var tryAgainTitle: String { loc("location.unavailable.tryAgain") }

    /// "You don’t have permission to access “%@”."
    public static func accessDenied(name: String) -> String { loc("navigation.accessDenied \(name)") }

    /// "MacExplorer needs permission to show this folder."
    public static var privacyPlaceholder: String { loc("navigation.privacy.message") }

    /// "Open Privacy Settings" / „Datenschutzeinstellungen öffnen“.
    public static var openPrivacySettingsTitle: String { loc("navigation.privacy.openSettings") }

    /// "You don’t have permission to see this folder’s contents."
    public static var accessDeniedPlaceholder: String { loc("navigation.accessDenied.placeholder") }

    /// "“Sealed” can’t be searched because you don’t have permission to see its contents."
    /// (GATE-R7: a search whose scope folder was refused).
    public static func searchRefused(name: String) -> String { loc("navigation.search.refused \(name)") }

    /// "“%@” no longer exists." (NAV-084).
    public static func noLongerExists(name: String) -> String { loc("navigation.banner.noLongerExists \(name)") }

    /// "“%@” was deleted." (NAV-152).
    public static func wasDeleted(name: String) -> String { loc("navigation.banner.deleted \(name)") }

    /// "Not connected" / „Nicht verbunden“ (TAB-070).
    public static var notConnectedTitle: String { loc("tab.notConnected.title") }

    /// "Connect" / „Verbinden“.
    public static var connectTitle: String { loc("tab.notConnected.connect") }

    /// "Search results were cleared to free memory." (VIEWS-G281).
    public static var searchClearedMessage: String { loc("search.cleared.message") }

    /// "Search Again" / „Erneut suchen“.
    public static var searchAgainTitle: String { loc("search.cleared.searchAgain") }
}

/// The result of checking a history entry before stepping to it (NAV-084).
nonisolated enum HistoryEntryStatus: Hashable, Sendable {
    /// The entry's location exists.
    case exists
    /// The folder moved; its bookmark resolved to this location.
    case moved(Location, bookmark: Data?)
    /// The location no longer exists.
    case missing
    /// The location is on a volume that is not mounted (the NAV-150 flow runs, the entry stays).
    case volumeUnavailable(remountURL: URL?)
}
