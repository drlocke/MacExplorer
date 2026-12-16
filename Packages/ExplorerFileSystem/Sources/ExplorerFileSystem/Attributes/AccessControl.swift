import Darwin
import ExplorerCore
import Foundation

// MARK: - Folder access classification (NAV-G020)

/// How the current user may use a folder, from its read (r), write (w) and search (x)
/// permissions for the effective user, ACLs included (NAV-G020).
///
/// | r | w | x | Class |
/// |---|---|---|---|
/// | yes | yes | yes | ``normal`` |
/// | yes | no | yes | ``readOnly`` (no badge) |
/// | no | yes | yes | ``writeOnly`` (drop box) |
/// | no | no | yes | ``traverseOnly`` |
/// | yes | any | no | ``listOnly`` (names only, NAV-G026) |
/// | no | any | no | ``noAccess`` |
///
/// `EACCES` (POSIX or ACL) is kept apart from `EPERM` (macOS privacy protection or SIP,
/// NAV-151): a probe that fails with `EPERM` is not a class but an
/// ``ExplorerError/Kind/privacyDenied`` error.
public enum FolderAccessClass: String, Sendable, Hashable, Codable, CaseIterable {
    case normal
    case readOnly
    case writeOnly
    case traverseOnly
    case listOnly
    case noAccess

    /// The class for the three effective permissions.
    public static func classify(canRead: Bool, canWrite: Bool, canSearch: Bool) -> FolderAccessClass {
        switch (canRead, canWrite, canSearch) {
        case (true, true, true): .normal
        case (true, false, true): .readOnly
        case (false, true, true): .writeOnly
        case (false, false, true): .traverseOnly
        case (true, _, false): .listOnly
        case (false, _, false): .noAccess
        }
    }

    /// The class from `ATTR_CMN_USERACCESS` bits (`R_OK`, `W_OK`, `X_OK`).
    public static func classify(userAccess bits: UInt32) -> FolderAccessClass {
        classify(canRead: bits & UInt32(R_OK) != 0, canWrite: bits & UInt32(W_OK) != 0, canSearch: bits & UInt32(X_OK) != 0)
    }

    /// Classifies the folder at `path` with `faccessat(…, AT_EACCESS)`. Throws `notFound` for a
    /// missing folder and `privacyDenied` when a probe fails with `EPERM`.
    public static func classify(folderAtPath path: String) throws(ExplorerError) -> FolderAccessClass {
        try classify(path: path) { path, mode in
            faccessat(AT_FDCWD, path, mode, AT_EACCESS) == 0 ? 0 : errno
        }
    }

    /// Classifies with an injected probe that returns 0 (granted) or an `errno` value.
    public static func classify(path: String, probe: (String, Int32) -> Int32) throws(ExplorerError) -> FolderAccessClass {
        func granted(_ mode: Int32) throws(ExplorerError) -> Bool {
            let result = probe(path, mode)
            switch result {
            case 0: return true
            case EACCES: return false
            case EPERM: throw ExplorerError.posix(EPERM, url: URL(filePath: path), context: .privacyProtectedLocation)
            default: throw ExplorerError.posix(result, url: URL(filePath: path))
            }
        }
        let search = try granted(X_OK)
        let read = try granted(R_OK)
        let write = try granted(W_OK)
        return classify(canRead: read, canWrite: write, canSearch: search)
    }

    /// Whether the folder's contents can be listed (with attributes).
    public var canList: Bool { self == .normal || self == .readOnly }
    /// Whether items can be created in the folder (drops, new folders, pastes).
    public var canCreateItems: Bool { self == .normal || self == .writeOnly }
    /// Whether known children resolve (typed paths, NAV-G024).
    public var resolvesKnownChildren: Bool { self != .noAccess && self != .listOnly }
    /// Whether the icon shows a restriction badge (NAV-G021): every class except normal and read-only.
    public var showsRestrictionBadge: Bool { !canList }
    /// Whether items dragged over the folder may spring it open (NAV-G014).
    public var allowsSpringLoading: Bool { canList }
}

// MARK: - Folder ownership (DEV-162)

/// Whether a folder belongs to another user (DEV-162). A denied folder of another user (another
/// account's home folder, `drwx------`) gets Windows' "You don't currently have permission to
/// access this folder" page with Open as Administrator (Read-Only) and Get Access Permanently…;
/// the user's own folders keep the NAV-G023 placeholders.
public enum FolderOwnership {
    /// Whether the item at `path` (a final symbolic link followed) is owned by a user other
    /// than `userID`, the effective user by default; `nil` when its owner cannot be read.
    /// Blocking: one `stat`, which needs search permission on the ancestors only, so it answers
    /// for folders whose contents are denied.
    public static func isOwnedByAnotherUser(path: String, userID: uid_t = geteuid()) -> Bool? {
        BlockingCallGuard.check()
        var info = stat()
        guard systemStat(path, &info) == 0 else { return nil }
        return info.st_uid != userID
    }

    /// ``isOwnedByAnotherUser(path:userID:)`` on the metadata lane of the folder's volume. The
    /// root of an automount map (`/home` with `auto_home`) answers `nil` without any I/O, like
    /// ``FolderItemCounter/hasSubfolders(_:visibility:)``.
    public static func isOwnedByAnotherUser(_ folder: URL, userID: uid_t = geteuid(), scheduler: IOScheduler = .shared) async -> Bool? {
        let path = Location.normalizedPath(POSIX.path(folder))
        if scheduler.automountMaps.isMapRoot(path) { return nil }
        return try? await scheduler.run(.metadata, for: folder) { isOwnedByAnotherUser(path: path, userID: userID) }
    }
}

// MARK: - Access control lists (DEV-157)

/// Reads extended ACLs (`acl_get_link_np`, `ACL_TYPE_EXTENDED`) without following a final
/// symbolic link.
public enum AccessControlList {
    /// Whether the item has at least one extended ACL entry (the "+" of the permissions column).
    public static func hasExtendedEntries(atPath path: String) -> Bool {
        guard let acl = acl_get_link_np(path, ACL_TYPE_EXTENDED) else { return false }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var entry: acl_entry_t?
        return acl_get_entry(acl, ACL_FIRST_ENTRY.rawValue, &entry) == 0
    }

    /// The entries of the item's ACL in stored order (empty without ACL).
    public static func entries(atPath path: String, accounts: AccountNames = .shared) -> [ACLEntry] {
        guard let acl = acl_get_link_np(path, ACL_TYPE_EXTENDED) else { return [] }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var result: [ACLEntry] = []
        var entry: acl_entry_t?
        var which = ACL_FIRST_ENTRY.rawValue
        while acl_get_entry(acl, which, &entry) == 0, let current = entry {
            which = ACL_NEXT_ENTRY.rawValue
            var tag = acl_tag_t(0)
            guard acl_get_tag_type(current, &tag) == 0 else { continue }
            let isAllow = tag == ACL_EXTENDED_ALLOW
            guard isAllow || tag == ACL_EXTENDED_DENY else { continue }
            var principal = ACLEntry.Principal.unknown(uuid: nil)
            if let qualifier = acl_get_qualifier(current) {
                principal = Self.principal(forUUID: qualifier.assumingMemoryBound(to: UInt8.self), accounts: accounts)
                acl_free(qualifier)
            }
            var permissions = ACLEntry.Permissions()
            var permset: acl_permset_t?
            if acl_get_permset(current, &permset) == 0, let permset {
                for (flag, perm) in ACLEntry.Permissions.systemPermissions where acl_get_perm_np(permset, perm) == 1 {
                    permissions.insert(flag)
                }
            }
            var flags = ACLEntry.Flags()
            var flagset: acl_flagset_t?
            if acl_get_flagset_np(UnsafeMutableRawPointer(current), &flagset) == 0, let flagset {
                for (flag, value) in ACLEntry.Flags.systemFlags where acl_get_flag_np(flagset, value) == 1 {
                    flags.insert(flag)
                }
            }
            result.append(ACLEntry(principal: principal, isAllow: isAllow, permissions: permissions, flags: flags))
        }
        return result
    }

    private typealias UUIDToID = @convention(c) (UnsafePointer<UInt8>, UnsafeMutablePointer<uid_t>, UnsafeMutablePointer<Int32>) -> Int32

    /// `mbr_uuid_to_id` from libSystem (not exported by the Darwin module), looked up once.
    private static let uuidToID: UUIDToID? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "mbr_uuid_to_id") else { return nil }
        return unsafeBitCast(symbol, to: UUIDToID.self)
    }()

    private static func principal(forUUID pointer: UnsafePointer<UInt8>, accounts: AccountNames) -> ACLEntry.Principal {
        let bytes = (0..<16).map { pointer[$0] }
        let uuid = UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9],
                               bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
        guard let uuidToID else { return .unknown(uuid: uuid) }
        var id = uid_t(0)
        var type: Int32 = -1
        guard uuidToID(pointer, &id, &type) == 0 else { return .unknown(uuid: uuid) }
        switch type {
        case 0: return .user(id: id, name: accounts.userName(id))
        case 1: return .group(id: id, name: accounts.groupName(id))
        default: return .unknown(uuid: uuid)
        }
    }
}

/// One extended ACL entry.
public struct ACLEntry: Sendable, Hashable {
    /// Who the entry applies to.
    public enum Principal: Sendable, Hashable {
        case user(id: UInt32, name: String)
        case group(id: UInt32, name: String)
        case unknown(uuid: UUID?)

        /// The account name shown in the Security tab ("nobody", "everyone", "staff").
        public var name: String {
            switch self {
            case .user(_, let name), .group(_, let name): name
            case .unknown(let uuid): uuid?.uuidString ?? "?"
            }
        }

        /// The `everyone` group (gid 12).
        public var isEveryone: Bool {
            if case .group(12, _) = self { return true }
            return false
        }
    }

    /// The permission bits of an entry (`acl_perm_t`).
    public struct Permissions: OptionSet, Sendable, Hashable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        /// Read data (files) / list directory (folders).
        public static let readData = Permissions(rawValue: 1 << 0)
        /// Write data (files) / add file (folders).
        public static let writeData = Permissions(rawValue: 1 << 1)
        /// Execute (files) / search (folders).
        public static let execute = Permissions(rawValue: 1 << 2)
        public static let delete = Permissions(rawValue: 1 << 3)
        /// Append data (files) / add subdirectory (folders).
        public static let appendData = Permissions(rawValue: 1 << 4)
        public static let deleteChild = Permissions(rawValue: 1 << 5)
        public static let readAttributes = Permissions(rawValue: 1 << 6)
        public static let writeAttributes = Permissions(rawValue: 1 << 7)
        public static let readExtendedAttributes = Permissions(rawValue: 1 << 8)
        public static let writeExtendedAttributes = Permissions(rawValue: 1 << 9)
        public static let readSecurity = Permissions(rawValue: 1 << 10)
        public static let writeSecurity = Permissions(rawValue: 1 << 11)
        public static let changeOwner = Permissions(rawValue: 1 << 12)

        static let systemPermissions: [(Permissions, acl_perm_t)] = [
            (.readData, ACL_READ_DATA), (.writeData, ACL_WRITE_DATA), (.execute, ACL_EXECUTE), (.delete, ACL_DELETE),
            (.appendData, ACL_APPEND_DATA), (.deleteChild, ACL_DELETE_CHILD), (.readAttributes, ACL_READ_ATTRIBUTES),
            (.writeAttributes, ACL_WRITE_ATTRIBUTES), (.readExtendedAttributes, ACL_READ_EXTATTRIBUTES),
            (.writeExtendedAttributes, ACL_WRITE_EXTATTRIBUTES), (.readSecurity, ACL_READ_SECURITY),
            (.writeSecurity, ACL_WRITE_SECURITY), (.changeOwner, ACL_CHANGE_OWNER),
        ]

        /// The permissions of Windows "Read".
        public static let windowsRead: Permissions = [.readData, .readAttributes, .readExtendedAttributes, .readSecurity]
        /// The permissions of Windows "Write".
        public static let windowsWrite: Permissions = [.writeData, .appendData, .writeAttributes, .writeExtendedAttributes]
        /// Every permission (Windows "Full control").
        public static let all: Permissions = Permissions(rawValue: (1 << 13) - 1)
    }

    /// Inheritance flags (`acl_flag_t`).
    public struct Flags: OptionSet, Sendable, Hashable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        public static let fileInherit = Flags(rawValue: 1 << 0)
        public static let directoryInherit = Flags(rawValue: 1 << 1)
        public static let limitInherit = Flags(rawValue: 1 << 2)
        public static let onlyInherit = Flags(rawValue: 1 << 3)
        public static let inherited = Flags(rawValue: 1 << 4)

        static let systemFlags: [(Flags, acl_flag_t)] = [
            (.fileInherit, ACL_ENTRY_FILE_INHERIT), (.directoryInherit, ACL_ENTRY_DIRECTORY_INHERIT),
            (.limitInherit, ACL_ENTRY_LIMIT_INHERIT), (.onlyInherit, ACL_ENTRY_ONLY_INHERIT), (.inherited, ACL_ENTRY_INHERITED),
        ]
    }

    public var principal: Principal
    public var isAllow: Bool
    public var permissions: Permissions
    public var flags: Flags

    public init(principal: Principal, isAllow: Bool, permissions: Permissions, flags: Flags = []) {
        self.principal = principal
        self.isAllow = isAllow
        self.permissions = permissions
        self.flags = flags
    }
}

// MARK: - Security tab model (DEV-157)

/// Finder's simplified privilege of a principal (Properties ▸ Security).
public enum SimplifiedPrivilege: String, Sendable, Hashable, CaseIterable {
    case readWrite
    case readOnly
    case writeOnly
    case noAccess

    /// From read and write permission.
    public static func from(canRead: Bool, canWrite: Bool) -> SimplifiedPrivilege {
        switch (canRead, canWrite) {
        case (true, true): .readWrite
        case (true, false): .readOnly
        case (false, true): .writeOnly
        case (false, false): .noAccess
        }
    }

    /// "Read & Write" / „Lesen & Schreiben“, "Read only" / „Nur lesen“, "Write only (Drop Box)" /
    /// „Nur schreiben (Briefkasten)“, "No Access" / „Keine Rechte“.
    public var localizedName: String {
        switch self {
        case .readWrite: loc("fs.privilege.readWrite")
        case .readOnly: loc("fs.privilege.readOnly")
        case .writeOnly: loc("fs.privilege.writeOnly")
        case .noAccess: loc("fs.privilege.noAccess")
        }
    }
}

/// The Windows-style permission rows of the Security tab.
public enum WindowsPermission: String, Sendable, Hashable, CaseIterable {
    case fullControl
    case modify
    case readAndExecute
    /// Folders only.
    case listFolderContents
    case read
    case write
    case specialPermissions

    /// The localized row title.
    public var localizedName: String {
        switch self {
        case .fullControl: loc("fs.permission.fullControl")
        case .modify: loc("fs.permission.modify")
        case .readAndExecute: loc("fs.permission.readAndExecute")
        case .listFolderContents: loc("fs.permission.listFolderContents")
        case .read: loc("fs.permission.read")
        case .write: loc("fs.permission.write")
        case .specialPermissions: loc("fs.permission.specialPermissions")
        }
    }

    /// The rows for an item (List folder contents only for folders).
    public static func rows(isDirectory: Bool) -> [WindowsPermission] {
        allCases.filter { isDirectory || $0 != .listFolderContents }
    }

    /// The rows granted by a set of ACL permissions.
    public static func granted(by permissions: ACLEntry.Permissions, isDirectory: Bool) -> Set<WindowsPermission> {
        var rows = Set<WindowsPermission>()
        let read = permissions.contains(.readData)
        let write = permissions.contains(.writeData)
        let execute = permissions.contains(.execute)
        if permissions.isSuperset(of: .windowsRead) || read { rows.insert(.read) }
        if permissions.isSuperset(of: .windowsWrite) || write { rows.insert(.write) }
        if read, execute { rows.insert(.readAndExecute) }
        if isDirectory, read, execute { rows.insert(.listFolderContents) }
        if read, write, execute, permissions.contains(.delete) || permissions.contains(.deleteChild) { rows.insert(.modify) }
        if permissions == .all { rows.insert(.fullControl) }
        let standard: ACLEntry.Permissions = [.readData, .writeData, .execute]
        if !permissions.subtracting(standard).subtracting(.windowsRead).subtracting(.windowsWrite).isEmpty, permissions != .all {
            rows.insert(.specialPermissions)
        }
        return rows
    }

    /// The rows granted by POSIX permission bits (`isOwner`: the owner may also change
    /// permissions, which makes rwx Full control).
    public static func granted(read: Bool, write: Bool, execute: Bool, isOwner: Bool, isDirectory: Bool) -> Set<WindowsPermission> {
        var rows = Set<WindowsPermission>()
        if read { rows.insert(.read) }
        if write { rows.insert(.write) }
        if read, execute { rows.insert(.readAndExecute) }
        if isDirectory, read, execute { rows.insert(.listFolderContents) }
        if read, write, execute || !isDirectory { rows.insert(.modify) }
        if isOwner, read, write, execute || !isDirectory { rows.insert(.fullControl) }
        return rows
    }
}

/// One row of "Group or user names" in the Security tab.
public struct SecurityPrincipal: Sendable, Hashable {
    /// The kind of principal.
    public enum Role: String, Sendable, Hashable {
        /// The POSIX owner.
        case owner
        /// The POSIX group.
        case group
        /// Everyone else (POSIX "other").
        case everyone
        /// An ACL entry's user or group.
        case accessControlEntry
    }

    public var role: Role
    /// The account name ("alex", "staff", "everyone", "nobody").
    public var name: String
    public var privilege: SimplifiedPrivilege
    /// Windows-style rows allowed by this principal.
    public var allowed: Set<WindowsPermission>
    /// Windows-style rows denied by this principal (ACL deny entries).
    public var denied: Set<WindowsPermission>
    /// Whether the entry was inherited from a parent folder.
    public var isInherited: Bool

    public init(role: Role, name: String, privilege: SimplifiedPrivilege, allowed: Set<WindowsPermission>,
                denied: Set<WindowsPermission> = [], isInherited: Bool = false) {
        self.role = role
        self.name = name
        self.privilege = privilege
        self.allowed = allowed
        self.denied = denied
        self.isInherited = isInherited
    }

    /// The principals of an item: owner, group, everyone (from the mode bits), then one row per
    /// ACL principal in stored order (allow and deny entries of the same principal merged).
    public static func principals(mode: UInt32, ownerName: String, groupName: String, acl: [ACLEntry], isDirectory: Bool) -> [SecurityPrincipal] {
        func bits(_ shift: UInt32) -> (Bool, Bool, Bool) {
            ((mode >> shift) & 0o4 != 0, (mode >> shift) & 0o2 != 0, (mode >> shift) & 0o1 != 0)
        }
        let owner = bits(6), group = bits(3), other = bits(0)
        var rows = [
            SecurityPrincipal(role: .owner, name: ownerName, privilege: .from(canRead: owner.0, canWrite: owner.1),
                              allowed: WindowsPermission.granted(read: owner.0, write: owner.1, execute: owner.2, isOwner: true, isDirectory: isDirectory)),
            SecurityPrincipal(role: .group, name: groupName, privilege: .from(canRead: group.0, canWrite: group.1),
                              allowed: WindowsPermission.granted(read: group.0, write: group.1, execute: group.2, isOwner: false, isDirectory: isDirectory)),
            SecurityPrincipal(role: .everyone, name: loc("fs.principal.everyone"), privilege: .from(canRead: other.0, canWrite: other.1),
                              allowed: WindowsPermission.granted(read: other.0, write: other.1, execute: other.2, isOwner: false, isDirectory: isDirectory)),
        ]
        var order: [ACLEntry.Principal] = []
        var allowedPermissions: [ACLEntry.Principal: ACLEntry.Permissions] = [:]
        var deniedPermissions: [ACLEntry.Principal: ACLEntry.Permissions] = [:]
        var inherited: [ACLEntry.Principal: Bool] = [:]
        for entry in acl {
            if !order.contains(entry.principal) { order.append(entry.principal) }
            if entry.isAllow {
                allowedPermissions[entry.principal, default: []].formUnion(entry.permissions)
            } else {
                deniedPermissions[entry.principal, default: []].formUnion(entry.permissions)
            }
            inherited[entry.principal] = (inherited[entry.principal] ?? true) && entry.flags.contains(.inherited)
        }
        for principal in order {
            let allowed = allowedPermissions[principal] ?? []
            let denied = deniedPermissions[principal] ?? []
            let effective = allowed.subtracting(denied)
            let privilege = SimplifiedPrivilege.from(canRead: effective.contains(.readData), canWrite: effective.contains(.writeData))
            let name = principal.isEveryone ? loc("fs.principal.everyone") : principal.name
            rows.append(SecurityPrincipal(
                role: .accessControlEntry, name: name, privilege: privilege,
                allowed: WindowsPermission.granted(by: allowed, isDirectory: isDirectory),
                denied: WindowsPermission.granted(by: denied, isDirectory: isDirectory),
                isInherited: inherited[principal] ?? false
            ))
        }
        return rows
    }
}
