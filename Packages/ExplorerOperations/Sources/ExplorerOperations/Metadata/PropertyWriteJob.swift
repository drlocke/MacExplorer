import Darwin
import ExplorerCore
import Foundation

/// The `PropertyWriter` job (D-26): writes property changes into one or more items — the details
/// pane and the Properties Details tab (PANE-075, PANE-076, PANE-128, PANE-143), tags from menus
/// and tag drops (MAC-G021, MAC-G026), Read-only (Locked), Hidden, Hide extension, Stationery pad,
/// backup exclusion, Unblock, Always Keep on This Device and dates (DEV-064, DEV-156, DEV-163,
/// DEV-164, DEV-169, PANE-113, PANE-119).
///
/// Every file is written atomically; a failure names the file and offers Try Again / Skip /
/// Cancel (and Continue as Administrator for flags of items the user does not own, D-55). All
/// items form one undo step that writes the previous values back.
public struct PropertyWriteJob: OperationJob {
    public let targets: [URL]
    public let changes: [PropertyChange]
    private let privileged: (any PrivilegedExecuting)?
    private let now: @Sendable () -> Date

    public init(targets: [URL], changes: [PropertyChange], privileged: (any PrivilegedExecuting)? = nil,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.targets = targets
        self.changes = changes
        self.privileged = privileged
        self.now = now
    }

    /// The job that writes undo values back (`UndoRecord.InverseStep.restoreMetadata`).
    public init(restoring values: [String: SettingValue], at item: URL, privileged: (any PrivilegedExecuting)? = nil,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.init(targets: [item], changes: PropertyChange.changes(fromUndoValues: values), privileged: privileged, now: now)
    }

    /// Tags only: Change Tags; flags only: Change Attributes; otherwise Change Properties.
    public var kind: FileOperationKind {
        if !changes.isEmpty, changes.allSatisfy({ $0.field == .tags }) { return .setTags }
        if !changes.isEmpty, changes.allSatisfy(\.field.isAttribute) { return .setAttributes }
        return .writeProperties
    }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: kind, phase: .running, sourceName: targets.first.map(FileNameCodec.displayName(of:)),
                          totalItems: targets.count, totalBytes: 0, startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { targets }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initialProgress, context: context, now: now)
        let io = WriterIOQueue(label: "properties")
        let names = WriterTemporaryNames(jobID: context.jobID)
        let fields = Set(changes.map(\.field))
        let changes = changes
        var undoItems: [UndoRecord.Item] = []
        var affected: [URL] = []
        var skipped: [URL] = []
        var failures: [OperationFailure] = []
        let elevatedCommands = Self.privilegedCommands(for: changes)
        for target in targets {
            do {
                try await context.checkpoint()
            } catch {
                progress.finish(cancelled: true)
                return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, undo: undo(undoItems), wasCancelled: true)
            }
            progress.advance(current: FileNameCodec.displayName(of: target))
            let stateBefore = WriterItemState.capture(target)
            let reason = loc("admin.reason.changeAttributes \(FileNameCodec.displayName(of: target))")
            var elevated: (@Sendable () async throws -> Written)?
            if let privileged, let elevatedCommands {
                elevated = {
                    _ = try await privileged.execute(PrivilegedRequest(commands: elevatedCommands(target), reason: reason))
                    return Written(before: [], usedAdministrator: true)
                }
            }
            let result = try await WriterRecovery.perform(context: context, item: target, elevatedDescription: reason, elevated: elevated) {
                let before = try await PropertyWriter.current(fields, of: target, io: io)
                try await PropertyWriter.apply(changes, to: target, io: io, names: names)
                return Written(before: before, usedAdministrator: false)
            }
            switch result {
            case .done(let written):
                affected.append(target)
                // Changes made with administrator rights are not undoable (OPS-111).
                if !written.usedAdministrator {
                    let after = (try? await PropertyWriter.current(fields, of: target, io: io)) ?? []
                    undoItems.append(UndoRecord.Item(before: .path(stateBefore), after: .path(WriterItemState.capture(target)),
                                                     metadataBefore: PropertyChange.undoValues(written.before),
                                                     metadataAfter: PropertyChange.undoValues(after)))
                }
            case .skipped(let failure):
                failures.append(failure)
                skipped.append(target)
            case .cancelled:
                progress.finish(cancelled: true)
                return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, undo: undo(undoItems), wasCancelled: true)
            }
            progress.advance(items: 1)
        }
        progress.finish(cancelled: false)
        return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, undo: undo(undoItems))
    }

    /// The result of writing one item.
    struct Written: Sendable {
        var before: [PropertyChange]
        var usedAdministrator: Bool
    }

    private func undo(_ items: [UndoRecord.Item]) -> UndoRecord? {
        items.isEmpty ? nil : UndoRecord(kind: kind, items: items, date: now())
    }

    /// The administrator commands for flag changes of items the user does not own (D-55): the
    /// locked and hidden flags and the quarantine removal. `nil` when a change has none. Unlocking
    /// comes first and locking last, so the other changes are not refused by the locked flag.
    static func privilegedCommands(for changes: [PropertyChange]) -> (@Sendable (URL) -> [PrivilegedCommand])? {
        var unlocks = false
        var locks = false
        var otherFlags: [String] = []
        var removesQuarantine = false
        for change in changes {
            switch change {
            case .locked(let locked): if locked { locks = true } else { unlocks = true }
            case .hidden(let hidden): otherFlags.append(hidden ? "hidden" : "nohidden")
            case .quarantine(nil): removesQuarantine = true
            default: return nil
            }
        }
        guard unlocks || locks || !otherFlags.isEmpty || removesQuarantine else { return nil }
        let flags = otherFlags
        let (unlocksValue, locksValue, removesQuarantineValue) = (unlocks, locks, removesQuarantine)
        return { url in
            var commands: [PrivilegedCommand] = []
            if unlocksValue { commands.append(PrivilegedCommand(.setFlags(url, flags: ["nouchg"], recursive: false))) }
            if removesQuarantineValue { commands.append(PrivilegedCommand(.removeExtendedAttribute(url, name: FinderMetadataWriter.quarantineAttribute))) }
            if !flags.isEmpty { commands.append(PrivilegedCommand(.setFlags(url, flags: flags, recursive: false))) }
            if locksValue { commands.append(PrivilegedCommand(.setFlags(url, flags: ["uchg"], recursive: false))) }
            return commands
        }
    }
}
