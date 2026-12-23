import ExplorerCore
import ExplorerOperations
import ExplorerSystem
import Foundation

/// Runs the actions of a rule on one item (RULE-005, RULE-006): every file change is a job of the
/// file operation engine, one after the other, and stops at the first step that fails.
@MainActor
struct RuleRunner {
    /// What happened to an item.
    struct Result {
        var activity: RuleActivity
        /// The items the rule made, moved or changed (their places now).
        var results: [URL] = []
    }

    let app: AppModel
    let planner: RulePlanner

    private var rule: FileRule { planner.rule }
    private var fileSystem: any FileSystemAccess { app.services.fileSystem }

    func run(on item: FileItem) async -> Result {
        var state = RuleItemState(item: item)
        var result = Result(activity: RuleActivity(date: app.scheduler.date, ruleID: rule.id, ruleTitle: RuleSentence.title(of: rule),
                                                   sourcePath: state.path, steps: []))
        for action in rule.actions {
            guard let step = planner.step(for: action, at: state) else { continue }
            let done = await perform(step, at: state)
            result.activity.steps.append(RuleActivity.Step(done.step ?? step, done.outcome))
            result.activity.undo += done.undo
            result.results += done.results
            guard done.outcome == .done else { break }
            state = state.applying(step)
            if step == .moveToTrash {
                result.activity.resultPath = nil
                return result
            }
            if let moved = done.itemURL {
                state.folderPath = moved.deletingLastPathComponent().modelPath
                state.name = FileNameCodec.display(fromPOSIX: moved.modelPath.split(separator: "/").last.map(String.init) ?? "")
            }
            // A script or app may have taken the item away; that is its business.
            if case .runShortcut = step, await !exists(state.path) { break }
            if case .runShellScript = step, await !exists(state.path) { break }
            if case .runAppleScript = step, await !exists(state.path) { break }
        }
        result.activity.resultPath = state.path
        result.results.append(URL(filePath: state.path))
        return result
    }

    // MARK: Steps

    private struct Done {
        var outcome: RuleActivity.Outcome = .done
        /// What was done, when that is not exactly the planned step.
        var step: RuleStep?
        /// Where the item is now, when the step moved or renamed it.
        var itemURL: URL?
        var results: [URL] = []
        var undo: [UndoRecord] = []

        static func failed(_ message: String) -> Done { Done(outcome: .failed(message)) }
    }

    private func perform(_ step: RuleStep, at state: RuleItemState) async -> Done {
        let source = URL(filePath: state.path)
        switch step {
        case .move(let folder): return await transfer(.move, source: source, name: state.name, to: folder)
        case .copy(let folder): return await transfer(.copy, source: source, name: state.name, to: folder)
        case .rename(let name): return await rename(source, to: name, in: state)
        case .addTags(let tags): return await run(.writeProperties(targets: [source], changes: [.addTags(tags)]))
        case .removeTags(let names): return await run(.writeProperties(targets: [source], changes: [.removeTags(names)]))
        case .compress(let folder):
            if let problem = await problem(with: folder) { return .failed(problem) }
            let base = NameGenerator.split(state.name, isFolder: state.item.isFolderLike).base
            return await run(.compress(items: [source], clickedItem: nil, destination: URL(filePath: folder, directoryHint: .isDirectory), baseName: base,
                                       options: ArchiveCreationOptions()))
        case .extract(let folder):
            if let problem = await problem(with: folder) { return .failed(problem) }
            return await run(.extract(archive: source, destination: .newFolderNamedAfterArchive(in: URL(filePath: folder, directoryHint: .isDirectory)),
                                      entries: nil, innerFolder: "", showsFilesWhenComplete: false))
        case .createAlias(let folder):
            if let problem = await problem(with: folder) { return .failed(problem) }
            return await run(.createAliases(targets: [source], in: URL(filePath: folder, directoryHint: .isDirectory), kind: .createAlias))
        case .open(let application):
            return await external { () async throws(ExplorerError) in
                try await app.services.applications.open([source], with: URL(filePath: application, directoryHint: .isDirectory))
            }
        case .freeUpSpace(let afterUpload): return await freeUpSpace(source, afterUpload: afterUpload)
        case .moveToTrash: return await moveToTrash(source)
        case .notify(let message):
            let request = UserNotificationRequest(id: UUID(), title: RuleSentence.title(of: rule), body: message,
                                                  action: .showFolder(URL(filePath: state.folderPath, directoryHint: .isDirectory)))
            await app.notifications?.post(request)
            return Done()
        case .runShortcut(let name):
            return await external { () async throws(ExplorerError) in try await app.services.rules.runShortcut(named: name, item: source) }
        case .runShellScript(let script):
            return await external { () async throws(ExplorerError) in try await app.services.rules.runShellScript(script, item: source) }
        case .runAppleScript(let script):
            return await external { () async throws(ExplorerError) in try await app.services.rules.runAppleScript(script, item: source) }
        }
    }

    private func transfer(_ mode: TransferJob.Mode, source: URL, name: String, to folder: String) async -> Done {
        if let problem = await problem(with: folder, isCreated: true) { return .failed(problem) }
        let destination = URL(filePath: folder, directoryHint: .isDirectory)
        let conflicts = await conflictPolicy(for: folder + "/" + FileNameCodec.posix(fromDisplay: name))
        var done = await run(.ruleTransfer(mode: mode, items: [TransferItem(source: source, destinationFolder: destination, destinationName: nil)]),
                             conflicts: conflicts, destination: destination)
        if mode == .move, done.outcome == .done { done.itemURL = done.results.first }
        return done
    }

    private func rename(_ source: URL, to name: String, in state: RuleItemState) async -> Done {
        func url(_ name: String) -> URL { URL(filePath: state.folderPath + "/" + FileNameCodec.posix(fromDisplay: name)) }
        let isCaseChange = name.compare(state.name, options: .caseInsensitive) == .orderedSame
        var name = name
        var trashed: Done?
        if !isCaseChange, await exists(url(name).modelPath) {
            switch await conflictPolicy(for: url(name).modelPath) {
            case .skip: return Done(outcome: .skipped)
            case .replace:
                let done = await moveToTrash(url(name))
                guard done.outcome == .done else { return done }
                trashed = done
            case .keepBoth:
                for candidate in NameGenerator().candidates(for: name, isFolder: state.item.isFolderLike, strategy: .numbered) {
                    name = candidate
                    if await !exists(url(candidate).modelPath) { break }
                }
            }
        }
        var done = await run(.rename(item: source, newName: name))
        if done.outcome == .done { done.itemURL = done.results.first ?? url(name) }
        done.undo = (trashed?.undo ?? []) + done.undo
        return done
    }

    private func moveToTrash(_ url: URL) async -> Done {
        guard await hasTrash(url) else { return .failed(loc("rules.failure.noTrash")) }
        // `confirmed: false`: should the drive turn out to have no Trash after all, the job asks,
        // and a rule answers every such question with Cancel.
        return await run(.moveToTrash(items: [url], confirmed: false))
    }

    /// Frees the local copy of a file in a cloud (RULE-013). A file that is still uploading or
    /// open is freed later, because most rules look at an item only once.
    private func freeUpSpace(_ url: URL, afterUpload: Bool) async -> Done {
        func later() -> Done {
            app.cloudSpace.freeAfterUpload(url) ? Done(step: .freeUpSpace(afterUpload: true)) : .failed(CloudSpaceObstacle.notInCloud.text)
        }
        if afterUpload { return later() }
        switch await app.cloudSpace.free(url) {
        case .freed: return Done()
        case .alreadyCloudOnly: return Done(outcome: .skipped)
        case .skipped(let obstacle): return obstacle.isTemporary && !rule.looksAgain ? later() : Done(outcome: .skipped)
        case .refused(let message): return .failed(loc("rules.failure.cloudRefused \(message)"))
        case .noEffect: return .failed(loc("rules.failure.cloudNoEffect"))
        case nil: return .failed(loc("rules.status.cloudRefuses \(app.cloudName(of: url.modelPath) ?? "")"))
        }
    }

    private func external(_ body: () async throws(ExplorerError) -> Void) async -> Done {
        do {
            try await body()
            return Done()
        } catch {
            let details = error.underlyingDescription.map { "\n" + $0 } ?? ""
            return .failed(error.message + details)
        }
    }

    private func run(_ intent: FileOperationIntent, conflicts: RuleConflictPolicy? = nil, destination: URL? = nil) async -> Done {
        let job: any OperationJob
        do {
            job = try app.services.jobs.makeJob(for: intent, settings: app.settings)
        } catch {
            return .failed(((error as? ExplorerError) ?? ExplorerError(error, url: nil)).message)
        }
        guard let outcome = await app.operations.performAutomatically(job, conflicts: conflicts ?? rule.conflicts, destination: destination ?? intent.destinationFolder)
        else { return .failed(loc("rules.failure.stopped")) }
        var done = Done(results: outcome.createdItems + outcome.affectedItems, undo: outcome.undo.map { [$0] } ?? [])
        if let failure = outcome.failures.first {
            done.outcome = .failed(failure.error.message)
        } else if outcome.wasCancelled {
            done.outcome = .failed(loc("rules.failure.needsAnswer"))
        } else if !outcome.skippedItems.isEmpty, done.results.isEmpty {
            done.outcome = .skipped
        }
        return done
    }

    // MARK: Checks

    private func exists(_ path: String) async -> Bool {
        (try? await fileSystem.item(at: URL(filePath: path))) != nil
    }

    /// Whether the drive of an item has a Trash. Without one, "replace" keeps both, because a
    /// rule never deletes anything permanently (RULE-006).
    private func hasTrash(_ url: URL) async -> Bool {
        let plan = await app.services.jobs.planDelete([url], permanently: false, settings: app.settings)
        return plan.confirmation?.kind != .deletePermanently
    }

    private func conflictPolicy(for path: String) async -> RuleConflictPolicy {
        guard rule.conflicts == .replace, await exists(path) else { return rule.conflicts }
        return await hasTrash(URL(filePath: path)) ? .replace : .keepBoth
    }

    /// Why nothing can be put into a folder: its drive is not connected, or it is gone.
    /// `isCreated`: missing folders are created, as long as the drive is there.
    private func problem(with folder: String, isCreated: Bool = false) async -> String? {
        if let drive = await RulesCenter.missingDrive(of: folder, fileSystem: fileSystem) { return loc("rules.status.driveMissing \(drive)") }
        if isCreated { return nil }
        return await exists(folder) ? nil : loc("rules.status.folderMissing \(RuleSentence.folderName(folder))")
    }
}
