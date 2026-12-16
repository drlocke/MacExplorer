import Foundation

/// One record of `trash-ledger.json`: where an item MacExplorer moved to the Trash came from
/// (DEV-095, DEV-098, DEV-099, DEVICES-G8). Paths are volume-relative and volumes are identified
/// by UUID, because mount points change ("/Volumes/KINGSTON 1"); records stay while their volume
/// is disconnected.
public struct TrashRecord: Hashable, Codable, Sendable, Identifiable {
    /// The record identity.
    public var id: UUID
    /// The item's path inside the Trash, relative to the Trash volume's root
    /// (".Trashes/501/report.pdf", or "Users/alex/.Trash/report.pdf" on the startup volume).
    public var trashedPath: String
    /// The volume of the Trash that holds the item.
    public var trashVolumeUUID: String
    /// The original location of the item, relative to its volume's root.
    public var originalPath: String
    /// The volume the item came from.
    public var originalVolumeUUID: String
    /// The original name (the Trash may have renamed the item to avoid a collision).
    public var originalName: String
    /// When the item was moved to the Trash (Date deleted column).
    public var dateDeleted: Date
    /// The size recorded at deletion (folders included, like the Recycle Bin).
    public var size: Int64?
    /// Whether the item is a folder.
    public var isDirectory: Bool
    /// The file resource identifier inside the Trash.
    public var fileResourceIdentifier: UInt64?

    /// A ledger record.
    public init(
        id: UUID = UUID(),
        trashedPath: String,
        trashVolumeUUID: String,
        originalPath: String,
        originalVolumeUUID: String,
        originalName: String? = nil,
        dateDeleted: Date,
        size: Int64? = nil,
        isDirectory: Bool = false,
        fileResourceIdentifier: UInt64? = nil
    ) {
        self.id = id
        self.trashedPath = Self.relative(trashedPath)
        self.trashVolumeUUID = trashVolumeUUID
        self.originalPath = Self.relative(originalPath)
        self.originalVolumeUUID = originalVolumeUUID
        self.originalName = originalName ?? (originalPath as NSString).lastPathComponent
        self.dateDeleted = dateDeleted
        self.size = size
        self.isDirectory = isDirectory
        self.fileResourceIdentifier = fileResourceIdentifier
    }

    /// A record from absolute paths and the volumes' mount points.
    public init(
        trashedAbsolutePath: String,
        trashVolumeRoot: String,
        trashVolumeUUID: String,
        originalAbsolutePath: String,
        originalVolumeRoot: String,
        originalVolumeUUID: String,
        dateDeleted: Date,
        size: Int64? = nil,
        isDirectory: Bool = false,
        fileResourceIdentifier: UInt64? = nil
    ) {
        self.init(
            trashedPath: Self.volumeRelativePath(trashedAbsolutePath, volumeRoot: trashVolumeRoot),
            trashVolumeUUID: trashVolumeUUID,
            originalPath: Self.volumeRelativePath(originalAbsolutePath, volumeRoot: originalVolumeRoot),
            originalVolumeUUID: originalVolumeUUID,
            originalName: (originalAbsolutePath as NSString).lastPathComponent,
            dateDeleted: dateDeleted,
            size: size,
            isDirectory: isDirectory,
            fileResourceIdentifier: fileResourceIdentifier
        )
    }

    /// `path` relative to `volumeRoot` (both absolute POSIX paths).
    public static func volumeRelativePath(_ path: String, volumeRoot: String) -> String {
        let path = Location.normalizedPath(path)
        let root = Location.normalizedPath(volumeRoot)
        if root == "/" { return String(path.dropFirst()) }
        if path == root { return "" }
        if path.hasPrefix(root + "/") { return String(path.dropFirst(root.count + 1)) }
        return String(path.drop { $0 == "/" })
    }

    private static func relative(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: true).joined(separator: "/")
    }

    /// The absolute path of a volume-relative path on a volume mounted at `volumeRoot`.
    public static func absolutePath(_ relativePath: String, volumeRoot: String) -> String {
        let root = Location.normalizedPath(volumeRoot)
        guard !relativePath.isEmpty else { return root }
        return root == "/" ? "/" + relativePath : root + "/" + relativePath
    }

    /// The item's current absolute path in the Trash, given the Trash volume's mount point.
    public func trashedAbsolutePath(volumeRoot: String) -> String {
        Self.absolutePath(trashedPath, volumeRoot: volumeRoot)
    }

    /// The original absolute path, given the original volume's mount point.
    public func originalAbsolutePath(volumeRoot: String) -> String {
        Self.absolutePath(originalPath, volumeRoot: volumeRoot)
    }

    /// The folder the item came from (the Original location column, DEV-098).
    public func originalFolderPath(volumeRoot: String) -> String {
        (originalAbsolutePath(volumeRoot: volumeRoot) as NSString).deletingLastPathComponent
    }

    /// Whether restoring needs a volume that is not mounted ("The original location of “X” is
    /// on “Disk”, which isn't connected.", DEV-099).
    public func needsDisconnectedVolume(mountedVolumeUUIDs: Set<String>) -> Bool {
        !mountedVolumeUUIDs.contains(originalVolumeUUID)
    }

    /// The records whose items are on a mounted volume (the Trash view shows only those,
    /// DEVICES-G8), and the disconnected ones grouped by volume UUID (the footer note).
    public static func partition(_ records: [TrashRecord], mountedVolumeUUIDs: Set<String>) -> (connected: [TrashRecord], disconnected: [String: [TrashRecord]]) {
        var connected: [TrashRecord] = []
        var disconnected: [String: [TrashRecord]] = [:]
        for record in records {
            if mountedVolumeUUIDs.contains(record.trashVolumeUUID) {
                connected.append(record)
            } else {
                disconnected[record.trashVolumeUUID, default: []].append(record)
            }
        }
        return (connected, disconnected)
    }
}

/// What Delete does on a volume (DEV-101, DEVICES-G6, OPS-075, OPS-078).
public enum TrashPolicy {
    /// The effective delete behaviour.
    public enum Mode: Hashable, Sendable {
        /// Move to the Trash (undoable).
        case moveToTrash
        /// Delete immediately with the permanent-delete confirmation, no undo.
        case deleteImmediately(Reason)
        /// The volume has no Trash: ask "“%@” can't be moved to the Trash. Do you want to delete it
        /// immediately?" (OPS-078).
        case askToDeleteImmediately
    }

    /// Why an item is deleted immediately.
    public enum Reason: String, Hashable, Sendable {
        /// `files.trash.removeImmediately[volumeUUID]` is on.
        case volumeSetting
        /// `files.trash.removableDrives = deleteImmediately` on a removable drive.
        case removableDrive
    }

    /// The mode for a volume: the per-volume override wins, then the removable-drive class, then
    /// the volume's trash capability.
    public static func effectiveMode(volumeUUID: String?, isRemovable: Bool, hasTrash: Bool, settings: AppSettings) -> Mode {
        if let volumeUUID, let override = settings.files.removesImmediately(onVolume: volumeUUID) {
            if override { return .deleteImmediately(.volumeSetting) }
            return hasTrash ? .moveToTrash : .askToDeleteImmediately
        }
        if isRemovable, settings.files.trashRemovableDrives == .deleteImmediately {
            return .deleteImmediately(.removableDrive)
        }
        return hasTrash ? .moveToTrash : .askToDeleteImmediately
    }

    /// Whether Move to Trash asks first: only with `files.confirmTrash` (D-10); permanent deletes
    /// always ask.
    public static func confirmsDeletion(mode: Mode, settings: AppSettings) -> Bool {
        switch mode {
        case .moveToTrash: settings.files.confirmTrash
        case .deleteImmediately, .askToDeleteImmediately: true
        }
    }

    /// The Trash size limit in bytes (`files.trash.maxSizeGB`, gigabytes per `view.sizeUnits`,
    /// D-02), or `nil` without a limit.
    public static func sizeLimitInBytes(settings: AppSettings) -> Int64? {
        guard let gigabytes = settings.files.trashMaxSizeGB else { return nil }
        let unit: Int64 = settings.view.sizeUnits == .binary ? 1 << 30 : 1_000_000_000
        return Int64(gigabytes) * unit
    }

    /// The oldest records (by Date deleted) to delete so the Trash drops below `limit` bytes
    /// ("Delete Oldest Items", DEV-101). Records without a size count as 0.
    public static func recordsToDelete(_ records: [TrashRecord], totalBytes: Int64, limit: Int64) -> [TrashRecord] {
        guard totalBytes > limit else { return [] }
        var excess = totalBytes - limit
        var result: [TrashRecord] = []
        for record in records.sorted(by: { ($0.dateDeleted, $0.trashedPath) < ($1.dateDeleted, $1.trashedPath) }) {
            guard excess >= 0 else { break }
            result.append(record)
            excess -= record.size ?? 0
        }
        return result
    }
}
