import Darwin
import ExplorerCore
import Foundation

/// The blocking worker of a ``TransferJob``: discovery, pre-flight, conflict planning (this
/// file) and execution (`TransferWorker+Execution.swift`). Runs on the job's private queue.
final class TransferWorker {
    /// What happens to an item that meets an existing destination item.
    enum Decision: Equatable {
        /// No conflict: create the item under its name.
        case create
        case replace
        case skip
        /// Keep both: the incoming item gets this (POSIX) name.
        case keepBoth(String)
        /// Merge two folders (never packages, OPS-062).
        case merge
        /// A resumed copy already committed this item (OPS-G012).
        case alreadyDone
    }

    /// One top-level item with its plan.
    final class Planned {
        let index: Int
        let item: TransferItem
        let sourceURL: URL
        var node: SourceNode?
        var destinationFolder: URL
        /// The POSIX name at the destination.
        var destinationName: String = ""
        var sourceVolume: VolumeCapability?
        var destinationVolume: VolumeCapability?
        var decision: Decision = .create
        var isSkipped = false
        /// Moving into the own folder: nothing to do (OPS-064).
        var isNoOp = false
        /// Copy into the own folder: "Name - Copy" (OPS-005).
        var usesCopyName = false
        /// Decisions for items inside merged folders, by source-relative path.
        var nested: [String: Decision] = [:]
        /// Destination names that differ from the source names (invalid characters, DEV-055), by
        /// source-relative path ("" is the item itself).
        var renamed: [String: String] = [:]
        /// Source-relative paths skipped by the pre-flight.
        var skippedPaths: Set<String> = []
        /// Committed items of a resumed copy by destination path (OPS-G012).
        var resumeCommitted: [String: JournalEntry] = [:]
        /// Everything below the item was transferred (moves collapse their undo record).
        var isComplete = true
        /// The destination is in iCloud Drive or a File Provider domain: file temps are written
        /// to the item replacement directory, outside the synced folder (OPS-G005).
        var stagesOutsideDestination = false

        init(index: Int, item: TransferItem) {
            self.index = index
            self.item = item
            sourceURL = item.source.standardizedFileURL
            destinationFolder = item.destinationFolder.standardizedFileURL
        }

        var isActive: Bool { !isSkipped && !isNoOp && node != nil }
        var sameVolume: Bool {
            guard let sourceVolume, let destinationVolume else { return false }
            return sourceVolume.device == destinationVolume.device
        }
        var destinationURL: URL { destinationFolder.appending(component: destinationName) } // posix-name: destinationName is POSIX
    }

    let job: TransferJob
    let runtime: JobRuntime
    let services: OperationServices
    lazy var copier = FileCopier(runtime: runtime)
    lazy var publisher = Publisher(runtime: runtime)
    lazy var trashMover = TrashMover(runtime: runtime)
    lazy var discovery = SourceDiscovery(runtime: runtime)

    var isMove: Bool { job.mode == .move }
    var settings: AppSettings { runtime.settings }

    // Outcome
    var created: [URL] = []
    var affected: [URL] = []
    /// Skipped and failed items are journaled as they happen (OPS-G034: a crash must not lose
    /// the summary); the counters remember how far the journal got.
    var skipped: [URL] = [] {
        didSet { journalNewSkips() }
    }
    var failures: [OperationFailure] = [] {
        didSet { journalNewFailures() }
    }
    private var journaledSkipCount = 0
    private var journaledFailureCount = 0
    var notes: [OperationNote] = []
    var undoItems: [UndoRecord.Item] = []
    var suppressesSelection = false
    var dropBoxCount = 0
    var dropBoxName: String?

    // Cross-volume moves (OPS-G008)
    struct PendingDeletion {
        var rootPath: String
        var components: [String]
        var isDirectory: Bool
        var sourceState: UndoRecord.ItemState
        var destination: URL
        var plannedIndex: Int
        var isTopLevel: Bool
        var replaced: ReplacedOriginal?
    }

    var pendingDeletions: [PendingDeletion] = []
    var pendingUnlocks: [Bool] = []
    /// Plans whose moved folder could not be removed completely.
    var incompletePlans: Set<Int> = []
    /// The plan index of each undo item (negative markers: a completely moved top-level folder).
    var undoPlanIndex: [Int] = []
    /// Trash ledger records of items restored by this job (DEV-099).
    var restoredRecordIDs: Set<UUID> = []
    var batchFiles = 0
    var batchBytes: Int64 = 0
    var batchStart = ContinuousClock.now
    /// Destination folders that need the final flush (OPS-G008).
    var flushFolders: [String: VolumeCapability] = [:]
    /// The staging folders of cloud destinations by volume (OPS-G005); `nil` records a volume
    /// whose replacement directory could not be used (temps then go to the destination).
    var stagingFolders: [Int64: StagingFolder?] = [:]
    /// Cloud-only sources the download phase made local, by path (DEV-066).
    var downloadedPlaceholders: Set<String> = []

    /// An item replacement directory the job writes its temps to, open for the whole job.
    final class StagingFolder {
        let descriptor: OwnedDescriptor
        let path: String

        init(descriptor: OwnedDescriptor, path: String) {
            self.descriptor = descriptor
            self.path = path
        }

        var staging: Publisher.Staging { Publisher.Staging(descriptor: descriptor.fd, folder: path) }
    }

    init(job: TransferJob, context: any OperationContext, nested: Bool = false) {
        self.job = job
        services = job.services
        runtime = JobRuntime(context: context, services: job.services, kind: job.kind, initial: job.initialProgress, operationID: nested ? UUID() : nil)
    }

    // MARK: Run

    func run() throws -> OperationOutcome {
        var cancelled = false
        do {
            var planned = try discover()
            try preflight(planned)
            planned += extraPlans
            try openJournal(planned)
            try planConflicts(planned)
            let active = planned.filter(\.isActive)
            runtime.context.setStatusDetail(nil)
            runtime.setTotals(items: active.reduce(0) { $0 + ($1.node?.itemCount ?? 0) }, bytes: active.reduce(0) { $0 + ($1.node?.totalBytes ?? 0) })
            defer { removeStagingFolders() }
            try downloadCloudOnlyItems(active)
            try execute(planned)
            try finishDurability()
            try finalFlush()
            runtime.journal?.finish(.completed)
            if let resumed = job.options.resumedOperationID { services.journals.remove(resumed) }
        } catch is CancellationError {
            cancelled = true
            completePendingMovesAfterCancel()
            runtime.journal?.finish(.cancelled)
        } catch is JobStopped {
            cancelled = true
            completePendingMovesAfterCancel()
            runtime.journal?.finish(.stopped)
        } catch let error where simulatedCrash(in: error) != nil {
            throw error
        } catch {
            runtime.journal?.finish(.failed)
            throw error
        }
        trashMover.flush()
        return makeOutcome(cancelled: cancelled)
    }

    // MARK: Discovery (OPS-046)

    func discover() throws -> [Planned] {
        var planned: [Planned] = []
        var counters = (items: 0, bytes: Int64(0))
        runtime.reportDiscovering(items: 0, bytes: 0)
        for (index, item) in job.items.enumerated() {
            try runtime.checkpoint()
            let plan = Planned(index: index, item: item)
            let subject = AttemptSubject(source: plan.sourceURL, containingFolderName: FileNameCodec.displayName(of: plan.sourceURL.deletingLastPathComponent()))
            let result = try runtime.attempt(subject) { _ -> SourceNode in
                guard let node = try discovery.discover(plan.sourceURL, counters: &counters) else {
                    throw EngineIOError.posix(ENOENT, call: .openSource, path: plan.sourceURL.path)
                }
                return node
            }
            switch result {
            case .done(let node):
                plan.node = node
            case .skipped(let failure):
                recordSkip(plan.sourceURL, failure: failure)
                plan.isSkipped = true
            case .elevated:
                plan.isSkipped = true
            }
            runtime.reportDiscovering(items: counters.items, bytes: counters.bytes)
            planned.append(plan)
        }
        for plan in planned where plan.node != nil {
            plan.sourceVolume = try? services.volumes.capability(for: plan.sourceURL.deletingLastPathComponent())
            try prepareDestination(plan)
        }
        return planned
    }

    private func prepareDestination(_ plan: Planned) throws {
        let folder = plan.destinationFolder
        let subject = AttemptSubject(destination: folder, isFolder: true, privileged: .createFolder(folder))
        let result = try runtime.attempt(subject) { _ -> Bool in
            var info = stat()
            if lstat(folder.path, &info) == 0 {
                guard info.isDirectory else { throw EngineIOError.posix(ENOTDIR, call: .create, path: folder.path) }
                return true
            }
            guard job.options.createsMissingFolders else { throw EngineIOError.posix(ENOENT, call: .create, path: folder.path) }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                throw EngineIOError.posix((error as NSError).underlyingPOSIXCode ?? EACCES, call: .create, path: folder.path)
            }
            return true
        }
        switch result {
        case .done, .elevated:
            plan.destinationVolume = try? services.volumes.capability(for: folder)
        case .skipped(let failure):
            recordSkip(plan.sourceURL, failure: failure)
            plan.isSkipped = true
        }
    }

    // MARK: Pre-flight (OPS-046, OPS-064, OPS-069, OPS-071, DEV-013, DEV-055, OPS-G016, OPS-G017, MAC-G041)

    func preflight(_ planned: [Planned]) throws {
        try checkReadOnlyDestinations(planned)
        try checkSameFolderAndNesting(planned)
        let active = planned.filter(\.isActive)
        guard !active.isEmpty else { return }
        if !job.options.isUndoStep, !job.options.skipsWarnings {
            try checkProviderRules(active)
            if isMove { try checkCloudRemoval(active) }
            try checkBusyItems(active)
        }
        try checkConstraints(planned.filter(\.isActive))
        if !job.options.isUndoStep, !job.options.skipsWarnings {
            try checkProviderNames(planned.filter(\.isActive))
        }
        try checkAppleDoubleProperties(planned.filter(\.isActive))
        try checkFreeSpace(planned.filter(\.isActive))
        noteDropBoxes(planned.filter(\.isActive))
    }

    private func checkReadOnlyDestinations(_ planned: [Planned]) throws {
        var checked: Set<Int64> = []
        for plan in planned where plan.isActive {
            guard let volume = plan.destinationVolume, !checked.contains(volume.device) else { continue }
            checked.insert(volume.device)
            guard volume.isReadOnly else { continue }
            let error = ExplorerError(.readOnlyVolume, url: plan.destinationFolder, itemName: volume.name, domain: NSPOSIXErrorDomain, code: Int(EROFS), posixCode: EROFS)
            var failure = runtime.makeFailure(error, phase: .create, subject: AttemptSubject(destination: plan.destinationFolder, destinationVolume: volume), isRetryable: false)
            failure.context?.volumeName = volume.name
            failure.context?.fileSystemType = volume.fileSystemType
            _ = try runtime.decide(failure)
            throw CancellationError()
        }
    }

    private func checkSameFolderAndNesting(_ planned: [Planned]) throws {
        for plan in planned where plan.isActive {
            guard let node = plan.node else { continue }
            let sourceParent = Self.canonical(plan.sourceURL.deletingLastPathComponent().path)
            let destination = Self.canonical(plan.destinationFolder.path)
            if sourceParent == destination {
                if isMove, plan.item.destinationName == nil || plan.item.destinationName == FileNameCodec.display(fromPOSIX: node.name) {
                    plan.isNoOp = true
                    continue
                }
                if !isMove, plan.item.destinationName == nil { plan.usesCopyName = true }
            }
            if job.mode == .duplicate, plan.item.destinationName == nil { plan.usesCopyName = true }
            let source = Self.canonical(plan.sourceURL.path)
            if node.isContainer, destination == source || destination.hasPrefix(source + "/") {
                var context = FailureContext(phase: .create, role: .destination, operation: job.kind, isFolder: true)
                context.special = .destinationInsideSource
                let failure = OperationFailure(error: ExplorerError(.sourceInsideDestination, url: plan.sourceURL), item: plan.sourceURL, isRetryable: false, context: context)
                try skipOrCancel(plan, failure: failure)
            }
        }
    }

    /// Asks a Skip / Cancel sheet for an item that can't be transferred.
    func skipOrCancel(_ plan: Planned, failure: OperationFailure) throws {
        let decision = try runtime.decide(failure)
        switch decision.recovery {
        case .cancel: throw CancellationError()
        default:
            recordSkip(plan.sourceURL, failure: failure)
            plan.isSkipped = true
        }
    }

    /// The declared rules of File Provider domains (MAC-G045), once per destination folder.
    private func checkProviderRules(_ active: [Planned]) throws {
        guard services.providerRules != nil else { return }
        var order: [URL] = []
        var groups: [URL: [FileProviderRuleItem]] = [:]
        for plan in active {
            guard let node = plan.node else { continue }
            if groups[plan.destinationFolder] == nil { order.append(plan.destinationFolder) }
            groups[plan.destinationFolder, default: []].append(FileProviderRuleItem(url: plan.sourceURL, isFolder: node.kind == .directory))
        }
        for folder in order {
            let items = groups[folder] ?? []
            try runtime.checkProviderRules(isMove ? .move(destination: folder) : .copy(destination: folder), items: items)
        }
    }

    private func checkCloudRemoval(_ active: [Planned]) throws {
        let destination = active[0].destinationFolder
        guard let warning = CloudRemovalCheck.warning(for: active.map(\.sourceURL), operation: .move(destination: destination), settings: settings, provider: services.ubiquity) else { return }
        let answer = try runtime.ask(OperationQuestion(.cloudRemoval(warning), items: active.map(\.sourceURL)))
        guard answer.choice == warning.confirmChoice else { throw CancellationError() }
    }

    private func checkBusyItems(_ active: [Planned]) throws {
        let detector = services.busyDetector
        let busy = detector.busyItems(active.map(\.sourceURL))
        if !busy.isEmpty {
            let names = busy.map { FileNameCodec.displayName(of: $0.url) }
            let answer = try runtime.ask(OperationQuestion(.busyItems(names: Array(names.prefix(OperationQuestion.listedNameLimit)), count: busy.count), items: busy.map(\.url)))
            switch answer.choice {
            case .waitAndCopy:
                runtime.context.setStatusDetail(.waitingForBusyItems)
                let context = runtime.context
                try detector.waitUntilStable(busy.map(\.url), stableFor: services.retries.busyStability, isCancelled: { context.isCancellationRequested })
                runtime.context.setStatusDetail(nil)
            case .copyAnyway:
                break
            default:
                let busyURLs = Set(busy.map { $0.url.standardizedFileURL })
                for plan in active where busyURLs.contains(plan.sourceURL) {
                    plan.isSkipped = true
                    skipped.append(plan.sourceURL)
                }
            }
        }
        for plan in active where plan.isActive {
            guard let node = plan.node else { continue }
            if node.kind == .file {
                let siblings = detector.databaseSiblings(of: plan.sourceURL).filter { sibling in !active.contains { $0.sourceURL == sibling.standardizedFileURL } }
                if let sibling = siblings.first {
                    let answer = try runtime.ask(OperationQuestion(
                        .databaseSiblings(name: FileNameCodec.displayName(of: plan.sourceURL), sibling: FileNameCodec.displayName(of: sibling)),
                        items: [plan.sourceURL] + siblings
                    ))
                    switch answer.choice {
                    case .includeThem: try includeSiblings(siblings, like: plan)
                    case .copyOnlySelected: break
                    default: throw CancellationError()
                    }
                }
            }
            if node.kind == .package, let application = detector.applicationUsingLibrary(plan.sourceURL) {
                let answer = try runtime.ask(OperationQuestion(.packageInUse(name: FileNameCodec.displayName(of: plan.sourceURL), application: application), items: [plan.sourceURL]))
                switch answer.choice {
                case .copyAnyway: break
                case .skip:
                    plan.isSkipped = true
                    skipped.append(plan.sourceURL)
                default: throw CancellationError()
                }
            }
        }
        if isMove {
            let inUse = active.filter { $0.isActive && !services.openFiles.processesUsing($0.sourceURL).isEmpty }
            if !inUse.isEmpty {
                let answer = try runtime.ask(OperationQuestion(.itemsInUseDuringMove, items: inUse.map(\.sourceURL)))
                guard answer.choice == .moveAnyway else { throw CancellationError() }
            }
        }
    }

    /// Adds the `-wal`/`-shm` siblings to the job ("Include Them", OPS-G017).
    private func includeSiblings(_ siblings: [URL], like plan: Planned) throws {
        var counters = (items: 0, bytes: Int64(0))
        for sibling in siblings {
            let extra = Planned(index: extraPlans.count + 10_000, item: TransferItem(source: sibling, destinationFolder: plan.destinationFolder))
            extra.node = try discovery.discover(sibling, counters: &counters)
            extra.sourceVolume = plan.sourceVolume
            extra.destinationVolume = plan.destinationVolume
            extra.usesCopyName = plan.usesCopyName
            extraPlans.append(extra)
        }
    }

    /// Items added during the pre-flight (database siblings).
    var extraPlans: [Planned] = []

    private func checkConstraints(_ active: [Planned]) throws {
        var issues: [OperationQuestion.ConstraintIssue] = []
        var issuePaths: [(Planned, String)] = []
        var invalid: [(Planned, String, String)] = []
        for plan in active {
            guard let node = plan.node, let volume = plan.destinationVolume else { continue }
            let rules = volume.nameRules(windowsRulesEverywhere: settings.files.windowsNameRulesEverywhere)
            walk(node, relativePath: "") { child, relative in
                let isTop = relative.isEmpty
                let name = isTop ? (plan.item.destinationName ?? FileNameCodec.display(fromPOSIX: child.name)) : FileNameCodec.display(fromPOSIX: child.name)
                let violations = NameValidator.constraintViolations(
                    name: name, fileSize: child.kind == .file || child.kind == .package ? child.totalBytes : nil,
                    isFolder: child.kind == .directory, isSymbolicLink: child.kind == .symbolicLink, rules: rules
                )
                for violation in violations {
                    switch violation {
                    case .invalidName(let nameIssues) where nameIssues.contains(where: { $0 != .tooLong }):
                        if !invalid.contains(where: { $0.0 === plan && $0.1 == relative }) { invalid.append((plan, relative, name)) }
                    case .invalidName:
                        // A name that is only too long gets the "Destination Path Too Long" sheet
                        // with Rename… when it is written (OPS-068).
                        break
                    case .hardLinksUnsupported:
                        // Hard links become independent files (OPS-056).
                        break
                    default:
                        issues.append(OperationQuestion.ConstraintIssue(name: name, violation: violation))
                        issuePaths.append((plan, relative))
                    }
                }
                return true
            }
        }
        if !issues.isEmpty {
            let destinationName = active[0].destinationVolume?.name ?? FileNameCodec.displayName(of: active[0].destinationFolder)
            let answer = try runtime.ask(OperationQuestion(.constraintViolations(issues: issues, destinationName: destinationName)))
            guard answer.choice == .skip else { throw CancellationError() }
            for (plan, relative) in issuePaths { skipPath(plan, relative) }
        }
        let remaining = invalid.filter { !$0.0.skippedPaths.contains($0.1) && !$0.0.isSkipped }
        guard !remaining.isEmpty else { return }
        var choice: OperationChoice
        switch settings.files.windowsInvalidCharacters {
        case .replace: choice = .renameAutomatically
        case .keep: choice = .keep
        case .ask:
            let fileSystem = remaining[0].0.destinationVolume?.fileSystemType ?? ""
            let canKeep = fileSystem != "msdos"
            let answer = try runtime.ask(OperationQuestion(.invalidNames(names: Array(remaining.map(\.2).prefix(OperationQuestion.listedNameLimit)), count: remaining.count, canKeep: canKeep)))
            choice = answer.choice
        }
        switch choice {
        case .renameAutomatically:
            for (plan, relative, name) in remaining {
                guard let volume = plan.destinationVolume else { continue }
                let rules = volume.nameRules(windowsRulesEverywhere: settings.files.windowsNameRulesEverywhere)
                let sanitized = FileNameCodec.posix(fromDisplay: NameValidator.sanitized(name, rules: rules))
                plan.renamed[relative] = sanitized
                notes.append(.renamed(originalName: name, to: plan.destinationFolder.appending(component: sanitized))) // posix-name: codec output
            }
        case .keep:
            break
        case .skip:
            for (plan, relative, _) in remaining { skipPath(plan, relative) }
        default:
            throw CancellationError()
        }
    }

    /// Names, sizes and items that cloud providers reject or exclude (OPS-G027). For a
    /// destination in a OneDrive or SharePoint domain, "OneDrive can't sync some of these
    /// items" lists every item OneDrive's rules reject, with the reasons, and offers [Rename
    /// Automatically] [Copy Anyway] [Skip These]. Items excluded from sync are no error; the
    /// summary reports them ("1 item won't be synced by OneDrive").
    private func checkProviderNames(_ active: [Planned]) throws {
        var destinations: [URL: UbiquityInfo] = [:]
        var rejected: [(plan: Planned, relative: String, issue: OperationQuestion.ProviderIssue)] = []
        var rejectingProvider: String?
        var excluded: [(provider: String, count: Int)] = []
        for plan in active where plan.isActive {
            guard let node = plan.node else { continue }
            let destination = destinations[plan.destinationFolder] ?? services.ubiquity.info(for: plan.destinationFolder)
            destinations[plan.destinationFolder] = destination
            guard destination.isUbiquitous else { continue }
            // A move inside the same synced folder tree changes nothing for the provider.
            if isMove, plan.sameVolume, services.ubiquity.info(for: plan.sourceURL.deletingLastPathComponent()).isUbiquitous { continue }
            let providerName = destination.providerName ?? loc("ops.provider.defaultName")
            var excludedHere = 0
            walk(node, relativePath: "") { child, relative in
                if plan.skippedPaths.contains(relative) { return false }
                let url = relative.isEmpty ? plan.sourceURL : plan.sourceURL.appending(path: relative) // posix-name: source tree
                if services.ubiquity.isExcludedFromSync(url) {
                    // Counted once; its contents are excluded with it.
                    excludedHere += 1
                    return false
                }
                guard let provider = destination.nameRuleProvider else { return child.kind == .directory }
                let name = Self.destinationDisplayName(plan, relative: relative, node: child)
                let size: Int64? = child.kind == .file || child.kind == .package ? child.totalBytes : nil
                let reasons = NameValidator.providerReasons(for: name, fileSize: size, provider: provider)
                if !reasons.isEmpty {
                    rejected.append((plan, relative, OperationQuestion.ProviderIssue(name: name, reasons: reasons)))
                    rejectingProvider = rejectingProvider ?? providerName
                }
                return child.kind == .directory
            }
            if excludedHere > 0 {
                if let index = excluded.firstIndex(where: { $0.provider == providerName }) {
                    excluded[index].count += excludedHere
                } else {
                    excluded.append((providerName, excludedHere))
                }
            }
        }
        for entry in excluded { notes.append(.notSyncedByProvider(count: entry.count, providerName: entry.provider)) }
        guard let provider = rejectingProvider, !rejected.isEmpty else { return }
        let answer = try runtime.ask(OperationQuestion(.providerRejects(providerName: provider, issues: rejected.map(\.issue)),
                                                       items: rejected.map { $0.relative.isEmpty ? $0.plan.sourceURL : $0.plan.sourceURL.appending(path: $0.relative) })) // posix-name: source tree
        switch answer.choice {
        case .renameAutomatically:
            for entry in rejected {
                let repaired = Self.providerSafeName(entry.issue.name, reasons: entry.issue.reasons)
                guard repaired != entry.issue.name else { continue }
                let posix = FileNameCodec.posix(fromDisplay: repaired)
                entry.plan.renamed[entry.relative] = posix
                let folder = entry.relative.contains("/")
                    ? entry.plan.destinationURL.appending(path: (entry.relative as NSString).deletingLastPathComponent) // posix-name: source tree
                    : (entry.relative.isEmpty ? entry.plan.destinationFolder : entry.plan.destinationURL)
                notes.append(.renamed(originalName: entry.issue.name, to: folder.appending(component: posix))) // posix-name: codec output
            }
        case .copyAnyway:
            break
        case .skipThese:
            for entry in rejected { skipPath(entry.plan, entry.relative) }
        default:
            throw CancellationError()
        }
    }

    /// The display name an item gets at the destination (renames of the pre-flight, the
    /// requested name of a top-level item, or its own name).
    static func destinationDisplayName(_ plan: Planned, relative: String, node: SourceNode) -> String {
        if let renamed = plan.renamed[relative] { return FileNameCodec.display(fromPOSIX: renamed) }
        if relative.isEmpty, let requested = plan.item.destinationName { return requested }
        return FileNameCodec.display(fromPOSIX: node.name)
    }

    /// A name OneDrive accepts for "Rename Automatically" (OPS-G027): rejected characters
    /// become "_", leading and trailing spaces go, reserved and excluded names get a "_" so
    /// they are synced. A file that is too large keeps its name.
    static func providerSafeName(_ name: String, reasons: [NameValidator.ProviderReason]) -> String {
        var result = name
        for reason in reasons {
            switch reason {
            case .invalidCharacters(let characters):
                result = String(result.map { characters.contains($0) ? "_" : $0 })
            case .leadingOrTrailingSpace:
                result = result.trimmingCharacters(in: .whitespaces)
            case .reservedName, .desktopIni, .lockFile:
                // "desktop.ini" → "desktop_.ini", "CON.txt" → "CON_.txt", ".lock" → ".lock_".
                let (base, pathExtension) = NameGenerator.split(result, isFolder: false)
                result = pathExtension.map { base + "_." + $0 } ?? base + "_"
            case .containsVTI:
                result = result.replacingOccurrences(of: "_vti_", with: "-vti-", options: .caseInsensitive)
            case .officeTemporaryFile:
                if result.hasPrefix("~$") { result = "_" + result.dropFirst(2) }
            case .fileTooLarge:
                break
            }
        }
        return result.isEmpty ? "_" : result
    }

    private func skipPath(_ plan: Planned, _ relative: String) {
        if relative.isEmpty {
            plan.isSkipped = true
            skipped.append(plan.sourceURL)
        } else {
            plan.skippedPaths.insert(relative)
            plan.isComplete = false
            skipped.append(plan.sourceURL.appending(path: relative))
        }
    }

    private func checkAppleDoubleProperties(_ active: [Planned]) throws {
        guard settings.files.avoidAppleDoubleFiles else { return }
        for plan in active where plan.isActive {
            guard let node = plan.node, let volume = plan.destinationVolume, !volume.storesExtendedAttributesNatively else { continue }
            var losing: [String] = []
            walk(node, relativePath: "") { child, relative in
                if child.kind == .file || child.kind == .package {
                    let url = relative.isEmpty ? plan.sourceURL : plan.sourceURL.appending(path: relative)
                    if Self.hasPropertiesLostWithoutAttributes(url) { losing.append(relative) }
                }
                return child.kind == .directory
            }
            for relative in losing {
                let url = relative.isEmpty ? plan.sourceURL : plan.sourceURL.appending(path: relative)
                let answer = try runtime.ask(OperationQuestion(.copyWithoutProperties(name: FileNameCodec.displayName(of: url)), items: [url]))
                switch answer.choice {
                case .copyWithoutProperties: continue
                case .skip: skipPath(plan, relative)
                default: throw CancellationError()
                }
            }
        }
    }

    /// Whether a file has tags or a resource fork, which a copy without extended attributes
    /// loses (OPS-054).
    static func hasPropertiesLostWithoutAttributes(_ url: URL) -> Bool {
        let names = ["com.apple.metadata:_kMDItemUserTags", "com.apple.ResourceFork", "com.apple.metadata:kMDItemFinderComment"]
        return names.contains { getxattr(url.path, $0, nil, 0, 0, XATTR_NOFOLLOW) > 0 }
    }

    private func checkFreeSpace(_ active: [Planned]) throws {
        var needs: [Int64: (Int64, VolumeCapability, URL)] = [:]
        for plan in active {
            guard let node = plan.node, let volume = plan.destinationVolume else { continue }
            if plan.sameVolume, isMove || volume.supportsCloning { continue }
            let current = needs[volume.device]?.0 ?? 0
            needs[volume.device] = (current + node.allocatedBytes, volume, plan.destinationFolder)
        }
        for (_, value) in needs {
            let (need, volume, folder) = value
            while let available = services.hooks?.availableSpace(forFolder: folder) ?? VolumeSpace.available(at: folder), need > available {
                var context = FailureContext(phase: .create, role: .destination, operation: job.kind, volumeName: volume.name, requiredBytes: need)
                context.fileSystemType = volume.fileSystemType
                let error = ExplorerError(.diskFull, url: folder, itemName: volume.name, domain: NSPOSIXErrorDomain, code: Int(ENOSPC), posixCode: ENOSPC)
                let failure = OperationFailure(error: error, item: folder, isRetryable: true, context: context)
                let decision = try runtime.decide(failure)
                guard decision.recovery == .retry else { throw CancellationError() }
            }
        }
    }

    private func noteDropBoxes(_ active: [Planned]) {
        for plan in active {
            let path = plan.destinationFolder.path
            if access(path, R_OK) != 0, access(path, W_OK | X_OK) == 0 {
                suppressesSelection = true
                dropBoxName = FileNameCodec.displayName(of: plan.destinationFolder)
            }
        }
    }

    // MARK: Journal (OPS-G009)

    private func openJournal(_ planned: [Planned]) throws {
        let active = planned.filter(\.isActive)
        guard !active.isEmpty else { return }
        let sources = active.map { plan in
            JournalLocation(path: plan.sourceURL.path, volumeUUID: plan.sourceVolume?.uuid, volumeRoot: plan.sourceVolume?.rootPath)
        }
        let destination = active[0].destinationVolume.map {
            JournalLocation(path: active[0].destinationFolder.path, volumeUUID: $0.uuid, volumeRoot: $0.rootPath)
        }
        // Copies into iCloud Drive or a File Provider domain stage their temps outside the synced
        // folder (OPS-G005); a move within the volume is a rename and writes no temp.
        var cloudFolders: [URL: Bool] = [:]
        for plan in active where !(isMove && plan.sameVolume) {
            if cloudFolders[plan.destinationFolder] == nil {
                cloudFolders[plan.destinationFolder] = services.ubiquity.info(for: plan.destinationFolder).isUbiquitous
            }
            plan.stagesOutsideDestination = cloudFolders[plan.destinationFolder] ?? false
        }
        let header = JournalHeader(
            operationID: runtime.operationID, kind: job.kind, createdAt: services.now(), destination: destination, sources: sources,
            sourceName: runtime.progress.sourceName, destinationName: runtime.progress.destinationName,
            itemCount: active.reduce(0) { $0 + Self.leafCount($1.node) }
        )
        do {
            runtime.journal = try services.journals.create(header)
        } catch {
            Log.ops.error("The operation journal could not be created: \(error.kind.classID, privacy: .public)")
        }
        // Items skipped during discovery and pre-flight (OPS-G034); failures first for their reasons.
        for failure in failures { runtime.journalFailure(failure) }
        for url in skipped { runtime.journalSkipped(url) }
        if let resumed = job.options.resumedOperationID, let old = services.journals.journal(for: resumed) {
            let committed = old.entries(.committed)
            for plan in active {
                for entry in committed {
                    guard let folder = entry.folder, let name = entry.name else { continue }
                    plan.resumeCommitted[(folder as NSString).appendingPathComponent(name)] = entry // posix-name: journal record
                }
            }
            OperationRecovery.removeLeftovers(of: old, posix: runtime.posix, temporaryNames: services.temporaryNames, trash: services.trash)
        }
    }

    // MARK: Conflicts (OPS-059 … OPS-064, OPS-013, NAV-G025)

    func planConflicts(_ planned: [Planned]) throws {
        let all = planned
        let generator = NameGenerator(style: settings.files.copyNaming == .finder ? .finder : .windows)
        // Top-level names.
        for plan in all where plan.isActive {
            guard let node = plan.node else { continue }
            let base = plan.renamed[""] ?? plan.item.destinationName.map { FileNameCodec.posix(fromDisplay: $0) } ?? node.name
            let normalized = normalizedForDestination(base, plan)
            if plan.usesCopyName {
                let folder = plan.destinationFolder.path
                let display = generator.uniqueName(for: FileNameCodec.display(fromPOSIX: normalized), isFolder: node.kind == .directory, strategy: .copySuffix) { candidate in
                    Self.exists(folder, FileNameCodec.posix(fromDisplay: candidate))
                }
                plan.destinationName = FileNameCodec.posix(fromDisplay: display)
            } else {
                plan.destinationName = normalized
            }
        }
        // Existing items and collisions between sources (OPS-013).
        var folderConflicts: [(Planned, String, FileConflict)] = []
        var fileConflicts: [(Planned, String, FileConflict)] = []
        var claimed: [String: [(Planned, String)]] = [:]
        for plan in all where plan.isActive && !plan.usesCopyName {
            guard let node = plan.node, let volume = plan.destinationVolume else { continue }
            let destination = plan.destinationURL
            let key = Self.canonical(plan.destinationFolder.path) + "/" + Self.foldedName(plan.destinationName, caseSensitive: volume.isCaseSensitive)
            if let earlier = claimed[key]?.first {
                let conflict = FileConflict(
                    kind: .fileOntoFile,
                    source: plan.sourceURL, destination: earlier.0.sourceURL, sourceName: FileNameCodec.display(fromPOSIX: plan.destinationName),
                    sourceSize: node.totalBytes, sourceDateModified: node.status.modificationDate, destinationSize: earlier.0.node?.totalBytes,
                    destinationDateModified: earlier.0.node?.status.modificationDate, destinationHasCoarseTimestamps: volume.hasCoarseTimestamps,
                    isSourceCollision: true, sourceDateCreated: node.status.creationDate, destinationDateCreated: earlier.0.node?.status.creationDate
                )
                fileConflicts.append((plan, "", conflict))
                claimed[key]?.append((plan, ""))
                continue
            }
            claimed[key] = [(plan, "")]
            reserve(plan.destinationName, in: plan.destinationFolder.path, caseSensitive: volume.isCaseSensitive)
            guard let existing = Self.status(destination.path) else { continue }
            if let resumed = plan.resumeCommitted[destination.path], Self.matches(existing, resumed) {
                plan.decision = .alreadyDone
                continue
            }
            if existing.identity == node.status.identity {
                if isMove {
                    plan.isNoOp = true
                } else {
                    var context = FailureContext(phase: .create, role: .destination, operation: job.kind)
                    context.special = .sameSourceAndDestination
                    let failure = OperationFailure(error: ExplorerError(.alreadyExists, url: destination), item: plan.sourceURL, isRetryable: false, context: context)
                    try skipOrCancel(plan, failure: failure)
                }
                continue
            }
            let conflict = makeConflict(node: node, source: plan.sourceURL, existing: existing, destination: destination, volume: volume)
            if conflict.kind == .folderOntoFolder {
                if plan.resumedFolder(destination.path) {
                    plan.decision = .merge
                    try scanMerge(plan, relative: "", folderConflicts: &folderConflicts, fileConflicts: &fileConflicts)
                } else {
                    folderConflicts.append((plan, "", conflict))
                }
            } else if conflict.kind == .fileOntoFile, isApproved(destination, existing: existing) {
                plan.decision = .replace
            } else {
                fileConflicts.append((plan, "", conflict))
            }
        }
        // Folder merges first (possibly in several rounds), then all file conflicts in one batch.
        while !folderConflicts.isEmpty {
            let round = folderConflicts
            folderConflicts = []
            let resolutions = try runtime.resolve(round.map(\.2))
            for ((plan, relative, _), resolution) in zip(round, resolutions) {
                switch resolution {
                case .merge, .replace:
                    setDecision(plan, relative, .merge)
                    try scanMerge(plan, relative: relative, folderConflicts: &folderConflicts, fileConflicts: &fileConflicts)
                case .keepBoth:
                    setDecision(plan, relative, .keepBoth(try keepBothName(plan, relative: relative, isFolder: true, generator: generator)))
                case .skip, .cancel:
                    setDecision(plan, relative, .skip)
                    markSkipped(plan, relative)
                }
            }
        }
        guard !fileConflicts.isEmpty else { return }
        let counted = Self.withRemainingCounts(fileConflicts.map(\.2))
        let resolutions = try runtime.resolve(counted)
        for ((plan, relative, conflict), resolution) in zip(fileConflicts, resolutions) {
            switch resolution {
            case .replace:
                if conflict.isSourceCollision {
                    // The later source wins; the earlier one is not transferred.
                    if let earlier = all.first(where: { $0.sourceURL == conflict.destination.standardizedFileURL }) {
                        earlier.isSkipped = true
                        skipped.append(earlier.sourceURL)
                    }
                } else {
                    setDecision(plan, relative, .replace)
                }
            case .keepBoth:
                setDecision(plan, relative, .keepBoth(try keepBothName(plan, relative: relative, isFolder: conflict.kind == .folderOntoFolder, generator: generator,
                                                                        extraTaken: conflict.isSourceCollision ? [FileNameCodec.display(fromPOSIX: plan.destinationName)] : [])))
            case .merge:
                setDecision(plan, relative, .merge)
            case .skip, .cancel:
                setDecision(plan, relative, .skip)
                markSkipped(plan, relative)
            }
        }
    }

    /// Whether the user already agreed to replace this file and it did not change since (CMP-008).
    private func isApproved(_ destination: URL, existing: stat) -> Bool {
        guard let approved = job.options.approvedReplacements[destination.path] else { return false }
        if let size = approved.size, size != Int64(existing.st_size) { return false }
        return abs(existing.modificationDate.timeIntervalSince(approved.modified)) < 0.001
    }

    private func setDecision(_ plan: Planned, _ relative: String, _ decision: Decision) {
        if case .keepBoth(let name) = decision {
            // The incoming item simply gets another name.
            if relative.isEmpty {
                plan.destinationName = name
                plan.decision = .create
            } else {
                plan.renamed[relative] = name
                plan.nested[relative] = .create
            }
            return
        }
        if relative.isEmpty { plan.decision = decision } else { plan.nested[relative] = decision }
    }

    private func markSkipped(_ plan: Planned, _ relative: String) {
        if relative.isEmpty {
            plan.isSkipped = true
            skipped.append(plan.sourceURL)
        } else {
            plan.isComplete = false
            skipped.append(plan.sourceURL.appending(path: relative))
        }
    }

    /// Collects the conflicts inside a merged folder (NAV-G025: single-name probes, never a
    /// listing of the destination).
    private func scanMerge(_ plan: Planned, relative: String, folderConflicts: inout [(Planned, String, FileConflict)], fileConflicts: inout [(Planned, String, FileConflict)]) throws {
        guard let root = plan.node, let volume = plan.destinationVolume else { return }
        let node = relative.isEmpty ? root : Self.descendant(of: root, path: relative)
        guard let node else { return }
        let destinationFolder = destinationPath(plan, relative: relative)
        for child in node.children {
            let childRelative = relative.isEmpty ? child.name : relative + "/" + child.name
            if plan.skippedPaths.contains(childRelative) { continue }
            let childName = destinationName(plan, relative: childRelative, sourceName: child.name)
            let childPath = (destinationFolder as NSString).appendingPathComponent(childName) // posix-name: POSIX destination name
            guard let existing = Self.status(childPath) else { continue }
            if let resumed = plan.resumeCommitted[childPath], Self.matches(existing, resumed) {
                plan.nested[childRelative] = .alreadyDone
                continue
            }
            let conflict = makeConflict(node: child, source: plan.sourceURL.appending(path: childRelative), existing: existing,
                                        destination: URL(fileURLWithPath: childPath), volume: volume)
            if conflict.kind == .folderOntoFolder {
                if plan.resumedFolder(childPath) {
                    plan.nested[childRelative] = .merge
                    try scanMerge(plan, relative: childRelative, folderConflicts: &folderConflicts, fileConflicts: &fileConflicts)
                } else {
                    folderConflicts.append((plan, childRelative, conflict))
                }
            } else {
                fileConflicts.append((plan, childRelative, conflict))
            }
        }
    }

    private func makeConflict(node: SourceNode, source: URL, existing: stat, destination: URL, volume: VolumeCapability) -> FileConflict {
        let existingIsFolder = existing.isDirectory && !SourceDiscovery.isPackage(name: destination.lastPathComponent)
        let kind: ConflictResolution.Kind = switch (node.isFolderForConflicts, existingIsFolder) {
        case (true, true): .folderOntoFolder
        case (false, false): .fileOntoFile
        default: .typeMismatch
        }
        return FileConflict(
            kind: kind, source: source, destination: destination, sourceName: FileNameCodec.display(fromPOSIX: destination.lastPathComponent),
            sourceSize: node.isFolderForConflicts ? nil : node.totalBytes, sourceDateModified: node.status.modificationDate,
            destinationSize: existing.isDirectory ? nil : Int64(existing.st_size), destinationDateModified: existing.modificationDate,
            destinationHasCoarseTimestamps: volume.hasCoarseTimestamps, sourceDateCreated: node.status.creationDate,
            destinationDateCreated: existing.creationDate, sourceIsFolder: node.isFolderForConflicts, destinationIsFolder: existingIsFolder
        )
    }

    private func keepBothName(_ plan: Planned, relative: String, isFolder: Bool, generator: NameGenerator, extraTaken: [String] = []) throws -> String {
        let folder = relative.isEmpty ? plan.destinationFolder.path : destinationPath(plan, relative: (relative as NSString).deletingLastPathComponent)
        let current = relative.isEmpty ? plan.destinationName : destinationName(plan, relative: relative, sourceName: (relative as NSString).lastPathComponent)
        let caseSensitive = plan.destinationVolume?.isCaseSensitive ?? false
        let reserved = reservedNames[Self.canonical(folder), default: []]
        let display = generator.uniqueName(for: FileNameCodec.display(fromPOSIX: current), isFolder: isFolder, strategy: .numbered) { candidate in
            let posixName = FileNameCodec.posix(fromDisplay: candidate)
            return candidate == FileNameCodec.display(fromPOSIX: current) || reserved.contains(Self.foldedName(posixName, caseSensitive: caseSensitive))
                || Self.exists(folder, posixName)
        }
        let name = FileNameCodec.posix(fromDisplay: display)
        reserve(name, in: folder, caseSensitive: caseSensitive)
        return name
    }

    /// Names already given to incoming items per destination folder (keep-both names never
    /// collide with each other).
    var reservedNames: [String: Set<String>] = [:]

    func reserve(_ name: String, in folder: String, caseSensitive: Bool) {
        reservedNames[Self.canonical(folder), default: []].insert(Self.foldedName(name, caseSensitive: caseSensitive))
    }

    /// Adds "N further conflicts of the same kind" to each conflict (OPS-059).
    static func withRemainingCounts(_ conflicts: [FileConflict]) -> [FileConflict] {
        var result = conflicts
        for index in result.indices {
            result[index].remainingConflictsOfSameKind = result[(index + 1)...].filter { $0.kind == result[index].kind }.count
        }
        return result
    }

    // MARK: Names

    /// The destination name of a nested item (renamed for the destination where needed).
    func destinationName(_ plan: Planned, relative: String, sourceName: String) -> String {
        normalizedForDestination(plan.renamed[relative] ?? sourceName, plan)
    }

    /// The destination path of the item at `relative` (the top-level item for "").
    func destinationPath(_ plan: Planned, relative: String) -> String {
        var path = plan.destinationURL.path
        guard !relative.isEmpty else { return path }
        var prefix = ""
        for component in relative.split(separator: "/").map(String.init) {
            prefix = prefix.isEmpty ? component : prefix + "/" + component
            path = (path as NSString).appendingPathComponent(destinationName(plan, relative: prefix, sourceName: component)) // posix-name: POSIX destination name
        }
        return path
    }

    /// Names written to SMB volumes are NFC (DEV-055).
    func normalizedForDestination(_ name: String, _ plan: Planned) -> String {
        plan.destinationVolume?.fileSystemType == "smbfs" ? name.precomposedStringWithCanonicalMapping : name
    }

    // MARK: Helpers

    func walk(_ node: SourceNode, relativePath: String, _ body: (SourceNode, String) -> Bool) {
        guard body(node, relativePath) else { return }
        for child in node.children {
            walk(child, relativePath: relativePath.isEmpty ? child.name : relativePath + "/" + child.name, body)
        }
    }

    /// Files, links and packages of a tree (the journal's item count).
    static func leafCount(_ node: SourceNode?) -> Int {
        guard let node else { return 0 }
        switch node.kind {
        case .directory: return node.children.reduce(0) { $0 + leafCount($1) }
        default: return 1
        }
    }

    static func descendant(of node: SourceNode, path: String) -> SourceNode? {
        var current: SourceNode? = node
        for component in path.split(separator: "/") {
            current = current?.children.first { $0.name == component }
        }
        return current
    }

    static func status(_ path: String) -> stat? {
        var info = stat()
        return lstat(path, &info) == 0 ? info : nil
    }

    static func exists(_ folder: String, _ name: String) -> Bool {
        status((folder as NSString).appendingPathComponent(name)) != nil // posix-name: POSIX name
    }

    static func matches(_ existing: stat, _ entry: JournalEntry) -> Bool {
        guard let size = entry.size, Int64(existing.st_size) == size else { return false }
        if let mtime = entry.mtimeNs, existing.modificationNanoseconds / 1_000_000_000 != mtime / 1_000_000_000 { return false }
        return true
    }

    static func canonical(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return Location.normalizedPath(path) }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    static func foldedName(_ name: String, caseSensitive: Bool) -> String {
        let normalized = name.precomposedStringWithCanonicalMapping
        return caseSensitive ? normalized : normalized.lowercased()
    }

    // MARK: Staging outside cloud folders (OPS-G005)

    /// The staging folder for file temps of `plan` whose destination folder is open as
    /// `destination`, `nil` when temps go to the destination itself (not a cloud destination,
    /// or no replacement directory on its volume).
    func stagingFolder(for plan: Planned, destination: Int32) -> StagingFolder? {
        guard plan.stagesOutsideDestination, let volume = plan.destinationVolume else { return nil }
        if let known = stagingFolders[volume.device] { return known }
        let staging = makeStagingFolder(near: plan.destinationFolder, destination: destination)
        stagingFolders[volume.device] = .some(staging)
        return staging
    }

    private func makeStagingFolder(near folder: URL, destination: Int32) -> StagingFolder? {
        do {
            let url = try services.replacementDirectory(folder)
            let descriptor = try posix.openDirectory(path: url.path, call: .create)
            var stagingInfo = stat()
            var destinationInfo = stat()
            guard fstat(descriptor.fd, &stagingInfo) == 0, fstat(destination, &destinationInfo) == 0, stagingInfo.st_dev == destinationInfo.st_dev else {
                Log.ops.error("The replacement directory is on another volume; temps go to the destination folder")
                descriptor.close()
                _ = rmdir(url.path)
                return nil
            }
            return StagingFolder(descriptor: descriptor, path: url.path)
        } catch {
            Log.ops.error("No replacement directory for a cloud destination: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return nil
        }
    }

    /// Closes the staging folders and removes them (they are empty unless a crash point left
    /// a temp for the recovery).
    func removeStagingFolders() {
        for case let staging? in stagingFolders.values {
            staging.descriptor.close()
            _ = rmdir(staging.path)
        }
        stagingFolders.removeAll()
    }

    func recordSkip(_ url: URL, failure: OperationFailure) {
        // The failure first: its journal record carries the reason.
        failures.append(failure)
        skipped.append(url)
    }

    private func journalNewSkips() {
        guard journaledSkipCount < skipped.count else {
            journaledSkipCount = skipped.count
            return
        }
        // Items skipped after a failure were journaled with its reason already (recordSkip).
        for url in skipped[journaledSkipCount...] { runtime.journalSkipped(url) }
        journaledSkipCount = skipped.count
    }

    private func journalNewFailures() {
        guard journaledFailureCount < failures.count else {
            journaledFailureCount = failures.count
            return
        }
        for failure in failures[journaledFailureCount...] { runtime.journalFailure(failure) }
        journaledFailureCount = failures.count
    }
}

extension TransferWorker.Planned {
    /// Whether a destination folder was created by the resumed operation (merged silently).
    func resumedFolder(_ path: String) -> Bool {
        !resumeCommitted.isEmpty && resumeCommitted.values.contains { entry in
            guard let folder = entry.folder else { return false }
            return folder == path || folder.hasPrefix(path + "/")
        }
    }
}

extension NSError {
    /// The POSIX code of the error or its underlying error.
    var underlyingPOSIXCode: Int32? {
        if domain == NSPOSIXErrorDomain { return Int32(code) }
        return (userInfo[NSUnderlyingErrorKey] as? NSError)?.underlyingPOSIXCode
    }
}
