import ExplorerCore
import Foundation

/// The plan of a Delete command before the job starts: which items go to the Trash, which are
/// deleted immediately, and the one confirmation to show (D-10, OPS-075 … OPS-077, DEVICES-G6,
/// MAC-G042: a cloud warning replaces the generic confirmation, never both).
public struct DeletePlan: Hashable, Sendable {
    /// Items that go to the Trash (undoable).
    public var trashItems: [URL]
    /// Items deleted immediately: Delete Permanently, `files.trash.removeImmediately`, removable
    /// drives with `deleteImmediately` (no undo).
    public var immediateItems: [URL]
    /// Items on volumes without a usable Trash (network shares, read-only volumes, DEV-054):
    /// the job never tries the Trash for them and asks "“X” can't be moved to the Trash. Do you
    /// want to delete it immediately?" first (OPS-078, "Apply to all current items").
    public var unavailableTrashItems: [URL]
    /// The confirmation to show first, `nil` when the operation starts without asking.
    public var confirmation: DeleteConfirmation?
    /// The first delete on a removable drive in move mode shows the one-time tip "Items deleted
    /// from “KINGSTON” stay on the drive until you empty the Trash." (DEVICES-G6).
    public var removableDriveTipVolumeName: String?

    /// A plan. ``DeletePlanner/plan(_:permanently:settings:services:dismissedTipVolumes:)`` builds
    /// the plan of a Delete command; this initializer serves callers that decide themselves (the
    /// model's delete requests, tests).
    public init(trashItems: [URL] = [], immediateItems: [URL] = [], unavailableTrashItems: [URL] = [], confirmation: DeleteConfirmation? = nil,
                removableDriveTipVolumeName: String? = nil) {
        self.trashItems = trashItems
        self.immediateItems = immediateItems
        self.unavailableTrashItems = unavailableTrashItems
        self.confirmation = confirmation
        self.removableDriveTipVolumeName = removableDriveTipVolumeName
    }

    /// Whether the operation registers an undo record.
    public var registersUndo: Bool { !trashItems.isEmpty }

    /// The job to submit after the confirmation was accepted: one row per operation (a Move to
    /// Trash job deletes the items of remove-immediately volumes itself).
    public func job(services: OperationServices) -> any OperationJob {
        if trashItems.isEmpty, unavailableTrashItems.isEmpty { return DeletePermanentlyJob(items: immediateItems, services: services) }
        return MoveToTrashJob(items: trashItems + unavailableTrashItems + immediateItems, services: services, confirmation: .alreadyConfirmed)
    }
}

/// Plans Delete, Move to Trash and Delete Permanently.
public enum DeletePlanner {
    /// The tip text of DEVICES-G6.
    public static func removableDriveTip(volumeName: String) -> String { loc("ops.delete.removableTip \(volumeName)") }

    /// Plans deleting `items`. Blocking parts run off the caller's actor.
    ///
    /// - Parameters:
    ///   - permanently: Delete Permanently (⌥⌘⌫, ⇧⌦) instead of Move to Trash.
    ///   - dismissedTipVolumes: volumes whose removable-drive tip was dismissed (`ui.dismissedTips`).
    public static func plan(
        _ items: [URL], permanently: Bool, settings: AppSettings, services: OperationServices, dismissedTipVolumes: Set<String> = []
    ) async -> DeletePlan {
        let queue = JobQueue(label: "delete-planner")
        return await queue.run {
            planBlocking(items, permanently: permanently, settings: settings, services: services, dismissedTipVolumes: dismissedTipVolumes)
        }
    }

    static func planBlocking(_ items: [URL], permanently: Bool, settings: AppSettings, services: OperationServices, dismissedTipVolumes: Set<String>) -> DeletePlan {
        var trash: [URL] = []
        var immediate: [URL] = []
        var unavailable: [URL] = []
        var tipVolume: String?
        var classified: [Int64: Bool] = [:]
        for url in items {
            if permanently {
                immediate.append(url)
                continue
            }
            guard let capability = try? services.volumes.capability(for: url.deletingLastPathComponent()) else {
                trash.append(url)
                continue
            }
            let removable = classified[capability.device] ?? services.driveClassifier.isRemovableDrive(capability)
            classified[capability.device] = removable
            switch TrashPolicy.effectiveMode(volumeUUID: capability.uuid, isRemovable: removable, hasTrash: capability.supportsTrash, settings: settings) {
            case .deleteImmediately:
                immediate.append(url)
            case .askToDeleteImmediately:
                unavailable.append(url)
            case .moveToTrash:
                trash.append(url)
                if removable, tipVolume == nil, !dismissedTipVolumes.contains(capability.uuid ?? capability.mountPoint) { tipVolume = capability.name }
            }
        }
        var confirmation: DeleteConfirmation?
        let provider = services.ubiquity
        if let warning = CloudRemovalCheck.warning(for: immediate, operation: .deletePermanently, settings: settings, provider: provider)
            ?? CloudRemovalCheck.warning(for: trash, operation: .moveToTrash, settings: settings, provider: provider) {
            confirmation = DeleteConfirmation(kind: .cloud(warning), names: warning.names, count: warning.count)
        } else if !immediate.isEmpty {
            let names = immediate.map(FileNameCodec.displayName(of:))
            let open = immediate.prefix(OperationQuestion.listedNameLimit).compactMap { url -> DeleteConfirmation.OpenItem? in
                services.openFiles.processesUsing(url).first.map { DeleteConfirmation.OpenItem(itemName: FileNameCodec.displayName(of: url), applicationName: $0.name) }
            }
            confirmation = DeleteConfirmation(kind: .deletePermanently, names: names, count: immediate.count, openItems: Array(open))
        } else if !trash.isEmpty, TrashPolicy.confirmsDeletion(mode: .moveToTrash, settings: settings) {
            confirmation = DeleteConfirmation(kind: .moveToTrash, names: trash.map(FileNameCodec.displayName(of:)), count: trash.count)
        }
        return DeletePlan(trashItems: trash, immediateItems: immediate, unavailableTrashItems: unavailable, confirmation: confirmation,
                          removableDriveTipVolumeName: tipVolume)
    }

    /// The Empty Trash confirmation (DEV-100, DEVICES-G8).
    public static func emptyTrashConfirmation(itemCount: Int, hasItemsOnDisconnectedDrives: Bool) -> DeleteConfirmation {
        DeleteConfirmation(kind: .emptyTrash, names: [], count: itemCount, hasItemsOnDisconnectedDrives: hasItemsOnDisconnectedDrives)
    }
}
