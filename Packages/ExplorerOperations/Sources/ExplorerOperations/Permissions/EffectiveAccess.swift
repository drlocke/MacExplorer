import Darwin
import ExplorerCore
import Foundation

/// The "Effective Access" section of Advanced Security (DEV-159): what a user can do with an item.
///
/// For the current user the answer comes from the system (`access(2)`, `FileManager` delete
/// check). For other users it is computed from the POSIX bits and the ACL (deny entries first,
/// then allow entries, then the owner/group/everyone class) — a documented approximation,
/// because macOS offers no query for other users.
public struct EffectiveAccess: Hashable, Sendable {
    public var canRead: Bool
    public var canWrite: Bool
    public var canExecute: Bool
    public var canDelete: Bool

    public init(canRead: Bool, canWrite: Bool, canExecute: Bool, canDelete: Bool) {
        self.canRead = canRead
        self.canWrite = canWrite
        self.canExecute = canExecute
        self.canDelete = canDelete
    }

    /// The access of the current user (`access(2)`).
    public static func currentUser(_ url: URL) -> EffectiveAccess {
        EffectiveAccess(canRead: access(url.path, R_OK) == 0, canWrite: access(url.path, W_OK) == 0, canExecute: access(url.path, X_OK) == 0,
                        canDelete: FileManager().isDeletableFile(atPath: url.path))
    }

    /// The computed access of another user (`uid` with membership in `groups`).
    public static func evaluate(_ url: URL, uid: UInt32, groups: Set<UInt32>) throws(ExplorerError) -> EffectiveAccess {
        let info = try WriterPOSIX.linkStatus(url)
        let entries = try AccessControlList.entries(of: url)
        let parent = url.deletingLastPathComponent()
        let parentInfo = try? WriterPOSIX.linkStatus(parent)
        let parentEntries = (try? AccessControlList.entries(of: parent)) ?? []
        return evaluate(mode: UInt16(info.st_mode & 0o7777), owner: info.st_uid, group: info.st_gid, acl: entries,
                        parentMode: parentInfo.map { UInt16($0.st_mode & 0o7777) }, parentOwner: parentInfo?.st_uid,
                        parentGroup: parentInfo?.st_gid, parentACL: parentEntries, uid: uid, groups: groups)
    }

    /// The evaluation itself (pure): root may do everything; an ACL entry that names the user or
    /// one of the groups decides a right (deny wins over allow); rights no entry decides come
    /// from the POSIX class. Deleting needs `delete` on the item or, when the item's ACL does not
    /// decide, `delete_child` or write and search on the parent folder (with the sticky bit only
    /// for one's own items).
    public static func evaluate(
        mode: UInt16, owner: UInt32, group: UInt32, acl: [ACLEntrySpec],
        parentMode: UInt16?, parentOwner: UInt32?, parentGroup: UInt32?, parentACL: [ACLEntrySpec],
        uid: UInt32, groups: Set<UInt32>
    ) -> EffectiveAccess {
        if uid == 0 { return EffectiveAccess(canRead: true, canWrite: true, canExecute: true, canDelete: true) }
        func applies(_ entry: ACLEntrySpec) -> Bool {
            guard !entry.inheritance.contains(.onlyInherit) else { return false }
            switch entry.principal.kind {
            case .user: return entry.principal.id == uid
            case .group: return entry.principal == .everyone || groups.contains(entry.principal.id)
            }
        }
        func decision(_ right: ACLEntrySpec.Rights, in entries: [ACLEntrySpec]) -> Bool? {
            let relevant = entries.filter { applies($0) && !$0.rights.intersection(right).isEmpty }
            if relevant.contains(where: { $0.kind == .deny }) { return false }
            if relevant.contains(where: { $0.kind == .allow }) { return true }
            return nil
        }
        func posix(_ bit: UInt16, mode: UInt16, owner: UInt32, group: UInt32) -> Bool {
            if uid == owner { return mode & (bit << 6) != 0 }
            if groups.contains(group) { return mode & (bit << 3) != 0 }
            return mode & bit != 0
        }
        let read = decision(.readData, in: acl) ?? posix(0o4, mode: mode, owner: owner, group: group)
        let write = decision(.writeData, in: acl) ?? posix(0o2, mode: mode, owner: owner, group: group)
        let execute = decision(.execute, in: acl) ?? posix(0o1, mode: mode, owner: owner, group: group)
        // An explicit entry on the item decides (a deny also overrides the parent folder, as in
        // the kernel's delete check); otherwise the parent folder decides.
        let itemDelete = decision(.delete, in: acl)
        var delete = itemDelete ?? false
        if itemDelete == nil, let parentMode, let parentOwner, let parentGroup {
            let parentAllows = decision(.deleteChild, in: parentACL)
                ?? (posix(0o2, mode: parentMode, owner: parentOwner, group: parentGroup) && posix(0o1, mode: parentMode, owner: parentOwner, group: parentGroup))
            // The sticky bit allows deleting only one's own items.
            let sticky = parentMode & UInt16(S_ISVTX) != 0
            delete = parentAllows && (!sticky || uid == owner || uid == parentOwner)
        }
        return EffectiveAccess(canRead: read, canWrite: write, canExecute: execute, canDelete: delete)
    }
}
