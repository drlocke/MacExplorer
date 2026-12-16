import ExplorerCore
import Foundation

/// When cross-volume moves close a durability batch (OPS-G008): at 256 files, 256 MB or 2 s.
public struct DurabilityPolicy: Hashable, Sendable {
    public var maximumFiles: Int
    public var maximumBytes: Int64
    public var maximumInterval: Duration

    public init(maximumFiles: Int = 256, maximumBytes: Int64 = 256 << 20, maximumInterval: Duration = .seconds(2)) {
        self.maximumFiles = max(1, maximumFiles)
        self.maximumBytes = max(1, maximumBytes)
        self.maximumInterval = maximumInterval
    }

    public static let standard = DurabilityPolicy()
}

/// The delays of the engine's automatic retries and waits (tests shorten them).
public struct RetryPolicy: Hashable, Sendable {
    /// The pause before the automatic smaller-block retry of a read failure (OPS-G033: 1 s).
    public var readRetryDelay: Duration
    /// The retry delays after `EMFILE` (OPS-G021: 50, 200, 800 ms).
    public var descriptorRetryDelays: [Duration]
    /// How long the engine waits for a lost network share before offering Try Again (OPS-048).
    public var networkWait: Duration
    /// The delay before the first automatic re-read of a changed source (OPS-G015: 0.5 s).
    public var changedSourceRetryDelay: Duration
    /// The retries of a temporarily unavailable provider (OPS-G026: 1, 5, 15 s).
    public var providerRetryDelays: [Duration]
    /// How long sizes must be stable for "Wait and Copy" (OPS-G016).
    public var busyStability: Duration

    public init(
        readRetryDelay: Duration = .seconds(1), descriptorRetryDelays: [Duration] = [.milliseconds(50), .milliseconds(200), .milliseconds(800)],
        networkWait: Duration = .seconds(60), changedSourceRetryDelay: Duration = .milliseconds(500),
        providerRetryDelays: [Duration] = [.seconds(1), .seconds(5), .seconds(15)], busyStability: Duration = .seconds(2)
    ) {
        self.readRetryDelay = readRetryDelay
        self.descriptorRetryDelays = descriptorRetryDelays
        self.networkWait = networkWait
        self.changedSourceRetryDelay = changedSourceRetryDelay
        self.providerRetryDelays = providerRetryDelays
        self.busyStability = busyStability
    }

    public static let standard = RetryPolicy()
}

/// Restores metadata values of an undo record that the engine's own attribute and tag jobs
/// didn't write: property writes of the `PropertyWriter`, permissions, entries added to a ZIP,
/// file compression, custom icons. The composition root adapts
/// `WriterUndo.restorationJob(values:at:dependencies:)`; ``UndoJob`` runs the returned job as
/// one of its steps (its conflicts, errors and questions reach the user through the undo job,
/// its progress stays the undo job's).
public protocol UndoMetadataRestoring: Sendable {
    /// The job that writes `values` (keyed by undo value key) back at `url`, or `nil` when no
    /// value belongs to the restorer.
    func restorationJob(for values: [String: SettingValue], at url: URL) -> (any OperationJob)?
}

/// The injectable services of the file operation jobs. Tests build them on temporary folders,
/// so no test touches the user's real home folders, Trash, settings or journals.
public struct OperationServices: Sendable {
    public var trash: any TrashProviding
    public var ledger: TrashLedger
    public var journals: OperationJournalStore
    public var volumes: VolumeCapabilities
    public var volumeMonitor: any VolumeMonitoring
    public var ubiquity: any UbiquityInfoProviding
    public var openFiles: any OpenFileInspecting
    /// Detects published download progress (OPS-G016); `nil` skips that signal.
    public var progressProbe: (any PublishedProgressProbing)?
    /// Publishes progress for other apps (OPS-051).
    public var progressPublisher: any FileProgressPublishing
    /// Fault injection and observation (tests); `nil` in production.
    public var hooks: IOHooks?
    /// The central descriptor budget (OPS-G019); `nil` disables the accounting.
    public var descriptorBudget: DescriptorBudget?
    /// The temp names of running and journaled operations (OPS-G011).
    public var temporaryNames: TemporaryNameRegistry
    /// The home folder (privacy-protected locations, OPS-072).
    public var homeDirectory: URL
    /// The Desktop, where aliases go when their folder is not writable (OPS-101).
    public var desktopDirectory: URL
    public var durability: DurabilityPolicy
    public var retries: RetryPolicy
    public var metadataRestorer: (any UndoMetadataRestoring)?
    /// Removable-drive classification for the delete policy (DEVICES-G6).
    public var driveClassifier: any RemovableDriveClassifying
    /// The declared rules of third-party File Provider domains (MAC-G045); `nil` evaluates none.
    public var providerRules: (any FileProviderRuleEvaluating)?
    public var now: @Sendable () -> Date
    /// The monotonic clock of the engine's own timers, such as the Time Machine exclusion of
    /// temps that live longer than 60 s (OPS-G011); tests let time pass faster.
    public var clock: @Sendable () -> ContinuousClock.Instant
    /// A new folder for temps outside a cloud destination's synced folder, on the same volume
    /// (`FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor:create:)`,
    /// OPS-G005). Copies into iCloud Drive and File Provider domains write their temps there,
    /// so the provider never syncs a half-written file.
    public var replacementDirectory: @Sendable (URL) throws -> URL

    public init(
        trash: any TrashProviding,
        ledger: TrashLedger,
        journals: OperationJournalStore,
        volumes: VolumeCapabilities = VolumeCapabilities(),
        volumeMonitor: any VolumeMonitoring = PollingVolumeMonitor(),
        ubiquity: any UbiquityInfoProviding,
        openFiles: any OpenFileInspecting = LibprocOpenFileInspector(),
        progressProbe: (any PublishedProgressProbing)? = nil,
        progressPublisher: any FileProgressPublishing = NoFileProgressPublisher(),
        hooks: IOHooks? = nil,
        descriptorBudget: DescriptorBudget? = nil,
        temporaryNames: TemporaryNameRegistry = TemporaryNameRegistry(),
        homeDirectory: URL,
        desktopDirectory: URL? = nil,
        durability: DurabilityPolicy = .standard,
        retries: RetryPolicy = .standard,
        metadataRestorer: (any UndoMetadataRestoring)? = nil,
        driveClassifier: any RemovableDriveClassifying = DiskArbitrationDriveClassifier(),
        providerRules: (any FileProviderRuleEvaluating)? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        clock: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now },
        replacementDirectory: @escaping @Sendable (URL) throws -> URL = OperationServices.systemReplacementDirectory
    ) {
        self.trash = trash
        self.ledger = ledger
        self.journals = journals
        self.volumes = volumes
        self.volumeMonitor = volumeMonitor
        self.ubiquity = ubiquity
        self.openFiles = openFiles
        self.progressProbe = progressProbe
        self.progressPublisher = progressPublisher
        self.hooks = hooks
        self.descriptorBudget = descriptorBudget
        self.temporaryNames = temporaryNames
        self.homeDirectory = homeDirectory
        self.desktopDirectory = desktopDirectory ?? homeDirectory.appending(component: "Desktop", directoryHint: .isDirectory)
        self.durability = durability
        self.retries = retries
        self.metadataRestorer = metadataRestorer
        self.driveClassifier = driveClassifier
        self.providerRules = providerRules
        self.now = now
        self.clock = clock
        self.replacementDirectory = replacementDirectory
    }

    /// The system's item replacement directory for `folder` (created on its volume).
    public static let systemReplacementDirectory: @Sendable (URL) throws -> URL = { folder in
        try FileManager().url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true)
    }

    /// The production wiring: the system Trash, `trash-ledger.json` and the `Operations` journal
    /// folder in `applicationSupportDirectory`, system ubiquity facts, libproc, published
    /// progress in both directions.
    public static func standard(
        applicationSupportDirectory: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        descriptorBudget: DescriptorBudget? = nil
    ) -> OperationServices {
        OperationServices(
            trash: SystemTrash(),
            ledger: TrashLedger(applicationSupportDirectory: applicationSupportDirectory),
            journals: OperationJournalStore(applicationSupportDirectory: applicationSupportDirectory),
            ubiquity: SystemUbiquityInfo(homeDirectory: homeDirectory),
            progressProbe: SystemPublishedProgressProbe(),
            progressPublisher: SystemFileProgressPublisher(),
            descriptorBudget: descriptorBudget,
            homeDirectory: homeDirectory
        )
    }

    /// The busy-item detector over these services.
    public var busyDetector: BusyItemDetector {
        BusyItemDetector(openFiles: openFiles, progressProbe: progressProbe, ubiquity: ubiquity, now: now)
    }

    var posix: EnginePOSIX { EnginePOSIX(hooks: hooks) }
}
