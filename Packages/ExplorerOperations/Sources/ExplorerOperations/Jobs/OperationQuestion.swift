import ExplorerCore
import Foundation

/// A button of an operation question.
public enum OperationChoice: String, Hashable, Codable, Sendable, CaseIterable {
    case `continue`
    case stop
    case delete
    case skip
    case cancel
    case waitAndCopy
    case copyAnyway
    case skipThese
    case includeThem
    case copyOnlySelected
    case move
    case moveAnyway
    case renameAutomatically
    case keep
    case copyWithoutProperties
    case tryAgain
    case keepCopy
    case keepResumableCopy
    case skipAllUnreadable
    case openDiskUtility
    case moveToTrash
    case yes
    case no
    /// The single button of a blocking provider alert (MAC-G045).
    case ok
    /// Restore items of other users or computers from the Trash (DEVICES-G11, D-47).
    case restore

    /// The localized button title.
    public var title: String {
        switch self {
        case .continue: loc("ops.choice.continue")
        case .stop: loc("ops.choice.stop")
        case .delete: loc("ops.choice.delete")
        case .skip: loc("ops.choice.skip")
        case .cancel: loc("ops.choice.cancel")
        case .waitAndCopy: loc("ops.choice.waitAndCopy")
        case .copyAnyway: loc("ops.choice.copyAnyway")
        case .skipThese: loc("ops.choice.skipThese")
        case .includeThem: loc("ops.choice.includeThem")
        case .copyOnlySelected: loc("ops.choice.copyOnlySelected")
        case .move: loc("ops.choice.move")
        case .moveAnyway: loc("ops.choice.moveAnyway")
        case .renameAutomatically: loc("ops.choice.renameAutomatically")
        case .keep: loc("ops.choice.keep")
        case .copyWithoutProperties: loc("ops.choice.copyWithoutProperties")
        case .tryAgain: loc("ops.choice.tryAgain")
        case .keepCopy: loc("ops.choice.keepCopy")
        case .keepResumableCopy: loc("ops.choice.keepResumableCopy")
        case .skipAllUnreadable: loc("ops.choice.skipAllUnreadable")
        case .openDiskUtility: loc("ops.choice.openDiskUtility")
        case .moveToTrash: loc("ops.choice.moveToTrash")
        case .yes: loc("ops.choice.yes")
        case .no: loc("ops.choice.no")
        case .ok: loc("ops.button.ok")
        case .restore: loc("ops.choice.restore")
        }
    }

    /// Whether the button destroys data (drawn as a destructive button).
    public var isDestructive: Bool {
        switch self {
        case .delete: true
        default: false
        }
    }
}

/// The user's answer to an ``OperationQuestion``.
public struct OperationAnswer: Hashable, Sendable {
    public var choice: OperationChoice
    /// "Do this for all current items" was checked.
    public var appliesToAll: Bool
    /// "Don't ask again" was checked (cloud warnings, MAC-G040); the presenter stores the setting.
    public var suppressesFutureWarnings: Bool

    public init(_ choice: OperationChoice, appliesToAll: Bool = false, suppressesFutureWarnings: Bool = false) {
        self.choice = choice
        self.appliesToAll = appliesToAll
        self.suppressesFutureWarnings = suppressesFutureWarnings
    }
}

/// A question a running job asks the user (PLAN §6.4): locked items (OPS-081, OPS-118), items
/// that can't go to the Trash (OPS-078), busy sources (OPS-G016, OPS-G017), names the destination
/// rejects (OPS-073, DEV-055, DEV-013), lost properties (OPS-054), changed sources (OPS-G015),
/// cloud warnings (MAC-G041…MAC-G044), disconnected and failing devices (OPS-G032, OPS-G033) and
/// the alias fallback to the Desktop (OPS-101).
///
/// The texts come from the ExplorerOperations String Catalog; the dialog layer only lays them out.
public struct OperationQuestion: Hashable, Sendable {
    /// What a locked-item question is about.
    public enum LockedAction: String, Hashable, Sendable, CaseIterable {
        case rename, move, trash, delete
    }

    /// One item a cloud provider can't sync, with its reasons (OPS-G027).
    public struct ProviderIssue: Hashable, Sendable {
        /// The display name.
        public var name: String
        public var reasons: [NameValidator.ProviderReason]

        public init(name: String, reasons: [NameValidator.ProviderReason]) {
            self.name = name
            self.reasons = reasons
        }

        /// "name – reason; reason".
        public var line: String {
            loc("ops.constraint.line \(name) \(reasons.map(\.localizedDescription).joined(separator: "; "))")
        }
    }

    /// One item that can't exist on the destination (DEV-013).
    public struct ConstraintIssue: Hashable, Sendable {
        public var name: String
        public var violation: NameValidator.ConstraintViolation

        public init(name: String, violation: NameValidator.ConstraintViolation) {
            self.name = name
            self.violation = violation
        }

        /// "name – reason".
        public var line: String {
            let reason: String
            switch violation {
            case .fileTooLarge: reason = loc("ops.constraint.fileTooLarge")
            case .invalidName(let issues): reason = issues.first?.localizedDescription ?? loc("ops.constraint.invalidName")
            case .symbolicLinksUnsupported: reason = loc("ops.constraint.symbolicLinks")
            case .hardLinksUnsupported: reason = loc("ops.constraint.hardLinks")
            }
            return loc("ops.constraint.line \(name) \(reason)")
        }
    }

    /// The kinds of questions.
    public enum Kind: Hashable, Sendable {
        /// "“a.txt” is locked. Do you want to … it anyway?" [Continue] [Stop].
        case lockedItem(name: String, action: LockedAction)
        /// Empty Trash: "Some items are locked. Delete them anyway?" (DEV-100).
        case lockedItemsInTrash(count: Int)
        /// "“a.txt” can't be moved to the Trash. Do you want to delete it immediately?" (OPS-078).
        case trashUnavailable(names: [String], count: Int)
        /// The permanent-delete confirmation for volumes whose items are deleted immediately
        /// (`files.trash.removeImmediately`, removable drives, DEVICES-G6).
        case deleteImmediately(names: [String], count: Int)
        /// "3 items are still being downloaded or written." (OPS-G016).
        case busyItems(names: [String], count: Int)
        /// An SQLite file without its non-empty -wal/-shm siblings (OPS-G017).
        case databaseSiblings(name: String, sibling: String)
        /// A package open in an app (OPS-G017).
        case packageInUse(name: String, application: String)
        /// A move of items that are in use (OPS-G017).
        case itemsInUseDuringMove
        /// Names the destination file system rejects (OPS-073, DEV-055).
        case invalidNames(names: [String], count: Int, canKeep: Bool)
        /// Items that can't exist on the destination (DEV-013).
        case constraintViolations(issues: [ConstraintIssue], destinationName: String)
        /// Tags or resource forks would be lost on a non-Mac volume (OPS-054).
        case copyWithoutProperties(name: String)
        /// A source changed while it was copied (OPS-G015); `writer` names the app that writes it.
        case sourceChanged(name: String, writer: String?)
        /// A cloud warning before a move out of or a delete in iCloud Drive (MAC-G041…MAC-G044).
        case cloudRemoval(CloudRemovalWarning)
        /// "“IMG” was disconnected." (OPS-G032).
        case deviceDisconnected(volumeName: String)
        /// "Several items on “IMG” can't be read. The disk might be failing." (OPS-G033).
        case failingDisk(volumeName: String)
        /// "MacExplorer can't create an alias here. …Desktop instead?" (OPS-101).
        case aliasDestinationNotWritable
        /// Undo of a copy or new item that changed since (OPS-109).
        case undoModifiedItem(name: String)
        /// The declared alert of a File Provider domain (MAC-G045), in the provider's words.
        case providerRule(FileProviderRuleAlert)
        /// "OneDrive can't sync some of these items" with the reasons (OPS-G027).
        case providerRejects(providerName: String, issues: [ProviderIssue])
        /// Restoring Trash items that another user or computer deleted (DEVICES-G11).
        case restoreOtherUsersItems(names: [String], count: Int)
    }

    public var kind: Kind
    /// The items the question is about.
    public var items: [URL]

    public init(_ kind: Kind, items: [URL] = []) {
        self.kind = kind
        self.items = items
    }

    /// The most names a question lists (then "and N more").
    public static let listedNameLimit = 5

    // MARK: Choices

    /// The buttons, in dialog order.
    public var choices: [OperationChoice] {
        switch kind {
        case .lockedItem: [.continue, .stop]
        case .lockedItemsInTrash: [.delete, .skip, .cancel]
        case .trashUnavailable: [.delete, .skip, .cancel]
        case .deleteImmediately: [.delete, .cancel]
        case .busyItems: [.waitAndCopy, .copyAnyway, .skipThese]
        case .databaseSiblings: [.includeThem, .copyOnlySelected, .cancel]
        case .packageInUse: [.copyAnyway, .skip, .cancel]
        case .itemsInUseDuringMove: [.moveAnyway, .cancel]
        case .invalidNames(_, _, let canKeep): canKeep ? [.renameAutomatically, .keep, .skip, .cancel] : [.renameAutomatically, .skip, .cancel]
        case .constraintViolations: [.skip, .cancel]
        case .copyWithoutProperties: [.copyWithoutProperties, .skip, .cancel]
        case .sourceChanged: [.tryAgain, .skip, .keepCopy]
        case .cloudRemoval(let warning): [warning.confirmChoice, .cancel]
        case .deviceDisconnected: [.keepResumableCopy, .stop]
        case .failingDisk: [.skipAllUnreadable, .stop, .openDiskUtility]
        case .aliasDestinationNotWritable: [.yes, .no]
        case .undoModifiedItem: [.moveToTrash, .skip]
        case .providerRule(let alert): alert.blocksAction ? [.ok] : [.continue, .cancel]
        case .providerRejects: [.renameAutomatically, .copyAnyway, .skipThese]
        case .restoreOtherUsersItems: [.restore, .cancel]
        }
    }

    /// The default button (↩), `nil` when the dialog has none.
    public var defaultChoice: OperationChoice? {
        switch kind {
        case .lockedItem: .continue
        case .lockedItemsInTrash, .trashUnavailable, .deleteImmediately: .cancel
        case .busyItems: .waitAndCopy
        case .databaseSiblings: .includeThem
        case .packageInUse, .itemsInUseDuringMove: .cancel
        case .invalidNames: .renameAutomatically
        case .constraintViolations: .skip
        case .copyWithoutProperties: .copyWithoutProperties
        case .sourceChanged: .tryAgain
        case .cloudRemoval(let warning): warning.isDestructive ? .cancel : warning.confirmChoice
        case .deviceDisconnected: .keepResumableCopy
        case .failingDisk: .stop
        case .aliasDestinationNotWritable: .yes
        case .undoModifiedItem: .moveToTrash
        case .providerRule(let alert): alert.blocksAction ? .ok : (alert.isDestructive ? .cancel : .continue)
        case .providerRejects: .renameAutomatically
        case .restoreOtherUsersItems: .restore
        }
    }

    /// The choice that changes nothing irreversible; used when no presenter is attached.
    public var safeChoice: OperationChoice {
        switch kind {
        case .lockedItem: .stop
        case .lockedItemsInTrash: .skip
        case .trashUnavailable, .deleteImmediately: .cancel
        case .busyItems: .skipThese
        case .databaseSiblings, .packageInUse, .itemsInUseDuringMove: .cancel
        case .invalidNames: .skip
        case .constraintViolations: .skip
        case .copyWithoutProperties: .skip
        case .sourceChanged: .skip
        case .cloudRemoval: .cancel
        case .deviceDisconnected: .stop
        case .failingDisk: .stop
        case .aliasDestinationNotWritable: .no
        case .undoModifiedItem: .skip
        case .providerRule(let alert): alert.blocksAction ? .ok : .cancel
        case .providerRejects: .skipThese
        case .restoreOtherUsersItems: .cancel
        }
    }

    /// The title of a button: the provider's own labels for its alerts (MAC-G045), the
    /// choice's title otherwise. Dialogs use this instead of ``OperationChoice/title``.
    public func title(for choice: OperationChoice) -> String {
        if case .providerRule(let alert) = kind {
            switch choice {
            case .continue: return alert.continueTitle ?? choice.title
            case .cancel, .ok: return alert.dismissTitle
            default: break
            }
        }
        return choice.title
    }

    /// Whether a button destroys data (a provider's destructive continue button, Delete).
    public func isDestructive(_ choice: OperationChoice) -> Bool {
        if case .providerRule(let alert) = kind, choice == .continue { return alert.isDestructive }
        return choice.isDestructive
    }

    /// Whether "Do this for all current items" is offered.
    public var offersApplyToAll: Bool {
        switch kind {
        case .lockedItem, .trashUnavailable, .invalidNames, .copyWithoutProperties, .sourceChanged, .undoModifiedItem: true
        default: false
        }
    }

    /// Whether "Don't ask again" is offered (MAC-G040).
    public var offersSuppression: Bool {
        if case .cloudRemoval(let warning) = kind { return warning.isSuppressible }
        return false
    }

    // MARK: Texts

    /// The dialog title, if the layout has one.
    public var title: String? {
        switch kind {
        case .sourceChanged: loc("ops.question.sourceChanged.title")
        case .copyWithoutProperties: loc("ops.question.copyWithoutProperties.title")
        case .cloudRemoval(let warning): warning.title
        case .providerRejects(let provider, _): loc("ops.question.providerRejects.title \(provider)")
        default: nil
        }
    }

    /// The main message.
    public var message: String {
        switch kind {
        case .lockedItem(let name, let action):
            switch action {
            case .rename: return loc("ops.question.locked.rename \(name)")
            case .move: return loc("ops.question.locked.move \(name)")
            case .trash: return loc("ops.question.locked.trash \(name)")
            case .delete: return loc("ops.question.locked.delete \(name)")
            }
        case .lockedItemsInTrash:
            return loc("ops.question.lockedInTrash")
        case .trashUnavailable(let names, let count):
            if count == 1, let name = names.first { return loc("ops.question.trashUnavailable.one \(name)") }
            return loc("ops.question.trashUnavailable.many \(count)")
        case .deleteImmediately(let names, let count):
            return DeleteConfirmation.permanentDeleteMessage(names: names, count: count)
        case .busyItems(_, let count):
            return loc("ops.question.busy \(count)")
        case .databaseSiblings(let name, let sibling):
            return loc("ops.question.databaseSiblings \(name) \(sibling)")
        case .packageInUse(let name, let application):
            return loc("ops.question.packageInUse \(name) \(application)")
        case .itemsInUseDuringMove:
            return loc("ops.question.itemsInUseDuringMove")
        case .invalidNames(let names, let count, _):
            if count == 1, let name = names.first { return loc("ops.question.invalidNames.one \(name)") }
            return loc("ops.question.invalidNames.many \(count)")
        case .constraintViolations(let issues, let destination):
            if issues.count == 1, let issue = issues.first, case .fileTooLarge = issue.violation {
                return loc("ops.question.constraints.tooLarge \(issue.name)")
            }
            return loc("ops.question.constraints.many \(issues.count) \(destination)")
        case .copyWithoutProperties(let name):
            return loc("ops.question.copyWithoutProperties.message \(name)")
        case .sourceChanged(let name, let writer):
            if let writer { return loc("ops.question.sourceChanged.writer \(name) \(writer)") }
            return loc("ops.question.sourceChanged.message \(name)")
        case .cloudRemoval(let warning):
            return warning.message
        case .deviceDisconnected(let volume):
            return loc("ops.question.deviceDisconnected \(volume)")
        case .failingDisk(let volume):
            return loc("ops.question.failingDisk \(volume)")
        case .aliasDestinationNotWritable:
            return loc("ops.question.aliasOnDesktop")
        case .undoModifiedItem(let name):
            return loc("ops.question.undoModified \(name)")
        case .providerRule(let alert):
            return alert.title
        case .providerRejects:
            return loc("ops.question.providerRejects.message")
        case .restoreOtherUsersItems(let names, let count):
            if count == 1, let name = names.first { return loc("ops.question.restoreOtherUsers.one \(name)") }
            return loc("ops.question.restoreOtherUsers.many \(count)")
        }
    }

    /// The informative text under the message, if any.
    public var informativeText: String? {
        switch kind {
        case .trashUnavailable, .deleteImmediately:
            return loc("ops.question.cannotUndo")
        case .busyItems(let names, let count):
            return Self.nameList(names, total: count)
        case .invalidNames(let names, let count, _):
            return count > 1 ? Self.nameList(names, total: count) : nil
        case .constraintViolations(let issues, _):
            if issues.count == 1, case .fileTooLarge = issues[0].violation { return nil }
            return Self.nameList(issues.map(\.line), total: issues.count)
        case .deviceDisconnected:
            return loc("ops.question.deviceDisconnected.detail")
        case .cloudRemoval(let warning):
            return warning.informativeText
        case .providerRule(let alert):
            return alert.message
        case .providerRejects(_, let issues):
            return Self.nameList(issues.map(\.line), total: issues.count)
        case .restoreOtherUsersItems(let names, let count):
            return count > 1 ? Self.nameList(names, total: count) : nil
        default:
            return nil
        }
    }

    /// At most ``listedNameLimit`` lines, then "and N more" (OPS-G016, MAC-G043).
    public static func nameList(_ names: [String], total: Int) -> String {
        var lines = Array(names.prefix(listedNameLimit))
        let more = max(total, names.count) - lines.count
        if more > 0 { lines.append(loc("ops.question.andMore \(more)")) }
        return lines.joined(separator: "\n")
    }
}
