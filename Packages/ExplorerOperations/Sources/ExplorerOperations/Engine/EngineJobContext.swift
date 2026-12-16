import ExplorerCore
import Foundation
import Synchronization

/// Broadcasts engine events to every subscriber (File Operations window, Dock tile, status
/// bars). `yield` never blocks, so blocking workers and C callbacks may publish.
final class UpdateHub: Sendable {
    private let continuations = Mutex<[UUID: AsyncStream<OperationUpdate>.Continuation]>([:])

    func stream() -> AsyncStream<OperationUpdate> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<OperationUpdate>.makeStream(bufferingPolicy: .bufferingNewest(10_000))
        continuation.onTermination = { [weak self] _ in
            _ = self?.continuations.withLock { $0.removeValue(forKey: id) }
        }
        continuations.withLock { $0[id] = continuation }
        return stream
    }

    func yield(_ update: OperationUpdate) {
        let targets = continuations.withLock { Array($0.values) }
        for continuation in targets { continuation.yield(update) }
    }
}

/// The ``OperationContext`` the engine gives each job: throttled progress with speed samples
/// (≤ 10 per second, OPS-042), pause and cancel (OPS-044), the job's standing answers
/// ("Do this for all current items", OPS-059, OPS-065) and the delegates.
final class EngineJobContext: OperationContext {
    private struct State {
        var meter: OperationProgress.Meter
        /// The phase the job reports (discovering, running).
        var basePhase: OperationProgress.Phase
        /// A waiting phase set by the engine (admission, network, volume).
        var waitingPhase: OperationProgress.Phase?
        var decisionsPending = 0
        var detail: OperationStatusDetail?
        var conflictPolicy: ConflictPolicy
        var errorStanding: [String: ErrorRecoveryDecision] = [:]
        var questionStanding: [String: OperationAnswer] = [:]
        var administratorRightsUsed = false
        var terminalPhase: OperationProgress.Phase?
        var descriptorAllowance: Int?
    }

    let jobID: UUID
    let settings: AppSettings
    let control = JobControl()
    private let interaction: OperationInteraction
    private let hub: UpdateHub
    private let now: @Sendable () -> Date
    private let state: Mutex<State>

    init(jobID: UUID, initial: OperationProgress, settings: AppSettings, interaction: OperationInteraction, hub: UpdateHub, now: @escaping @Sendable () -> Date) {
        self.jobID = jobID
        self.settings = settings
        self.interaction = interaction
        self.hub = hub
        self.now = now
        var progress = initial
        progress.id = jobID
        state = Mutex(State(meter: OperationProgress.Meter(progress: progress), basePhase: progress.phase, conflictPolicy: ConflictPolicy(settings: settings)))
    }

    // MARK: Engine side

    /// The current snapshot with the effective phase.
    var snapshot: OperationProgress { state.withLock { $0.meter.progress } }

    var detail: OperationStatusDetail? { state.withLock { $0.detail } }

    var administratorRightsUsed: Bool { state.withLock { $0.administratorRightsUsed } }

    /// The descriptors of the job's reservation (set by the engine before the job runs).
    var descriptorAllowance: Int? {
        get { state.withLock { $0.descriptorAllowance } }
        set { state.withLock { $0.descriptorAllowance = newValue } }
    }

    /// Sets or clears the engine's waiting phase and publishes.
    func setWaitingPhase(_ phase: OperationProgress.Phase?) {
        publish(state.withLock { state in
            state.waitingPhase = phase
            return applyEffectivePhase(&state)
        })
    }

    /// Re-derives the phase after pause or resume and publishes.
    func refreshPhase() {
        publish(state.withLock { state in applyEffectivePhase(&state) })
    }

    /// Publishes the final phase.
    func finish(_ phase: OperationProgress.Phase) -> OperationProgress {
        state.withLock { state in
            state.terminalPhase = phase
            state.detail = nil
            return state.meter.setPhase(phase, at: now())
        }
    }

    // MARK: OperationContext

    func report(_ progress: OperationProgress) {
        let snapshot = state.withLock { state -> (OperationProgress, OperationStatusDetail?)? in
            guard state.terminalPhase == nil else { return nil }
            let current = state.meter.progress
            if progress.sourceName != current.sourceName || progress.destinationName != current.destinationName {
                var renamed = current
                renamed.sourceName = progress.sourceName
                renamed.destinationName = progress.destinationName
                state.meter = OperationProgress.Meter(progress: renamed)
            }
            let date = now()
            var forced = false
            if let items = progress.totalItems, let bytes = progress.totalBytes,
               current.totalItems != items || current.totalBytes != bytes {
                // New totals are always delivered (the row shows them at once, OPS-046).
                state.meter.setTotals(items: items, bytes: bytes, at: date)
                if state.basePhase == .discovering { state.basePhase = .running }
                forced = true
            }
            switch progress.phase {
            case .discovering, .running: state.basePhase = progress.phase
            default: break
            }
            if state.meter.progress.phase != effectivePhase(state) {
                _ = state.meter.setPhase(effectivePhase(state), at: date)
                forced = true
            }
            let published = state.meter.update(
                completedItems: progress.completedItems, completedBytes: progress.completedBytes,
                currentItemName: progress.currentItemName, at: date
            )
            if let published { return (published, state.detail) }
            return forced ? (state.meter.progress, state.detail) : nil
        }
        if let snapshot { hub.yield(.progress(snapshot.0, detail: snapshot.1)) }
    }

    func checkpoint() async throws {
        try await control.checkpoint()
        try Task.checkCancellation()
    }

    func resolve(_ conflict: FileConflict) async throws -> ConflictResolution {
        try await resolve(batch: [conflict]).first ?? .skip
    }

    func resolve(batch conflicts: [FileConflict]) async throws -> [ConflictResolution] {
        guard !conflicts.isEmpty else { return [] }
        var results = [ConflictResolution?](repeating: nil, count: conflicts.count)
        let open = state.withLock { state -> [Int] in
            var pending: [Int] = []
            for (index, conflict) in conflicts.enumerated() {
                if let automatic = state.conflictPolicy.automaticResolution(for: conflict.kind, identicalDateAndSize: conflict.hasSameDateAndSize) {
                    results[index] = automatic
                } else {
                    pending.append(index)
                }
            }
            return pending
        }
        if !open.isEmpty {
            let asked = open.map { conflicts[$0] }
            let answer = try await deciding { try await self.interaction.conflicts.resolve(asked, in: self.snapshot) }
            state.withLock { state in
                for (kind, resolution) in answer.standing { state.conflictPolicy.applyToAll(resolution, for: kind) }
                if answer.skipsIdenticalFiles { state.conflictPolicy.skipIdenticalFiles = true }
            }
            for (position, index) in open.enumerated() {
                results[index] = position < answer.resolutions.count ? answer.resolutions[position] : .skip
            }
        }
        let resolutions = results.map { $0 ?? .skip }
        if resolutions.contains(.cancel) { control.cancel() }
        return resolutions
    }

    func recover(from failure: OperationFailure) async throws -> ErrorRecovery {
        let decision = try await decideRecovery(for: failure)
        if decision.appliesToAll, decision.recovery == .skip { return .skipAll }
        return decision.recovery
    }

    func decideRecovery(for failure: OperationFailure) async throws -> ErrorRecoveryDecision {
        let classID = failure.error.kind.classID
        if let standing = state.withLock({ $0.errorStanding[classID] }) { return standing }
        Log.error(failure.error, category: .ops, context: "Operation step failed")
        let decision = try await deciding { try await self.interaction.errors.recover(from: failure, in: self.snapshot) }
        if decision.recovery == .skipAll || (decision.appliesToAll && decision.recovery == .skip) {
            state.withLock { $0.errorStanding[classID] = ErrorRecoveryDecision(.skip, appliesToAll: true) }
        }
        if decision.recovery == .cancel { control.cancel() }
        return decision
    }

    func ask(_ question: OperationQuestion) async throws -> OperationAnswer {
        let key = question.standingKey
        if question.offersApplyToAll, let standing = state.withLock({ $0.questionStanding[key] }) { return standing }
        let answer = try await deciding { try await self.interaction.questions.answer(question, in: self.snapshot) }
        if question.offersApplyToAll, answer.appliesToAll {
            state.withLock { $0.questionStanding[key] = answer }
        }
        if answer.choice == .cancel { control.cancel() }
        return answer
    }

    func performAsAdministrator(_ description: String, _ body: @Sendable () async throws -> Void) async throws {
        noteAdministratorRightsUsed()
        try await body()
    }

    func runPrivileged(_ primitive: PrivilegedPrimitive, reason: String) async throws {
        guard let executor = interaction.privileged else { throw ExplorerError(.accessDenied) }
        noteAdministratorRightsUsed()
        try await executor.perform(primitive, reason: reason)
    }

    var isCancellationRequested: Bool { control.isCancelled }

    func waitWhilePausedBlocking() throws {
        try control.waitWhilePausedBlocking()
    }

    func noteAdministratorRightsUsed() {
        state.withLock { $0.administratorRightsUsed = true }
    }

    func requestCancellation() {
        control.cancel()
    }

    func setStatusDetail(_ detail: OperationStatusDetail?) {
        let snapshot = state.withLock { state -> (OperationProgress, OperationStatusDetail?)? in
            guard state.detail != detail, state.terminalPhase == nil else { return nil }
            state.detail = detail
            return (state.meter.progress, detail)
        }
        if let snapshot { hub.yield(.progress(snapshot.0, detail: snapshot.1)) }
    }

    // MARK: Helpers

    /// Runs a delegate call with the phase "waiting for a decision"; waits first while paused.
    private func deciding<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        try await control.checkpoint()
        publish(state.withLock { state in
            state.decisionsPending += 1
            return applyEffectivePhase(&state)
        })
        defer {
            publish(state.withLock { state in
                state.decisionsPending -= 1
                return applyEffectivePhase(&state)
            })
        }
        return try await withTaskCancellationHandler {
            try await operation()
        } onCancel: {
            self.control.cancel()
        }
    }

    private func effectivePhase(_ state: State) -> OperationProgress.Phase {
        if let terminal = state.terminalPhase { return terminal }
        if state.decisionsPending > 0 { return .waitingForDecision }
        if control.isPaused { return .paused }
        if let waiting = state.waitingPhase { return waiting }
        return state.basePhase
    }

    private func applyEffectivePhase(_ state: inout State) -> (OperationProgress, OperationStatusDetail?)? {
        let phase = effectivePhase(state)
        guard state.meter.progress.phase != phase else { return nil }
        return (state.meter.setPhase(phase, at: now()), state.detail)
    }

    private func publish(_ snapshot: (OperationProgress, OperationStatusDetail?)?) {
        if let snapshot { hub.yield(.progress(snapshot.0, detail: snapshot.1)) }
    }
}

extension OperationQuestion {
    /// The key of a standing "Do this for all current items" answer: questions of the same kind
    /// (and locked action) share it.
    var standingKey: String {
        switch kind {
        case .lockedItem(_, let action): "locked.\(action.rawValue)"
        case .lockedItemsInTrash: "lockedInTrash"
        case .trashUnavailable: "trashUnavailable"
        case .deleteImmediately: "deleteImmediately"
        case .busyItems: "busy"
        case .databaseSiblings: "databaseSiblings"
        case .packageInUse: "packageInUse"
        case .itemsInUseDuringMove: "inUseDuringMove"
        case .invalidNames: "invalidNames"
        case .constraintViolations: "constraints"
        case .copyWithoutProperties: "copyWithoutProperties"
        case .sourceChanged: "sourceChanged"
        case .cloudRemoval: "cloud"
        case .deviceDisconnected: "deviceDisconnected"
        case .failingDisk: "failingDisk"
        case .aliasDestinationNotWritable: "aliasOnDesktop"
        case .undoModifiedItem: "undoModified"
        case .providerRule: "providerRule"
        case .providerRejects: "providerRejects"
        case .restoreOtherUsersItems: "restoreOtherUsers"
        }
    }
}
