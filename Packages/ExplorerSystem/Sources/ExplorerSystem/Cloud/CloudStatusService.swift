import ExplorerCore
import Foundation
import Synchronization

/// The outcome of a cloud action on several items: the items that failed, with the reason;
/// the others were processed (DEV-064 … DEV-066, DEV-073).
public struct CloudActionResult: Sendable, Hashable {
    /// The items the action was applied to.
    public var processed: [URL]
    /// The items that failed, with the reason.
    public var failures: [URL: ExplorerError]

    public init(processed: [URL] = [], failures: [URL: ExplorerError] = [:]) {
        self.processed = processed
        self.failures = failures
    }

    /// Whether every item succeeded.
    public var succeeded: Bool { failures.isEmpty }
}

/// The outcome of Resume Syncing (DEV-069).
public enum CloudResumeOutcome: Sendable, Hashable {
    case resumed
    /// The provider reported a conflict: ask Keep My Changes · Use the Version in the Cloud · Cancel.
    case conflict
}

/// The status and actions of iCloud Drive and File Provider items (DEV-062 … DEV-070,
/// DEV-073, DEV-075, OPS-G023).
///
/// Status reads never download anything (DEV-067): they run on a private queue with the
/// dataless policy "do not materialize". Only Download Now, Always Keep on This Device and the
/// user's open start a download.
///
/// `~/Desktop` and `~/Documents` count as iCloud Drive while iCloud Desktop & Documents stores
/// them there (DEV-075): status reads of items inside them check the folder's
/// `isUbiquitousItem` first, and the synchronous lookups (``provider(for:)``,
/// ``isCloudItem(_:)``) use the latest check.
public final class CloudStatusService: Sendable {
    private let detector: CloudProviderDetector
    private let access: any CloudResourceAccessing
    private let reportsUbiquitousItem: @Sendable (URL) -> Bool
    private let syncedHomeFolders: SyncedHomeFolderCache
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.cloud")

    /// - Parameters:
    ///   - detector: the provider paths of the user's home folder.
    ///   - access: the resource values and actions (tests inject fakes).
    ///   - reportsUbiquitousItem: whether `~/Desktop` or `~/Documents` is stored in iCloud
    ///     Drive (blocking, runs on the service's queue); tests inject fixed answers.
    public init(detector: CloudProviderDetector, access: any CloudResourceAccessing = SystemCloudResourceReader(),
                reportsUbiquitousItem: @escaping @Sendable (URL) -> Bool = CloudProviderDetector.reportsUbiquitousItem) {
        self.detector = detector
        self.access = access
        self.reportsUbiquitousItem = reportsUbiquitousItem
        syncedHomeFolders = SyncedHomeFolderCache(detector.syncedHomeFolders)
    }

    // MARK: Providers (OPS-G023)

    /// The provider of an item ("iCloud Drive", "OneDrive"), `nil` outside cloud folders. A path
    /// lookup without file-system access: synced Desktop and Documents count as last checked.
    public func provider(for url: URL) -> CloudProvider? { currentDetector.provider(for: url) }

    /// Whether the item is inside a cloud folder (a path lookup, see ``provider(for:)``).
    public func isCloudItem(_ url: URL) -> Bool { currentDetector.isCloudItem(url) }

    /// The provider of an item and the root its pins stop at, checking whether Desktop and
    /// Documents are stored in iCloud Drive now; `nil` outside cloud folders.
    func location(of url: URL) async -> (provider: CloudProvider, root: URL)? {
        let base = detector, probe = reportsUbiquitousItem, synced = syncedHomeFolders
        return await queue.perform {
            let detector = Self.effectiveDetector(for: [url], base: base, probe: probe, synced: synced)
            guard let provider = detector.provider(for: url), let root = detector.root(for: url) else { return nil }
            return (provider, root)
        }
    }

    // MARK: iCloud Desktop & Documents (DEV-075)

    /// The home folders stored in iCloud Drive as last checked.
    public var knownSyncedHomeFolders: Set<ICloudHomeFolder> { syncedHomeFolders.folders }

    /// Checks which of `~/Desktop` and `~/Documents` are stored in iCloud Drive now (off the
    /// main thread) and remembers the answer for the synchronous lookups.
    @discardableResult
    public func refreshSyncedHomeFolders() async -> Set<ICloudHomeFolder> {
        let detector = detector, probe = reportsUbiquitousItem
        let folders = await queue.perform { detector.probeSyncedHomeFolders(reportsUbiquitousItem: probe) }
        syncedHomeFolders.folders = folders
        return folders
    }

    /// The URLs of the home folders stored in iCloud Drive now (`~/Desktop`, `~/Documents`).
    public func syncedHomeFolderURLs() async -> [URL] {
        let folders = await refreshSyncedHomeFolders()
        return ICloudHomeFolder.allCases.filter(folders.contains).map(detector.url(of:))
    }

    /// "Sync Desktop and Documents with iCloud…": the link of the Desktop and Documents
    /// Properties to the iCloud setting (DEV-075).
    public static var desktopAndDocumentsSettingsTitle: String { loc("cloud.desktopAndDocuments.settingsLink") }

    /// The help tag and VoiceOver hint of ``desktopAndDocumentsSettingsTitle``.
    public static var desktopAndDocumentsSettingsHelp: String { loc("cloud.desktopAndDocuments.settingsLink.help") }

    /// "Stored in iCloud Drive" / "Stored on this Mac": where Desktop and Documents live now.
    public static func desktopAndDocumentsStatusText(synced: Bool) -> String {
        synced ? loc("cloud.desktopAndDocuments.synced") : loc("cloud.desktopAndDocuments.notSynced")
    }

    /// System Settings ▸ Apple Account ▸ iCloud, where "Desktop & Documents Folders" is turned
    /// on (iCloud Drive options); enabling it stays a system setting (DEV-075).
    public static var desktopAndDocumentsSettingsURL: URL { SystemSettingsPane.iCloud.url }

    /// The detector with the synced home folders as last checked.
    private var currentDetector: CloudProviderDetector {
        detector.with(syncedHomeFolders: knownSyncedHomeFolders)
    }

    /// On the queue: the detector for `urls`, checking Desktop and Documents again when one of
    /// the URLs lies inside them (the user may have turned the option on or off).
    private static func effectiveDetector(for urls: [URL], base: CloudProviderDetector, probe: (URL) -> Bool,
                                          synced: SyncedHomeFolderCache) -> CloudProviderDetector {
        guard urls.contains(where: { base.homeFolder(containing: $0) != nil }) else {
            return base.with(syncedHomeFolders: synced.folders)
        }
        let folders = base.probeSyncedHomeFolders(reportsUbiquitousItem: probe)
        synced.folders = folders
        return base.with(syncedHomeFolders: folders)
    }

    /// iCloud Drive and every File Provider domain (the navigation pane's cloud roots).
    public func providers() async -> [CloudProvider] {
        let detector = detector
        return await queue.perform { detector.providers() }
    }

    /// The cloud roots for Core's ``Location/VolumeSnapshot``.
    public func cloudRoots() async -> [Location.VolumeSnapshot.CloudRoot] {
        await providers().map(\.cloudRoot)
    }

    // MARK: Status (DEV-062, DEV-063)

    /// The state of an item, `nil` outside cloud folders or when it cannot be read.
    public func state(of url: URL) async -> CloudItemState? {
        await states(of: [url])[url]
    }

    /// The states of several items (visible rows); items outside cloud folders are omitted.
    public func states(of urls: [URL]) async -> [URL: CloudItemState] {
        let base = detector, access = access, probe = reportsUbiquitousItem, synced = syncedHomeFolders
        return await queue.perform {
            let detector = Self.effectiveDetector(for: urls, base: base, probe: probe, synced: synced)
            var result: [URL: CloudItemState] = [:]
            for url in urls {
                guard let root = detector.root(for: url), let snapshot = try? access.snapshot(of: url, domainRoot: root) else { continue }
                result[url] = CloudStatusEvaluator.state(snapshot)
            }
            return result
        }
    }

    /// The number of sync issues among states (the status bar, DEV-068).
    public static func syncIssueCount(_ states: some Collection<CloudItemState>) -> Int {
        states.filter(\.isSyncIssue).count
    }

    // MARK: Download Now (DEV-066)

    /// Starts downloading the items (`cloud.downloadNow`); progress appears in the Status column.
    public func downloadNow(_ urls: [URL]) async -> CloudActionResult {
        let access = access
        return await queue.perform {
            var result = CloudActionResult()
            for url in urls {
                do {
                    try access.startDownloading(url)
                    result.processed.append(url)
                } catch {
                    result.failures[url] = ExplorerError(error, url: url)
                }
            }
            return result
        }
    }

    // MARK: Always Keep on This Device (DEV-064)

    /// Whether Always Keep on This Device shows a check mark: the item or an ancestor is pinned.
    public func isKeptOnDevice(_ url: URL) async -> Bool { await state(of: url)?.isPinned ?? false }

    /// Turns Always Keep on This Device on (sets the pin xattr on the item — for folders only
    /// the folder — then starts the download) or off (removes the xattr; the local copy stays).
    /// Returns the items whose own pin attribute changed, for undo.
    public func setKeepOnDevice(_ keep: Bool, for urls: [URL]) async -> CloudActionResult {
        let access = access
        return await queue.perform {
            var result = CloudActionResult()
            for url in urls {
                do {
                    let hadAttribute = access.hasPinAttribute(at: url)
                    if hadAttribute != keep { try access.setPinned(keep, at: url) }
                    if keep { try access.startDownloading(url) }
                    if hadAttribute != keep { result.processed.append(url) }
                } catch {
                    result.failures[url] = ExplorerError(error, url: url)
                }
            }
            return result
        }
    }

    // MARK: Free Up Space (DEV-065)

    /// Makes the items online-only (`cloud.freeUpSpace`): removes a pin first, then evicts.
    /// Items that cannot be evicted (not uploaded yet, open) fail with
    /// ``notUploadedMessage(_:)`` and keep their pin; the others continue.
    public func freeUpSpace(_ urls: [URL]) async -> CloudActionResult {
        let access = access
        return await queue.perform {
            var result = CloudActionResult()
            for url in urls {
                let wasPinned = access.hasPinAttribute(at: url)
                do {
                    if wasPinned { try access.setPinned(false, at: url) }
                    try access.evict(url)
                    result.processed.append(url)
                } catch {
                    if wasPinned, !access.hasPinAttribute(at: url) { try? access.setPinned(true, at: url) }
                    var mapped = ExplorerError(error, url: url)
                    let nsError = error as NSError
                    if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileWriteUnknownError
                        || mapped.kind == .writeFailed || mapped.kind == .fileInUse
                        || mapped.kind == .cloudProvider(code: -2_007) /* NSFileProviderErrorUnsyncedEdits */ {
                        mapped.underlyingDescription = Self.notUploadedMessage(url.lastPathComponent)
                    }
                    result.failures[url] = mapped
                }
            }
            return result
        }
    }

    // MARK: Don't Sync This Item (DEV-073)

    /// Turns Don't Sync This Item on or off (`ubiquitousItemIsExcludedFromSyncKey`); the caller
    /// shows ``excludeWarning(_:)`` first when turning it on.
    public func setExcludedFromSync(_ excluded: Bool, for urls: [URL]) async -> CloudActionResult {
        let access = access
        return await queue.perform {
            var result = CloudActionResult()
            for url in urls {
                do {
                    try access.setExcludedFromSync(excluded, at: url)
                    result.processed.append(url)
                } catch {
                    result.failures[url] = ExplorerError(error, url: url)
                }
            }
            return result
        }
    }

    // MARK: Pause and resume (DEV-069)

    /// Whether Pause Syncing is offered for the item (the provider supports sync controls).
    public func supportsSyncControls(_ url: URL) async -> Bool { await state(of: url)?.supportsSyncControls ?? false }

    /// Pauses syncing of an item.
    public func pauseSync(_ url: URL) async throws {
        try await access.pauseSync(url)
    }

    /// Resumes syncing. Without a choice the local version is uploaded and a conflict with
    /// the server is reported as ``CloudResumeOutcome/conflict``; the user's choice then
    /// resumes with Keep My Changes or Use the Version in the Cloud.
    public func resumeSync(_ url: URL, choice: CloudResumeBehavior? = nil) async throws -> CloudResumeOutcome {
        let behavior: CloudResumeBehavior
        if let choice {
            behavior = choice
        } else {
            let detector = currentDetector
            let snapshot = await queue.perform { [access] in try? access.snapshot(of: url, domainRoot: detector.root(for: url)) }
            behavior = snapshot?.supportsFailUploadOnConflict == true ? .failOnConflict : .keepLocalChanges
        }
        do {
            try await access.resumeSync(url, behavior: behavior)
            return .resumed
        } catch is CloudSyncConflict {
            return .conflict
        }
    }

    // MARK: Texts (D-13)

    /// "Always Keep on This Device".
    public static var keepOnDeviceTitle: String { loc("cloud.keepOnDevice") }
    /// The tooltip naming Finder's "Keep Downloaded".
    public static var keepOnDeviceTooltip: String { loc("cloud.keepOnDevice.tooltip") }
    /// "Free Up Space".
    public static var freeUpSpaceTitle: String { loc("cloud.freeUpSpace") }
    /// "Download Now".
    public static var downloadNowTitle: String { loc("cloud.downloadNow") }
    /// "Downloading 3 items…" (status-bar activity).
    public static func downloadingItemsText(count: Int) -> String { loc("cloud.downloadingItems \(count)") }
    /// "“X” can't be made online-only because it hasn't finished uploading."
    public static func notUploadedMessage(_ name: String) -> String { loc("cloud.freeUpSpace.notUploaded \(name)") }
    /// "Pause Syncing" / "Resume Syncing".
    public static var pauseSyncTitle: String { loc("cloud.pauseSync") }
    /// "Resume Syncing".
    public static var resumeSyncTitle: String { loc("cloud.resumeSync") }
    /// The resume conflict choices.
    public static var keepMyChangesTitle: String { loc("cloud.resume.keepMine") }
    /// "Use the Version in the Cloud".
    public static var useCloudVersionTitle: String { loc("cloud.resume.useCloud") }
    /// "Don't Sync This Item".
    public static var excludeTitle: String { loc("cloud.excludeFromSync") }
    /// "“X” will no longer sync and will be removed from your other devices."
    public static func excludeWarning(_ name: String) -> String { loc("cloud.excludeFromSync.warning \(name)") }
    /// [Don't Sync].
    public static var excludeConfirmTitle: String { loc("cloud.excludeFromSync.confirm") }
    /// "Resolve Conflicts…".
    public static var resolveConflictsTitle: String { loc("cloud.resolveConflicts") }
    /// "iCloud Settings…" and its deep link (DEV-072).
    public static var iCloudSettingsTitle: String { loc("cloud.iCloudSettings") }
    /// The deep link of iCloud Settings… (System Settings ▸ Apple Account, settings extension
    /// `com.apple.systempreferences.AppleIDSettings`; SystemLinksTests checks that it exists).
    public static var iCloudSettingsURL: URL { SystemSettingsPane.iCloud.url }
}

/// The home folders stored in iCloud Drive as last checked (DEV-075).
final class SyncedHomeFolderCache: Sendable {
    private let value: Mutex<Set<ICloudHomeFolder>>

    init(_ folders: Set<ICloudHomeFolder>) {
        value = Mutex(folders)
    }

    var folders: Set<ICloudHomeFolder> {
        get { value.withLock { $0 } }
        set { value.withLock { $0 = newValue } }
    }
}
