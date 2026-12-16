import Darwin
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// Turns file-system attributes into ``FileItem`` snapshots (NAV-003, DEV-115, VIEWS-G271).
///
/// Two entry points:
/// - the listing path (``DirectoryLister``) builds T0 + T1 items from bulk attributes without
///   any per-item I/O (the only exception is the target kind of symbolic links on local
///   volumes, one `stat` per link, so links to folders sort with folders, VIEW-044);
/// - ``item(at:details:)`` builds a complete snapshot of one item (T0, T1 and the T2 details
///   of ``ItemDetailKeys``) for Properties, the details pane and single-item refreshes.
///
/// Names: ``FileItem/name`` is the on-disk name; ``FileItem/displayName`` is its display form
/// (`FileNameCodec.display`, `:` shown as `/`). Localized names (`URLResourceValues.localizedName`)
/// are used only for localized system folders, `.localized` bundles and apps, and never on
/// network volumes (Appendix C `name`); they are T2. The extension is never hidden here; the
/// view hides it only when `view.showFileNameExtensions` is off (D-08), never because of
/// Finder's per-file flag.
public struct FileItemFactory: Sendable {
    /// The facts about the containing volume that shape the items of a listing.
    public struct VolumeContext: Sendable, Hashable {
        /// The volume is mounted read-only (items get ``ItemFlags/readOnly``).
        public var isReadOnly: Bool
        /// The network/slow-volume policy applies (VIEWS-G273): no per-item reads at all.
        public var usesNetworkPolicy: Bool

        public init(isReadOnly: Bool = false, usesNetworkPolicy: Bool = false) {
            self.isReadOnly = isReadOnly
            self.usesNetworkPolicy = usesNetworkPolicy
        }
    }

    /// T0 properties that can be copied into ``FileItem/extra`` by a listing when their
    /// columns are visible (DEV-060: only the keys of visible columns are prefetched).
    public static let listingExtraProperties: Set<PropertyKey> = [
        .owner, .group, .permissions, .hardLinkCount, .dateAttributesChanged,
    ]

    let types: TypeDescriptions
    let accounts: AccountNames
    let details: ItemDetailsLoader

    /// Creates a factory.
    public init(typeDescriptions: TypeDescriptions = .shared, accountNames: AccountNames = .shared,
                detailsLoader: ItemDetailsLoader = ItemDetailsLoader()) {
        types = typeDescriptions
        accounts = accountNames
        details = detailsLoader
    }

    // MARK: - Single items

    /// A complete snapshot of the item at `url` (blocking; call it on an I/O queue). Symbolic
    /// links and aliases describe themselves, not their targets.
    public func item(at url: URL, details keys: ItemDetailKeys = .all) throws(ExplorerError) -> FileItem {
        BlockingCallGuard.check()
        let path = Location.normalizedPath(POSIX.path(url))
        let record: AttributeRecord
        do {
            record = try AttributeList.record(atPath: path)
        } catch {
            // File systems without getattrlist support fall back to lstat.
            guard error.posixCode == ENOTSUP || error.posixCode == EINVAL else { throw error }
            record = AttributeRecord(name: POSIX.lastComponent(path), stat: try POSIX.lstat(path),
                                     userAccess: Self.userAccess(atPath: path))
        }
        let volume = Self.volumeContext(forPath: path)
        var item = makeItem(from: record, parentPath: POSIX.parent(path), volume: volume,
                            extraProperties: Self.listingExtraProperties, resolvesLinkTargetKinds: !volume.usesNetworkPolicy)
        if path == "/" || record.isMountPoint {
            item = Self.withVolumeRootName(item, url: URL(filePath: path, directoryHint: .isDirectory))
        }
        let loaded = details.details(for: item, keys: keys, usesNetworkPolicy: volume.usesNetworkPolicy)
        loaded.apply(to: &item)
        return item
    }

    /// Async form of ``item(at:details:)`` on the metadata lane of `scheduler`.
    public func item(at url: URL, details keys: ItemDetailKeys = .all, scheduler: IOScheduler) async throws -> FileItem {
        try await scheduler.run(.metadata, for: url) { try self.item(at: url, details: keys) }
    }

    // MARK: - Listing items

    /// Builds the T0 + T1 item for one bulk record in the folder `parentPath`.
    func makeItem(
        from record: AttributeRecord, parentPath: String, volume: VolumeContext,
        extraProperties: Set<PropertyKey>, resolvesLinkTargetKinds: Bool
    ) -> FileItem {
        let name = record.name
        let path = POSIX.child(parentPath, name)
        let fileExtension = (name as NSString).pathExtension
        let kind = Self.kind(of: record, fileExtension: fileExtension, types: types)
        let contentType = Self.contentType(kind: kind, fileExtension: fileExtension, types: types)
        var flags = Self.flags(of: record, name: name, path: path, kind: kind, volume: volume)
        if kind == .symlink, resolvesLinkTargetKinds, !volume.usesNetworkPolicy {
            var target = stat()
            if systemStat(path, &target) == 0, target.st_mode & S_IFMT == S_IFDIR { flags.insert(.linkTargetIsDirectory) }
        }
        let isContainerLike = kind == .folder || kind == .volume || kind == .package
        var extra: [PropertyKey: PropertyValue] = [:]
        if !extraProperties.isEmpty {
            if extraProperties.contains(.owner), let uid = record.ownerID { extra[.owner] = .string(accounts.userName(uid)) }
            if extraProperties.contains(.group), let gid = record.groupID { extra[.group] = .string(accounts.groupName(gid)) }
            if extraProperties.contains(.permissions), let mode = record.mode { extra[.permissions] = .string(PermissionString.string(mode: mode)) }
            if extraProperties.contains(.hardLinkCount), !record.isDirectory, let links = record.linkCount, links > 1 {
                extra[.hardLinkCount] = .integer(Int64(links))
            }
            if extraProperties.contains(.dateAttributesChanged), let changed = record.attributeModificationDate {
                extra[.dateAttributesChanged] = .date(changed)
            }
        }
        return FileItem(
            id: ItemID(rawValue: path),
            url: URL(filePath: path, directoryHint: isContainerLike ? .isDirectory : .notDirectory),
            name: name,
            displayName: FileNameCodec.display(name),
            kind: kind,
            contentType: contentType,
            typeDescription: types.typeDescription(kind: kind, name: name, contentType: contentType),
            size: isContainerLike ? nil : record.totalSize,
            allocatedSize: isContainerLike ? nil : record.allocatedSize,
            dateCreated: record.creationDate,
            dateModified: record.modificationDate,
            dateAccessed: record.accessDate,
            dateAdded: record.addedDate,
            flags: flags,
            cloudStatus: record.isDataless ? .cloudOnly : nil,
            extra: extra
        )
    }

    /// Builds the minimal item of a list-only folder (NAV-G026): names and the `d_type` kind
    /// only; every other column shows "—".
    func makeLimitedItem(name: String, directoryType: UInt8, parentPath: String) -> FileItem {
        let path = POSIX.child(parentPath, name)
        let kind: ItemKind = switch Int32(directoryType) {
        case DT_DIR: .folder
        case DT_LNK: .symlink
        default: .file
        }
        var flags: ItemFlags = [.unreadable]
        if name.hasPrefix(".") { flags.insert(.hidden) }
        if ProtectedItems.isProtected(name: name, path: path, bsdFlags: 0) { flags.insert(.system) }
        if PartialDownloadDetector.kind(name: name, isDirectory: kind == .folder) != nil { flags.insert(.partialDownload) }
        return FileItem(
            id: ItemID(rawValue: path),
            url: URL(filePath: path, directoryHint: kind == .folder ? .isDirectory : .notDirectory),
            name: name,
            displayName: FileNameCodec.display(name),
            kind: kind,
            contentType: nil,
            typeDescription: "",
            flags: flags
        )
    }

    /// The item presented for a legacy iCloud stub (DEV-074): the real name, cloud-only, the
    /// recorded logical size.
    func makePlaceholderItem(stub: LegacyCloudPlaceholder.Stub, stubRecord: AttributeRecord, parentPath: String) -> FileItem {
        let path = POSIX.child(parentPath, stub.name)
        let fileExtension = (stub.name as NSString).pathExtension
        let kind: ItemKind = stub.isDirectory ? .folder : .file
        let contentType = Self.contentType(kind: kind, fileExtension: fileExtension, types: types)
        var flags: ItemFlags = [.dataless]
        if stub.name.hasPrefix(".") { flags.insert(.hidden) }
        return FileItem(
            id: ItemID(rawValue: path),
            url: URL(filePath: path, directoryHint: stub.isDirectory ? .isDirectory : .notDirectory),
            name: stub.name,
            displayName: FileNameCodec.display(stub.name),
            kind: kind,
            contentType: contentType,
            typeDescription: types.typeDescription(kind: kind, name: stub.name, contentType: contentType),
            size: stub.isDirectory ? nil : stub.size,
            allocatedSize: stub.isDirectory ? nil : 0,
            dateCreated: stubRecord.creationDate,
            dateModified: stubRecord.modificationDate,
            dateAccessed: stubRecord.accessDate,
            dateAdded: stubRecord.addedDate,
            flags: flags,
            cloudStatus: .cloudOnly
        )
    }

    // MARK: - Classification (T1)

    static func kind(of record: AttributeRecord, fileExtension: String, types: TypeDescriptions) -> ItemKind {
        switch record.objectType {
        case .directory:
            if record.isMountPoint { return .volume }
            if record.finderInfo?.hasBundle == true || types.isPackageExtension(fileExtension) { return .package }
            return .folder
        case .symbolicLink:
            return .symlink
        case .regular:
            return record.finderInfo?.isAlias == true ? .alias : .file
        default:
            return .file
        }
    }

    static func contentType(kind: ItemKind, fileExtension: String, types: TypeDescriptions) -> UTType? {
        switch kind {
        case .folder, .archiveFolder: .folder
        case .volume: .volume
        case .package: types.folderType(forExtension: fileExtension) ?? .package
        case .symlink: .symbolicLink
        case .alias: .aliasFile
        case .file, .archiveEntry, .virtual: types.fileType(forExtension: fileExtension)
        }
    }

    static func flags(of record: AttributeRecord, name: String, path: String, kind: ItemKind, volume: VolumeContext) -> ItemFlags {
        var flags: ItemFlags = []
        let bsd = record.flags
        if name.hasPrefix(".") || bsd & FileFlags.userHidden != 0 || record.finderInfo?.isInvisible == true { flags.insert(.hidden) }
        if bsd & FileFlags.userImmutable != 0 { flags.insert(.locked) }
        if record.canWrite == false || volume.isReadOnly || bsd & FileFlags.systemImmutable != 0 { flags.insert(.readOnly) }
        if ProtectedItems.isProtected(name: name, path: path, bsdFlags: bsd) { flags.insert(.system) }
        if record.finderInfo?.hasHiddenExtension == true { flags.insert(.extensionHidden) }
        if kind == .package { flags.insert(.package) }
        if kind == .file, record.canExecute == true, let mode = record.mode, mode & 0o111 != 0 { flags.insert(.executable) }
        if bsd & FileFlags.systemDataless != 0 { flags.insert(.dataless) }
        if record.canRead == false { flags.insert(.unreadable) }
        if record.finderInfo?.hasCustomIcon == true { flags.insert(.customIcon) }
        if record.isMountPoint { flags.insert(.mountPoint) }
        if bsd & FileFlags.userCompressed != 0 { flags.insert(.compressed) }
        if BusyMarker.isBusy(finderInfo: record.finderInfo, creationDate: record.creationDate, isDirectory: record.isDirectory) {
            flags.insert(.busy)
        }
        // T1, from the name and kind only (MAC-G052): the Model shows the badge and Status
        // "Incomplete download" while no live foreign progress exists for the item.
        if PartialDownloadDetector.kind(name: name, isDirectory: kind == .folder || kind == .package) != nil { flags.insert(.partialDownload) }
        return flags
    }

    // MARK: - Volume facts

    /// The listing context of the volume holding `path` (`statfs`, no network round trip for
    /// local volumes; the kernel answers from its mount table).
    static func volumeContext(forPath path: String) -> VolumeContext {
        var info = statfs()
        guard systemStatfs(path, &info) == 0 else { return VolumeContext() }
        let readOnly = info.f_flags & UInt32(MNT_RDONLY) != 0
        let type = withUnsafeBytes(of: info.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let isLocal = info.f_flags & UInt32(MNT_LOCAL) != 0
        let slow = VolumeClassifier.slowFileSystemTypes.contains(type) || VolumeClassifier.networkFileSystemTypes.contains(type) || !isLocal
        // The sealed system volume is read-only but its items are not "read-only" for the user
        // in any actionable sense; the root folder is on the Data volume through firmlinks.
        return VolumeContext(isReadOnly: readOnly && path != "/", usesNetworkPolicy: slow)
    }

    /// The effective access of the current user as `ATTR_CMN_USERACCESS` bits.
    static func userAccess(atPath path: String) -> UInt32 {
        var bits: UInt32 = 0
        if POSIX.access(path, R_OK) { bits |= UInt32(R_OK) }
        if POSIX.access(path, W_OK) { bits |= UInt32(W_OK) }
        if POSIX.access(path, X_OK) { bits |= UInt32(X_OK) }
        return bits
    }

    /// Volume roots show the volume name (NAV-003).
    static func withVolumeRootName(_ item: FileItem, url: URL) -> FileItem {
        var item = item
        if let values = try? url.resourceValues(forKeys: [.volumeLocalizedNameKey, .volumeNameKey]) {
            if let name = values.volumeLocalizedName ?? values.volumeName, !name.isEmpty {
                item.displayName = FileNameCodec.display(name)
            }
        }
        var copy = url
        copy.removeAllCachedResourceValues()
        return item
    }
}
