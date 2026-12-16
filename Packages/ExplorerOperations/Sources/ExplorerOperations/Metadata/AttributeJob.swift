import Darwin
import ExplorerCore
import Foundation

/// Applies attribute changes (Read-only/Locked, Hidden, backup exclusion) to folders and
/// optionally to everything inside them — "Confirm Attribute Changes" (PANE-136, DEV-163,
/// DEV-164, PANE-115).
///
/// With ``Scope/includingEnclosedItems`` the job discovers every item below the targets (symbolic
/// links and packages are items, not entered) and processes them in the safe order: unlocking
/// goes parents before children, locking children before parents. Per-item errors offer Ignore /
/// Ignore All / Try Again / Cancel (the engine's Skip / Skip All / Try Again / Cancel). All items
/// form one undo step.
public struct AttributeJob: OperationJob {
    /// Which items the change applies to.
    public enum Scope: Hashable, Sendable {
        /// "Apply changes to this folder only".
        case itemsOnly
        /// "Apply changes to this folder, subfolders and files".
        case includingEnclosedItems
    }

    /// The attribute changes this job applies.
    public static let supportedFields: Set<PropertyField> = [.locked, .hidden, .excludedFromBackup]

    public let targets: [URL]
    public let changes: [PropertyChange]
    public let scope: Scope
    private let privileged: (any PrivilegedExecuting)?
    private let now: @Sendable () -> Date

    public init(targets: [URL], changes: [PropertyChange], scope: Scope, privileged: (any PrivilegedExecuting)? = nil,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.targets = targets
        self.changes = changes.filter { Self.supportedFields.contains($0.field) }
        self.scope = scope
        self.privileged = privileged
        self.now = now
    }

    public var kind: FileOperationKind { .setAttributes }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: .setAttributes, phase: scope == .itemsOnly ? .running : .discovering,
                          sourceName: targets.first.map(FileNameCodec.displayName(of:)),
                          totalItems: scope == .itemsOnly ? targets.count : nil, startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { targets }

    // MARK: Texts (PANE-136, DEV-163)

    /// "Confirm Attribute Changes".
    public static var confirmationTitle: String { loc("attributes.confirm.title") }

    /// "You have chosen to make the following attribute change(s): …" with the changes listed.
    public static func confirmationMessage(for changes: [PropertyChange]) -> String {
        let list = changes.compactMap(description(of:)).joined(separator: ", ")
        return loc("attributes.confirm.message \(list)")
    }

    /// "Apply changes to this folder only".
    public static var thisFolderOnlyTitle: String { loc("attributes.confirm.thisFolderOnly") }

    /// "Apply changes to this folder, subfolders and files".
    public static var enclosedItemsTitle: String { loc("attributes.confirm.enclosedItems") }

    /// "Applying attributes…" (the progress status).
    public static var progressStatus: String { loc("attributes.progress") }

    /// "An error occurred applying attributes to the file: %@" (the per-item error).
    public static func errorMessage(for failure: OperationFailure) -> String {
        let name = failure.item.map { $0.path } ?? failure.error.displayItemName ?? ""
        return loc("attributes.error \(name)") + " " + failure.error.message // lint:allow a complete sentence, then the error's own message
    }

    /// The Locked prompt for folders: "Apply to enclosed items too?" [This Folder Only] [Apply to All] (DEV-163).
    public static var lockEnclosedItemsQuestion: String { loc("attributes.locked.question") }
    public static var lockThisFolderOnlyTitle: String { loc("attributes.locked.thisFolderOnly") }
    public static var lockApplyToAllTitle: String { loc("attributes.locked.applyToAll") }

    /// The tooltip of the disabled Hidden box of dot names (DEV-164).
    public static var dotNameHiddenToolTip: String { loc("attributes.hidden.dotName") }

    static func description(of change: PropertyChange) -> String? {
        switch change {
        case .locked(true): loc("attributes.change.lock")
        case .locked(false): loc("attributes.change.unlock")
        case .hidden(true): loc("attributes.change.hide")
        case .hidden(false): loc("attributes.change.unhide")
        case .excludedFromBackup(true): loc("attributes.change.excludeFromBackup")
        case .excludedFromBackup(false): loc("attributes.change.includeInBackup")
        case .spotlightIndexing(true): loc("attributes.change.allowIndexing")
        case .spotlightIndexing(false): loc("attributes.change.preventIndexing")
        default: nil
        }
    }

    // MARK: Order

    /// The order of the items: unlocking parents first (pre-order), locking children first
    /// (post-order), everything else pre-order.
    static func ordered(_ items: [URL], locking: Bool) -> [URL] {
        let sorted = items.sorted { lhs, rhs in
            let left = lhs.standardizedFileURL.pathComponents
            let right = rhs.standardizedFileURL.pathComponents
            if left.count != right.count, locking { return left.count > right.count }
            if left.count != right.count { return left.count < right.count }
            return lhs.path < rhs.path
        }
        return sorted
    }

    // MARK: Run

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initialProgress, context: context, now: now)
        let io = WriterIOQueue(label: "attributes")
        var items = targets
        if scope == .includingEnclosedItems {
            let targets = targets
            items = []
            for target in targets {
                do {
                    try await context.checkpoint()
                } catch {
                    progress.finish(cancelled: true)
                    return OperationOutcome(wasCancelled: true)
                }
                items.append(target)
                items += (try? await io.run { Self.enclosedItems(of: target) }) ?? []
            }
        }
        let locking = changes.contains(.locked(true))
        items = Self.ordered(items, locking: locking)
        progress.setTotals(items: items.count, bytes: 0)
        let job = PropertyWriteJob(targets: items, changes: changes, privileged: privileged, now: now)
        let outcome = try await job.runItems(in: context, progress: progress)
        progress.finish(cancelled: outcome.wasCancelled)
        return outcome
    }

    /// Every item below a folder (not following symbolic links, not entering packages), as URLs
    /// below `folder` itself (the enumerator's resolved `/private` form is not leaked).
    static func enclosedItems(of folder: URL) -> [URL] {
        guard let info = try? WriterPOSIX.linkStatus(folder), WriterPOSIX.isDirectory(info),
              let enumerator = FileManager().enumerator(atPath: folder.path) else { return [] }
        var result: [URL] = []
        while let relative = enumerator.nextObject() as? String {
            let isDirectory = (enumerator.fileAttributes?[.type] as? FileAttributeType) == .typeDirectory
            let item = folder.appending(path: relative, directoryHint: .notDirectory)
            result.append(item)
            if isDirectory, (try? item.resourceValues(forKeys: [.isPackageKey]).isPackage) == true { enumerator.skipDescendants() }
        }
        return result
    }
}

extension PropertyWriteJob {
    /// Runs the job with an existing progress reporter (used by ``AttributeJob``).
    func runItems(in context: any OperationContext, progress: WriterProgress) async throws -> OperationOutcome {
        let relay = ProgressRelayContext(base: context, progress: progress)
        return try await run(in: relay)
    }
}

/// Forwards everything to the engine's context except progress, which the enclosing job reports:
/// the nested job's item count is added to the count the outer reporter had when the nested job
/// started. Terminal snapshots only contribute their counts (the outer job ends the phase).
final class ProgressRelayContext: OperationContext {
    private let base: any OperationContext
    private let progress: WriterProgress
    private let itemOffset: Int
    private let byteOffset: Int64

    init(base: any OperationContext, progress: WriterProgress) {
        self.base = base
        self.progress = progress
        itemOffset = progress.completedItems
        byteOffset = progress.completedBytes
    }

    var jobID: UUID { base.jobID }
    var descriptorAllowance: Int? { base.descriptorAllowance }

    func report(_ progress: OperationProgress) {
        guard progress.phase != .discovering else { return }
        self.progress.set(items: itemOffset + progress.completedItems, bytes: byteOffset + progress.completedBytes,
                          current: progress.currentItemName)
    }

    func checkpoint() async throws { try await base.checkpoint() }

    func resolve(_ conflict: FileConflict) async throws -> ConflictResolution { try await base.resolve(conflict) }

    func recover(from failure: OperationFailure) async throws -> ErrorRecovery { try await base.recover(from: failure) }

    func performAsAdministrator(_ description: String, _ body: @Sendable () async throws -> Void) async throws {
        try await base.performAsAdministrator(description, body)
    }
}
