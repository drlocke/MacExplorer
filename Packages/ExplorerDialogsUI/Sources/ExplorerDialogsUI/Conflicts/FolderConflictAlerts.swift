import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// "Confirm Folder Replace" (OPS-062, A11Y-G014): a standard alert shown for each colliding
/// folder while `view.hideFolderMergeConflicts` is off. Folders are merged, never replaced:
/// [Yes] (merge, ↩) [Skip] [Cancel] (⎋) and "Do this for all current items".
public enum FolderMergeAlert {
    /// The choices.
    public nonisolated enum Choice: String, Hashable, Sendable {
        case merge = "yes"
        case skip
        case cancel
    }

    /// The alert content (pure).
    public static func content(for conflict: FileConflict, offersApplyToAll: Bool) -> AlertContent {
        AlertContent(
            message: loc("ops.folderReplace.message \(conflict.sourceName)"),
            informativeText: loc("ops.folderReplace.informative"),
            style: .warning,
            buttons: [
                DialogButtonSpec(id: Choice.merge.rawValue, title: loc("dialog.yes"), role: .default),
                DialogButtonSpec(id: Choice.skip.rawValue, title: loc("dialog.skip"), role: .normal, keyEquivalent: .command("s")),
                DialogButtonSpec(id: Choice.cancel.rawValue, title: loc("dialog.cancel"), role: .cancel),
            ],
            checkboxTitle: offersApplyToAll ? loc("dialog.applyToAll") : nil,
            accessibilityTitle: loc("ops.folderReplace.title")
        )
    }

    /// The accessory: both folders with icon, name and modification date ("Merge this folder:"
    /// / "with this one:").
    public static func accessory(for conflict: FileConflict, environment: DialogEnvironment) -> NSView {
        var incoming = ItemSummary(url: conflict.source, name: conflict.sourceName, isFolder: true)
        incoming.dateModified = conflict.sourceDateModified
        var existing = ItemSummary(url: conflict.destination, name: conflict.sourceName, isFolder: true)
        existing.dateModified = conflict.destinationDateModified
        let first = ItemSummaryView(summary: incoming, heading: loc("ops.folderReplace.mergeThis"), environment: environment,
                                    iconSize: 32, loadsDetails: false, width: 300)
        let second = ItemSummaryView(summary: existing, heading: loc("ops.folderReplace.withThis"), environment: environment,
                                     iconSize: 32, loadsDetails: false, width: 300)
        let stack = NSStackView(views: [first, second])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.layoutSubtreeIfNeeded()
        return stack
    }

    /// Asks about one folder conflict; task cancellation answers Cancel.
    public static func ask(_ conflict: FileConflict, offersApplyToAll: Bool, environment: DialogEnvironment,
                           host: any DialogPresentationHost, placement: DialogPlacement) async -> (choice: Choice, appliesToAll: Bool) {
        let result = await AlertRunner.run(content(for: conflict, offersApplyToAll: offersApplyToAll),
                                           accessoryView: accessory(for: conflict, environment: environment),
                                           environment: environment, host: host, placement: placement)
        return (Choice(rawValue: result.buttonID) ?? .cancel, result.isCheckboxOn)
    }
}

/// A file and a folder with the same name (OPS-063): [Keep Both] [Skip] (↩) [Cancel] (⎋) and
/// "Do this for all current items"; Replace across types exists only in the detailed dialog.
public enum TypeMismatchAlert {
    /// The choices.
    public nonisolated enum Choice: String, Hashable, Sendable {
        case keepBoth
        case skip
        case cancel
    }

    /// The alert content (pure).
    public static func content(for conflict: FileConflict, offersApplyToAll: Bool) -> AlertContent {
        AlertContent(
            message: loc("ops.conflict.typeMismatch.message \(conflict.sourceName)"),
            informativeText: loc("ops.conflict.typeMismatch.informative"),
            style: .warning,
            buttons: [
                DialogButtonSpec(id: Choice.skip.rawValue, title: loc("dialog.skip"), role: .default),
                DialogButtonSpec(id: Choice.keepBoth.rawValue, title: loc("ops.conflict.keepBoth"), role: .normal),
                DialogButtonSpec(id: Choice.cancel.rawValue, title: loc("dialog.cancel"), role: .cancel),
            ],
            checkboxTitle: offersApplyToAll ? loc("dialog.applyToAll") : nil,
            accessibilityTitle: loc("ops.conflict.typeMismatch.title")
        )
    }

    /// Asks about one type mismatch; task cancellation answers Cancel.
    public static func ask(_ conflict: FileConflict, offersApplyToAll: Bool, environment: DialogEnvironment, host: any DialogPresentationHost,
                           placement: DialogPlacement) async -> (choice: Choice, appliesToAll: Bool) {
        let result = await AlertRunner.run(content(for: conflict, offersApplyToAll: offersApplyToAll), environment: environment,
                                           host: host, placement: placement)
        return (Choice(rawValue: result.buttonID) ?? .cancel, result.isCheckboxOn)
    }
}
