import Darwin
import ExplorerCore
import Foundation

/// Ends a job early while keeping what it did ("Stop" in the device-disconnected sheet,
/// OPS-G032; "Stop" in the failing-disk sheet, OPS-G033).
struct JobStopped: Error {}

/// The item an attempt is about, for failure texts and the administrator path.
struct AttemptSubject {
    /// The source item (or the only item of the step).
    var source: URL?
    /// The destination item, when the step writes one.
    var destination: URL?
    var isFolder: Bool = false
    /// The administrator variant of the step (OPS-066), if it has one.
    var privileged: PrivilegedPrimitive?
    /// The folder a missing source used to be in (OPS-070).
    var containingFolderName: String?
    /// The space the step needs (OPS-069).
    var requiredBytes: Int64?
    /// The source's volume as probed when the job started (a vanished device can't be probed).
    var sourceVolume: VolumeCapability?
    /// The destination's volume as probed when the job started.
    var destinationVolume: VolumeCapability?
}

/// What an attempt may change between tries.
struct AttemptState {
    /// Automatic retries done for the current failure class.
    var automaticRetries = 0
    /// The copy block size (`COPYFILE_STATE_BSIZE`, OPS-G033), `nil` = default.
    var blockSize: Int?
    /// Copy Readable Parts was chosen (OPS-G033).
    var rescue = false
    /// A shorter name chosen with Rename… (OPS-068).
    var renamedName: String?
    /// EMFILE retries done (OPS-G021).
    var descriptorRetries = 0
    /// The number of user retries.
    var userRetries = 0
    /// Automatic retries of a temporarily unavailable cloud provider (OPS-G026: 1, 5, 15 s).
    var providerRetries = 0
}

/// How an attempt ended.
enum AttemptResult<Value> {
    case done(Value)
    /// The step ran with administrator rights (not undoable, OPS-111).
    case elevated
    /// The user skipped the item.
    case skipped(OperationFailure)
}

/// The blocking side of a job: runs on the job's private queue from start to end and reaches
/// the engine (progress, questions, conflicts, errors) through the context.
final class JobRuntime {
    let context: any OperationContext
    let services: OperationServices
    let kind: FileOperationKind
    let posix: EnginePOSIX
    let temporaryNames: TemporaryNames
    private(set) var progress: OperationProgress
    var journal: OperationJournal?
    /// Consecutive unreadable items per device (OPS-G033 escalation).
    private var unreadableStreak: [Int64: Int] = [:]
    /// "Skip All Unreadable Items" was chosen.
    private var skipsUnreadable = false
    /// Called on `EMFILE` to close cached directory descriptors (OPS-G021).
    var releaseCachedDescriptors: () -> Void = {}
    /// The items already recorded as skipped in the journal.
    private var journaledSkips: Set<String> = []

    /// The identity of this worker's journal and temp names: the engine job, or a fresh one for
    /// workers nested in another job (undo steps, templates).
    let operationID: UUID

    init(context: any OperationContext, services: OperationServices, kind: FileOperationKind, initial: OperationProgress, operationID: UUID? = nil) {
        self.context = context
        self.services = services
        self.kind = kind
        self.operationID = operationID ?? context.jobID
        posix = EnginePOSIX(hooks: services.hooks, directoryCursorLimit: context.descriptorAllowance.map(DirectoryCursor.maximumOpen(forAllowance:))
            ?? DirectoryCursor.defaultMaximumOpen)
        temporaryNames = TemporaryNames(operationID: operationID ?? context.jobID)
        var progress = initial
        progress.id = context.jobID
        self.progress = progress
    }

    var settings: AppSettings { context.settings }
    var isCancelled: Bool { context.isCancellationRequested }

    // MARK: Journal

    /// Records a skipped or failed item in the journal once per item (`skipped` record with the
    /// reason), so the end-of-operation summary can be rebuilt after a crash (OPS-G034). Record
    /// a failure before the plain skip of the same item, or the summary shows "Skipped" instead
    /// of the reason.
    func journalSkipped(_ url: URL, reason: String? = nil) {
        guard let journal else { return }
        let path = url.path(percentEncoded: false)
        guard journaledSkips.insert(path).inserted else { return }
        var entry = JournalEntry(.skipped)
        entry.item = path
        entry.reason = reason
        journal.append(entry)
    }

    /// ``journalSkipped(_:reason:)`` for a failure: the item (or the error's URL) with the
    /// failure's message as the reason.
    func journalFailure(_ failure: OperationFailure) {
        guard let url = failure.item ?? failure.error.url else { return }
        journalSkipped(url, reason: failure.error.message)
    }

    // MARK: Progress

    /// Publishes the totals found by discovery.
    func setTotals(items: Int, bytes: Int64) {
        progress.totalItems = items
        progress.totalBytes = bytes
        progress.phase = .running
        context.report(progress)
    }

    /// Adds finished items and bytes.
    func advance(items: Int = 0, bytes: Int64 = 0, current: String? = nil) {
        progress.completedItems += items
        progress.completedBytes += bytes
        if let current { progress.currentItemName = current }
        context.report(progress)
    }

    /// Sets the byte counter of the file in flight (copyfile callbacks).
    func reportBytes(base: Int64, inFlight: Int64) {
        var snapshot = progress
        snapshot.completedBytes = base + inFlight
        context.report(snapshot)
    }

    /// Reports the discovery phase.
    func reportDiscovering(items: Int, bytes: Int64) {
        progress.phase = .discovering
        context.setStatusDetail(.discovering(items: items, bytes: bytes))
        context.report(progress)
    }

    // MARK: Engine calls

    /// Waits while paused; throws `CancellationError` once cancelled.
    func checkpoint() throws {
        try context.waitWhilePausedBlocking()
        if context.isCancellationRequested { throw CancellationError() }
    }

    /// Runs an async engine call from the job's queue.
    func waitFor<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) throws -> T {
        let context = context
        return try blockingAwait(isCancelled: { context.isCancellationRequested }, operation)
    }

    func ask(_ question: OperationQuestion) throws -> OperationAnswer {
        let context = context
        return try waitFor { try await context.ask(question) }
    }

    func resolve(_ conflicts: [FileConflict]) throws -> [ConflictResolution] {
        guard !conflicts.isEmpty else { return [] }
        let context = context
        let resolutions = try waitFor { try await context.resolve(batch: conflicts) }
        if resolutions.contains(.cancel) { throw CancellationError() }
        return resolutions
    }

    func decide(_ failure: OperationFailure) throws -> ErrorRecoveryDecision {
        let context = context
        return try waitFor { try await context.decideRecovery(for: failure) }
    }

    /// Sleeps without blocking pause and cancel for longer than 50 ms.
    func sleep(_ duration: Duration) throws {
        let context = context
        guard blockingSleep(duration, isCancelled: { context.isCancellationRequested }) else { throw CancellationError() }
    }

    // MARK: Attempts

    /// Runs `body` until it succeeds, the user skips it, or the job is cancelled or stopped.
    ///
    /// Failures are classified by `errno`, phase and volume state (OPS-G029) and handled per
    /// class: silent retries, the smaller-block retry of read failures (OPS-G033), one automatic
    /// retry of write failures, waiting for a lost network share (OPS-048) or a removed device
    /// (OPS-G032), descriptor-exhaustion retries (OPS-G021), otherwise the error sheet with Try
    /// Again, Skip, Skip All, Cancel, Rename… and Continue as Administrator.
    func attempt<Value>(_ subject: AttemptSubject, _ body: (inout AttemptState) throws -> Value) throws -> AttemptResult<Value> {
        var state = AttemptState()
        while true {
            try checkpoint()
            do {
                let value = try body(&state)
                return .done(value)
            } catch let error as EngineIOError {
                switch error {
                case .crash(let crash):
                    throw crash
                case .posix(let code, let call, _):
                    switch try handle(code: code, call: call, subject: subject, state: &state) {
                    case .retry: continue
                    case .skip(let failure): return .skipped(failure)
                    case .elevated: return .elevated
                    }
                }
            } catch let error as CancellationError {
                throw error
            } catch let error where simulatedCrash(in: error) != nil {
                throw error
            } catch let error as JobStopped {
                throw error
            } catch let failure as OperationFailure {
                // A step that describes its own failure (texts with a special context).
                switch try ask(failure, subject: subject, state: &state) {
                case .retry: continue
                case .skip(let failure): return .skipped(failure)
                case .elevated: return .elevated
                }
            } catch {
                let explorerError = ExplorerError(error, url: subject.source ?? subject.destination)
                if explorerError.kind == .cancelled { throw CancellationError() }
                let failure = makeFailure(explorerError, phase: .other, subject: subject, isRetryable: explorerError.isRetryable)
                switch try ask(failure, subject: subject, state: &state) {
                case .retry: continue
                case .skip(let failure): return .skipped(failure)
                case .elevated: return .elevated
                }
            }
        }
    }

    enum Handling {
        case retry
        case skip(OperationFailure)
        case elevated
    }

    /// The failure for a POSIX error of `call` on the subject.
    func failure(code: Int32, call: IOCall, subject: AttemptSubject, attempts: Int = 0) -> (OperationFailure, ErrorClassifier.Handling) {
        let phase = call.phase
        let url = (call.isSourceSide ? subject.source : (subject.destination ?? subject.source)) ?? subject.destination
        let known = call.isSourceSide ? subject.sourceVolume : (subject.destinationVolume ?? subject.sourceVolume)
        let capability = known ?? url.flatMap { try? services.volumes.capability(for: $0) }
        let present = capability.map { services.volumes.isMounted($0) } ?? true
        var flags: UInt32?
        if let url, code == EPERM, let info = try? posix.status(path: url.path) { flags = info.st_flags }
        let privacy = code == EPERM && url.map { ErrorClassifier.isPrivacyProtectedPath($0.path, homeDirectory: services.homeDirectory.path) } == true
        let volumeState = capability?.classifierState(isPresent: present) ?? .local
        let classification = ErrorClassifier.classify(
            errno: code, phase: phase, volume: volumeState, privacyProtected: privacy, flags: flags,
            systemProtectedPath: url.map { ErrorClassifier.isSystemProtectedPath($0.path) } ?? false,
            applicationBundle: code == EPERM && url.map { ErrorClassifier.isInsideApplicationBundle($0.path) } == true
        )
        var context = failureContext(phase: phase, role: call.isSourceSide ? .source : .destination, subject: subject, capability: capability)
        context.attempts = attempts
        if classification.kind == .fileInUse, let url {
            context.processName = services.openFiles.processesUsing(url).first?.name
        }
        var failure = ErrorClassifier.failure(
            errno: code, phase: phase, url: url, volume: volumeState, privacyProtected: privacy, flags: flags, context: context
        )
        if privacy {
            failure.error.kind = .privacyDenied
            if let root = url.flatMap({ ErrorClassifier.privacyProtectedRoot(of: $0.path, homeDirectory: services.homeDirectory.path) }) {
                failure.error.itemName = FileNameCodec.displayName(of: URL(fileURLWithPath: root, isDirectory: true))
            }
        }
        if let url, services.ubiquity.info(for: url).isUbiquitous {
            let providerURL = call.isSourceSide ? url : Self.nearestExisting(url)
            let info = services.ubiquity.info(for: providerURL)
            if failure.context?.providerName == nil { failure.context?.providerName = info.providerName }
            failure = ErrorClassifier.reclassify(failure, providerError: services.ubiquity.providerError(for: providerURL, isRead: call.isSourceSide))
        }
        if subject.privileged == nil { failure.canRetryAsAdministrator = false }
        return (failure, classification.handling)
    }

    /// The item itself, or its folder when the item does not exist (yet).
    static func nearestExisting(_ url: URL) -> URL {
        var info = stat()
        return lstat(url.path, &info) == 0 ? url : url.deletingLastPathComponent()
    }

    private func handle(code: Int32, call: IOCall, subject: AttemptSubject, state: inout AttemptState) throws -> Handling {
        let (failure, handling) = failure(code: code, call: call, subject: subject, attempts: state.automaticRetries + state.userRetries)
        if case .cloudProvider(let providerCode) = failure.error.kind,
           ProviderErrorCatalogue.situation(domain: failure.error.domain, code: providerCode, isRead: call.isSourceSide) == .temporarilyUnavailable {
            // OPS-G026: automatic retries after 1, 5 and 15 s before the sheet appears.
            let delays = services.retries.providerRetryDelays
            if state.providerRetries < delays.count {
                try sleep(delays[state.providerRetries])
                state.providerRetries += 1
                return .retry
            }
            return try ask(failure, subject: subject, state: &state)
        }
        switch handling {
        case .retrySilently:
            return .retry
        case .retryWithSmallerBlocks:
            if state.automaticRetries == 0 {
                state.automaticRetries = 1
                state.blockSize = CopyBlockSizes.firstRetry
                try sleep(services.retries.readRetryDelay)
                return .retry
            }
            return try ask(failure, subject: subject, state: &state)
        case .retryOnceThenAsk:
            if state.automaticRetries == 0 {
                state.automaticRetries = 1
                return .retry
            }
            return try ask(failure, subject: subject, state: &state)
        case .waitForNetwork:
            return try waitForNetwork(failure, subject: subject, state: &state)
        case .waitForDevice:
            return try waitForDevice(failure, subject: subject)
        case .retryAfterReleasingDescriptors:
            let delays = services.retries.descriptorRetryDelays
            if state.descriptorRetries < delays.count {
                if state.descriptorRetries == 0 { logDescriptorExhaustion(call: call) }
                releaseCachedDescriptors()
                try sleep(delays[state.descriptorRetries])
                state.descriptorRetries += 1
                return .retry
            }
            return try ask(failure, subject: subject, state: &state)
        case .internalFault:
            Log.ops.fault("Internal I/O fault: \(failure.error.logDescription, privacy: .public)")
            return try ask(failure, subject: subject, state: &state)
        case .notAnError:
            return .retry
        case .ask:
            return try ask(failure, subject: subject, state: &state)
        }
    }

    /// Shows the error sheet (after the failing-disk escalation) and applies the decision.
    func ask(_ failure: OperationFailure, subject: AttemptSubject, state: inout AttemptState) throws -> Handling {
        let unreadable = failure.error.kind == .readFailed || failure.error.kind == .corrupt
        if unreadable {
            if skipsUnreadable { return .skip(failure) }
            if let escalated = try escalateUnreadable(failure, subject: subject) { return escalated }
        }
        let decision = try decide(failure)
        switch decision.recovery {
        case .retry:
            state.userRetries += 1
            if failure.error.kind == .readFailed { state.blockSize = CopyBlockSizes.userRetry }
            switch decision.action {
            case .rename(let name): state.renamedName = name
            case .copyReadableParts: state.rescue = true
            case nil: break
            }
            return .retry
        case .skip, .skipAll:
            return .skip(failure)
        case .cancel:
            throw CancellationError()
        case .retryAsAdministrator:
            guard let primitive = subject.privileged else { return .skip(failure) }
            let context = context
            let reason = failure.error.message
            do {
                try waitFor { try await context.runPrivileged(primitive, reason: reason) }
                return .elevated
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let elevatedError = ExplorerError(error, url: subject.source ?? subject.destination)
                if elevatedError.kind == .cancelled { return .skip(failure) }
                Log.error(elevatedError, category: .ops, context: "Administrator step failed")
                return .retry
            }
        }
    }

    // MARK: Waiting (OPS-048, OPS-G032)

    private func waitForNetwork(_ failure: OperationFailure, subject: AttemptSubject, state: inout AttemptState) throws -> Handling {
        let url = subject.destination ?? subject.source
        let known = subject.destinationVolume ?? subject.sourceVolume
        guard let url, let capability = known ?? (try? services.volumes.capability(for: url)), let uuid = capability.uuid else {
            return try ask(failure, subject: subject, state: &state)
        }
        let monitor = services.volumeMonitor
        let timeout = services.retries.networkWait
        context.setWaitingPhase(.waitingForNetwork)
        defer { context.setWaitingPhase(nil) }
        while true {
            let returned = try waitFor { try await monitor.waitForVolume(uuid: uuid, timeout: timeout) }
            if returned != nil, isReachable(url, capability: capability) {
                services.volumes.invalidate(device: capability.device)
                return .retry
            }
            // After the wait the row offers Try Again and Cancel (OPS-048).
            var networkFailure = failure
            networkFailure.error.kind = .networkLost
            let decision = try decide(networkFailure)
            switch decision.recovery {
            case .retry, .retryAsAdministrator:
                if isReachable(url, capability: capability) { return .retry }
                continue
            case .skip, .skipAll:
                return .skip(failure)
            case .cancel:
                throw CancellationError()
            }
        }
    }

    private func waitForDevice(_ failure: OperationFailure, subject: AttemptSubject) throws -> Handling {
        let url = subject.destination ?? subject.source
        let known = failure.context?.role == .source ? subject.sourceVolume : (subject.destinationVolume ?? subject.sourceVolume)
        let capability = known ?? url.flatMap { services.volumes.cachedCapabilityOrProbe(for: $0) }
        let name = capability?.name ?? failure.context?.volumeName ?? ""
        let answer = try ask(OperationQuestion(.deviceDisconnected(volumeName: name), items: [url].compactMap { $0 }))
        guard answer.choice == .keepResumableCopy, let uuid = capability?.uuid else { throw JobStopped() }
        context.setWaitingPhase(.waitingForVolume(name: name))
        defer { context.setWaitingPhase(nil) }
        let monitor = services.volumeMonitor
        _ = try waitFor { try await monitor.waitForVolume(uuid: uuid, timeout: nil) }
        if let capability { services.volumes.invalidate(device: capability.device) }
        return .retry
    }

    private func isReachable(_ url: URL, capability: VolumeCapability) -> Bool {
        var info = stat()
        return stat(capability.mountPoint, &info) == 0 && stat(url.deletingLastPathComponent().path, &info) == 0
    }

    // MARK: Escalation (OPS-G033)

    private func escalateUnreadable(_ failure: OperationFailure, subject: AttemptSubject) throws -> Handling? {
        guard let url = subject.source, let capability = subject.sourceVolume ?? (try? services.volumes.capability(for: url)) else { return nil }
        let count = (unreadableStreak[capability.device] ?? 0) + 1
        unreadableStreak[capability.device] = count
        guard count >= 3 else { return nil }
        while true {
            let answer = try ask(OperationQuestion(.failingDisk(volumeName: capability.name), items: [url]))
            switch answer.choice {
            case .skipAllUnreadable:
                skipsUnreadable = true
                return .skip(failure)
            case .openDiskUtility:
                // The presenter opened Disk Utility; the job stays paused on the question.
                continue
            default:
                throw JobStopped()
            }
        }
    }

    /// Ends a run of unreadable items on the source's device: an item was read completely
    /// (OPS-G033 counts unreadable items in a row).
    func noteItemRead(_ subject: AttemptSubject) {
        guard !unreadableStreak.isEmpty, let url = subject.source,
              let capability = subject.sourceVolume ?? services.volumes.cachedCapabilityOrProbe(for: url) else { return }
        unreadableStreak[capability.device] = 0
    }

    private func logDescriptorExhaustion(call: IOCall) {
        let usage = services.descriptorBudget?.usage() ?? [:]
        let pools = usage.map { "\($0.key.rawValue)=\($0.value.inUse)/\($0.value.capacity)" }.sorted().joined(separator: " ")
        Log.ops.error("EMFILE during \(call.rawValue, privacy: .public); pools: \(pools, privacy: .public); process descriptors: \(ProcessDescriptors.count(), privacy: .public)")
    }

    // MARK: Failures

    func failureContext(phase: IOPhase, role: FailureContext.Role?, subject: AttemptSubject, capability: VolumeCapability?) -> FailureContext {
        FailureContext(
            phase: phase,
            role: role,
            operation: kind,
            isFolder: subject.isFolder,
            volumeName: capability?.name,
            fileSystemType: capability?.fileSystemType,
            containingFolderName: subject.containingFolderName ?? subject.source.map { FileNameCodec.displayName(of: $0.deletingLastPathComponent()) },
            requiredBytes: subject.requiredBytes
        )
    }

    /// A failure for an `ExplorerError` of a step (not a POSIX call).
    func makeFailure(_ error: ExplorerError, phase: IOPhase, subject: AttemptSubject, isRetryable: Bool? = nil) -> OperationFailure {
        let url = subject.source ?? subject.destination
        let capability = url.flatMap { services.volumes.cachedCapabilityOrProbe(for: $0) }
        var failure = ErrorClassifier.makeFailure(error: error, url: url, context: failureContext(phase: phase, role: nil, subject: subject, capability: capability))
        if let isRetryable { failure.isRetryable = isRetryable }
        if subject.privileged == nil { failure.canRetryAsAdministrator = false }
        return failure
    }
}

/// The copy block sizes of the read-failure retries (OPS-G033).
enum CopyBlockSizes {
    /// The automatic retry after 1 s.
    static let firstRetry = 64 * 1024
    /// Try Again.
    static let userRetry = 4 * 1024
}

extension IOCall {
    /// The phase of a failing call (OPS-G029).
    var phase: IOPhase {
        switch self {
        case .openSource, .readMetadata: .sourceMetadataRead
        case .readSource: .sourceDataRead
        case .create, .clone: .create
        case .write: .destinationWrite
        case .writeMetadata, .setFlags: .destinationMetadata
        case .flush, .fullFlush, .barrierFlush: .destinationFlush
        case .renameExclusive, .renameSwap, .rename: .rename
        case .unlink, .removeDirectory: .delete
        case .trash: .trash
        }
    }

    /// Whether the call reads the source.
    var isSourceSide: Bool {
        switch self {
        case .openSource, .readMetadata, .readSource: true
        default: false
        }
    }
}

extension VolumeCapabilities {
    /// The cached capability of the volume of `url`, probing it when needed; `nil` on failure.
    func cachedCapabilityOrProbe(for url: URL) -> VolumeCapability? {
        try? capability(for: url)
    }
}

/// The number of descriptors the process holds (`proc_pidinfo(PROC_PIDLISTFDS)`, OPS-G021 logs).
enum ProcessDescriptors {
    static func count() -> Int {
        let size = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, nil, 0)
        return size > 0 ? Int(size) / MemoryLayout<proc_fdinfo>.stride : -1
    }
}
