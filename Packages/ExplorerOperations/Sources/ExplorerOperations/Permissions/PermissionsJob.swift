import Darwin
import ExplorerCore
import Foundation

/// Finder's simplified privileges of the Security tab (DEV-157, PANE-120).
public enum FinderPrivilege: String, Hashable, Codable, Sendable, CaseIterable {
    case readWrite
    case readOnly
    /// Write only (Drop Box).
    case writeOnly
    case noAccess

    /// "Read & Write" / „Lesen & Schreiben“ …
    public var localizedTitle: String {
        switch self {
        case .readWrite: loc("permissions.privilege.readWrite")
        case .readOnly: loc("permissions.privilege.readOnly")
        case .writeOnly: loc("permissions.privilege.writeOnly")
        case .noAccess: loc("permissions.privilege.noAccess")
        }
    }

    /// The privilege of three permission bits (`rwx` → Read & Write).
    public init(bits: UInt16) {
        switch (bits & 0o4 != 0, bits & 0o2 != 0) {
        case (true, true): self = .readWrite
        case (true, false): self = .readOnly
        case (false, true): self = .writeOnly
        case (false, false): self = .noAccess
        }
    }

    /// The three permission bits: folders get search (x) whenever they can be read or written;
    /// files keep their execute bit.
    public func bits(isDirectory: Bool, currentBits: UInt16) -> UInt16 {
        let execute: UInt16 = isDirectory ? (self == .noAccess ? 0 : 0o1) : currentBits & 0o1
        switch self {
        case .readWrite: return 0o6 | execute
        case .readOnly: return 0o4 | execute
        case .writeOnly: return 0o2 | execute
        case .noAccess: return 0
        }
    }
}

/// Which POSIX class a privilege edit concerns.
public enum PermissionClass: String, Hashable, Codable, Sendable, CaseIterable {
    case owner, group, everyone

    var shift: UInt16 {
        switch self {
        case .owner: 6
        case .group: 3
        case .everyone: 0
        }
    }
}

/// One permission change (DEV-158, DEV-159, DEV-160, PANE-121, PANE-122).
public enum PermissionChange: Hashable, Sendable {
    /// Sets the permission bits (`0o7777`).
    case mode(UInt16)
    /// Sets the Finder privilege of the owner, the group or everyone.
    case privilege(PermissionClass, FinderPrivilege)
    /// Changes the owner (administrator rights, PANE-122).
    case owner(uid: UInt32)
    /// Changes the group (no administrator for the user's own groups).
    case group(gid: UInt32)
    /// Replaces the whole extended ACL.
    case accessControlList([ACLEntrySpec])
    /// Adds an ACL entry (the + button with the identity picker).
    case addEntry(ACLEntrySpec)
    /// Removes the entries of a principal (the − button).
    case removeEntries(PermissionPrincipal)
    /// Disable Inheritance (DEV-159): inherited entries become explicit, or are removed.
    case disableInheritance(convertToExplicit: Bool)
}

/// Changes POSIX permissions, owner, group and ACL entries (the `PermissionsJob` of DEV-158):
/// the Security tab edits, "Apply to enclosed items…", Take Ownership (DEV-160) and the owner
/// change of Advanced Security (PANE-122).
///
/// Items owned by someone else, and every owner change, go through the administrator path
/// (D-55): the engine asks for *Continue as Administrator*, then the ``PrivilegedExecuting``
/// runs the vetted `chmod`/`chown`/`chgrp` commands. Changes made that way are not undoable
/// (OPS-111); all others form one undo step.
public struct PermissionsJob: OperationJob {
    /// What the job does.
    public enum Operation: Hashable, Sendable {
        /// Applies the changes to the targets (and with `recursive` to everything inside).
        case change([PermissionChange], recursive: Bool)
        /// "Apply to enclosed items…": the folder's mode, group and ACL go to every item inside
        /// it (files keep their own execute bits).
        case applyToEnclosedItems
        /// Take Ownership (DEV-160): makes `owner` the owner, optionally of everything inside.
        case takeOwnership(uid: UInt32, recursive: Bool)
    }

    /// The undo value keys.
    public static let modeUndoKey = "permissions.mode"
    public static let groupUndoKey = "permissions.group"
    public static let aclUndoKey = "permissions.acl"

    public let targets: [URL]
    public let operation: Operation
    private let privileged: (any PrivilegedExecuting)?
    private let now: @Sendable () -> Date

    public init(targets: [URL], operation: Operation, privileged: (any PrivilegedExecuting)? = nil, now: @escaping @Sendable () -> Date = Date.init) {
        self.targets = targets
        self.operation = operation
        self.privileged = privileged
        self.now = now
    }

    /// The job that writes undo values back.
    public init?(restoring values: [String: SettingValue], at item: URL, now: @escaping @Sendable () -> Date = Date.init) {
        var changes: [PermissionChange] = []
        if let mode = values[Self.modeUndoKey]?.intValue { changes.append(.mode(UInt16(clamping: mode))) }
        if let group = values[Self.groupUndoKey]?.intValue { changes.append(.group(gid: UInt32(clamping: group))) }
        if let acl = values[Self.aclUndoKey]?.arrayValue {
            changes.append(.accessControlList(acl.compactMap(Self.entry(from:))))
        }
        guard !changes.isEmpty else { return nil }
        self.init(targets: [item], operation: .change(changes, recursive: false), now: now)
    }

    /// "Get Access Permanently…" (DEV-162): an ACL entry that lets `user` list and read the
    /// folder, inherited by its contents; runs with administrator rights.
    public static func grantAccessPermanently(to folder: URL, user: PermissionPrincipal, privileged: any PrivilegedExecuting) -> PermissionsJob {
        let entry = ACLEntrySpec(kind: .allow, principal: user, rights: [.readData, .execute, .readAttributes, .readExtendedAttributes, .readSecurity],
                                 inheritance: [.fileInherit, .directoryInherit])
        return PermissionsJob(targets: [folder], operation: .change([.addEntry(entry)], recursive: false), privileged: privileged)
    }

    /// The warning before Get Access Permanently: "This changes the permissions of “X”." (DEV-162).
    public static func grantAccessWarning(for folder: URL) -> String {
        loc("permissions.grantAccess.warning \(FileNameCodec.displayName(of: folder))")
    }

    /// "Apply to Enclosed Items…" / „Auf alle Unterobjekte anwenden …“.
    public static var applyToEnclosedItemsTitle: String { loc("permissions.applyToEnclosed.title") }

    /// The confirmation of Apply to Enclosed Items.
    public static func applyToEnclosedItemsConfirmation(for folder: URL) -> String {
        loc("permissions.applyToEnclosed.confirm \(FileNameCodec.displayName(of: folder))")
    }

    /// "Unable to save permission changes on “X”. Access is denied." (PANE-121).
    public static func saveFailedMessage(for item: URL) -> String {
        loc("permissions.error.saveFailed \(FileNameCodec.displayName(of: item))")
    }

    /// "Take Ownership…" / „Besitz übernehmen …“ and its check box (DEV-160).
    public static var takeOwnershipTitle: String { loc("permissions.takeOwnership.title") }
    public static var replaceOwnerOnSubitemsTitle: String { loc("permissions.takeOwnership.recursive") }

    public var kind: FileOperationKind { .setPermissions }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: .setPermissions, phase: .discovering, sourceName: targets.first.map(FileNameCodec.displayName(of:)), startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { targets }

    // MARK: Run

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initialProgress, context: context, now: now)
        let io = WriterIOQueue(label: "permissions")
        switch operation {
        case .takeOwnership(let uid, let recursive):
            return try await takeOwnership(uid: uid, recursive: recursive, context: context, progress: progress)
        case .change(let changes, let recursive):
            let ownerChanges = changes.filter(Self.isOwnerChange)
            let otherChanges = changes.filter { !Self.isOwnerChange($0) }
            var ownerOutcome: OperationOutcome?
            if !ownerChanges.isEmpty {
                // Owner changes need administrator rights; the group travels with the owner.
                let onlyOwner = otherChanges.allSatisfy(Self.isGroupChange)
                let outcome = try await changeOwner(changes, recursive: recursive, context: context, progress: progress, finishes: onlyOwner)
                if outcome.wasCancelled || onlyOwner { return outcome }
                ownerOutcome = outcome
            }
            let remaining = ownerOutcome == nil ? otherChanges : otherChanges.filter { !Self.isGroupChange($0) }
            let items = try await discover(recursive: recursive, io: io)
            let outcome = try await apply(items.map { ($0, remaining) }, context: context, progress: progress, io: io)
            guard let ownerOutcome else { return outcome }
            return OperationOutcome(affectedItems: ownerOutcome.affectedItems + outcome.affectedItems.filter { !ownerOutcome.affectedItems.contains($0) },
                                    skippedItems: ownerOutcome.skippedItems + outcome.skippedItems, failures: ownerOutcome.failures + outcome.failures,
                                    undo: outcome.undo, wasCancelled: outcome.wasCancelled)
        case .applyToEnclosedItems:
            var work: [(URL, [PermissionChange])] = []
            for folder in targets {
                let snapshot = try await io.run { () -> (UInt16, UInt32, [ACLEntrySpec]) in
                    let info = try WriterPOSIX.linkStatus(folder)
                    return (UInt16(info.st_mode & 0o7777), info.st_gid, try AccessControlList.entries(of: folder))
                }
                let (mode, gid, acl) = snapshot
                let children = try await io.run { AttributeJob.enclosedItems(of: folder) }
                for child in children {
                    let childInfo = try? await io.run { try WriterPOSIX.linkStatus(child) }
                    guard let childInfo, !WriterPOSIX.isSymbolicLink(childInfo) else { continue }
                    let isDirectory = WriterPOSIX.isDirectory(childInfo)
                    let childMode = isDirectory ? mode : (mode & ~0o111 & 0o7777) | (UInt16(childInfo.st_mode) & 0o111)
                    var changes: [PermissionChange] = [.mode(childMode & ~UInt16(S_ISUID | S_ISGID))]
                    if childInfo.st_gid != gid { changes.append(.group(gid: gid)) }
                    changes.append(.accessControlList(acl))
                    work.append((child, changes))
                }
            }
            return try await apply(work, context: context, progress: progress, io: io)
        }
    }

    private static func isOwnerChange(_ change: PermissionChange) -> Bool {
        if case .owner = change { return true }
        return false
    }

    private static func isGroupChange(_ change: PermissionChange) -> Bool {
        if case .group = change { return true }
        return false
    }

    private func discover(recursive: Bool, io: WriterIOQueue) async throws -> [URL] {
        guard recursive else { return targets }
        var items: [URL] = []
        for target in targets {
            items.append(target)
            items += try await io.run { AttributeJob.enclosedItems(of: target) }
        }
        return items
    }

    /// Applies per-item changes with recovery and the administrator path.
    private func apply(_ work: [(URL, [PermissionChange])], context: any OperationContext, progress: WriterProgress,
                       io: WriterIOQueue) async throws -> OperationOutcome {
        progress.setTotals(items: work.count, bytes: 0)
        var affected: [URL] = []
        var skipped: [URL] = []
        var failures: [OperationFailure] = []
        var undoItems: [UndoRecord.Item] = []
        for (item, changes) in work {
            do {
                try await context.checkpoint()
            } catch {
                progress.finish(cancelled: true)
                return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, undo: undo(undoItems), wasCancelled: true)
            }
            progress.advance(current: FileNameCodec.displayName(of: item))
            let before = WriterItemState.capture(item)
            let reason = loc("admin.reason.changePermissions \(FileNameCodec.displayName(of: item))")
            var elevated: (@Sendable () async throws -> [String: SettingValue]?)?
            if let privileged {
                elevated = {
                    let commands = try Self.privilegedCommands(for: changes, item: item)
                    _ = try await privileged.execute(PrivilegedRequest(commands: commands, reason: reason))
                    return nil
                }
            }
            let result = try await WriterRecovery.perform(context: context, item: item, elevatedDescription: reason, elevated: elevated) {
                try await io.run { try Self.applyDirectly(changes, to: item) }
            }
            switch result {
            case .done(let previous):
                affected.append(item)
                if let previous {
                    undoItems.append(UndoRecord.Item(before: .path(before), after: .path(WriterItemState.capture(item)), metadataBefore: previous,
                                                     metadataAfter: (try? await io.run { try Self.snapshot(of: item) }) ?? [:]))
                }
            case .skipped(let failure):
                failures.append(failure)
                skipped.append(item)
            case .cancelled:
                progress.finish(cancelled: true)
                return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, undo: undo(undoItems), wasCancelled: true)
            }
            progress.advance(items: 1)
        }
        progress.finish(cancelled: false)
        return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, undo: undo(undoItems))
    }

    private func undo(_ items: [UndoRecord.Item]) -> UndoRecord? {
        items.isEmpty ? nil : UndoRecord(kind: .setPermissions, items: items, date: now())
    }

    // MARK: Owner changes (administrator rights)

    private func changeOwner(_ changes: [PermissionChange], recursive: Bool, context: any OperationContext, progress: WriterProgress,
                             finishes: Bool) async throws -> OperationOutcome {
        var owner: UInt32?
        var group: UInt32?
        for change in changes {
            if case .owner(let uid) = change { owner = uid }
            if case .group(let gid) = change { group = gid }
        }
        guard let owner else { return OperationOutcome() }
        return try await runOwnerChange(owner: owner, group: group, recursive: recursive, context: context, progress: progress, finishes: finishes)
    }

    private func takeOwnership(uid: UInt32, recursive: Bool, context: any OperationContext, progress: WriterProgress) async throws -> OperationOutcome {
        try await runOwnerChange(owner: uid, group: nil, recursive: recursive, context: context, progress: progress, finishes: true)
    }

    /// `chown` through the administrator path: owners can only be changed by root (PANE-122).
    private func runOwnerChange(owner: UInt32, group: UInt32?, recursive: Bool, context: any OperationContext,
                                progress: WriterProgress, finishes: Bool) async throws -> OperationOutcome {
        progress.setTotals(items: targets.count, bytes: 0)
        guard let privileged else {
            let failure = OperationFailure(error: ExplorerError(.accessDenied, url: targets.first), item: targets.first, isRetryable: false)
            if finishes { progress.finish(cancelled: false) }
            return OperationOutcome(skippedItems: targets, failures: [failure])
        }
        let ownerName = PermissionPrincipal(kind: .user, id: owner).name ?? String(owner)
        let groupName = group.map { PermissionPrincipal(kind: .group, id: $0).name ?? String($0) }
        var affected: [URL] = []
        var skipped: [URL] = []
        var failures: [OperationFailure] = []
        for target in targets {
            do {
                try await context.checkpoint()
            } catch {
                progress.finish(cancelled: true)
                return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: true)
            }
            progress.advance(current: FileNameCodec.displayName(of: target))
            if SystemProtection.isProtected(target) {
                let failure = WriterRecovery.makeFailure(ExplorerError(.accessDenied, url: target), item: target, canElevate: false)
                failures.append(failure)
                skipped.append(target)
                progress.advance(items: 1)
                continue
            }
            let reason = loc("admin.reason.changeOwner \(FileNameCodec.displayName(of: target))")
            let command = PrivilegedCommand(.changeOwner(target, owner: ownerName, group: groupName, recursive: recursive))
            do {
                try await context.performAsAdministrator(reason) {
                    _ = try await privileged.execute(PrivilegedRequest(command, reason: reason))
                }
                affected.append(target)
            } catch is CancellationError {
                progress.finish(cancelled: true)
                return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: true)
            } catch {
                let failure = OperationFailure(error: ExplorerError(error, url: target), item: target, isRetryable: true)
                if failure.error.kind == .cancelled {
                    progress.finish(cancelled: true)
                    return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: true)
                }
                failures.append(failure)
                skipped.append(target)
            }
            progress.advance(items: 1)
        }
        if finishes { progress.finish(cancelled: false) }
        // Changes with administrator rights are not undoable (OPS-111).
        return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures)
    }

    // MARK: Applying

    /// The undo values of an item now.
    static func snapshot(of item: URL) throws(ExplorerError) -> [String: SettingValue] {
        let info = try WriterPOSIX.linkStatus(item)
        let acl = try AccessControlList.entries(of: item)
        return [
            modeUndoKey: .int(Int(info.st_mode & 0o7777)),
            groupUndoKey: .int(Int(info.st_gid)),
            aclUndoKey: .array(acl.map(settingValue(of:))),
        ]
    }

    /// Applies the changes as the current user; returns the previous values (undo).
    static func applyDirectly(_ changes: [PermissionChange], to item: URL) throws(ExplorerError) -> [String: SettingValue]? {
        let previous = try snapshot(of: item)
        var info = try WriterPOSIX.linkStatus(item)
        let isDirectory = WriterPOSIX.isDirectory(info)
        var acl = try AccessControlList.entries(of: item)
        var aclChanged = false
        for change in changes {
            switch change {
            case .mode(let mode):
                try setMode(mode, on: item, isSymbolicLink: WriterPOSIX.isSymbolicLink(info))
            case .privilege(let permissionClass, let privilege):
                let mode = UInt16(info.st_mode & 0o7777)
                let current = (mode >> permissionClass.shift) & 0o7
                let bits = privilege.bits(isDirectory: isDirectory, currentBits: current)
                let updated = (mode & ~(0o7 << permissionClass.shift)) | (bits << permissionClass.shift)
                try setMode(updated, on: item, isSymbolicLink: WriterPOSIX.isSymbolicLink(info))
            case .group(let gid):
                guard lchown(item.path, UInt32.max, gid) == 0 else { throw ExplorerError.posix(errno, url: item) }
            case .owner(let uid):
                guard uid == info.st_uid || lchown(item.path, uid, UInt32.max) == 0 else { throw ExplorerError.posix(errno, url: item) }
            case .accessControlList(let entries):
                acl = entries
                aclChanged = true
            case .addEntry(let entry):
                acl.removeAll { $0.principal == entry.principal && $0.kind == entry.kind && !$0.inheritance.contains(.inherited) }
                // Deny entries come first (canonical order).
                if entry.kind == .deny { acl.insert(entry, at: 0) } else { acl.append(entry) }
                aclChanged = true
            case .removeEntries(let principal):
                acl.removeAll { $0.principal == principal && !$0.inheritance.contains(.inherited) }
                aclChanged = true
            case .disableInheritance(let convert):
                if convert {
                    acl = acl.map { entry in
                        var explicit = entry
                        explicit.inheritance.remove(.inherited)
                        return explicit
                    }
                } else {
                    acl.removeAll { $0.inheritance.contains(.inherited) }
                }
                aclChanged = true
            }
            info = try WriterPOSIX.linkStatus(item)
        }
        if aclChanged { try AccessControlList.set(acl, on: item) }
        return previous
    }

    private static func setMode(_ mode: UInt16, on item: URL, isSymbolicLink: Bool) throws(ExplorerError) {
        let result = isSymbolicLink ? lchmod(item.path, mode_t(mode & 0o7777)) : chmod(item.path, mode_t(mode & 0o7777))
        guard result == 0 else { throw ExplorerError.posix(errno, url: item) }
    }

    /// The administrator commands of the changes of one item (D-55).
    static func privilegedCommands(for changes: [PermissionChange], item: URL) throws(ExplorerError) -> [PrivilegedCommand] {
        var commands: [PrivilegedCommand] = []
        let info = try WriterPOSIX.linkStatus(item)
        var mode = UInt16(info.st_mode & 0o7777)
        let isDirectory = WriterPOSIX.isDirectory(info)
        for change in changes {
            switch change {
            case .mode(let value):
                mode = value
                commands.append(PrivilegedCommand(.changeMode(item, mode: value, recursive: false)))
            case .privilege(let permissionClass, let privilege):
                let current = (mode >> permissionClass.shift) & 0o7
                mode = (mode & ~(0o7 << permissionClass.shift)) | (privilege.bits(isDirectory: isDirectory, currentBits: current) << permissionClass.shift)
                commands.append(PrivilegedCommand(.changeMode(item, mode: mode, recursive: false)))
            case .group(let gid):
                commands.append(PrivilegedCommand(.changeGroup(item, group: PermissionPrincipal(kind: .group, id: gid).name ?? String(gid), recursive: false)))
            case .owner(let uid):
                commands.append(PrivilegedCommand(.changeOwner(item, owner: PermissionPrincipal(kind: .user, id: uid).name ?? String(uid), group: nil,
                                                               recursive: false)))
            case .addEntry(let entry):
                guard let text = entry.chmodText else { throw ExplorerError(.invalidName, url: item) }
                commands.append(PrivilegedCommand(.addACLEntry(item, entry: text)))
            case .accessControlList(let entries):
                commands.append(PrivilegedCommand(.removeACL(item)))
                for entry in entries {
                    guard let text = entry.chmodText else { continue }
                    commands.append(PrivilegedCommand(.addACLEntry(item, entry: text)))
                }
            case .removeEntries, .disableInheritance:
                // The resulting list is written as a whole.
                var acl = try AccessControlList.entries(of: item)
                if case .removeEntries(let principal) = change { acl.removeAll { $0.principal == principal } }
                if case .disableInheritance(let convert) = change {
                    acl = convert ? acl.map { var entry = $0; entry.inheritance.remove(.inherited); return entry }
                        : acl.filter { !$0.inheritance.contains(.inherited) }
                }
                commands.append(PrivilegedCommand(.removeACL(item)))
                for entry in acl {
                    guard let text = entry.chmodText else { continue }
                    commands.append(PrivilegedCommand(.addACLEntry(item, entry: text)))
                }
            }
        }
        return commands
    }

    // MARK: Undo coding

    static func settingValue(of entry: ACLEntrySpec) -> SettingValue {
        .object([
            "kind": .string(entry.kind.rawValue), "principalKind": .string(entry.principal.kind.rawValue),
            "principal": .int(Int(entry.principal.id)), "rights": .int(Int(entry.rights.rawValue)),
            "inheritance": .int(Int(entry.inheritance.rawValue)),
        ])
    }

    static func entry(from value: SettingValue) -> ACLEntrySpec? {
        guard let object = value.objectValue, let kind = object["kind"]?.stringValue.flatMap(ACLEntrySpec.Kind.init(rawValue:)),
              let principalKind = object["principalKind"]?.stringValue.flatMap(PermissionPrincipal.Kind.init(rawValue:)),
              let principal = object["principal"]?.intValue, let rights = object["rights"]?.intValue,
              let inheritance = object["inheritance"]?.intValue else { return nil }
        return ACLEntrySpec(kind: kind, principal: PermissionPrincipal(kind: principalKind, id: UInt32(clamping: principal)),
                            rights: ACLEntrySpec.Rights(rawValue: UInt32(clamping: rights)),
                            inheritance: ACLEntrySpec.Inheritance(rawValue: UInt32(clamping: inheritance)))
    }
}
