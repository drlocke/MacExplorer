import ExplorerCore
import Foundation

/// Identifies a file of this Mac, however it is named.
public struct CloudFileID: Hashable, Sendable {
    /// The device.
    public var device: Int32
    /// The inode.
    public var inode: UInt64

    /// An identity.
    public init(device: Int32, inode: UInt64) {
        self.device = device
        self.inode = inode
    }
}

/// Everything the system says about a file before its local copy is freed (DEV-211). What the
/// system does not say stays `nil`: unknown never counts as "uploaded".
///
/// ``CloudResourceSnapshot`` fills gaps with the usual answer, which is right for a badge and
/// wrong for a decision about data that may exist only once.
public struct CloudSpaceFacts: Hashable, Sendable {
    /// What kind of item it is.
    public enum Kind: Hashable, Sendable {
        case file, folder, package, other
    }

    /// The kind.
    public var kind: Kind
    /// The file's identity.
    public var fileID: CloudFileID
    /// The size in bytes.
    public var size: Int64
    /// The space the file takes on this Mac.
    public var allocatedBytes: Int64
    /// The modification time.
    public var modified: Date
    /// The time of the last change of the contents or the attributes.
    public var statusChanged: Date
    /// How many names the file has (hard links).
    public var linkCount: Int
    /// Whether only the entry is on this Mac (`SF_DATALESS`).
    public var isDataless: Bool
    /// `isUbiquitousItemKey`.
    public var isUbiquitous: Bool?
    /// `ubiquitousItemDownloadingStatusKey`.
    public var downloadingStatus: CloudResourceSnapshot.DownloadingStatus?
    /// `ubiquitousItemIsDownloadingKey`.
    public var isDownloading: Bool?
    /// `ubiquitousItemIsUploadedKey`.
    public var isUploaded: Bool?
    /// `ubiquitousItemIsUploadingKey`.
    public var isUploading: Bool?
    /// Whether the last upload or download failed.
    public var hasTransferError: Bool
    /// `ubiquitousItemHasUnresolvedConflictsKey`.
    public var hasConflicts: Bool?
    /// `ubiquitousItemIsExcludedFromSyncKey`. An excluded item is no longer ubiquitous
    /// (`NSURL.h`), so an unknown value of a ubiquitous item is no reason to stop.
    public var isExcluded: Bool?
    /// Whether syncing is paused.
    public var isSyncPaused: Bool
    /// Whether the item or a folder above it is always kept on this device.
    public var isPinned: Bool
    /// When the file was opened last, as Finder and Spotlight know it.
    public var lastOpened: Date?
    /// When the file came into its folder.
    public var dateAdded: Date?

    /// Facts; the defaults describe an uploaded file nobody touched for a long time.
    public init(
        kind: Kind = .file, fileID: CloudFileID = CloudFileID(device: 1, inode: 1), size: Int64 = 1_000, allocatedBytes: Int64 = 4_096,
        modified: Date = .distantPast, statusChanged: Date = .distantPast, linkCount: Int = 1, isDataless: Bool = false,
        isUbiquitous: Bool? = true, downloadingStatus: CloudResourceSnapshot.DownloadingStatus? = .current, isDownloading: Bool? = false,
        isUploaded: Bool? = true, isUploading: Bool? = false, hasTransferError: Bool = false, hasConflicts: Bool? = false,
        isExcluded: Bool? = false, isSyncPaused: Bool = false, isPinned: Bool = false, lastOpened: Date? = nil, dateAdded: Date? = nil
    ) {
        self.kind = kind
        self.fileID = fileID
        self.size = size
        self.allocatedBytes = allocatedBytes
        self.modified = modified
        self.statusChanged = statusChanged
        self.linkCount = linkCount
        self.isDataless = isDataless
        self.isUbiquitous = isUbiquitous
        self.downloadingStatus = downloadingStatus
        self.isDownloading = isDownloading
        self.isUploaded = isUploaded
        self.isUploading = isUploading
        self.hasTransferError = hasTransferError
        self.hasConflicts = hasConflicts
        self.isExcluded = isExcluded
        self.isSyncPaused = isSyncPaused
        self.isPinned = isPinned
        self.lastOpened = lastOpened
        self.dateAdded = dateAdded
    }

    /// Whether the contents are only in the cloud.
    public var isCloudOnly: Bool { isDataless || downloadingStatus == .notDownloaded }

    /// Whether another look at the same path found the same, unchanged file.
    public func isUnchanged(since earlier: CloudSpaceFacts) -> Bool {
        fileID == earlier.fileID && size == earlier.size && modified == earlier.modified && statusChanged == earlier.statusChanged
    }

    /// The last time somebody worked with the file: opened, changed, or put it here.
    public var lastUsed: Date { max(lastOpened ?? dateAdded ?? modified, modified) }
}

/// Why the local copy of a file stays (DEV-211).
public enum CloudSpaceObstacle: String, Hashable, Sendable, CaseIterable {
    /// The item is gone.
    case missing
    /// The item is not in a cloud folder, or the cloud does not sync it.
    case notInCloud
    /// Not a plain file: a link, or a file with several names.
    case notAPlainFile
    /// The provider does not say whether the file is uploaded.
    case unknownStatus
    /// Always Keep on This Device is on for the file or a folder above it.
    case keptOnDevice
    /// Don't Sync This Item is on.
    case excluded
    /// Another version of the file exists; the user has to choose.
    case conflict
    /// An upload or download failed.
    case transferError
    /// Syncing is paused.
    case syncPaused
    /// The file is uploading or waits for it.
    case notUploaded
    /// The file is downloading, or a newer version is in the cloud.
    case downloading
    /// The file changed a moment ago, or while it was checked.
    case justChanged
    /// An app has the file open.
    case open
    /// Another file of the same package has to stay, and a package is not torn apart.
    case partOfPackage

    /// Whether it is worth looking again later. The others stay until the user does something.
    public var isTemporary: Bool {
        switch self {
        case .conflict, .transferError, .syncPaused, .notUploaded, .downloading, .justChanged, .open, .partOfPackage, .unknownStatus: true
        case .missing, .notInCloud, .notAPlainFile, .keptOnDevice, .excluded: false
        }
    }

    /// The reason in plain words: "is not uploaded yet".
    public var text: String {
        switch self {
        case .missing: loc("cloudSpace.obstacle.missing")
        case .notInCloud: loc("cloudSpace.obstacle.notInCloud")
        case .notAPlainFile: loc("cloudSpace.obstacle.notAPlainFile")
        case .unknownStatus: loc("cloudSpace.obstacle.unknownStatus")
        case .keptOnDevice: loc("cloudSpace.obstacle.keptOnDevice")
        case .excluded: loc("cloudSpace.obstacle.excluded")
        case .conflict: loc("cloudSpace.obstacle.conflict")
        case .transferError: loc("cloudSpace.obstacle.transferError")
        case .syncPaused: loc("cloudSpace.obstacle.syncPaused")
        case .notUploaded: loc("cloudSpace.obstacle.notUploaded")
        case .downloading: loc("cloudSpace.obstacle.downloading")
        case .justChanged: loc("cloudSpace.obstacle.justChanged")
        case .open: loc("cloudSpace.obstacle.open")
        case .partOfPackage: loc("cloudSpace.obstacle.partOfPackage")
        }
    }
}

/// Decides whether the local copy of a file may be freed (DEV-211). This is data the user may
/// have only once, so every condition has to be known and met; the first one that is not is the
/// reason the file stays. Pure, so that every condition is tested.
public enum CloudSpaceGuard {
    /// How long a file must not have changed.
    public static let quietTime: TimeInterval = 60

    /// Why the file stays; `nil` when it may be freed. `openFiles` are the files any app has open
    /// (`nil`: could not be found out).
    public static func obstacle(for facts: CloudSpaceFacts, openFiles: Set<CloudFileID>?, now: Date) -> CloudSpaceObstacle? {
        guard facts.kind == .file, facts.linkCount == 1 else { return .notAPlainFile }
        if facts.isExcluded == true { return .excluded }
        guard let isUbiquitous = facts.isUbiquitous else { return .unknownStatus }
        guard isUbiquitous else { return .notInCloud }
        if facts.isPinned { return .keptOnDevice }
        if facts.hasConflicts == true { return .conflict }
        if facts.hasTransferError { return .transferError }
        if facts.isSyncPaused { return .syncPaused }
        if facts.isUploading == true || facts.isUploaded == false { return .notUploaded }
        if facts.isDownloading == true || facts.downloadingStatus == .downloaded { return .downloading }
        guard facts.isUploaded == true, facts.isUploading == false, facts.hasConflicts == false, facts.isDownloading == false,
              facts.downloadingStatus == .current else { return .unknownStatus }
        if now.timeIntervalSince(max(facts.modified, facts.statusChanged)) < quietTime { return .justChanged }
        guard let openFiles else { return .unknownStatus }
        return openFiles.contains(facts.fileID) ? .open : nil
    }
}
