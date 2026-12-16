import Darwin
import ExplorerCore
import Foundation

/// One trash folder (PANE-012, DEV-094, DEVICES-G11).
public struct TrashRoot: Sendable, Hashable {
    /// Whose trash it is.
    public enum Kind: Sendable, Hashable {
        /// The current user's home trash (`~/.Trash`).
        case home
        /// The current user's trash on another volume (`/Volumes/X/.Trashes/<uid>`).
        case volume
        /// Another user's or another Mac's trash on an external drive (`.Trashes/<other uid>`).
        case otherUser(uid: UInt32)
        /// A Windows Recycle Bin (`$RECYCLE.BIN\<SID>`).
        case windowsRecycleBin(sid: String)

        /// Items of other users, other Macs and Windows (the "Items deleted on other computers" group).
        public var isOtherComputer: Bool {
            switch self {
            case .home, .volume: false
            case .otherUser, .windowsRecycleBin: true
            }
        }
    }

    /// The trash folder.
    public var url: URL
    public var kind: Kind
    /// The mount point of the volume that holds it ("/" for the startup disk).
    public var volumeRoot: URL
    /// The volume name ("KINGSTON").
    public var volumeName: String
    /// `volumeUUIDString` of the volume (ledger records refer to it).
    public var volumeUUID: String?

    public init(url: URL, kind: Kind, volumeRoot: URL, volumeName: String, volumeUUID: String?) {
        self.url = url
        self.kind = kind
        self.volumeRoot = volumeRoot
        self.volumeName = volumeName
        self.volumeUUID = volumeUUID
    }

    /// The label of an other-computer group row: "Deleted on another Mac (user 501)" /
    /// „Auf einem anderen Mac gelöscht (Benutzer 501)“, "Deleted on Windows" / „Unter Windows gelöscht“.
    public var otherComputerLabel: String? {
        switch kind {
        case .home, .volume: nil
        case .otherUser(let uid): loc("fs.trash.deletedOnAnotherMac \(Int64(uid))")
        case .windowsRecycleBin: loc("fs.trash.deletedOnWindows")
        }
    }
}

/// Finds the trash folders of the current user on every mounted local volume.
public protocol TrashRootLocating: Sendable {
    /// The trash folders. `includesOtherComputers` adds other users' `.Trashes/<uid>` folders
    /// and Windows `$RECYCLE.BIN\<SID>` folders of external drives (DEVICES-G11).
    func roots(includesOtherComputers: Bool) -> [TrashRoot]
}

/// The production locator: `~/.Trash` plus `/Volumes/<X>/.Trashes/<uid>` for every mounted
/// local volume, found with `FileManager.url(for: .trashDirectory, in: .userDomainMask,
/// appropriateFor: volumeURL, create: false)`. Error 3328 or `ENOENT` means "no trash yet" =
/// empty; a scan never creates a trash folder. The `.Trashes` root of APFS volumes is not
/// listable, so `<uid>` is opened directly; other uids and Windows bins are only looked for when
/// asked.
public struct SystemTrashRootLocator: TrashRootLocating {
    let userID: uid_t
    let homeTrash: @Sendable () -> URL?
    let volumes: @Sendable () -> [VolumeClassifier.MountFacts]

    public init(
        userID: uid_t = getuid(),
        homeTrash: @escaping @Sendable () -> URL? = {
            try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        },
        volumes: @escaping @Sendable () -> [VolumeClassifier.MountFacts] = { VolumeClassifier.mountedVolumes() }
    ) {
        self.userID = userID
        self.homeTrash = homeTrash
        self.volumes = volumes
    }

    public func roots(includesOtherComputers: Bool) -> [TrashRoot] {
        BlockingCallGuard.check()
        var roots: [TrashRoot] = []
        if let home = homeTrash() {
            let info = VolumeFacts.of(path: "/")
            roots.append(TrashRoot(url: home.standardizedFileURL, kind: .home, volumeRoot: URL(filePath: "/", directoryHint: .isDirectory),
                                   volumeName: info.name, volumeUUID: VolumeFacts.of(path: POSIX.path(home)).uuid))
        }
        for facts in volumes() where facts.isLocal && !facts.isHiddenFromBrowsing && Location.path(facts.mountPoint, isInside: "/Volumes") {
            let volumeURL = URL(filePath: facts.mountPoint, directoryHint: .isDirectory)
            let info = VolumeFacts.of(path: facts.mountPoint)
            let own = (try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: volumeURL, create: false))
                ?? volumeURL.appending(components: ".Trashes", String(userID), directoryHint: .isDirectory) // posix-name: uid folder
            if POSIX.exists(POSIX.path(own)) {
                roots.append(TrashRoot(url: own, kind: .volume, volumeRoot: volumeURL, volumeName: info.name, volumeUUID: info.uuid))
            }
            if includesOtherComputers {
                roots += Self.otherComputerRoots(volumeRoot: volumeURL, volumeName: info.name, volumeUUID: info.uuid, userID: userID)
            }
        }
        return roots
    }

    /// Other uids' trash folders and Windows Recycle Bins on a volume.
    public static func otherComputerRoots(volumeRoot: URL, volumeName: String, volumeUUID: String?, userID: uid_t) -> [TrashRoot] {
        var roots: [TrashRoot] = []
        let root = POSIX.path(volumeRoot)
        if let entries = try? POSIX.directoryEntries(POSIX.child(Location.normalizedPath(root), ".Trashes")) {
            for entry in entries {
                guard let uid = UInt32(entry.name), uid != userID else { continue }
                let url = volumeRoot.appending(components: ".Trashes", entry.name, directoryHint: .isDirectory) // posix-name: readdir
                roots.append(TrashRoot(url: url, kind: .otherUser(uid: uid), volumeRoot: volumeRoot, volumeName: volumeName, volumeUUID: volumeUUID))
            }
        }
        if let entries = try? POSIX.directoryEntries(POSIX.child(Location.normalizedPath(root), "$RECYCLE.BIN")) {
            for entry in entries where entry.name.hasPrefix("S-1-") {
                let url = volumeRoot.appending(components: "$RECYCLE.BIN", entry.name, directoryHint: .isDirectory) // posix-name: readdir
                roots.append(TrashRoot(url: url, kind: .windowsRecycleBin(sid: entry.name), volumeRoot: volumeRoot, volumeName: volumeName,
                                       volumeUUID: volumeUUID))
            }
        }
        return roots.sorted { $0.url.path < $1.url.path }
    }
}

/// Fixed roots (tests and injected configurations).
public struct FixedTrashRootLocator: TrashRootLocating {
    public var ownRoots: [TrashRoot]
    public var otherComputerRoots: [TrashRoot]

    public init(ownRoots: [TrashRoot], otherComputerRoots: [TrashRoot] = []) {
        self.ownRoots = ownRoots
        self.otherComputerRoots = otherComputerRoots
    }

    public func roots(includesOtherComputers: Bool) -> [TrashRoot] {
        ownRoots + (includesOtherComputers ? otherComputerRoots : [])
    }
}

/// Where a trashed item's original location came from.
public enum TrashOriginSource: String, Sendable, Hashable {
    /// MacExplorer's trash ledger.
    case ledger
    /// Finder's `.DS_Store` put-back record (`ptbL`/`ptbN`).
    case finderPutBack
    /// A Windows `$I` file.
    case windowsInfo
    /// Unknown ("Unknown" / „Unbekannt“).
    case unknown
}

/// One item in a trash folder (DEV-098 columns Original Location and Date Deleted).
public struct TrashItem: Sendable, Hashable {
    /// The item as it is stored in the trash; ``FileItem/displayName`` is the original name and
    /// `extra` carries `originalLocation` (the full original folder path, `.none` when unknown)
    /// and `dateDeleted`.
    public var item: FileItem
    public var root: TrashRoot
    /// The original name (the Trash may have renamed the item to avoid a collision).
    public var originalName: String
    /// The original folder (absolute POSIX path), `nil` when unknown.
    public var originalFolderPath: String?
    /// Where the item goes on Restore (absolute POSIX path), `nil` when unknown.
    public var restorePath: String?
    public var dateDeleted: Date?
    public var originSource: TrashOriginSource
    /// The ledger record, when MacExplorer trashed the item.
    public var record: TrashRecord?
    /// The Windows `$I` file of a Recycle Bin item (Restore removes both).
    public var windowsInfoURL: URL?

    /// An item; ``TrashInventory`` builds them from its scans, other packages' tests use this
    /// initializer for fakes.
    public init(
        item: FileItem, root: TrashRoot, originalName: String, originalFolderPath: String? = nil, restorePath: String? = nil,
        dateDeleted: Date? = nil, originSource: TrashOriginSource, record: TrashRecord? = nil, windowsInfoURL: URL? = nil
    ) {
        self.item = item
        self.root = root
        self.originalName = originalName
        self.originalFolderPath = originalFolderPath
        self.restorePath = restorePath
        self.dateDeleted = dateDeleted
        self.originSource = originSource
        self.record = record
        self.windowsInfoURL = windowsInfoURL
    }

    /// The item was deleted by another user, on another Mac or on Windows (the "Items deleted on
    /// other computers" group): restoring it asks once for confirmation, and a Windows item takes
    /// its ``windowsInfoURL`` with it (DEVICES-G11; ExplorerOperations' `RestoreItem`).
    public var isFromOtherComputer: Bool { root.kind.isOtherComputer }

    /// The Original Location cell: `~`-abbreviated folder, "Unknown" / „Unbekannt“ otherwise;
    /// Windows items show the path as written.
    public func originalLocationText(homeDirectory: String = NSHomeDirectory()) -> String {
        guard let folder = originalFolderPath else { return TrashInventory.unknownOriginText }
        if originSource == .windowsInfo { return folder }
        let home = Location.normalizedPath(homeDirectory)
        if folder == home { return "~" }
        if folder.hasPrefix(home + "/") { return "~" + folder.dropFirst(home.count) }
        return folder
    }
}

/// A scan of every trash folder (DEV-094, DEVICES-G8, DEVICES-G11).
public struct TrashSnapshot: Sendable, Hashable {
    /// The current user's items on connected volumes.
    public var items: [TrashItem]
    /// Items of other users, other Macs and Windows (only when requested).
    public var otherComputerItems: [TrashItem]
    /// Trash folders that exist but could not be read ("The Trash items on “X” can't be read.");
    /// the home trash needs Full Disk Access (DEV-106).
    public var unreadableRoots: [TrashRoot]
    /// Ledger records of volumes that are not connected, by trash volume UUID (the footer note).
    public var disconnectedRecords: [String: [TrashRecord]]
    /// The scanned roots.
    public var roots: [TrashRoot]

    /// A snapshot; ``TrashInventory`` builds them from its scans, other packages' tests use this
    /// initializer for fakes.
    public init(items: [TrashItem] = [], otherComputerItems: [TrashItem] = [], unreadableRoots: [TrashRoot] = [],
                disconnectedRecords: [String: [TrashRecord]] = [:], roots: [TrashRoot] = []) {
        self.items = items
        self.otherComputerItems = otherComputerItems
        self.unreadableRoots = unreadableRoots
        self.disconnectedRecords = disconnectedRecords
        self.roots = roots
    }

    /// Whether the Trash icon shows empty (PANE-012): no item on any connected volume.
    public var isEmpty: Bool { items.isEmpty }

    /// The total logical size of the connected items (folders count when their size is known).
    public var totalSize: Int64 { items.reduce(0) { $0 + ($1.item.size ?? $1.record?.size ?? 0) } }

    /// The footer text for a disconnected volume: "3 items on “KINGSTON” aren't shown because
    /// the drive isn't connected." (DEVICES-G8).
    public static func disconnectedNote(count: Int, volumeName: String) -> String {
        loc("fs.trash.disconnectedNote \(Int64(count)) \(volumeName)")
    }
}

/// The contents of every trash folder of every mounted volume, with the original locations
/// (PANE-012, DEV-094, DEV-098, DEVICES-G8, DEVICES-G11).
///
/// Original Location = ledger record → Finder `.DS_Store` of that trash (`ptbL` + `ptbN`) →
/// Unknown. Date Deleted = ledger → the item's date added to the trash folder
/// (`ATTR_CMN_ADDEDTIME`; nil on FAT/exFAT). Roots and the ledger are injected, so tests never
/// touch the user's Trash.
public final class TrashInventory: Sendable {
    let locator: any TrashRootLocating
    let ledger: @Sendable () async -> [TrashRecord]
    let lister: DirectoryLister
    let volumeRootForUUID: @Sendable (String) -> String?
    let scheduler: IOScheduler

    /// Creates an inventory. `ledger` supplies MacExplorer's trash records (ExplorerOperations'
    /// `TrashLedger`); `volumeRootForUUID` maps a volume UUID to its current mount point (records
    /// are volume-relative because mount points change, "/Volumes/KINGSTON 1").
    public init(
        locator: any TrashRootLocating = SystemTrashRootLocator(),
        ledger: @escaping @Sendable () async -> [TrashRecord] = { [] },
        volumeRootForUUID: @escaping @Sendable (String) -> String? = { TrashInventory.mountedVolumeRoot(forUUID: $0) },
        scheduler: IOScheduler = .shared,
        lister: DirectoryLister? = nil
    ) {
        self.locator = locator
        self.ledger = ledger
        self.volumeRootForUUID = volumeRootForUUID
        self.scheduler = scheduler
        self.lister = lister ?? DirectoryLister(scheduler: scheduler)
    }

    /// "Unknown" / „Unbekannt“ (Original Location without record).
    public static var unknownOriginText: String { loc("fs.trash.unknownOrigin") }
    /// "Trash" / „Papierkorb“ (the navigation-pane node and the location title; Core's name).
    public static var trashTitle: String { Location.trash.virtualDisplayName ?? "" }
    /// "Items deleted on other computers" / „Auf anderen Computern gelöschte Objekte“.
    public static var otherComputersGroupTitle: String { loc("fs.trash.otherComputersGroup") }
    /// "Items on drives that aren't connected aren't affected." (Empty Trash confirmation).
    public static var disconnectedItemsUnaffectedText: String { loc("fs.trash.disconnectedUnaffected") }

    /// "The Trash items on “X” can't be read." / „Die Papierkorbobjekte auf „X“ können nicht gelesen werden.“
    public static func unreadableRootText(volumeName: String) -> String {
        loc("fs.trash.unreadableRoot \(volumeName)")
    }

    /// The trash folders (blocking locator call on the trash lane).
    public func roots(includesOtherComputers: Bool = false) async -> [TrashRoot] {
        let locator = locator
        return (try? await scheduler.run(.trash) { locator.roots(includesOtherComputers: includesOtherComputers) }) ?? []
    }

    /// Scans every trash folder.
    public func scan(includesOtherComputers: Bool = false) async -> TrashSnapshot {
        let records = await ledger()
        let roots = await roots(includesOtherComputers: includesOtherComputers)
        var snapshot = TrashSnapshot(items: [], otherComputerItems: [], unreadableRoots: [], disconnectedRecords: [:], roots: roots)
        let mountedUUIDs = Set(roots.compactMap(\.volumeUUID))
        let partition = TrashRecord.partition(records, mountedVolumeUUIDs: mountedUUIDs)
        snapshot.disconnectedRecords = partition.disconnected
        for root in roots {
            if Task.isCancelled { break }
            do {
                let items = try await scanRoot(root, records: partition.connected)
                if root.kind.isOtherComputer {
                    snapshot.otherComputerItems += items
                } else {
                    snapshot.items += items
                }
            } catch {
                snapshot.unreadableRoots.append(root)
                Log.fs.info("Trash folder \(POSIX.path(root.url), privacy: .private) unreadable: \(ExplorerError(error).kind.classID, privacy: .public)")
            }
        }
        return snapshot
    }

    /// Whether every trash folder is empty (the navigation-pane icon, PANE-012); unreadable
    /// folders count as empty.
    public func isEmpty() async -> Bool {
        let roots = await roots()
        for root in roots {
            let hasItems = (try? await scheduler.run(.trash, for: root.url) { TrashInventory.containsItems(POSIX.path(root.url)) }) ?? false
            if hasItems { return false }
        }
        return true
    }

    /// Whether a trash folder holds an item other than metadata files.
    static func containsItems(_ path: String) -> Bool {
        guard let entries = try? POSIX.directoryEntries(path) else { return false }
        return entries.contains { !ProtectedItems.isMetadataName($0.name) && !$0.name.hasPrefix("$I") }
    }

    /// Streams a signal whenever a trash folder changes (FSEvents on every root).
    public func changes() async -> AsyncStream<Void> {
        let roots = await roots()
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let tasks = roots.map { root in
            Task.detached(priority: .utility) {
                for await _ in DirectoryWatcher.watch(root.url, options: DirectoryWatcherOptions(mechanism: .fileSystemEvents)) {
                    continuation.yield(())
                }
            }
        }
        continuation.onTermination = { _ in tasks.forEach { $0.cancel() } }
        return stream
    }

    // MARK: - Scanning one root

    func scanRoot(_ root: TrashRoot, records: [TrashRecord]) async throws -> [TrashItem] {
        let items = try await lister.items(in: root.url, options: ListingOptions(includesHiddenItems: true, presentsLegacyCloudPlaceholders: false))
        let rootPath = Location.normalizedPath(POSIX.path(root.url))
        let volumeRoot = Location.normalizedPath(POSIX.path(root.volumeRoot))
        if case .windowsRecycleBin = root.kind {
            return try await scheduler.run(.trash, for: root.url) {
                Self.windowsItems(items, root: root, rootPath: rootPath, volumeRoot: volumeRoot)
            }
        }
        let rootRecords = records.filter { root.volumeUUID == nil || $0.trashVolumeUUID == root.volumeUUID }
        let candidates = items.filter { !ProtectedItems.isMetadataName($0.name) }
        // The Finder records and the file IDs of items without a path match are read on the
        // trash lane (one `.DS_Store` read per folder, one `lstat` per unmatched item).
        let (putBack, matches) = try await scheduler.run(.trash, for: root.url) { () -> ([String: DSStoreReader.PutBack], [ItemID: TrashRecord]) in
            let putBack = DSStoreReader(contentsOf: URL(filePath: POSIX.child(rootPath, ".DS_Store"))).putBackLocations
            var byPath: [String: TrashRecord] = [:]
            var byFileID: [UInt64: TrashRecord] = [:]
            for record in rootRecords {
                byPath[Location.normalizedPath(record.trashedAbsolutePath(volumeRoot: volumeRoot))] = record
                if let id = record.fileResourceIdentifier { byFileID[id] = record }
            }
            var matches: [ItemID: TrashRecord] = [:]
            for item in candidates {
                let path = Location.normalizedPath(POSIX.path(item.url))
                if let record = byPath[path] {
                    matches[item.id] = record
                } else if !byFileID.isEmpty, let identity = try? FileIdentity.of(path: path), let record = byFileID[identity.inode] {
                    matches[item.id] = record
                }
            }
            return (putBack, matches)
        }
        return candidates.map { item in
            makeTrashItem(item, root: root, record: matches[item.id], putBack: putBack[item.name], volumeRoot: volumeRoot)
        }
    }

    private func makeTrashItem(_ item: FileItem, root: TrashRoot, record: TrashRecord?, putBack: DSStoreReader.PutBack?,
                               volumeRoot: String) -> TrashItem {
        var presented = item
        var originalName = item.name
        var originalFolder: String?
        var restorePath: String?
        var source = TrashOriginSource.unknown
        if let record {
            let originalRoot = volumeRootForUUID(record.originalVolumeUUID) ?? (record.originalVolumeUUID == record.trashVolumeUUID ? volumeRoot : nil)
            originalName = record.originalName
            if let originalRoot {
                originalFolder = record.originalFolderPath(volumeRoot: originalRoot)
                restorePath = record.originalAbsolutePath(volumeRoot: originalRoot)
            }
            source = .ledger
        } else if let putBack, let path = putBack.originalPath(volumeRoot: volumeRoot, trashedName: item.name) {
            originalName = putBack.originalName ?? item.name
            originalFolder = POSIX.parent(path)
            restorePath = path
            source = .finderPutBack
        }
        let dateDeleted = record?.dateDeleted ?? item.dateAdded
        presented.displayName = FileNameCodec.display(originalName)
        presented.extra[.originalLocation] = originalFolder.map(PropertyValue.string) ?? PropertyValue.none
        presented.extra[.dateDeleted] = dateDeleted.map(PropertyValue.date) ?? PropertyValue.none
        if presented.size == nil, let size = record?.size { presented.size = size }
        return TrashItem(item: presented, root: root, originalName: originalName, originalFolderPath: originalFolder, restorePath: restorePath,
                         dateDeleted: dateDeleted, originSource: source, record: record, windowsInfoURL: nil)
    }

    static func windowsItems(_ items: [FileItem], root: TrashRoot, rootPath: String, volumeRoot: String) -> [TrashItem] {
        var result: [TrashItem] = []
        for item in items where item.name.hasPrefix("$R") {
            guard let infoName = RecycleBinInfo.infoName(forItemName: item.name) else { continue }
            let infoPath = POSIX.child(rootPath, infoName)
            let info = FileHandle(forReadingAtPath: infoPath).flatMap { handle -> RecycleBinInfo? in
                defer { try? handle.close() }
                return (try? handle.read(upToCount: 64 * 1024)).flatMap(RecycleBinInfo.init(data:))
            }
            var presented = item
            let originalName = info?.originalName ?? item.name
            presented.displayName = FileNameCodec.display(originalName)
            presented.extra[.originalLocation] = info.map { PropertyValue.string($0.originalFolder) } ?? PropertyValue.none
            presented.extra[.dateDeleted] = info.map { PropertyValue.date($0.dateDeleted) } ?? PropertyValue.none
            if presented.size == nil, let size = info?.size { presented.size = size }
            result.append(TrashItem(
                item: presented, root: root, originalName: originalName, originalFolderPath: info?.originalFolder,
                restorePath: info?.restorePath(volumeRoot: volumeRoot), dateDeleted: info?.dateDeleted,
                originSource: info == nil ? .unknown : .windowsInfo, record: nil,
                windowsInfoURL: info == nil ? nil : URL(filePath: infoPath)
            ))
        }
        return result
    }

    /// The mount point of the mounted volume with `uuid` (mount table plus volume UUIDs).
    public static func mountedVolumeRoot(forUUID uuid: String) -> String? {
        for facts in VolumeClassifier.mountedVolumes() where facts.isLocal {
            if VolumeFacts.of(path: facts.mountPoint).uuid == uuid {
                return facts.mountPoint == "/System/Volumes/Data" ? "/" : facts.mountPoint
            }
        }
        return nil
    }
}

/// Volume name and UUID from URL resource values (blocking; removed from the URL cache).
enum VolumeFacts {
    static func of(path: String) -> (name: String, uuid: String?) {
        var url = URL(filePath: path, directoryHint: .isDirectory)
        defer { url.removeAllCachedResourceValues() }
        let values = try? url.resourceValues(forKeys: [.volumeNameKey, .volumeLocalizedNameKey, .volumeUUIDStringKey])
        return (values?.volumeLocalizedName ?? values?.volumeName ?? POSIX.lastComponent(path), values?.volumeUUIDString)
    }
}
