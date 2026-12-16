import Darwin
import Foundation
import Synchronization

/// User and group names for IDs (`getpwuid_r`, `getgrgid_r`), cached for the process
/// (Appendix C `owner`, `group`: unknown IDs are shown as the number).
public final class AccountNames: Sendable {
    /// The shared cache.
    public static let shared = AccountNames()

    private let users = Mutex<[UInt32: String]>([:])
    private let groups = Mutex<[UInt32: String]>([:])

    public init() {}

    /// The account name of `uid`, or the number when the ID is unknown.
    public func userName(_ uid: UInt32) -> String {
        if let cached = users.withLock({ $0[uid] }) { return cached }
        var entry = passwd()
        var result: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 4096)
        let name: String
        if getpwuid_r(uid, &entry, &buffer, buffer.count, &result) == 0, result != nil, let pointer = entry.pw_name {
            name = String(cString: pointer)
        } else {
            name = String(uid)
        }
        users.withLock { $0[uid] = name }
        return name
    }

    /// The group name of `gid`, or the number when the ID is unknown.
    public func groupName(_ gid: UInt32) -> String {
        if let cached = groups.withLock({ $0[gid] }) { return cached }
        var entry = group()
        var result: UnsafeMutablePointer<group>?
        var buffer = [CChar](repeating: 0, count: 4096)
        let name: String
        if getgrgid_r(gid, &entry, &buffer, buffer.count, &result) == 0, result != nil, let pointer = entry.gr_name {
            name = String(cString: pointer)
        } else {
            name = String(gid)
        }
        groups.withLock { $0[gid] = name }
        return name
    }

    /// The groups the current user belongs to (for effective-permission checks).
    public static func currentUserGroups() -> Set<UInt32> {
        var count = getgroups(0, nil)
        guard count > 0 else { return [getegid()] }
        var list = [gid_t](repeating: 0, count: Int(count))
        count = getgroups(count, &list)
        return Set(list.prefix(Int(max(0, count)))).union([getegid()])
    }
}

/// POSIX permission strings ("rw-r--r--", Appendix C `permissions`).
public enum PermissionString {
    /// The nine permission characters of a mode, with setuid/setgid/sticky shown like `ls`;
    /// `hasACL` appends "+".
    public static func string(mode: UInt32, hasACL: Bool = false) -> String {
        let mode = UInt16(truncatingIfNeeded: mode)
        func triplet(_ read: UInt16, _ write: UInt16, _ execute: UInt16, special: UInt16, specialCharacter: Character) -> String {
            var text = ""
            text.append(mode & read != 0 ? "r" : "-")
            text.append(mode & write != 0 ? "w" : "-")
            let executable = mode & execute != 0
            if mode & special != 0 {
                text.append(executable ? specialCharacter : Character(specialCharacter.uppercased()))
            } else {
                text.append(executable ? "x" : "-")
            }
            return text
        }
        let owner = triplet(0o400, 0o200, 0o100, special: 0o4000, specialCharacter: "s")
        let group = triplet(0o040, 0o020, 0o010, special: 0o2000, specialCharacter: "s")
        let others = triplet(0o004, 0o002, 0o001, special: 0o1000, specialCharacter: "t")
        return owner + group + others + (hasACL ? "+" : "")
    }
}
