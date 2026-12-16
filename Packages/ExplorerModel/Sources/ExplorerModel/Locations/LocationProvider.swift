import ExplorerCore
import ExplorerFileSystem
import ExplorerSystem
import Foundation

// The extension point for every kind of location (plan §4.2): folders (this package's
// ``FolderLocationProvider``) and the virtual locations (Home, This Mac, Network, Trash, Libraries,
// Gallery, search streams, archives, tags, union folders, devices) that further providers add
// without changing this API.
//
// A provider describes a location (``LocationCapabilities``) and creates a ``LocationSession``
// that streams ``LocationEvent``s into the shared ``DirectoryModel`` of the location: item
// batches, incremental changes, whole replacements, sections (Home, This Mac), status and
// progress texts, identity changes and failures. Everything above the directory model (sorting,
// grouping, filters, selection, history, tabs) works the same for every provider.
//
// Registering a provider: `appModel.locationProviders.register(MyProvider(), priority: 100)`.
// Providers are asked in descending priority order; the first whose `handles(_:)` returns true
// serves the location. `FakeLocationProvider` (ExplorerModelTestSupport) is a scriptable example.
//
// The app registers ``FolderLocationProvider`` (priority 0), ``SearchResultsProvider`` and the
// providers of the virtual locations (priority 10, ``AppModel/virtualProviders``): Home, This
// Mac, Network, network hosts, Trash, Libraries, Gallery, archives, tags and All Tags, the union
// folders and devices. Virtual providers build on ``ComputedLocationSession`` (snapshots),
// ``UnionLocationSession`` (several folders) and ``WrappingLocationSession`` (filtered or
// replaceable queries); items without a file-system counterpart are ``VirtualItems``.

// MARK: - Capabilities

/// What a drop on a location does (OPS-022, TAB-029, MAC-G021).
public nonisolated enum LocationDropBehavior: Hashable, Sendable {
    /// Copy or move into ``LocationCapabilities/pasteDestination`` by the volume rule.
    case transfer
    /// Move to Trash (⌥: Delete Permanently…).
    case moveToTrash
    /// Add a tag to the dropped items without moving them (tag views).
    case addTag(TagRef)
    /// Drops are refused (no highlight).
    case refuse
}

/// What a location supports; commands, drop targets and the command bar read it.
public nonisolated struct LocationCapabilities: Hashable, Sendable {
    /// New Folder, New ▸ and Paste as New File are possible.
    public var canCreateItems: Bool
    /// Paste is possible (into ``pasteDestination``).
    public var canPaste: Bool
    /// Items can be renamed in place.
    public var canRenameItems: Bool
    /// Items can be moved to the Trash.
    public var canMoveItemsToTrash: Bool
    /// Items can be deleted permanently.
    public var canDeleteItems: Bool
    /// Items can be cut (moved elsewhere).
    public var canCutItems: Bool
    /// The drop behaviour.
    public var dropBehavior: LocationDropBehavior
    /// The folder that receives pastes, drops and new items (`/Applications` for the
    /// Applications union, §4.3); `nil` for locations without one.
    public var pasteDestination: URL?
    /// The location may spring open during a drag (NAV-G014).
    public var isSpringTarget: Bool
    /// Search is possible in the location.
    public var supportsSearch: Bool
    /// Column filters and the Filter ▾ menu apply.
    public var supportsFilters: Bool
    /// The location contains hidden items that ⇧⌘. shows or hides.
    public var supportsHiddenItems: Bool
    /// The location updates itself (watchers, live queries).
    public var isLive: Bool
    /// The provider supplies sections (Home, This Mac); the item views show them.
    public var hasSections: Bool
    /// The view template of a virtual location (its view record is keyed by it, D-66); `nil`
    /// for real folders (detection decides) and fixed pages without view settings.
    public var viewTemplate: FolderTemplates.TemplateID?
    /// Sorting ties are broken by path (items of several folders: search results, Trash).
    public var itemsComeFromSeveralFolders: Bool

    /// Capabilities; the defaults describe a read-only virtual location.
    public init(
        canCreateItems: Bool = false,
        canPaste: Bool = false,
        canRenameItems: Bool = false,
        canMoveItemsToTrash: Bool = false,
        canDeleteItems: Bool = false,
        canCutItems: Bool = false,
        dropBehavior: LocationDropBehavior = .refuse,
        pasteDestination: URL? = nil,
        isSpringTarget: Bool = false,
        supportsSearch: Bool = true,
        supportsFilters: Bool = true,
        supportsHiddenItems: Bool = false,
        isLive: Bool = false,
        hasSections: Bool = false,
        viewTemplate: FolderTemplates.TemplateID? = nil,
        itemsComeFromSeveralFolders: Bool = false
    ) {
        self.canCreateItems = canCreateItems
        self.canPaste = canPaste
        self.canRenameItems = canRenameItems
        self.canMoveItemsToTrash = canMoveItemsToTrash
        self.canDeleteItems = canDeleteItems
        self.canCutItems = canCutItems
        self.dropBehavior = dropBehavior
        self.pasteDestination = pasteDestination
        self.isSpringTarget = isSpringTarget
        self.supportsSearch = supportsSearch
        self.supportsFilters = supportsFilters
        self.supportsHiddenItems = supportsHiddenItems
        self.isLive = isLive
        self.hasSections = hasSections
        self.viewTemplate = viewTemplate
        self.itemsComeFromSeveralFolders = itemsComeFromSeveralFolders
    }

    /// A writable file-system folder.
    public static func folder(_ url: URL, isReadOnly: Bool = false) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: !isReadOnly, canPaste: !isReadOnly, canRenameItems: !isReadOnly, canMoveItemsToTrash: !isReadOnly,
            canDeleteItems: !isReadOnly, canCutItems: !isReadOnly, dropBehavior: isReadOnly ? .refuse : .transfer,
            pasteDestination: isReadOnly ? nil : url, isSpringTarget: true, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: true, isLive: true, hasSections: false, viewTemplate: nil, itemsComeFromSeveralFolders: false
        )
    }

    /// Nothing is possible (a location no provider serves).
    public static let none = LocationCapabilities(supportsSearch: false, supportsFilters: false)

    /// The capabilities of a folder as its access class allows them (NAV-G020, DEV-061): a folder
    /// the user cannot write (read-only folders such as a `dr-x------` File Provider domain root,
    /// traverse-only, list-only and no-access folders) creates, pastes, renames, cuts and deletes
    /// nothing and refuses drops; a folder that cannot be listed (write-only drop boxes,
    /// traverse-only and no-access folders) never springs open (NAV-G014). A write-only drop box
    /// still accepts drops and pastes (with the warning of NAV-G022).
    public func restricted(by accessClass: FolderAccessClass) -> LocationCapabilities {
        var result = self
        if !accessClass.acceptsDrops {
            result.canCreateItems = false
            result.canPaste = false
            result.canRenameItems = false
            result.canMoveItemsToTrash = false
            result.canDeleteItems = false
            result.canCutItems = false
            result.pasteDestination = nil
            if result.dropBehavior == .transfer { result.dropBehavior = .refuse }
        }
        if !accessClass.isListable { result.isSpringTarget = false }
        return result
    }
}

// MARK: - Sections

/// A section of a virtual location (Home: Quick access, Favorites, Recent; This Mac: Folders,
/// Devices and drives, Network locations).
public nonisolated struct LocationSection: Hashable, Sendable, Identifiable {
    /// How the item views present the section.
    public enum Presentation: String, Hashable, Sendable {
        /// Tiles (Quick access, This Mac folders and drives).
        case tiles
        /// A details list (Favorites, Recent).
        case list
        /// Icons.
        case icons
    }

    /// The stable identifier (`ui.home.expandedSections` keys).
    public var id: String
    /// The localized title.
    public var title: String
    /// The items of the section in order.
    public var itemIDs: [ItemID]
    /// The presentation.
    public var presentation: Presentation
    /// Whether the user can collapse the section.
    public var isCollapsible: Bool
    /// The columns of a list section.
    public var columns: [PropertyKey]

    /// A section.
    public init(id: String, title: String, itemIDs: [ItemID], presentation: Presentation = .list, isCollapsible: Bool = true, columns: [PropertyKey] = []) {
        self.id = id
        self.title = title
        self.itemIDs = itemIDs
        self.presentation = presentation
        self.isCollapsible = isCollapsible
        self.columns = columns
    }
}

// MARK: - Events

/// A batch of items (first ≤ 500, then 2 000; §4.4).
public nonisolated struct LocationBatch: Sendable {
    /// The new items.
    public var items: [FileItem]
    /// The first batch (the view paints it at once).
    public var isFirst: Bool
    /// The last batch (loading is complete).
    public var isFinal: Bool
    /// The access class of a folder for the current user (NAV-G020).
    public var accessClass: FolderAccessClass?
    /// The folder is list-only: names without attributes (NAV-G026).
    public var isLimitedAccess: Bool
    /// The network and slow-volume policy applied (VIEWS-G273).
    public var usesNetworkPolicy: Bool

    /// A batch.
    public init(items: [FileItem], isFirst: Bool, isFinal: Bool, accessClass: FolderAccessClass? = nil, isLimitedAccess: Bool = false,
                usesNetworkPolicy: Bool = false) {
        self.items = items
        self.isFirst = isFirst
        self.isFinal = isFinal
        self.accessClass = accessClass
        self.isLimitedAccess = isLimitedAccess
        self.usesNetworkPolicy = usesNetworkPolicy
    }
}

/// Incremental changes (watchers, live queries).
public nonisolated struct LocationChangeSet: Sendable {
    /// Items that appeared.
    public var added: [FileItem]
    /// Items whose attributes changed (same identity).
    public var updated: [FileItem]
    /// Items that disappeared.
    public var removed: [ItemID]
    /// The change was caught up when the tab became visible (TABS-G13: applied without
    /// animations and without announcements).
    public var isCatchUp: Bool

    /// A change set.
    public init(added: [FileItem] = [], updated: [FileItem] = [], removed: [ItemID] = [], isCatchUp: Bool = false) {
        self.added = added
        self.updated = updated
        self.removed = removed
        self.isCatchUp = isCatchUp
    }

    /// Whether nothing changed.
    public var isEmpty: Bool { added.isEmpty && updated.isEmpty && removed.isEmpty }

    /// One change set with the effect of applying `sets` in order (``ItemTable/applying(added:updated:removed:)``
    /// removes first, then adds or replaces): the last state of every item counts. An item that
    /// went and came back is removed and added again, so it moves to the end of the load order
    /// like it would step by step. Additions and updates are both upserts there, so the merged
    /// set lists every remaining item as added, in the order of its last arrival.
    public static func merging(_ sets: [LocationChangeSet]) -> LocationChangeSet {
        guard sets.count > 1, let first = sets.first else { return sets.first ?? LocationChangeSet() }
        var removedOrder: [ItemID] = []
        var removedSet = Set<ItemID>()
        var latest: [ItemID: FileItem] = [:]
        var arrivals: [ItemID] = []
        for set in sets {
            for id in set.removed {
                latest[id] = nil
                if removedSet.insert(id).inserted { removedOrder.append(id) }
            }
            for item in set.updated + set.added {
                // A new arrival (first, or after a removal) decides the item's place.
                if latest[item.id] == nil { arrivals.append(item.id) }
                latest[item.id] = item
            }
        }
        var placed = Set<ItemID>()
        var order: [ItemID] = []
        for id in arrivals.reversed() where placed.insert(id).inserted { order.append(id) }
        return LocationChangeSet(added: order.reversed().compactMap { latest[$0] }, removed: removedOrder, isCatchUp: first.isCatchUp)
    }
}

/// A slow first response (VIEWS-G263, NAV-154).
public nonisolated enum LocationSlowReason: Hashable, Sendable {
    /// A rotational disk wakes up: "Waking disk “Name”…".
    case wakingDisk(volumeName: String)
    /// A network server answers slowly: "Connecting to “server”…".
    case connecting(server: String)
}

/// The loading status a provider reports.
public nonisolated enum LocationStatus: Hashable, Sendable {
    /// Loading has started.
    case loading
    /// The first response is slow.
    case slow(LocationSlowReason)
    /// Everything is loaded.
    case loaded
}

/// A progress line of a location (search "Searching…", "Reading details for 4,812 items…").
public nonisolated struct LocationProgress: Hashable, Sendable {
    /// The text.
    public var text: String
    /// The fraction 0…1, `nil` when indeterminate.
    public var fraction: Double?

    /// A progress line.
    public init(text: String, fraction: Double? = nil) {
        self.text = text
        self.fraction = fraction
    }
}

/// What happened to the location itself (TAB-022, NAV-152, NAV-153).
public nonisolated enum LocationIdentityChange: Hashable, Sendable {
    /// The location moved (renamed folder): the tab follows without a new history entry.
    case moved(to: Location)
    /// The location was deleted: the tab goes to the nearest existing ancestor.
    case deleted
    /// The volume was unmounted: the tab goes to This Mac.
    case volumeUnmounted
}

/// Why a location could not be loaded.
public nonisolated struct LocationFailure: Error, Hashable, Sendable {
    /// The class of the failure; it decides between sheet, placeholder and empty state.
    public enum Kind: Hashable, Sendable {
        /// The volume or server is missing, the item does not exist or the network volume did
        /// not answer in time (NAV-150, NAV-154). `remountURL` enables Reconnect.
        case unavailable(remountURL: URL?)
        /// POSIX/ACL denial of the folder itself (NAV-G020, NAV-G023 placeholders).
        case accessDenied
        /// A typed path is blocked by an ancestor without search permission (NAV-151 sheet).
        case ancestorDenied(URL)
        /// Privacy protection (TCC, `EPERM`): the placeholder with Open Privacy Settings.
        case privacyDenied
        /// A network folder that answered but whose listing never came (a stale mount, DEV-052):
        /// "The server “host” isn't responding." with Try Again and Disconnect.
        case serverNotResponding(host: String, remountURL: URL?)
        /// The location type is not supported (for example an encrypted RAR).
        case unsupported
        /// Any other error.
        case other
    }

    /// The class.
    public var kind: Kind
    /// The underlying error.
    public var error: ExplorerError

    /// A failure.
    public init(kind: Kind, error: ExplorerError) {
        self.kind = kind
        self.error = error
    }

    /// Whether the navigation that led here is rolled back with a sheet (instead of staying
    /// with a placeholder).
    public var rollsBackNavigation: Bool {
        switch kind {
        case .unavailable, .ancestorDenied: true
        case .accessDenied, .privacyDenied, .serverNotResponding, .unsupported, .other: false
        }
    }
}

/// One event of a ``LocationSession``, delivered on the main actor.
public nonisolated enum LocationEvent: Sendable {
    /// Items were loaded.
    case batch(LocationBatch)
    /// Items changed incrementally.
    case changes(LocationChangeSet)
    /// The complete item list (Refresh, a rescan, a re-run): the model computes the difference
    /// and keeps selection and scroll position.
    case reset([FileItem], isCatchUp: Bool)
    /// The sections changed.
    case sections([LocationSection])
    /// The loading status changed.
    case status(LocationStatus)
    /// A progress line (`nil` removes it).
    case progress(LocationProgress?)
    /// The location itself moved, was deleted or its volume went away.
    case identity(LocationIdentityChange)
    /// Loading failed.
    case failed(LocationFailure)
}

// MARK: - Sessions and providers

/// How visible the tabs of a location are (TABS-G10): the directory model uses the highest tier
/// of its tabs.
public nonisolated enum TabActivityTier: Int, Hashable, Sendable, Comparable, CaseIterable {
    /// Only the tab model remains; no work runs.
    case cold = 0
    /// A background tab whose view is cached, or the active tab of an occluded window: changes
    /// are recorded, not applied.
    case warm = 1
    /// The active tab of a visible window: live.
    case foreground = 2

    public static func < (lhs: TabActivityTier, rhs: TabActivityTier) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The activity a session runs at.
public nonisolated struct LocationActivity: Hashable, Sendable {
    /// The highest tier of the location's tabs.
    public var tier: TabActivityTier
    /// Whether a foreground tab of the location is in the key window (network polling runs
    /// only then, VIEWS-G260).
    public var isInKeyWindow: Bool
    /// The network polling interval (5 s; 15 s in Low Power Mode, TABS-G15).
    public var pollInterval: TimeInterval

    /// An activity.
    public init(tier: TabActivityTier, isInKeyWindow: Bool = false, pollInterval: TimeInterval = 5) {
        self.tier = tier
        self.isInKeyWindow = isInKeyWindow
        self.pollInterval = pollInterval
    }
}

/// What a session should load.
public nonisolated struct LocationLoadConfiguration: Hashable, Sendable {
    /// T0 properties of visible columns copied into `FileItem.extra` (DEV-060).
    public var extraProperties: Set<PropertyKey>
    /// The first batch size.
    public var firstBatchSize: Int
    /// The size of the following batches.
    public var batchSize: Int
    /// The timeout of resolving a network folder (its `stat`, NAV-154: 10 s): without an answer
    /// the navigation is rolled back with the Location-not-available sheet.
    public var networkTimeout: TimeInterval
    /// The timeout of a network folder's listing once the folder answered (DEV-052: 15 s): the
    /// tab says "The server “host” isn't responding." with Try Again and Disconnect.
    public var listingTimeout: TimeInterval
    /// After this time without a first response on a rotational or network volume the slow
    /// status is reported (VIEWS-G263: 500 ms).
    public var slowThreshold: TimeInterval
    /// Capacity of the change accumulator of warm tabs (TABS-G13: 2 000 names).
    public var warmChangeCapacity: Int

    /// A configuration with the §4.4 defaults.
    public init(extraProperties: Set<PropertyKey> = [], firstBatchSize: Int = 500, batchSize: Int = 2_000, networkTimeout: TimeInterval = 10,
                listingTimeout: TimeInterval = 15, slowThreshold: TimeInterval = 0.5, warmChangeCapacity: Int = ChangeAccumulator.defaultCapacity) {
        self.extraProperties = extraProperties
        self.firstBatchSize = firstBatchSize
        self.batchSize = batchSize
        self.networkTimeout = networkTimeout
        self.listingTimeout = listingTimeout
        self.slowThreshold = slowThreshold
        self.warmChangeCapacity = warmChangeCapacity
    }
}

/// A running load of one location. The directory model starts it once, forwards the activity
/// of its tabs and stops it when the last tab leaves (or the model is discarded to free memory).
///
/// Implementations deliver every event through the handler passed to ``start(_:)`` on the main
/// actor, never block the main actor (listing, stat and queries run off it) and stop all work
/// promptly in ``stop()``.
public protocol LocationSession: AnyObject {
    /// Starts loading; `handler` receives every event on the main actor until ``stop()``.
    func start(_ handler: @escaping (LocationEvent) -> Void)
    /// Stops loading and watching; no event is delivered afterwards.
    func stop()
    /// Stops a running enumeration but keeps the delivered items and the watchers (⌘., NAV-022).
    func stopLoading()
    /// Loads everything again and reports a ``LocationEvent/reset(_:isCatchUp:)`` (Refresh;
    /// `invalidatingCaches` also drops cached properties, VIEW-203).
    func reload(invalidatingCaches: Bool)
    /// The tabs' activity changed (TABS-G12, TABS-G13): warm records changes, foreground catches
    /// up and applies live, cold stops watching contents.
    func setActivity(_ activity: LocationActivity)
}

/// Serves one or more kinds of locations.
public protocol LocationProvider: AnyObject {
    /// A stable identifier for diagnostics ("folder", "home", "trash" …).
    var identifier: String { get }
    /// Whether the provider serves `location`.
    func handles(_ location: Location) -> Bool
    /// What the location supports.
    func capabilities(for location: Location) -> LocationCapabilities
    /// The key under which tabs share one directory model (VIEWS-G281); two locations with the
    /// same key show the same items. The default is `location.identityKey`.
    func modelKey(for location: Location) -> String
    /// Creates the session of a location (not started yet).
    func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession
}

extension LocationProvider {
    public func modelKey(for location: Location) -> String { location.identityKey }
}

// MARK: - Registry

/// The providers of the app, asked in descending priority order (plan §4.2 extension point).
public final class LocationProviderRegistry {
    private struct Entry {
        var provider: any LocationProvider
        var priority: Int
        var order: Int
    }

    private var entries: [Entry] = []
    private var counter = 0

    /// An empty registry.
    public init() {}

    /// Registers a provider; higher priorities are asked first, equal priorities in
    /// registration order. The folder provider registers with priority 0.
    public func register(_ provider: any LocationProvider, priority: Int = 100) {
        entries.removeAll { $0.provider.identifier == provider.identifier }
        counter += 1
        entries.append(Entry(provider: provider, priority: priority, order: counter))
        entries.sort { $0.priority != $1.priority ? $0.priority > $1.priority : $0.order < $1.order }
    }

    /// Removes a provider by identifier.
    public func unregister(identifier: String) {
        entries.removeAll { $0.provider.identifier == identifier }
    }

    /// The registered providers in the order they are asked.
    public var providers: [any LocationProvider] { entries.map(\.provider) }

    /// The provider that serves `location`, `nil` when none does.
    public func provider(for location: Location) -> (any LocationProvider)? {
        entries.first { $0.provider.handles(location) }?.provider
    }

    /// The capabilities of `location` (``LocationCapabilities/none`` without a provider).
    public func capabilities(for location: Location) -> LocationCapabilities {
        provider(for: location)?.capabilities(for: location) ?? .none
    }
}
