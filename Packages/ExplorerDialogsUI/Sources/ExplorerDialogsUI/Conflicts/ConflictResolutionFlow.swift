import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// Answers one batch of name conflicts of a job (`DialogPresenting.resolveConflicts`, OPS-059 …
/// OPS-063, D-41) with the dialogs of each kind, in the order the kinds first occur:
///
/// - File onto file: "Replace or Skip Files"; its Replace or Skip applies to the batch and,
///   with "Do this for the next N conflicts", to later file conflicts of the job; "Let me
///   decide" opens "File Conflicts" for the file conflicts and the batch's type mismatches
///   (Replace across types only there).
/// - Folder onto folder: "Confirm Folder Replace" per folder, "Do this for all current items"
///   answers the batch's other folders and later ones.
/// - File onto folder or the reverse: Skip / Keep Both / Cancel per item.
///
/// Stop or Cancel anywhere cancels the job (every resolution `.cancel`); items already done
/// stay. Task cancellation (the job was cancelled from its row) ends the open dialog the same way.
public final class ConflictResolutionFlow {
    private let conflicts: [FileConflict]
    private let job: OperationProgress
    private let environment: DialogEnvironment
    private let host: any DialogPresentationHost
    private let placement: () -> DialogPlacement

    /// The dialogs shown so far (tests inspect them).
    public private(set) var replaceOrSkipDialog: ReplaceOrSkipDialog?
    /// The detailed dialog, if it was opened.
    public private(set) var fileConflictsDialog: FileConflictsDialog?

    /// A flow for one batch; `placement` is evaluated for each dialog.
    public init(conflicts: [FileConflict], job: OperationProgress, environment: DialogEnvironment, host: any DialogPresentationHost,
                placement: @escaping () -> DialogPlacement) {
        self.conflicts = conflicts
        self.job = job
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    /// Runs the dialogs and returns one resolution per conflict.
    public func run() async -> ConflictAnswer {
        guard !conflicts.isEmpty else { return ConflictAnswer(resolutions: []) }
        var resolutions = [ConflictResolution?](repeating: nil, count: conflicts.count)
        var standing: [ConflictResolution.Kind: ConflictResolution] = [:]
        var skipsIdentical = false
        var kinds: [ConflictResolution.Kind] = []
        for conflict in conflicts where !kinds.contains(conflict.kind) { kinds.append(conflict.kind) }
        let cancelled = ConflictAnswer.all(.cancel, for: conflicts)

        for kind in kinds {
            let indices = conflicts.indices.filter { conflicts[$0].kind == kind && resolutions[$0] == nil }
            guard !indices.isEmpty else { continue }
            switch kind {
            case .fileOntoFile:
                let dialog = ReplaceOrSkipDialog(conflicts: indices.map { conflicts[$0] }, job: job, environment: environment)
                replaceOrSkipDialog = dialog
                let result = await dialog.run(host: host, placement: placement())
                switch result.choice {
                case .replace, .skip:
                    let resolution: ConflictResolution = result.choice == .replace ? .replace : .skip
                    for index in indices { resolutions[index] = resolution }
                    if result.appliesToLaterConflicts { standing[.fileOntoFile] = resolution }
                case .decide:
                    let detailed = conflicts.indices.filter {
                        resolutions[$0] == nil && (conflicts[$0].kind == .fileOntoFile || conflicts[$0].kind == .typeMismatch)
                    }
                    let details = FileConflictsDialog(conflicts: detailed.map { conflicts[$0] }, job: job, environment: environment)
                    fileConflictsDialog = details
                    switch await details.run(host: host, placement: placement()) {
                    case .continue(let answer):
                        for (offset, index) in detailed.enumerated() {
                            resolutions[index] = offset < answer.resolutions.count ? answer.resolutions[offset] : .skip
                        }
                        skipsIdentical = answer.skipsIdenticalFiles
                    case .cancel:
                        return cancelled
                    }
                case .stop:
                    return cancelled
                }
            case .folderOntoFolder:
                for (position, index) in indices.enumerated() {
                    guard resolutions[index] == nil else { continue }
                    let later = indices.count - position - 1 + conflicts[index].remainingConflictsOfSameKind
                    let answer = await FolderMergeAlert.ask(conflicts[index], offersApplyToAll: later > 0, environment: environment,
                                                            host: host, placement: placement())
                    let resolution: ConflictResolution
                    switch answer.choice {
                    case .merge: resolution = .merge
                    case .skip: resolution = .skip
                    case .cancel: return cancelled
                    }
                    resolutions[index] = resolution
                    if answer.appliesToAll {
                        for other in indices[(position + 1)...] where resolutions[other] == nil { resolutions[other] = resolution }
                        standing[.folderOntoFolder] = resolution
                    }
                }
            case .typeMismatch:
                for (position, index) in indices.enumerated() {
                    guard resolutions[index] == nil else { continue }
                    let later = indices.count - position - 1 + conflicts[index].remainingConflictsOfSameKind
                    let answer = await TypeMismatchAlert.ask(conflicts[index], offersApplyToAll: later > 0, environment: environment,
                                                              host: host, placement: placement())
                    let resolution: ConflictResolution
                    switch answer.choice {
                    case .keepBoth: resolution = .keepBoth
                    case .skip: resolution = .skip
                    case .cancel: return cancelled
                    }
                    resolutions[index] = resolution
                    if answer.appliesToAll {
                        for other in indices[(position + 1)...] where resolutions[other] == nil { resolutions[other] = resolution }
                        standing[.typeMismatch] = resolution
                    }
                }
            }
        }
        return ConflictAnswer(resolutions: resolutions.map { $0 ?? .skip }, standing: standing, skipsIdenticalFiles: skipsIdentical)
    }
}
