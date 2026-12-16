import Darwin
import ExplorerCore
import Foundation

/// Every attribute of one item that Properties, the details pane and the operations pre-flight
/// show: flags, locked, hidden, POSIX permissions, owner and group names, ACL entries,
/// quarantine and where-from, extended attributes, hard links, busy markers and the folder
/// access class (DEV-157, DEV-169, DEV-179, OPS-G013, NAV-G020, VIEW-110).
///
/// ``read(at:accounts:)`` is blocking (one `getattrlist`, `getxattr`/`listxattr`, the ACL and,
/// for folders, three `faccessat` probes); run it on an ``IOScheduler`` queue.
public struct ItemAttributes: Sendable, Hashable {
    /// The POSIX path of the item.
    public var path: String
    /// The object type.
    public var isDirectory: Bool
    public var isSymbolicLink: Bool
    /// The permission bits including setuid/setgid/sticky (no file type bits).
    public var mode: UInt16
    public var ownerID: UInt32
    public var groupID: UInt32
    public var ownerName: String
    public var groupName: String
    /// The BSD flags (`st_flags`).
    public var bsdFlags: UInt32
    public var linkCount: Int
    public var creationDate: Date?
    public var finderInfo: FinderInfo?
    /// The extended ACL entries.
    public var accessControlEntries: [ACLEntry]
    /// Every extended attribute name.
    public var extendedAttributeNames: [String]
    public var quarantine: QuarantineInfo?
    /// "Where from" URLs (`kMDItemWhereFroms`).
    public var whereFrom: [String]
    /// The folder access class for the current user (folders only).
    public var folderAccess: FolderAccessClass?

    /// Locked (`UF_IMMUTABLE`, "uchg"): the Windows Read-only attribute maps here.
    public var isLocked: Bool { bsdFlags & FileFlags.userImmutable != 0 }
    /// System immutable (`SF_IMMUTABLE`, "schg"): only root can change it.
    public var isSystemImmutable: Bool { bsdFlags & FileFlags.systemImmutable != 0 }
    /// Append only (`UF_APPEND`).
    public var isAppendOnly: Bool { bsdFlags & FileFlags.userAppend != 0 }
    /// Hidden by flag (`UF_HIDDEN`), by a dot name or by the FinderInfo invisible bit.
    public var isHidden: Bool {
        bsdFlags & FileFlags.userHidden != 0 || POSIX.lastComponent(path).hasPrefix(".") || finderInfo?.isInvisible == true
    }
    /// Transparently compressed (`UF_COMPRESSED`).
    public var isCompressed: Bool { bsdFlags & FileFlags.userCompressed != 0 }
    /// A dataless cloud placeholder (`SF_DATALESS`).
    public var isDataless: Bool { bsdFlags & FileFlags.systemDataless != 0 }
    /// Protected by System Integrity Protection (`SF_RESTRICTED` or `com.apple.rootless`).
    public var isRestricted: Bool {
        bsdFlags & FileFlags.systemRestricted != 0 || extendedAttributeNames.contains("com.apple.rootless")
    }
    /// A protected operating system file (VIEW-110).
    public var isProtectedSystemItem: Bool {
        isRestricted || ProtectedItems.isProtected(name: POSIX.lastComponent(path), path: path, bsdFlags: bsdFlags)
    }
    /// A file with more than one hard link (DEV-179: "Links: 3").
    public var hardLinkCount: Int? { !isDirectory && linkCount > 1 ? linkCount : nil }
    /// Whether the item has an extended ACL.
    public var hasACL: Bool { !accessControlEntries.isEmpty }
    /// "rw-r--r--", with "+" when an ACL exists (Appendix C `permissions`).
    public var permissionString: String { PermissionString.string(mode: UInt32(mode), hasACL: hasACL) }
    /// Extended attributes beyond the standard ones (attribute letter X).
    public var customExtendedAttributeNames: [String] {
        extendedAttributeNames.filter { !ExtendedAttributes.standardNames.contains($0) && !ExtendedAttributes.isStandardName($0) }
    }
    /// Another app is still writing the item (OPS-G013).
    public var isBusy: Bool { BusyMarker.isBusy(finderInfo: finderInfo, creationDate: creationDate, isDirectory: isDirectory) }
    /// "Downloaded from" date: the quarantine timestamp.
    public var dateDownloaded: Date? { quarantine?.timestamp }

    /// The Security tab rows (DEV-157).
    public var principals: [SecurityPrincipal] {
        SecurityPrincipal.principals(mode: UInt32(mode), ownerName: ownerName, groupName: groupName, acl: accessControlEntries,
                                     isDirectory: isDirectory)
    }

    /// Reads the attributes of the item at `url` without following a final symbolic link.
    public static func read(at url: URL, accounts: AccountNames = .shared) throws(ExplorerError) -> ItemAttributes {
        BlockingCallGuard.check()
        let path = Location.normalizedPath(POSIX.path(url))
        let info = try POSIX.lstat(path)
        let type = info.st_mode & S_IFMT
        var finderInfo: FinderInfo?
        if let record = try? AttributeList.record(atPath: path) { finderInfo = record.finderInfo }
        let names = (try? ExtendedAttributes.names(atPath: path)) ?? []
        let quarantine = names.contains(QuarantineInfo.attributeName) ? try? QuarantineInfo.read(at: url) : nil
        let whereFrom = names.contains(WhereFrom.attributeName) ? ((try? WhereFrom.sources(at: url)) ?? []) : []
        var access: FolderAccessClass?
        if type == S_IFDIR { access = try? FolderAccessClass.classify(folderAtPath: path) }
        return ItemAttributes(
            path: path,
            isDirectory: type == S_IFDIR,
            isSymbolicLink: type == S_IFLNK,
            mode: UInt16(info.st_mode) & 0o7777,
            ownerID: info.st_uid,
            groupID: info.st_gid,
            ownerName: accounts.userName(info.st_uid),
            groupName: accounts.groupName(info.st_gid),
            bsdFlags: info.st_flags,
            linkCount: Int(info.st_nlink),
            creationDate: POSIX.date(info.st_birthtimespec),
            finderInfo: finderInfo,
            accessControlEntries: AccessControlList.entries(atPath: path, accounts: accounts),
            extendedAttributeNames: names,
            quarantine: quarantine,
            whereFrom: whereFrom,
            folderAccess: access
        )
    }

    /// Async form of ``read(at:accounts:)`` on the metadata lane.
    public static func read(at url: URL, scheduler: IOScheduler, accounts: AccountNames = .shared) async throws -> ItemAttributes {
        try await scheduler.run(.metadata, for: url) { try read(at: url, accounts: accounts) }
    }
}

/// Finder's busy and in-progress markers (OPS-G013): an item another app is still creating.
public enum BusyMarker {
    /// `kMagicBusyCreationDate`: 0x4F3AFDB0 seconds after 1904-01-01 00:00 UTC.
    public static let magicBusyCreationDate = Date(timeIntervalSince1970: TimeInterval(0x4F3A_FDB0) - 2_082_844_800)

    /// Whether the markers say "busy": file type `'bzy '`…`'bzy?'`, the magic creation date,
    /// the extended busy flag, or type `'brok'` with creator `'MACS'` (a Finder copy in progress).
    /// Folders have no type and creator (their first 16 FinderInfo bytes are window data), so
    /// only the date and the extended flag apply to them.
    public static func isBusy(finderInfo: FinderInfo?, creationDate: Date?, isDirectory: Bool = false) -> Bool {
        if let creationDate, abs(creationDate.timeIntervalSince(magicBusyCreationDate)) < 1 { return true }
        guard let finderInfo else { return false }
        if isDirectory { return finderInfo.hasBusyFlag }
        if finderInfo.fileType >> 8 == FinderInfo.fourCharacterCode("bzy ") >> 8 { return true }
        if finderInfo.fileType == FinderInfo.fourCharacterCode("brok"), finderInfo.creator == FinderInfo.fourCharacterCode("MACS") {
            return true
        }
        return finderInfo.hasBusyFlag
    }
}
