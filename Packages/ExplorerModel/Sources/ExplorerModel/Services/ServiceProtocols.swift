import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerPreview
import ExplorerSearch
import ExplorerSystem
import Foundation

// The protocol-typed services of ``AppServices``. Each has a live implementation built from a
// service package (conformances in `LiveServices.swift`) and a test double in `TestSupport/`.
// Every protocol is `Sendable` and nonisolated: implementations run their blocking work off the
// main actor (IOScheduler lanes, actors, private queues).

// MARK: - File system

/// Streams the items of a folder in batches (ExplorerFileSystem `DirectoryLister`).
public nonisolated protocol FolderListing: Sendable {
    /// The batches of `directory` (first ≤ 500 items, then 2 000; §4.4). Throws an
    /// ``ExplorerError`` (access denied, not found, privacy denied).
    func list(_ directory: URL, options: ListingOptions) -> AsyncThrowingStream<ListingBatch, any Error>
}

/// What happened to a watched folder itself (TAB-022, NAV-152, NAV-153).
public nonisolated enum FolderIdentityEvent: Sendable, Hashable {
    /// The folder now lives at this URL.
    case renamed(URL)
    /// The folder was deleted or moved into a Trash.
    case deleted
    /// The folder's volume was unmounted or ejected.
    case volumeUnmounted
}

/// A subscription to a folder's identity events.
public nonisolated final class FolderIdentitySubscription: Sendable, Hashable {
    /// The identity of the subscription.
    public let id = UUID()
    /// The watched folder.
    public let folder: URL
    /// The events until the subscription is released.
    public let events: AsyncStream<FolderIdentityEvent>

    /// A subscription.
    public init(folder: URL, events: AsyncStream<FolderIdentityEvent>) {
        self.folder = folder
        self.events = events
    }

    public static func == (lhs: FolderIdentitySubscription, rhs: FolderIdentitySubscription) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// How visible the tab of a content subscription is (DirectoryWatchHub tiers).
public nonisolated enum FolderWatchTier: String, Sendable, Hashable {
    /// A visible tab: live changes; network volumes get vnode watchers.
    case foreground
    /// A background tab kept warm: changes are recorded (local volumes only).
    case warm
}

/// A subscription to the changes of a folder's direct children.
public nonisolated final class FolderContentSubscription: Sendable, Hashable {
    /// The identity of the subscription.
    public let id = UUID()
    /// The watched folder.
    public let folder: URL
    /// The coalesced change sets until the subscription is released.
    public let changes: AsyncStream<DirectoryChangeSet>

    /// A subscription.
    public init(folder: URL, changes: AsyncStream<DirectoryChangeSet>) {
        self.folder = folder
        self.changes = changes
    }

    public static func == (lhs: FolderContentSubscription, rhs: FolderContentSubscription) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Folder identity and content watching (ExplorerFileSystem `DirectoryWatchHub`, the only owner
/// of watchers; TABS-G11).
public nonisolated protocol FolderWatching: Sendable {
    /// Watches the identity of a folder (rename, delete, unmount).
    func watchIdentity(of folder: URL) async -> FolderIdentitySubscription
    /// Re-validates a folder now (a tab becomes visible, TABS-G13 step 2): `nil` when unchanged.
    func revalidate(_ subscription: FolderIdentitySubscription) async -> FolderIdentityEvent?
    /// Ends an identity subscription.
    func release(_ subscription: FolderIdentitySubscription) async
    /// Watches the direct children of a folder.
    func watchContents(of folder: URL, tier: FolderWatchTier) async -> FolderContentSubscription
    /// Watches the direct children of a folder from an event anchor taken before the folder was
    /// listed (`ListingBatch.eventAnchor`): changes made between the listing and the start of
    /// the watch are delivered too. Default: ``watchContents(of:tier:)`` (changes from now on).
    func watchContents(of folder: URL, tier: FolderWatchTier, since eventID: UInt64?) async -> FolderContentSubscription
    /// Changes the tier of a content subscription.
    func setTier(_ tier: FolderWatchTier, for subscription: FolderContentSubscription) async
    /// Ends a content subscription.
    func release(_ subscription: FolderContentSubscription) async
    /// Drops every watcher on a volume before it unmounts (NAV-153).
    func volumeWillUnmount(_ mountPoint: URL) async
}

public extension FolderWatching {
    func watchContents(of folder: URL, tier: FolderWatchTier, since eventID: UInt64?) async -> FolderContentSubscription {
        await watchContents(of: folder, tier: tier)
    }
}

/// Decides what opening an alias, link or internet shortcut does (DEV-176, DEV-178).
public nonisolated protocol LinkResolving: Sendable {
    /// The open action of an item (off the main actor).
    func openAction(for item: FileItem) async -> ExplorerFileSystem.LinkResolver.OpenAction
    /// Resolves an alias the user opens; with `allowsMounting` a server volume is mounted.
    func resolveAliasForOpening(at url: URL, allowsMounting: Bool) async throws -> URL
}

/// The cloud roots of the breadcrumb (NAV-009): iCloud Drive and File Provider domains.
public nonisolated protocol CloudRootProviding: Sendable {
    /// The roots that exist now (off the main actor).
    func cloudRoots() async -> [Location.VolumeSnapshot.CloudRoot]
    /// The iCloud Drive folder, `nil` when iCloud Drive is not set up.
    func iCloudDriveFolder() async -> URL?
    /// The home folders (`~/Desktop`, `~/Documents`) that iCloud Desktop & Documents stores in
    /// iCloud Drive now (DEV-075); they are not cloud roots (breadcrumb and navigation pane stay
    /// unchanged), but their contents get the cloud status.
    func iCloudSyncedHomeFolders() async -> [URL]
}

public extension CloudRootProviding {
    func iCloudSyncedHomeFolders() async -> [URL] { [] }
}

// MARK: - Volumes and network

/// Mounted volumes and volume events (ExplorerSystem `VolumeMonitor`).
public nonisolated protocol VolumeEventSource: Sendable {
    /// Loads the list and starts observing (no effect when already started).
    func start() async -> VolumeList
    /// The events from now on.
    func events() -> AsyncStream<VolumeEvent>
}

/// Remounts a network share for Reconnect (NAV-150) and Connect on activation (TAB-070).
public nonisolated protocol NetworkMounting: Sendable {
    /// Mounts `url` (`smb://server/share`) with the system authentication UI; returns the mount
    /// point. Throws ``ExplorerError`` (`network(.userCancelled)` when cancelled).
    func mount(_ url: URL) async throws -> URL
    /// Mounts `url`; with `usingDifferentCredentials` the authentication dialog always appears
    /// and a new session opens ("Connect using different credentials", DEV-044). Default:
    /// ``mount(_:)``.
    func mount(_ url: URL, usingDifferentCredentials: Bool) async throws -> URL
    /// Mounts what the complete address `url` names and returns the mount point with the folder
    /// the address leads to (`smb://nas/share/Projects`, `https://cloud/dav/files`). Default:
    /// ``mount(_:usingDifferentCredentials:)`` and the path below the share.
    func connect(to url: URL, usingDifferentCredentials: Bool) async throws -> MountedAddress
}

/// Where a mounted address leads.
public nonisolated struct MountedAddress: Hashable, Sendable {
    /// The mount point of the share.
    public var mountPoint: URL
    /// The folder the address names: the mount point or a folder below it.
    public var folder: URL
    /// The server refused the saved password; the user signed in another way (SRV-011).
    public var refusedPassword: Bool

    /// A mounted address.
    public init(mountPoint: URL, folder: URL, refusedPassword: Bool = false) {
        self.mountPoint = mountPoint
        self.folder = folder
        self.refusedPassword = refusedPassword
    }
}

public extension NetworkMounting {
    func connect(to url: URL, usingDifferentCredentials: Bool) async throws -> MountedAddress {
        try await defaultConnect(to: url, usingDifferentCredentials: usingDifferentCredentials)
    }

    /// Mounts and walks to the folder below the share, for mounters that only know mount points.
    func defaultConnect(to url: URL, usingDifferentCredentials: Bool) async throws -> MountedAddress {
        let mountPoint = try await mount(url, usingDifferentCredentials: usingDifferentCredentials)
        var folder = mountPoint
        if case .address(let address)? = NetworkPathParser.parse(url.absoluteString) {
            for component in address.pathBelowConnection.split(separator: "/") {
                folder = folder.appending(component: String(component), directoryHint: .isDirectory) // posix-name: a POSIX component of the mounted URL’s path
            }
        }
        return MountedAddress(mountPoint: mountPoint, folder: folder)
    }

    func mount(_ url: URL, usingDifferentCredentials: Bool) async throws -> URL {
        try await mount(url)
    }
}

// MARK: - Operations

/// The file operation engine (ExplorerOperations `FileOperationEngine`).
public nonisolated protocol FileOperationRunning: Sendable {
    /// Every submission, progress snapshot and completion.
    func updates() -> AsyncStream<OperationUpdate>
    /// Submits a job; returns its identifier.
    func submit(_ job: any OperationJob) async -> UUID
    /// Waits for the outcome of a job; throws the failure that stopped it.
    func outcome(of id: UUID) async throws -> OperationOutcome
    /// Pauses a job after its current block.
    func pause(_ id: UUID) async
    /// Resumes a paused job.
    func resume(_ id: UUID) async
    /// Cancels a job.
    func cancel(_ id: UUID) async
    /// Cancels every job.
    func cancelAll() async
    /// Starts a waiting job without admission (OPS-047).
    func startNow(_ id: UUID) async
}

/// Validates undo records and builds their inverse jobs (ExplorerOperations `UndoExecutor`).
public nonisolated protocol UndoExecuting: Sendable {
    /// Validates a record against the file system (OPS-110, DEVICES-G9).
    func validate(_ record: UndoRecord) async -> UndoRecord.Validation
    /// The job that undoes the record (only the given item indices when set).
    func job(for record: UndoRecord, onlyItems: [Int]?) -> any OperationJob
}

// MARK: - Apps, sounds, system

/// Opening files and apps (ExplorerSystem `ApplicationService`).
public nonisolated protocol ApplicationOpening: Sendable {
    /// Groups files by their default app (one request per app, DEV-184).
    func openPlan(for urls: [URL]) async -> OpenPlan
    /// Opens a plan; returns the failures.
    func open(_ plan: OpenPlan) async -> [ApplicationOpenFailure]
    /// Opens files with a specific app (Open With).
    func open(_ urls: [URL], with applicationURL: URL) async throws(ExplorerError)
    /// Makes the app the default for the files' type, then opens them (Choose Application ▸ Always, D-68).
    func openAlways(_ urls: [URL], with applicationURL: URL) async throws(ExplorerError)
    /// Opens a URL with its default handler (internet shortcuts, `mailto:`).
    func openWithDefaultHandler(_ url: URL) async -> Bool
    /// The Open With list (DEV-185).
    func openWithList(for urls: [URL]) async -> OpenWithList
    /// The default app of a URL scheme (the FTP note of NAV-048 names it); `nil` when none is
    /// registered. Default: `nil`.
    func defaultApplication(forURLScheme scheme: String) async -> ApplicationInfo?
}

public extension ApplicationOpening {
    func defaultApplication(forURLScheme scheme: String) async -> ApplicationInfo? { nil }
}

/// Sounds (ExplorerSystem `UISoundPlayer` and `NSSound.beep`).
public nonisolated protocol UISoundPlaying: Sendable {
    /// The navigation click (NAV-G030) with its rate limit.
    @discardableResult
    func playNavigationClick(enabled: Bool, sound: NavigationClickSound) -> Bool
    /// A Trash sound, once per operation (OPS-082).
    @discardableResult
    func playTrashSound(_ sound: TrashSound, enabled: Bool) -> Bool
    /// The user's alert sound (only together with a visible message, A11Y-G121).
    func beep()
}

/// The system's symbolic hot keys (ExplorerSystem `SystemShortcutService`, MENUS-G15).
public nonisolated protocol SystemShortcutProviding: Sendable {
    /// Reads and classifies the system hot keys.
    func snapshot() -> SystemShortcutSnapshot
}

/// Privacy settings (ExplorerSystem `PermissionsService`, NAV-151, DEV-199).
public nonisolated protocol PrivacyServicing: Sendable {
    /// The Full Disk Access state (probe, no prompt).
    func fullDiskAccessStatus() async -> PrivacyAccessStatus
    /// Opens the Privacy & Security pane of a category.
    @discardableResult
    func openPrivacySettings(for category: PrivacyCategory) async -> Bool
}

/// Whether VoiceOver runs (A11Y-G020 gate; `NSWorkspace.isVoiceOverEnabled` observed by KVO).
public protocol ScreenReaderStatusProviding: AnyObject {
    /// Whether VoiceOver runs.
    var isVoiceOverRunning: Bool { get }
    /// Called whenever the state changes.
    var onChange: (() -> Void)? { get set }
}

// MARK: - Search and metadata

/// Runs searches (ExplorerSearch `SearchEngine`).
public nonisolated protocol SearchRunning: Sendable {
    /// Runs a search; the stream ends after `finished` unless results are live.
    func search(_ request: SearchRequest, settings: SearchSettings, locations: SearchEngine.Locations,
                query: SearchQuery?) -> AsyncThrowingStream<SearchEvent, any Error>
    /// A matcher for re-evaluating items in memory (refinements, SRCH-107).
    func matcher(for request: SearchRequest, settings: SearchSettings, query: SearchQuery?) -> SearchMatcher
    /// Parses AQS text.
    func parse(_ text: String) -> SearchQuery
}

/// Extended properties for visible columns (ExplorerSearch `MetadataProvider`, VIEWS-G272).
public nonisolated protocol MetadataLoading: Sendable {
    /// The values of `keys` for an item (cached per file version, off the main actor).
    func values(for item: FileItem, keys: Set<PropertyKey>, allowsSpotlight: Bool) async -> [PropertyKey: PropertyValue]
    /// Drops the cached values of a file (Refresh, changes).
    func invalidate(_ url: URL)
}

// MARK: - Quick Look

/// File preparation for Quick Look (MAC-G008, MAC-G010): archive entries, Trash clones,
/// thumbnails of dataless files and the blocked-web-file placeholder.
public nonisolated protocol QuickLookFilePreparing: Sendable {
    /// Extracts an archive entry read-only with the archive's quarantine; returns the copy.
    func extractArchiveEntry(_ entryPath: String, of archive: URL) async throws -> URL
    /// A clone of an item the Quick Look service cannot read (Trash items).
    func cloneForPreview(_ url: URL) async throws -> URL
    /// A PNG thumbnail of a dataless file, never downloading it; `nil` when none can be made.
    func thumbnailFile(for url: URL, title: String) async -> URL?
    /// The placeholder image "Preview blocked for a downloaded web file" for a file type.
    func blockedWebFilePlaceholder(for url: URL, text: String) async -> URL?
    /// Whether the item is a quarantined web file that must not be previewed (MAC-G010).
    func isBlockedWebFile(_ url: URL) async -> Bool
    /// Removes the temporary preview folders (panel closed, launch, older than 24 h).
    func removeTemporaryFiles(olderThan age: TimeInterval?) async
    /// Extracts an encrypted archive entry with a password (DEV-085); a missing or wrong password
    /// fails with ``ExplorerError/Kind/archiveError(_:)`` `wrongPassword`. Default: the entry
    /// without a password.
    func extractArchiveEntry(_ entryPath: String, of archive: URL, password: ArchivePassword?) async throws -> URL
}

public nonisolated extension QuickLookFilePreparing {
    func extractArchiveEntry(_ entryPath: String, of archive: URL, password: ArchivePassword?) async throws -> URL {
        try await extractArchiveEntry(entryPath, of: archive)
    }
}

// MARK: - Folder facts

/// The access class of a folder for the current user (NAV-G020, NAV-G022 drop boxes).
public nonisolated protocol FolderAccessChecking: Sendable {
    /// The class, `nil` when the folder cannot be examined.
    func accessClass(of folder: URL) async -> FolderAccessClass?
}

/// T2 details of single items: localized names of system folders (breadcrumbs, tab titles),
/// tags, link targets (ExplorerFileSystem `FileSystemService`).
public nonisolated protocol ItemDetailsLoading: Sendable {
    /// One item with T2 details.
    func item(at url: URL, details keys: ItemDetailKeys) async throws -> FileItem
    /// T2 details of a listed item (visible rows only, VIEWS-G271).
    func details(of item: FileItem, keys: ItemDetailKeys) async throws -> ItemDetails
}

/// Cloud facts for operations (OPS-G024, OPS-G025): provider names, paused sync and the upload
/// monitor.
public nonisolated protocol CloudStatusProviding: Sendable {
    /// The display name of the provider that contains `url` ("iCloud Drive", "OneDrive"),
    /// `nil` outside cloud folders.
    func providerName(for url: URL) async -> String?
    /// Whether sync is paused for the provider of `url`.
    func isSyncPaused(for url: URL) async -> Bool
    /// The upload monitor's events.
    func uploadEvents() -> AsyncStream<CloudUploadEvent>
    /// Watches the top-level items of a finished job until they are uploaded.
    func watchUploads(of items: [URL], job: UUID) async
    /// Stops watching a job.
    func stopWatchingUploads(job: UUID) async
    /// The sync state of a folder inside iCloud Drive or a File Provider domain (the address
    /// bar's cloud indicator, NAV-021); `nil` outside cloud folders. Default: `nil`.
    func syncState(of folder: URL) async -> CloudItemState?
    /// The sharing facts of cloud items that are shared with or by the user (Home's Shared
    /// section, PANE-049; `ubiquitousItemIsShared` and the shared-item keys); items that are
    /// not shared are left out. Default: none.
    func sharing(of items: [URL]) async -> [URL: CloudSharingInfo]
    /// Requests the download of a cloud-only item (`startDownloadingUbiquitousItem`; a legacy
    /// `.icloud` stub downloads its real file, DEV-074). Default: nothing to request.
    func requestDownload(of url: URL) async throws(ExplorerError)
}

/// Runs search connectors (SRCH-094, ExplorerSearch's `OpenSearchProvider`): one network
/// request per run, only when the user runs the connector.
public nonisolated protocol SearchConnectorRunning: Sendable {
    /// The results of `query` from `connector`. Throws when the server does not answer.
    func results(of query: String, connector: SearchConnector) async throws -> [OpenSearchResult]
}

nonisolated extension OpenSearchProvider: SearchConnectorRunning {
    public func results(of query: String, connector: SearchConnector) async throws -> [OpenSearchResult] {
        try await search(query, with: connector)
    }
}

public extension CloudStatusProviding {
    func syncState(of folder: URL) async -> CloudItemState? { nil }
    func sharing(of items: [URL]) async -> [URL: CloudSharingInfo] { [:] }
    func requestDownload(of url: URL) async throws(ExplorerError) {}
}

/// Drops cached thumbnails (ExplorerPreview's `ThumbnailService`): Refresh regenerates the
/// thumbnails of the refreshed folder (VIEW-203).
public nonisolated protocol ThumbnailInvalidating: AnyObject, Sendable {
    /// Forgets the thumbnails of every item inside `folder`.
    func invalidate(itemsUnder folder: URL) async
}

/// Recursive sizes of folders and packages for the Size column (VIEW-029, ExplorerFileSystem's
/// `FolderSizeCalculator`): walks run on the low-priority sizes lane, never follow links, count
/// hard links once, do not enter dataless folders and keep final results cached until a change
/// invalidates them.
public nonisolated protocol FolderSizeMeasuring: Sendable {
    /// Live sizes of a folder or package; the last snapshot is complete. Ending the iteration
    /// (or cancelling the consuming task) stops the walk.
    func measure(_ url: URL) -> AsyncStream<FolderSizeSnapshot>
    /// Forgets the cached sizes of `url`, of everything inside it and of its ancestors.
    func invalidate(_ url: URL)
}

nonisolated extension FolderSizeCalculator: FolderSizeMeasuring {
    public func measure(_ url: URL) -> AsyncStream<FolderSizeSnapshot> {
        sizes(of: url, options: FolderSizeOptions())
    }
}

/// Git data of the item views (DEV-125, ExplorerSystem's `GitStatusService`): repository
/// detection per Settings ▸ Integrations, the cached porcelain status of a repository, last
/// commits of the visible rows (≤ 4 git processes) and the repositories whose status changed.
/// Every call runs off the main actor; git never takes `index.lock` and never runs hooks.
public nonisolated protocol GitStatusProviding: Sendable {
    /// The repository whose Git data is shown for `folder`, `nil` outside one (listed
    /// repositories, or detected ones with `integrations.git.detectRepositories`).
    func repository(for folder: URL, settings: GitIntegrationSettings) async -> GitRepository?
    /// The repository's status (cached until HEAD, a ref or the index change).
    func status(of repository: GitRepository) async -> Result<GitRepositoryStatus, GitUnavailableReason>
    /// The last commit touching each URL (only the ones asked for: visible rows).
    func lastCommits(for urls: [URL], in repository: GitRepository) async -> [URL: GitCommitInfo]
    /// The working tree changed (a folder watcher saw it): the status is read again.
    func invalidate(repositoryAt root: URL) async
    /// The roots of repositories whose status changed.
    func changes() async -> AsyncStream<URL>
}

/// ``GitStatusProviding`` over ExplorerSystem's `GitStatusService`; repository detection (a
/// walk up the folder's ancestors) runs on a private queue.
public nonisolated struct LiveGitStatus: GitStatusProviding {
    /// The service (the app shares it with the status bar's summary, DEV-126).
    public let service: GitStatusService

    /// Git data over a status service.
    public init(service: GitStatusService = GitStatusService()) {
        self.service = service
    }

    public func repository(for folder: URL, settings: GitIntegrationSettings) async -> GitRepository? {
        let service = service
        return await withCheckedContinuation { continuation in
            DispatchQueue(label: "de.macexplorer.model.gitRepository").async {
                // A folder that is only in the cloud is not loaded to look for ".git" (DEV-067).
                continuation.resume(returning: withIOPolicy(.doNotMaterialize) { service.repository(for: folder, settings: settings) })
            }
        }
    }

    public func status(of repository: GitRepository) async -> Result<GitRepositoryStatus, GitUnavailableReason> {
        await service.status(of: repository)
    }

    public func lastCommits(for urls: [URL], in repository: GitRepository) async -> [URL: GitCommitInfo] {
        await service.lastCommits(for: urls, in: repository)
    }

    public func invalidate(repositoryAt root: URL) async {
        await service.invalidate(repositoryAt: root)
    }

    public func changes() async -> AsyncStream<URL> {
        await service.changes()
    }
}

/// The temp names of running and journaled operations (OPS-G011, ExplorerOperations'
/// `TemporaryNameRegistry`): listings never show them, even with hidden items shown.
public nonisolated protocol OperationTemporaryNames: Sendable {
    /// Whether `name` inside the folder at `folderPath` is a temp of a running or journaled
    /// operation.
    func isActive(_ name: String, inFolder folderPath: String) -> Bool
    /// Every temp name in use, keyed by the folder path that holds it.
    var activeNames: [String: Set<String>] { get }
}

nonisolated extension TemporaryNameRegistry: OperationTemporaryNames {}

/// Progress other apps publish for files in visible folders (MAC-G050, ExplorerFileSystem's
/// `ForeignProgressMonitor`): one subscription per visible folder (at most 64), MacExplorer's own
/// publications ignored.
public protocol ForeignProgressObserving: AnyObject {
    /// Snapshots as they change (each change of a progress yields a new snapshot, same id).
    var updates: AsyncStream<ForeignProgressMonitor.Snapshot> { get }
    /// The subscribed folders, most recently shown first.
    var subscribedFolders: [URL] { get }
    /// Sets the visible folders, most recently shown first (at most 64 are subscribed).
    func setVisibleFolders(_ folders: [URL])
    /// A URL one of MacExplorer's own jobs publishes progress for (OPS-051).
    func registerOwnPublication(_ url: URL)
    /// Removes a registration.
    func unregisterOwnPublication(_ url: URL)
    /// Cancels a foreign progress (the publisher's cancellation handler runs).
    func cancel(_ id: UUID)
    /// Pauses a pausable foreign progress.
    func pause(_ id: UUID)
    /// Resumes a paused foreign progress.
    func resume(_ id: UUID)
}

extension ForeignProgressMonitor: ForeignProgressObserving {}
