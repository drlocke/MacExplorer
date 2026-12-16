import ExplorerCore
import Foundation
import Synchronization

/// The file operation engine (PLAN §4.2, OPS-041 … OPS-051): the app-wide queue of jobs.
///
/// - Every job runs in its own task with its own private dispatch queue for blocking I/O
///   (OPS-043); conflict and error sheets pause only their job.
/// - Jobs that transfer data wait for admission: at most `files.parallelJobsPerVolume` (default 2,
///   range 1–8) run at the same time per destination volume; further jobs show "Waiting…" until
///   a slot frees or the user chooses Start Now (OPS-047).
/// - Pause, resume and cancel act per job (OPS-044); progress is throttled to ≤ 10 snapshots per
///   second with speed samples (OPS-042).
/// - Conflicts, errors and questions go to the injected ``OperationInteraction`` delegates with
///   the job's standing answers applied first ("Do this for all current items").
/// - A completed job's outcome carries its undo record (`nil` when the job needed administrator
///   rights, OPS-111); ExplorerModel's `UndoCoordinator` registers it.
public actor FileOperationEngine {
    /// The services the jobs are built with.
    public nonisolated let services: OperationServices
    /// The delegates.
    public nonisolated let interaction: OperationInteraction

    private enum JobState {
        case preparing
        case waiting(key: String)
        case running(key: String?)
        case finished
    }

    private struct Entry {
        var job: any OperationJob
        var context: EngineJobContext
        /// The language forced for the submitting task (tests, the debug menu): the job's names
        /// and texts follow it.
        var language: String?
        var state: JobState
        var task: Task<Void, Never>?
        var result: Result<OperationOutcome, OperationFailure>?
        var waiters: [CheckedContinuation<OperationOutcome, any Error>] = []
        var volumeUUIDs: Set<String> = []
        var finishedAt: Date?
    }

    private let settingsProvider: @Sendable () -> AppSettings
    private let hub = UpdateHub()
    private let preparation = JobQueue(label: "engine.admission")
    private var entries: [UUID: Entry] = [:]
    private var order: [UUID] = []
    private var running: [String: Set<UUID>] = [:]
    private var waiting: [String: [UUID]] = [:]

    /// The number of finished jobs whose outcomes stay available through ``outcome(of:)``.
    public static let retainedFinishedJobs = 200
    /// The descriptors a data job reserves from the copy pool (OPS-G020).
    public static let descriptorsPerJob = 35
    /// The fewest descriptors a data job starts with when the copy pool is short: its directory
    /// stacks collapse to fit (OPS-G019).
    public static let minimumDescriptorsPerJob = DirectoryCursor.minimumAllowance
    /// Admits one job at a time to the copy pool, so jobs never each hold part of it while
    /// waiting for the rest.
    private let reservationGate = ReservationGate()

    /// - Parameters:
    ///   - services: the services of the jobs (Trash, ledger, journals, volumes …).
    ///   - interaction: the conflict, error and question delegates and the privileged executor.
    ///   - settings: the current settings (read when a job is submitted).
    public init(
        services: OperationServices,
        interaction: OperationInteraction = OperationInteraction(),
        settings: @escaping @Sendable () -> AppSettings = { AppSettings() }
    ) {
        self.services = services
        self.interaction = interaction
        self.settingsProvider = settings
    }

    // MARK: Events

    /// A stream of every submission, progress snapshot and completion.
    public nonisolated func updates() -> AsyncStream<OperationUpdate> {
        hub.stream()
    }

    // MARK: Submitting

    /// Submits a job and returns its identifier (equal to its progress snapshot's `id`).
    @discardableResult
    public func submit(_ job: any OperationJob) -> UUID {
        var progress = job.initialProgress
        var id = progress.id
        if entries[id] != nil { id = UUID() }
        progress.id = id
        progress.startedAt = services.now()
        progress.updatedAt = progress.startedAt
        let context = EngineJobContext(
            jobID: id, initial: progress, settings: settingsProvider(), interaction: interaction, hub: hub, now: services.now
        )
        entries[id] = Entry(job: job, context: context, language: LocalizationOverride.language, state: .preparing)
        order.append(id)
        hub.yield(.submitted(context.snapshot))
        Task { await self.prepare(id) }
        return id
    }

    /// Submits a job and waits for its outcome. Throws the failure that stopped the job.
    public func perform(_ job: any OperationJob) async throws -> OperationOutcome {
        let id = submit(job)
        return try await outcome(of: id)
    }

    /// Waits for the outcome of a job. Throws the failure that stopped it.
    public func outcome(of id: UUID) async throws -> OperationOutcome {
        guard let entry = entries[id] else { throw ExplorerError(.notFound) }
        if let result = entry.result { return try result.get() }
        return try await withCheckedThrowingContinuation { continuation in
            if let result = entries[id]?.result {
                continuation.resume(with: result.mapError { $0 as any Error })
            } else {
                entries[id]?.waiters.append(continuation)
            }
        }
    }

    // MARK: Control (OPS-044, OPS-047)

    /// Pauses a job after its current block.
    public func pause(_ id: UUID) {
        guard let entry = entries[id], entry.result == nil else { return }
        entry.context.control.pause()
        entry.context.refreshPhase()
    }

    /// Resumes a paused job.
    public func resume(_ id: UUID) {
        guard let entry = entries[id], entry.result == nil else { return }
        entry.context.control.resume()
        entry.context.refreshPhase()
    }

    /// Cancels a job: completed items stay, the item in flight is discarded.
    public func cancel(_ id: UUID) {
        guard let entry = entries[id], entry.result == nil else { return }
        entry.context.control.cancel()
        entry.task?.cancel()
        switch entry.state {
        case .preparing:
            break
        case .waiting(let key):
            waiting[key]?.removeAll { $0 == id }
            complete(id, with: .success(OperationOutcome(wasCancelled: true)))
        case .running, .finished:
            break
        }
    }

    /// Cancels every job (Quit Anyway, OPS-049).
    public func cancelAll() {
        for id in order { cancel(id) }
    }

    /// Admits a waiting job at once ([Start Now], OPS-047).
    public func startNow(_ id: UUID) {
        guard let entry = entries[id], case .waiting(let key) = entry.state else { return }
        waiting[key]?.removeAll { $0 == id }
        start(id, key: key)
    }

    // MARK: State

    /// The snapshot of a job.
    public func progress(of id: UUID) -> OperationProgress? {
        entries[id]?.context.snapshot
    }

    /// The snapshots of the jobs that have not finished, in submission order.
    public var activeJobs: [OperationProgress] {
        order.compactMap { id in
            guard let entry = entries[id], entry.result == nil else { return nil }
            return entry.context.snapshot
        }
    }

    /// Whether any job is still running or waiting (quit protection, OPS-049).
    public var hasActiveJobs: Bool { order.contains { entries[$0]?.result == nil } }

    /// The unfinished jobs that read from or write to the volume `uuid` ("“KINGSTON” is being
    /// used by MacExplorer (Copying 12 items …)", DEVICES-G10).
    public func jobs(touchingVolumeUUID uuid: String) -> [OperationProgress] {
        order.compactMap { id in
            guard let entry = entries[id], entry.result == nil, entry.volumeUUIDs.contains(uuid) else { return nil }
            return entry.context.snapshot
        }
    }

    /// Forgets a finished job.
    public func forget(_ id: UUID) {
        guard entries[id]?.result != nil else { return }
        entries[id] = nil
        order.removeAll { $0 == id }
    }

    // MARK: Admission

    private func prepare(_ id: UUID) async {
        guard let entry = entries[id] else { return }
        let job = entry.job
        let volumes = services.volumes
        let admissionURL = job.kind.usesVolumeAdmission ? job.admissionVolumeURL : nil
        let involved = job.involvedVolumeURLs
        let (key, uuids) = await preparation.run { () -> (String?, Set<String>) in
            var uuids = Set<String>()
            for url in involved {
                if let capability = try? volumes.capability(for: url) { uuids.insert(capability.uuid ?? capability.mountPoint) }
            }
            guard let admissionURL else { return (nil, uuids) }
            guard let capability = try? volumes.capability(for: admissionURL) else { return ("path:" + admissionURL.path, uuids) }
            return (capability.uuid ?? capability.mountPoint, uuids)
        }
        guard entries[id]?.result == nil else { return }
        entries[id]?.volumeUUIDs = uuids
        guard let key else {
            start(id, key: nil)
            return
        }
        let limit = min(max(entries[id]?.context.settings.files.parallelJobsPerVolume ?? 2, 1), 8)
        if running[key, default: []].count < limit {
            start(id, key: key)
        } else {
            entries[id]?.state = .waiting(key: key)
            waiting[key, default: []].append(id)
            entries[id]?.context.setWaitingPhase(.waitingForAdmission)
        }
    }

    private func start(_ id: UUID, key: String?) {
        guard let entry = entries[id], entry.result == nil else { return }
        entries[id]?.state = .running(key: key)
        if let key { running[key, default: []].insert(id) }
        entry.context.setWaitingPhase(nil)
        let job = entry.job
        let context = entry.context
        let budget = job.kind.usesVolumeAdmission ? services.descriptorBudget : nil
        let language = entry.language
        let gate = reservationGate
        entries[id]?.task = Task.detached(priority: .userInitiated) { [weak self] in
            let result = await LocalizationOverride.$language.withValue(language) {
                await Self.execute(job, context: context, budget: budget, gate: gate)
            }
            await self?.complete(id, with: result)
        }
    }

    private static func execute(
        _ job: any OperationJob, context: EngineJobContext, budget: DescriptorBudget?, gate: ReservationGate
    ) async -> Result<OperationOutcome, OperationFailure> {
        var reservation: DescriptorReservation?
        if let budget {
            do {
                let acquired = try await DescriptorReservation.acquire(
                    budget: budget, preferred: descriptorsPerJob, minimum: minimumDescriptorsPerJob, gate: gate, context: context
                )
                context.descriptorAllowance = acquired.count
                reservation = acquired
            } catch {
                return .success(OperationOutcome(wasCancelled: true))
            }
        }
        defer { reservation?.release() }
        do {
            var outcome = try await job.run(in: context)
            if context.control.isCancelled { outcome.wasCancelled = true }
            if context.administratorRightsUsed {
                outcome.undo = nil
                if !outcome.notes.contains(.administratorRightsUsed) { outcome.notes.append(.administratorRightsUsed) }
            }
            return .success(outcome)
        } catch is CancellationError {
            return .success(OperationOutcome(wasCancelled: true))
        } catch let failure as OperationFailure {
            return .failure(failure)
        } catch let error where simulatedCrash(in: error) != nil {
            let crash = simulatedCrash(in: error)
            let explorerError = ExplorerError(.underlying, domain: "de.macexplorer.SimulatedCrash", underlyingDescription: crash?.event.description)
            return .failure(OperationFailure(error: explorerError, isRetryable: false))
        } catch {
            let mapped = ExplorerError(error)
            if mapped.kind == .cancelled { return .success(OperationOutcome(wasCancelled: true)) }
            return .failure(ErrorClassifier.makeFailure(error: mapped, url: mapped.url, context: nil))
        }
    }

    private func complete(_ id: UUID, with result: Result<OperationOutcome, OperationFailure>) {
        guard var entry = entries[id], entry.result == nil else { return }
        let phase: OperationProgress.Phase
        switch result {
        case .success(let outcome): phase = outcome.wasCancelled ? .cancelled : .finished
        case .failure: phase = .failed
        }
        let snapshot = entry.context.finish(phase)
        entry.result = result
        entry.finishedAt = services.now()
        let waiters = entry.waiters
        entry.waiters = []
        var freedKey: String?
        if case .running(let key) = entry.state { freedKey = key }
        entry.state = .finished
        entry.task = nil
        entries[id] = entry
        switch result {
        case .success(let outcome): hub.yield(.finished(snapshot, outcome))
        case .failure(let failure): hub.yield(.failed(snapshot, failure))
        }
        for waiter in waiters { waiter.resume(with: result.mapError { $0 as any Error }) }
        if let freedKey {
            running[freedKey]?.remove(id)
            admitNext(for: freedKey)
        }
        pruneFinished()
    }

    private func admitNext(for key: String) {
        while var queue = waiting[key], !queue.isEmpty {
            let limit = min(max(entries[queue[0]]?.context.settings.files.parallelJobsPerVolume ?? 2, 1), 8)
            guard running[key, default: []].count < limit else { return }
            let next = queue.removeFirst()
            waiting[key] = queue
            start(next, key: key)
        }
    }

    private func pruneFinished() {
        let finished = order.filter { entries[$0]?.result != nil }
        guard finished.count > Self.retainedFinishedJobs else { return }
        for id in finished.prefix(finished.count - Self.retainedFinishedJobs) {
            entries[id] = nil
            order.removeAll { $0 == id }
        }
    }
}

/// Descriptor slots a data job holds from the copy-engine pool while it runs (OPS-G019,
/// OPS-G020). A job that cannot get them waits with "Waiting…" instead of failing.
///
/// Reservations are taken one job at a time (``ReservationGate``, first come first served): a
/// job collects its slots while the others wait for their turn, so two jobs never each hold
/// part of the pool while waiting for the rest (jobs that took slots one by one at the same
/// time split a short pool between them, timed out, returned everything and started over).
///
/// When the pool is short the copy engine shrinks its stacks instead of its parallelism: a job
/// takes all it wants (35) while that leaves room for another job, otherwise what is free minus
/// one minimum reservation, and never less than ``FileOperationEngine/minimumDescriptorsPerJob``;
/// its directory stacks shrink to fit (``DirectoryCursor/maximumOpen(forAllowance:)``). At the
/// default limit of 256 (64 slots) three transfers run side by side with 35, 20 and 9
/// descriptors; with whole reservations only one of them could run at a time.
final class DescriptorReservation: Sendable {
    private final class Slot: Sendable {
        private let token: Mutex<DescriptorToken?>

        init(_ token: consuming DescriptorToken) {
            self.token = Mutex(Optional(token))
        }

        func release() {
            token.withLock { token in
                if let held = token.take() { held.release() }
            }
        }
    }

    private let slots: Mutex<[Slot]>
    /// The slots reserved.
    let count: Int

    private init(slots: [Slot]) {
        self.slots = Mutex(slots)
        count = slots.count
    }

    /// Reserves `preferred` slots, or as many as are free but at least `minimum` (both capped by
    /// the pool size), waiting while fewer are free. Throws `CancellationError` when the job is
    /// cancelled meanwhile.
    static func acquire(budget: DescriptorBudget, preferred: Int, minimum: Int, gate: ReservationGate,
                        context: EngineJobContext) async throws -> DescriptorReservation {
        let capacity = budget.sizes.capacity(of: .copyEngine)
        // A limit too small for a copy pool at all: the job runs with the smallest stacks.
        guard capacity > 0 else { return DescriptorReservation(slots: []) }
        let wanted = max(1, min(preferred, capacity))
        let least = max(1, min(minimum, wanted))
        if !gate.tryEnter() {
            context.setStatusDetail(.waitingForDescriptors)
            try await gate.enter()
        }
        defer { gate.leave() }
        var acquired: [Slot] = []
        /// Takes free slots up to the share of this job: everything it wants while the pool is
        /// large, but never so many that fewer than `least` stay free for the next job.
        func takeShare() {
            let free = max(0, capacity - budget.inUse(.copyEngine))
            let target = acquired.count + min(wanted - acquired.count, max(least - acquired.count, free - least))
            while acquired.count < target, let token = budget.tryAcquire(.copyEngine) { acquired.append(Slot(token)) }
        }
        do {
            takeShare()
            while acquired.count < least {
                if context.control.isCancelled { throw CancellationError() }
                do {
                    // The pool hands released slots to the oldest waiter: this job.
                    let token = try await budget.acquire(.copyEngine)
                    acquired.append(Slot(token))
                    takeShare()
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // Nothing came free within the budget's timeout: keep the slots and wait on.
                    context.setStatusDetail(.waitingForDescriptors)
                    try await Task.sleep(for: .milliseconds(50))
                }
            }
            context.setStatusDetail(nil)
            return DescriptorReservation(slots: acquired)
        } catch {
            for slot in acquired { slot.release() }
            if context.control.isCancelled { throw CancellationError() }
            throw error
        }
    }

    /// Returns every slot.
    func release() {
        let all = slots.withLock { slots -> [Slot] in
            let current = slots
            slots.removeAll()
            return current
        }
        for slot in all { slot.release() }
    }
}

/// A first-come-first-served lock for async callers (the copy pool's reservations). Waiting is
/// cancellable.
final class ReservationGate: Sendable {
    private struct Waiter {
        let id: UInt64
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var isHeld = false
        var waiters: [Waiter] = []
        var nextID: UInt64 = 0
        /// Requests whose waiter is not registered yet, and those of them already cancelled.
        var pendingIDs: Set<UInt64> = []
        var cancelledIDs: Set<UInt64> = []
    }

    private let state = Mutex(State())

    /// Whether a caller holds the gate (tests).
    var isHeld: Bool { state.withLock { $0.isHeld } }

    /// The callers waiting for the gate (tests).
    var waitingCount: Int { state.withLock { $0.waiters.count } }

    /// Takes the gate when it is free and nobody waits.
    func tryEnter() -> Bool {
        state.withLock { state in
            guard !state.isHeld, state.waiters.isEmpty else { return false }
            state.isHeld = true
            return true
        }
    }

    /// Takes the gate, waiting behind earlier callers. Throws `CancellationError` when the task
    /// is cancelled while waiting (the gate is not held then).
    func enter() async throws {
        let id: UInt64? = state.withLock { state in
            if !state.isHeld, state.waiters.isEmpty {
                state.isHeld = true
                return nil
            }
            state.nextID += 1
            state.pendingIDs.insert(state.nextID)
            return state.nextID
        }
        guard let id else { return }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let immediate: Result<Void, any Error>? = state.withLock { state in
                    state.pendingIDs.remove(id)
                    if state.cancelledIDs.remove(id) != nil { return .failure(CancellationError()) }
                    if !state.isHeld, state.waiters.isEmpty {
                        state.isHeld = true
                        return .success(())
                    }
                    state.waiters.append(Waiter(id: id, continuation: continuation))
                    return nil
                }
                if let immediate { continuation.resume(with: immediate) }
            }
        } onCancel: {
            let waiter = state.withLock { state -> Waiter? in
                if let index = state.waiters.firstIndex(where: { $0.id == id }) { return state.waiters.remove(at: index) }
                if state.pendingIDs.contains(id) { state.cancelledIDs.insert(id) }
                return nil
            }
            waiter?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Releases the gate; the oldest waiter gets it.
    func leave() {
        let next = state.withLock { state -> Waiter? in
            guard !state.waiters.isEmpty else {
                state.isHeld = false
                return nil
            }
            return state.waiters.removeFirst()
        }
        next?.continuation.resume()
    }
}
