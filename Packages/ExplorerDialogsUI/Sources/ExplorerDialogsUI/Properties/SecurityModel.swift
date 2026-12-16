import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import Foundation

/// One row of the Security tab: the POSIX owner, group and everyone, then one row per ACL
/// principal (PANE-120, DEV-157).
public struct SecurityRow: Hashable, Sendable, Identifiable {
    /// Who the row is about.
    public enum Role: Hashable, Sendable {
        case owner, group, everyone
        case accessControlEntry(PermissionPrincipal)
    }

    /// The role.
    public var role: Role
    /// The account name ("alex", "staff", "everyone").
    public var name: String
    /// Finder's privilege.
    public var privilege: FinderPrivilege
    /// The Windows rows allowed.
    public var allowed: Set<WindowsPermission>
    /// The Windows rows denied (ACL deny entries).
    public var denied: Set<WindowsPermission>
    /// Whether the entries were inherited.
    public var isInherited: Bool

    public var id: String {
        switch role {
        case .owner: "owner"
        case .group: "group"
        case .everyone: "everyone"
        case .accessControlEntry(let principal): "acl:\(principal.kind.rawValue):\(principal.id)"
        }
    }

    /// The POSIX class of the owner, group and everyone rows.
    public var permissionClass: PermissionClass? {
        switch role {
        case .owner: .owner
        case .group: .group
        case .everyone: .everyone
        case .accessControlEntry: nil
        }
    }

    /// The ACL principal of an ACL row.
    public var principal: PermissionPrincipal? {
        if case .accessControlEntry(let principal) = role { return principal }
        return nil
    }

    /// Whether the row can be removed with [−] (the POSIX rows can't, PANE-121).
    public var isRemovable: Bool { principal != nil }
}

/// The Security tab's state and edits (PANE-120, PANE-121): the POSIX mode and the ACL of the
/// item, the privileges the user changed in the Finder view, the Allow/Deny check boxes of the
/// Windows view, added and removed principals. ``changes`` turns the edits into the
/// ``PermissionChange``s of ExplorerOperations' ``PermissionsJob``.
public struct SecurityEditState: Hashable, Sendable {
    /// Whether the item is a folder (List folder contents, search bits).
    public var isDirectory: Bool
    /// The permission bits.
    public var mode: UInt16
    /// The owner and group names.
    public var ownerName: String
    public var groupName: String
    /// The ACL entries (explicit and inherited).
    public var entries: [ACLEntrySpec]
    /// Names of ACL principals.
    public var principalNames: [PermissionPrincipal: String]

    /// Finder privileges changed per POSIX class.
    public var privileges: [PermissionClass: FinderPrivilege] = [:]
    /// ACL principals whose rights the user set (allow and deny rights).
    public var editedRights: [PermissionPrincipal: EditedRights] = [:]
    /// Principals added with [+], in order.
    public var addedPrincipals: [PermissionPrincipal] = []
    /// Principals removed with [−].
    public var removedPrincipals: Set<PermissionPrincipal> = []

    /// The rights of an edited principal.
    public struct EditedRights: Hashable, Sendable {
        public var allow: ACLEntrySpec.Rights
        public var deny: ACLEntrySpec.Rights

        public init(allow: ACLEntrySpec.Rights, deny: ACLEntrySpec.Rights) {
            self.allow = allow
            self.deny = deny
        }
    }

    /// A state for an item.
    public init(isDirectory: Bool, mode: UInt16, ownerName: String, groupName: String, entries: [ACLEntrySpec], principalNames: [PermissionPrincipal: String]) {
        self.isDirectory = isDirectory
        self.mode = mode
        self.ownerName = ownerName
        self.groupName = groupName
        self.entries = entries
        self.principalNames = principalNames
    }

    /// Whether anything was edited.
    public var hasChanges: Bool { !changes.isEmpty }

    // MARK: Rows

    /// The rows in order: owner, group, everyone, then the ACL principals.
    public var rows: [SecurityRow] {
        var rows: [SecurityRow] = [posixRow(.owner), posixRow(.group), posixRow(.everyone)]
        var order: [PermissionPrincipal] = []
        for entry in entries where !order.contains(entry.principal) { order.append(entry.principal) }
        for principal in addedPrincipals where !order.contains(principal) { order.append(principal) }
        for principal in order where !removedPrincipals.contains(principal) {
            let rights = effectiveRights(of: principal)
            let inherited = !entries.filter { $0.principal == principal }.isEmpty
                && entries.filter { $0.principal == principal }.allSatisfy { $0.inheritance.contains(.inherited) } && editedRights[principal] == nil
            rows.append(SecurityRow(
                role: .accessControlEntry(principal), name: name(of: principal), privilege: Self.privilege(allow: rights.allow, deny: rights.deny),
                allowed: WindowsPermission.granted(by: ACLEntry.Permissions(rawValue: rights.allow.rawValue), isDirectory: isDirectory),
                denied: WindowsPermission.granted(by: ACLEntry.Permissions(rawValue: rights.deny.rawValue), isDirectory: isDirectory),
                isInherited: inherited
            ))
        }
        return rows
    }

    /// The display name of a principal ("everyone" for group 12).
    public func name(of principal: PermissionPrincipal) -> String {
        if principal == .everyone { return loc("properties.security.everyone") }
        return principalNames[principal] ?? principal.name ?? String(principal.id)
    }

    /// The mode after the privilege edits.
    public var effectiveMode: UInt16 {
        var result = mode
        for (permissionClass, privilege) in privileges {
            let shift: UInt16 = switch permissionClass {
            case .owner: 6
            case .group: 3
            case .everyone: 0
            }
            let current = (mode >> shift) & 0o7
            let bits = privilege.bits(isDirectory: isDirectory, currentBits: current)
            result = (result & ~(0o7 << shift)) | (bits << shift)
        }
        return result
    }

    private func posixRow(_ permissionClass: PermissionClass) -> SecurityRow {
        let shift: UInt16 = switch permissionClass {
        case .owner: 6
        case .group: 3
        case .everyone: 0
        }
        let bits = (effectiveMode >> shift) & 0o7
        let role: SecurityRow.Role = switch permissionClass {
        case .owner: .owner
        case .group: .group
        case .everyone: .everyone
        }
        let name = switch permissionClass {
        case .owner: ownerName
        case .group: groupName
        case .everyone: loc("properties.security.everyone")
        }
        return SecurityRow(role: role, name: name, privilege: FinderPrivilege(bits: bits),
                           allowed: WindowsPermission.granted(read: bits & 4 != 0, write: bits & 2 != 0, execute: bits & 1 != 0,
                                                             isOwner: permissionClass == .owner, isDirectory: isDirectory),
                           denied: [], isInherited: false)
    }

    /// The allow and deny rights of a principal after the edits.
    public func effectiveRights(of principal: PermissionPrincipal) -> EditedRights {
        if let edited = editedRights[principal] { return edited }
        let own = entries.filter { $0.principal == principal && !$0.inheritance.contains(.onlyInherit) }
        let allow = own.filter { $0.kind == .allow }.reduce(ACLEntrySpec.Rights()) { $0.union($1.rights) }
        let deny = own.filter { $0.kind == .deny }.reduce(ACLEntrySpec.Rights()) { $0.union($1.rights) }
        return EditedRights(allow: allow, deny: deny)
    }

    // MARK: Edits

    /// Sets Finder's privilege of a row (the pop-up of the Finder view).
    public mutating func setPrivilege(_ privilege: FinderPrivilege, for row: SecurityRow) {
        if let permissionClass = row.permissionClass {
            let shift: UInt16 = switch permissionClass {
            case .owner: 6
            case .group: 3
            case .everyone: 0
            }
            if FinderPrivilege(bits: (mode >> shift) & 0o7) == privilege {
                privileges[permissionClass] = nil
            } else {
                privileges[permissionClass] = privilege
            }
        } else if let principal = row.principal {
            editedRights[principal] = Self.rights(for: privilege, isDirectory: isDirectory)
        }
    }

    /// Sets an Allow or Deny box of the Windows view.
    public mutating func setPermission(_ permission: WindowsPermission, allowed: Bool?, denied: Bool?, for row: SecurityRow) {
        guard permission != .specialPermissions else { return }
        if let permissionClass = row.permissionClass {
            // POSIX classes have no deny; Allow maps onto the rwx bits.
            guard let allowed else { return }
            var rows = row.allowed
            if allowed { rows.insert(permission) } else { rows.remove(permission) }
            let rights = rows.reduce(ACLEntrySpec.Rights()) { $0.union(Self.rights(for: $1, isDirectory: isDirectory)) }
            let read = rights.contains(.readData)
            let write = rights.contains(.writeData)
            setPrivilege(FinderPrivilege(bits: (read ? 4 : 0) | (write ? 2 : 0)), for: row)
            _ = permissionClass
            return
        }
        guard let principal = row.principal else { return }
        var current = effectiveRights(of: principal)
        let rights = Self.rights(for: permission, isDirectory: isDirectory)
        if let allowed {
            if allowed { current.allow.formUnion(rights) } else { current.allow.subtract(rights) }
        }
        if let denied {
            if denied { current.deny.formUnion(rights) } else { current.deny.subtract(rights) }
        }
        editedRights[principal] = current
    }

    /// [+]: adds a principal with Read only (Finder's default for a new entry).
    public mutating func add(_ principal: PermissionPrincipal, name: String) {
        principalNames[principal] = name
        removedPrincipals.remove(principal)
        if !entries.contains(where: { $0.principal == principal }), !addedPrincipals.contains(principal) {
            addedPrincipals.append(principal)
        }
        editedRights[principal] = Self.rights(for: .readOnly, isDirectory: isDirectory)
    }

    /// [−]: removes an ACL principal.
    public mutating func remove(_ row: SecurityRow) {
        guard let principal = row.principal else { return }
        editedRights[principal] = nil
        if let index = addedPrincipals.firstIndex(of: principal) {
            addedPrincipals.remove(at: index)
        } else {
            removedPrincipals.insert(principal)
        }
    }

    /// Revert Changes.
    public mutating func revert() {
        privileges = [:]
        editedRights = [:]
        addedPrincipals = []
        removedPrincipals = []
    }

    /// The job changes of the edits (PANE-121).
    public var changes: [PermissionChange] {
        var result: [PermissionChange] = []
        for permissionClass in PermissionClass.allCases {
            if let privilege = privileges[permissionClass] { result.append(.privilege(permissionClass, privilege)) }
        }
        for principal in removedPrincipals.sorted(by: { ($0.kind.rawValue, $0.id) < ($1.kind.rawValue, $1.id) }) {
            result.append(.removeEntries(principal))
        }
        let edited = editedRights.keys.sorted { ($0.kind.rawValue, $0.id) < ($1.kind.rawValue, $1.id) }
        for principal in edited where !removedPrincipals.contains(principal) {
            guard let rights = editedRights[principal] else { continue }
            let existingAllow = effectiveOriginalRights(of: principal)
            if existingAllow == rights, !addedPrincipals.contains(principal) { continue }
            if entries.contains(where: { $0.principal == principal }) { result.append(.removeEntries(principal)) }
            let inheritance: ACLEntrySpec.Inheritance = isDirectory ? [.fileInherit, .directoryInherit] : []
            if !rights.deny.isEmpty { result.append(.addEntry(ACLEntrySpec(kind: .deny, principal: principal, rights: rights.deny, inheritance: inheritance))) }
            if !rights.allow.isEmpty { result.append(.addEntry(ACLEntrySpec(kind: .allow, principal: principal, rights: rights.allow, inheritance: inheritance))) }
        }
        return result
    }

    private func effectiveOriginalRights(of principal: PermissionPrincipal) -> EditedRights {
        var copy = self
        copy.editedRights[principal] = nil
        return copy.effectiveRights(of: principal)
    }

    // MARK: Mappings

    /// Finder's privilege of allow and deny rights.
    public static func privilege(allow: ACLEntrySpec.Rights, deny: ACLEntrySpec.Rights) -> FinderPrivilege {
        let read = allow.contains(.readData) && !deny.contains(.readData)
        let write = allow.contains(.writeData) && !deny.contains(.writeData)
        return FinderPrivilege(bits: (read ? 4 : 0) | (write ? 2 : 0))
    }

    /// The ACL rights of a Finder privilege (No Access denies reading and writing).
    public static func rights(for privilege: FinderPrivilege, isDirectory: Bool) -> EditedRights {
        let search: ACLEntrySpec.Rights = [.execute]
        switch privilege {
        case .readWrite:
            var allow = ACLEntrySpec.Rights.read.union(.write).union(search).union(.delete)
            if isDirectory { allow.insert(.deleteChild) }
            return EditedRights(allow: allow, deny: [])
        case .readOnly:
            return EditedRights(allow: ACLEntrySpec.Rights.read.union(isDirectory ? search : []), deny: [])
        case .writeOnly:
            return EditedRights(allow: ACLEntrySpec.Rights.write.union(isDirectory ? search : []), deny: [])
        case .noAccess:
            return EditedRights(allow: [], deny: ACLEntrySpec.Rights.read.union(.write))
        }
    }

    /// The ACL rights of a Windows basic permission (PANE-120 mapping).
    public static func rights(for permission: WindowsPermission, isDirectory: Bool) -> ACLEntrySpec.Rights {
        switch permission {
        case .fullControl:
            return .fullControl
        case .modify:
            var rights = ACLEntrySpec.Rights.read.union(.write).union([.execute, .delete])
            if isDirectory { rights.insert(.deleteChild) }
            return rights
        case .readAndExecute, .listFolderContents:
            return ACLEntrySpec.Rights.read.union(.execute)
        case .read:
            return .read
        case .write:
            return .write
        case .specialPermissions:
            return []
        }
    }
}
