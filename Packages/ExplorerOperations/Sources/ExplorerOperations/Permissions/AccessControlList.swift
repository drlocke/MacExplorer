import Darwin
import Darwin.membership
import ExplorerCore
import Foundation

/// A user or group of a permission entry: POSIX id plus kind.
public struct PermissionPrincipal: Hashable, Codable, Sendable {
    public enum Kind: String, Hashable, Codable, Sendable {
        case user
        case group
    }

    public var kind: Kind
    public var id: UInt32

    public init(kind: Kind, id: UInt32) {
        self.kind = kind
        self.id = id
    }

    /// The "everyone" group (gid 12).
    public static let everyone = PermissionPrincipal(kind: .group, id: 12)

    /// The principal of a user or group name (`getpwnam`/`getgrnam`), `nil` when unknown.
    public init?(userName: String) {
        guard let entry = getpwnam(userName) else { return nil }
        self.init(kind: .user, id: entry.pointee.pw_uid)
    }

    public init?(groupName: String) {
        guard let entry = getgrnam(groupName) else { return nil }
        self.init(kind: .group, id: entry.pointee.gr_gid)
    }

    /// The short name (`getpwuid`/`getgrgid`), `nil` when unknown.
    public var name: String? {
        switch kind {
        case .user: getpwuid(id).map { String(cString: $0.pointee.pw_name) }
        case .group: getgrgid(id).map { String(cString: $0.pointee.gr_name) }
        }
    }

    /// The membership UUID of the principal (the ACL qualifier).
    func uuid() throws(ExplorerError) -> uuid_t {
        var uuid: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        let result = withUnsafeMutablePointer(to: &uuid) { pointer in
            pointer.withMemoryRebound(to: UInt8.self, capacity: 16) { bytes in
                kind == .user ? mbr_uid_to_uuid(id, bytes) : mbr_gid_to_uuid(id, bytes)
            }
        }
        guard result == 0 else { throw ExplorerError.posix(result, itemName: "\(kind.rawValue) \(id)") }
        return uuid
    }

    /// The principal of an ACL qualifier UUID.
    init?(uuid: UnsafeRawPointer) {
        var id: id_t = 0
        var type: Int32 = 0
        guard mbr_uuid_to_id(uuid.assumingMemoryBound(to: UInt8.self), &id, &type) == 0 else { return nil }
        switch type {
        case ID_TYPE_UID: self.init(kind: .user, id: id)
        case ID_TYPE_GID: self.init(kind: .group, id: id)
        default: return nil
        }
    }
}

/// One extended ACL entry to read or write (DEV-157, DEV-158, DEV-159, PANE-121).
public struct ACLEntrySpec: Hashable, Codable, Sendable {
    public enum Kind: String, Hashable, Codable, Sendable {
        case allow
        case deny
    }

    /// The rights of an entry (`acl_perm_t`); folder and file rights share bits.
    public struct Rights: OptionSet, Hashable, Codable, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        /// read_data (files) / list (folders).
        public static let readData = Rights(rawValue: 1 << 0)
        /// write_data (files) / add_file (folders).
        public static let writeData = Rights(rawValue: 1 << 1)
        /// execute (files) / search (folders).
        public static let execute = Rights(rawValue: 1 << 2)
        public static let delete = Rights(rawValue: 1 << 3)
        /// append (files) / add_subdirectory (folders).
        public static let append = Rights(rawValue: 1 << 4)
        public static let deleteChild = Rights(rawValue: 1 << 5)
        public static let readAttributes = Rights(rawValue: 1 << 6)
        public static let writeAttributes = Rights(rawValue: 1 << 7)
        public static let readExtendedAttributes = Rights(rawValue: 1 << 8)
        public static let writeExtendedAttributes = Rights(rawValue: 1 << 9)
        public static let readSecurity = Rights(rawValue: 1 << 10)
        public static let writeSecurity = Rights(rawValue: 1 << 11)
        public static let changeOwner = Rights(rawValue: 1 << 12)

        /// Read: data/list plus attributes, extended attributes and security (PANE-120).
        public static let read: Rights = [.readData, .readAttributes, .readExtendedAttributes, .readSecurity]
        /// Write: data/add file, append/add folder, attributes and extended attributes.
        public static let write: Rights = [.writeData, .append, .writeAttributes, .writeExtendedAttributes]
        /// Every right.
        public static let fullControl: Rights = [.readData, .writeData, .execute, .delete, .append, .deleteChild, .readAttributes,
                                                  .writeAttributes, .readExtendedAttributes, .writeExtendedAttributes, .readSecurity,
                                                  .writeSecurity, .changeOwner]

        /// The system permission of each right.
        static let mapping: [(Rights, acl_perm_t)] = [
            (.readData, ACL_READ_DATA), (.writeData, ACL_WRITE_DATA), (.execute, ACL_EXECUTE), (.delete, ACL_DELETE),
            (.append, ACL_APPEND_DATA), (.deleteChild, ACL_DELETE_CHILD), (.readAttributes, ACL_READ_ATTRIBUTES),
            (.writeAttributes, ACL_WRITE_ATTRIBUTES), (.readExtendedAttributes, ACL_READ_EXTATTRIBUTES),
            (.writeExtendedAttributes, ACL_WRITE_EXTATTRIBUTES), (.readSecurity, ACL_READ_SECURITY),
            (.writeSecurity, ACL_WRITE_SECURITY), (.changeOwner, ACL_CHANGE_OWNER),
        ]
    }

    /// The inheritance flags of an entry (`acl_flag_t`).
    public struct Inheritance: OptionSet, Hashable, Codable, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        public static let fileInherit = Inheritance(rawValue: 1 << 0)
        public static let directoryInherit = Inheritance(rawValue: 1 << 1)
        public static let limitInherit = Inheritance(rawValue: 1 << 2)
        public static let onlyInherit = Inheritance(rawValue: 1 << 3)
        /// The entry was inherited from a parent folder.
        public static let inherited = Inheritance(rawValue: 1 << 4)

        static let mapping: [(Inheritance, acl_flag_t)] = [
            (.fileInherit, ACL_ENTRY_FILE_INHERIT), (.directoryInherit, ACL_ENTRY_DIRECTORY_INHERIT),
            (.limitInherit, ACL_ENTRY_LIMIT_INHERIT), (.onlyInherit, ACL_ENTRY_ONLY_INHERIT), (.inherited, ACL_ENTRY_INHERITED),
        ]
    }

    public var kind: Kind
    public var principal: PermissionPrincipal
    public var rights: Rights
    public var inheritance: Inheritance

    public init(kind: Kind = .allow, principal: PermissionPrincipal, rights: Rights, inheritance: Inheritance = []) {
        self.kind = kind
        self.principal = principal
        self.rights = rights
        self.inheritance = inheritance
    }

    /// The entry in `chmod +a` text form ("user:alex allow read,write,file_inherit"); `nil` when
    /// the principal has no name.
    public var chmodText: String? {
        guard let name = principal.name else { return nil }
        let rightNames: [(Rights, String)] = [
            (.readData, "read"), (.writeData, "write"), (.execute, "execute"), (.delete, "delete"), (.append, "append"),
            (.deleteChild, "delete_child"), (.readAttributes, "readattr"), (.writeAttributes, "writeattr"),
            (.readExtendedAttributes, "readextattr"), (.writeExtendedAttributes, "writeextattr"), (.readSecurity, "readsecurity"),
            (.writeSecurity, "writesecurity"), (.changeOwner, "chown"),
        ]
        let flagNames: [(Inheritance, String)] = [
            (.fileInherit, "file_inherit"), (.directoryInherit, "directory_inherit"), (.limitInherit, "limit_inherit"),
            (.onlyInherit, "only_inherit"),
        ]
        let parts = rightNames.filter { rights.contains($0.0) }.map(\.1) + flagNames.filter { inheritance.contains($0.0) }.map(\.1)
        guard !parts.isEmpty else { return nil }
        return "\(principal.kind.rawValue):\(name) \(kind.rawValue) \(parts.joined(separator: ","))"
    }
}

/// Reads and writes extended ACLs (`acl_get_link_np`, `acl_set_link_np`; DEV-157, DEV-158).
enum AccessControlList {
    /// The entries of an item's extended ACL (empty without ACL).
    static func entries(of url: URL) throws(ExplorerError) -> [ACLEntrySpec] {
        guard let acl = acl_get_link_np(url.path, ACL_TYPE_EXTENDED) else {
            if errno == ENOENT || errno == 0 || errno == ENOTSUP || errno == EINVAL { return [] }
            throw ExplorerError.posix(errno, url: url)
        }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var entries: [ACLEntrySpec] = []
        var entry: acl_entry_t?
        var which = ACL_FIRST_ENTRY.rawValue
        while acl_get_entry(acl, Int32(which), &entry) == 0, let current = entry {
            which = ACL_NEXT_ENTRY.rawValue
            var tag = ACL_UNDEFINED_TAG
            guard acl_get_tag_type(current, &tag) == 0 else { continue }
            let kind: ACLEntrySpec.Kind
            switch tag {
            case ACL_EXTENDED_ALLOW: kind = .allow
            case ACL_EXTENDED_DENY: kind = .deny
            default: continue
            }
            guard let qualifier = acl_get_qualifier(current) else { continue }
            let principal = PermissionPrincipal(uuid: UnsafeRawPointer(qualifier))
            acl_free(qualifier)
            guard let principal else { continue }
            var rights: ACLEntrySpec.Rights = []
            var permset: acl_permset_t?
            if acl_get_permset(current, &permset) == 0, let permset {
                for (right, perm) in ACLEntrySpec.Rights.mapping where acl_get_perm_np(permset, perm) == 1 { rights.insert(right) }
            }
            var inheritance: ACLEntrySpec.Inheritance = []
            var flagset: acl_flagset_t?
            if acl_get_flagset_np(UnsafeMutableRawPointer(current), &flagset) == 0, let flagset {
                for (flag, value) in ACLEntrySpec.Inheritance.mapping where acl_get_flag_np(flagset, value) == 1 { inheritance.insert(flag) }
            }
            entries.append(ACLEntrySpec(kind: kind, principal: principal, rights: rights, inheritance: inheritance))
        }
        return entries
    }

    /// Replaces an item's extended ACL; an empty list removes it (`chmod -N`).
    static func set(_ entries: [ACLEntrySpec], on url: URL) throws(ExplorerError) {
        var acl: acl_t? = acl_init(Int32(max(entries.count, 1)))
        guard acl != nil else { throw ExplorerError.posix(errno, url: url) }
        defer { if let acl { acl_free(UnsafeMutableRawPointer(acl)) } }
        for spec in entries {
            var entry: acl_entry_t?
            guard acl_create_entry(&acl, &entry) == 0, let entry else { throw ExplorerError.posix(errno, url: url) }
            guard acl_set_tag_type(entry, spec.kind == .allow ? ACL_EXTENDED_ALLOW : ACL_EXTENDED_DENY) == 0 else {
                throw ExplorerError.posix(errno, url: url)
            }
            var uuid = try spec.principal.uuid()
            guard withUnsafeMutablePointer(to: &uuid, { acl_set_qualifier(entry, $0) }) == 0 else { throw ExplorerError.posix(errno, url: url) }
            var permset: acl_permset_t?
            guard acl_get_permset(entry, &permset) == 0, let permset else { throw ExplorerError.posix(errno, url: url) }
            acl_clear_perms(permset)
            for (right, perm) in ACLEntrySpec.Rights.mapping where spec.rights.contains(right) { acl_add_perm(permset, perm) }
            guard acl_set_permset(entry, permset) == 0 else { throw ExplorerError.posix(errno, url: url) }
            var flagset: acl_flagset_t?
            if acl_get_flagset_np(UnsafeMutableRawPointer(entry), &flagset) == 0, let flagset {
                acl_clear_flags_np(flagset)
                for (flag, value) in ACLEntrySpec.Inheritance.mapping where spec.inheritance.contains(flag) { acl_add_flag_np(flagset, value) }
                acl_set_flagset_np(UnsafeMutableRawPointer(entry), flagset)
            }
        }
        guard acl_set_link_np(url.path, ACL_TYPE_EXTENDED, acl) == 0 else { throw ExplorerError.posix(errno, url: url) }
    }
}
