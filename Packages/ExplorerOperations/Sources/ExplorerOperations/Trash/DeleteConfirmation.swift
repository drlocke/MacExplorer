import ExplorerCore
import Foundation

/// The data of a delete, trash, Empty Trash or restore confirmation (OPS-076, OPS-077,
/// DEV-099, DEV-100, DEVICES-G8, D-10). The command handlers show it through `DialogPresenting`
/// before they create the job; at most one dialog appears per operation (a cloud warning
/// replaces the generic confirmation, MAC-G042).
public struct DeleteConfirmation: Hashable, Sendable {
    /// What is confirmed.
    public enum Kind: Hashable, Sendable {
        /// Move to Trash with `files.confirmTrash` on (OPS-077).
        case moveToTrash
        /// Delete Permanently, and deletes on volumes whose items are removed immediately
        /// (OPS-076, DEVICES-G6).
        case deletePermanently
        /// Empty Trash (DEV-100).
        case emptyTrash
        /// Restore All Items with more than 10 items (DEV-099).
        case restoreAll
        /// A cloud warning that replaces the generic confirmation (MAC-G041 … MAC-G044).
        case cloud(CloudRemovalWarning)
    }

    /// An app that has one of the items open (OPS-067).
    public struct OpenItem: Hashable, Sendable {
        public var itemName: String
        public var applicationName: String

        public init(itemName: String, applicationName: String) {
            self.itemName = itemName
            self.applicationName = applicationName
        }
    }

    public var kind: Kind
    /// The display names of the items (for one item the message names it).
    public var names: [String]
    /// The number of items.
    public var count: Int
    /// Items that an app has open ("“a.txt” is open in Preview.", OPS-067).
    public var openItems: [OpenItem]
    /// Empty Trash: some trash items are on drives that aren't connected (DEVICES-G8).
    public var hasItemsOnDisconnectedDrives: Bool

    public init(kind: Kind, names: [String], count: Int? = nil, openItems: [OpenItem] = [], hasItemsOnDisconnectedDrives: Bool = false) {
        self.kind = kind
        self.names = names
        self.count = count ?? names.count
        self.openItems = openItems
        self.hasItemsOnDisconnectedDrives = hasItemsOnDisconnectedDrives
    }

    /// The number of items above which Restore All Items asks first (DEV-099).
    public static let restoreAllConfirmationThreshold = 10

    /// Whether Restore All Items with `count` items asks first.
    public static func restoreAllNeedsConfirmation(count: Int) -> Bool { count > restoreAllConfirmationThreshold }

    // MARK: Texts

    /// The alert title where the layout has one (cloud warnings).
    public var title: String? {
        if case .cloud(let warning) = kind { return warning.title }
        return nil
    }

    /// The main message.
    public var message: String {
        switch kind {
        case .moveToTrash:
            if count == 1, let name = names.first { return loc("ops.delete.confirmTrash.one \(name)") }
            return loc("ops.delete.confirmTrash.many \(count)")
        case .deletePermanently:
            return Self.permanentDeleteMessage(names: names, count: count)
        case .emptyTrash:
            return count == 1 ? loc("ops.delete.emptyTrash.one") : loc("ops.delete.emptyTrash.many \(count)")
        case .restoreAll:
            return loc("ops.restore.confirmAll \(count)")
        case .cloud(let warning):
            return warning.message
        }
    }

    /// The informative text.
    public var informativeText: String? {
        switch kind {
        case .moveToTrash, .restoreAll:
            return nil
        case .deletePermanently, .emptyTrash:
            var lines = [loc("ops.question.cannotUndo")]
            for item in openItems.prefix(OperationQuestion.listedNameLimit) {
                lines.append(loc("ops.delete.openIn \(item.itemName) \(item.applicationName)"))
            }
            if case .emptyTrash = kind, hasItemsOnDisconnectedDrives { lines.append(loc("ops.delete.emptyTrash.disconnected")) }
            return lines.joined(separator: " ")
        case .cloud(let warning):
            return warning.informativeText
        }
    }

    /// The confirm button's title.
    public var confirmTitle: String {
        switch kind {
        case .moveToTrash: loc("ops.choice.moveToTrash")
        case .deletePermanently: loc("ops.choice.delete")
        case .emptyTrash: loc("ops.delete.emptyTrash.button")
        case .restoreAll: loc("ops.restore.button")
        case .cloud(let warning): warning.confirmChoice.title
        }
    }

    /// The cancel button's title.
    public var cancelTitle: String { loc("ops.choice.cancel") }

    /// Whether the confirm button is destructive.
    public var isDestructive: Bool {
        switch kind {
        case .deletePermanently, .emptyTrash: true
        case .moveToTrash, .restoreAll: false
        case .cloud(let warning): warning.isDestructive
        }
    }

    /// Whether Cancel is the default button (↩): permanent deletes and destructive cloud
    /// warnings (OPS-076, DEV-100); Move to Trash and Restore default to the confirm button.
    public var cancelIsDefault: Bool { isDestructive }

    /// Whether the alert shows "Don't ask again" (MAC-G040).
    public var offersSuppression: Bool {
        if case .cloud(let warning) = kind { return warning.isSuppressible }
        return false
    }

    /// "Are you sure you want to permanently delete “a.txt”?" / "…these 3 items?" (OPS-076).
    public static func permanentDeleteMessage(names: [String], count: Int) -> String {
        if count == 1, let name = names.first { return loc("ops.delete.permanent.one \(name)") }
        return loc("ops.delete.permanent.many \(count)")
    }
}
