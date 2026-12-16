import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
@testable import ExplorerOperations

/// Delegates whose answers the test scripts; every call is recorded.
final class ScriptedInteraction: ConflictResolving, ErrorRecovering, OperationQuestionAnswering, PrivilegedPrimitiveExecuting {
    private struct State {
        var conflictHandler: @Sendable ([FileConflict]) async -> ConflictAnswer = { ConflictAnswer(resolutions: Array(repeating: .skip, count: $0.count)) }
        var errorHandler: @Sendable (OperationFailure) async -> ErrorRecoveryDecision = { _ in ErrorRecoveryDecision(.skip) }
        var questionHandler: @Sendable (OperationQuestion) async -> OperationAnswer = { OperationAnswer($0.safeChoice) }
        var privilegedHandler: @Sendable (PrivilegedPrimitive) throws -> Void = { _ in throw ExplorerError(.accessDenied) }
        var conflicts: [[FileConflict]] = []
        var failures: [OperationFailure] = []
        var questions: [OperationQuestion] = []
        var primitives: [PrivilegedPrimitive] = []
        var phasesWhileAsking: [OperationProgress.Phase] = []
    }

    private let state = Mutex(State())

    func onConflicts(_ handler: @escaping @Sendable ([FileConflict]) async -> ConflictAnswer) { state.withLock { $0.conflictHandler = handler } }
    func onError(_ handler: @escaping @Sendable (OperationFailure) async -> ErrorRecoveryDecision) { state.withLock { $0.errorHandler = handler } }
    func onQuestion(_ handler: @escaping @Sendable (OperationQuestion) async -> OperationAnswer) { state.withLock { $0.questionHandler = handler } }

    /// Answers questions by kind name (`String(describing:)` prefix of the kind), the safe
    /// choice otherwise.
    func answer(_ choices: [String: OperationChoice], appliesToAll: Bool = false) {
        onQuestion { question in
            let name = String(describing: question.kind)
            for (prefix, choice) in choices where name.hasPrefix(prefix) { return OperationAnswer(choice, appliesToAll: appliesToAll) }
            return OperationAnswer(question.safeChoice)
        }
    }
    func onPrivileged(_ handler: @escaping @Sendable (PrivilegedPrimitive) throws -> Void) { state.withLock { $0.privilegedHandler = handler } }

    /// Answers every conflict with `resolution` (and for all later ones).
    func resolveAll(_ resolution: ConflictResolution) {
        onConflicts { ConflictAnswer.all(resolution, for: $0) }
    }

    var askedConflicts: [[FileConflict]] { state.withLock { $0.conflicts } }
    var askedFailures: [OperationFailure] { state.withLock { $0.failures } }
    var askedQuestions: [OperationQuestion] { state.withLock { $0.questions } }
    var privilegedPrimitives: [PrivilegedPrimitive] { state.withLock { $0.primitives } }
    var phasesWhileAsking: [OperationProgress.Phase] { state.withLock { $0.phasesWhileAsking } }

    func resolve(_ conflicts: [FileConflict], in job: OperationProgress) async throws -> ConflictAnswer {
        let handler = state.withLock { state in
            state.conflicts.append(conflicts)
            state.phasesWhileAsking.append(job.phase)
            return state.conflictHandler
        }
        return await handler(conflicts)
    }

    func recover(from failure: OperationFailure, in job: OperationProgress) async throws -> ErrorRecoveryDecision {
        let handler = state.withLock { state in
            state.failures.append(failure)
            state.phasesWhileAsking.append(job.phase)
            return state.errorHandler
        }
        return await handler(failure)
    }

    func answer(_ question: OperationQuestion, in job: OperationProgress) async throws -> OperationAnswer {
        let handler = state.withLock { state in
            state.questions.append(question)
            state.phasesWhileAsking.append(job.phase)
            return state.questionHandler
        }
        return await handler(question)
    }

    func perform(_ primitive: PrivilegedPrimitive, reason: String) async throws {
        let handler = state.withLock { state in
            state.primitives.append(primitive)
            return state.privilegedHandler
        }
        try handler(primitive)
    }
}

/// Cloud facts from a table (CHECK MAC-G041: "fake ubiquity provider").
final class FakeUbiquity: UbiquityInfoProviding {
    private let infos = Mutex<[String: UbiquityInfo]>([:])
    private let roots = Mutex<[String: URL]>([:])
    private let downloads = Mutex<[String]>([])
    private let errors = Mutex<[String: NSError]>([:])

    func set(_ info: UbiquityInfo, for url: URL) { infos.withLock { $0[url.standardizedFileURL.path] = info } }
    func setShareRoot(_ root: URL, for url: URL) { roots.withLock { $0[url.standardizedFileURL.path] = root } }
    /// The provider error recorded for an item (reads and writes alike).
    func setProviderError(_ error: NSError?, for url: URL) { errors.withLock { $0[url.standardizedFileURL.path] = error } }
    var downloaded: [String] { downloads.withLock { $0 } }

    func providerError(for url: URL, isRead: Bool) -> NSError? {
        let path = url.standardizedFileURL.path
        return errors.withLock { errors in errors[path] ?? errors.first { path.hasPrefix($0.key + "/") }?.value }
    }

    func info(for url: URL) -> UbiquityInfo {
        let path = url.standardizedFileURL.path
        return infos.withLock { infos in
            if let exact = infos[path] { return exact }
            // Items inside a folder marked as iCloud Drive are in iCloud Drive too.
            for (prefix, info) in infos where info.isInICloudDrive && info.isFolder && path.hasPrefix(prefix + "/") {
                return UbiquityInfo(isInICloudDrive: true, isUbiquitous: true, providerName: info.providerName)
            }
            return .local
        }
    }

    func shareRoot(containing url: URL) -> URL? {
        let path = url.standardizedFileURL.path
        return roots.withLock { roots in roots.first { path == $0.key || path.hasPrefix($0.key + "/") }?.value }
    }

    func containsSharedItem(_ folder: URL) -> Bool {
        let path = folder.standardizedFileURL.path
        return infos.withLock { $0.contains { $0.key.hasPrefix(path + "/") && $0.value.isShared } }
    }

    func download(_ url: URL, isCancelled: @escaping @Sendable () -> Bool) throws {
        downloads.withLock { $0.append(url.standardizedFileURL.path) }
        let path = url.standardizedFileURL.path
        infos.withLock { infos in
            if var info = infos[path] {
                info.isDataless = false
                infos[path] = info
            }
        }
    }
}

/// A volume monitor whose volumes "come back" when the test says so.
final class FakeVolumeMonitor: VolumeMonitoring {
    private let returned = Mutex<Set<String>>([])
    private let waits = Mutex<[String]>([])

    func reconnect(_ uuid: String) { _ = returned.withLock { $0.insert(uuid) } }
    var waitedFor: [String] { waits.withLock { $0 } }

    func waitForVolume(uuid: String, timeout: Duration?) async throws -> URL? {
        waits.withLock { $0.append(uuid) }
        let start = ContinuousClock.now
        while true {
            try Task.checkCancellation()
            if returned.withLock({ $0.contains(uuid) }) { return URL(fileURLWithPath: "/") }
            if let timeout, ContinuousClock.now - start >= timeout { return nil }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

/// Processes that "hold" files open.
final class FakeOpenFiles: OpenFileInspecting {
    private let using = Mutex<[String: [OpenFileProcess]]>([:])
    private let writing = Mutex<[String: [OpenFileProcess]]>([:])

    func setUsing(_ url: URL, _ name: String) { using.withLock { $0[url.standardizedFileURL.path] = [OpenFileProcess(pid: 4242, name: name)] } }
    func setWriting(_ url: URL, _ name: String) { writing.withLock { $0[url.standardizedFileURL.path] = [OpenFileProcess(pid: 4243, name: name)] } }

    func processesUsing(_ url: URL) -> [OpenFileProcess] { using.withLock { $0[url.standardizedFileURL.path] ?? [] } }
    func processesWriting(_ url: URL) -> [OpenFileProcess] { writing.withLock { $0[url.standardizedFileURL.path] ?? [] } }
}

/// Published progress for items, from a table.
final class FakeProgressProbe: PublishedProgressProbing {
    private let items = Mutex<Set<URL>>([])

    func set(_ urls: Set<URL>) { items.withLock { $0 = Set(urls.map(\.standardizedFileURL)) } }

    func itemsWithPublishedProgress(_ urls: [URL]) -> Set<URL> {
        let current = items.withLock { $0 }
        return Set(urls.map(\.standardizedFileURL).filter { current.contains($0) })
    }
}

/// Records publications of file progress (OPS-051).
final class RecordingProgressPublisher: FileProgressPublishing {
    struct Publication: Sendable {
        var url: URL
        var totalBytes: Int64
        var isMove: Bool
    }

    private let state = Mutex<(published: [Publication], unpublished: Int, cancels: [@Sendable () -> Void])>(([], 0, []))

    var published: [Publication] { state.withLock { $0.published } }
    var unpublishedCount: Int { state.withLock { $0.unpublished } }

    /// Cancels like another app pressing the progress's cancel button.
    func cancelFirst() {
        let cancel = state.withLock { $0.cancels.first }
        cancel?()
    }

    func publish(fileURL: URL, totalBytes: Int64, isMove: Bool, cancel: @escaping @Sendable () -> Void) -> any PublishedFileProgress {
        state.withLock {
            $0.published.append(Publication(url: fileURL, totalBytes: totalBytes, isMove: isMove))
            $0.cancels.append(cancel)
        }
        return RecordingPublishedProgress { [weak self] in self?.state.withLock { $0.unpublished += 1 } }
    }
}

final class RecordingPublishedProgress: PublishedFileProgress {
    private let onUnpublish: @Sendable () -> Void

    init(onUnpublish: @escaping @Sendable () -> Void) {
        self.onUnpublish = onUnpublish
    }

    func update(completedBytes: Int64) {}
    func unpublish() { onUnpublish() }
}

/// A complete engine environment on a temporary folder: fake Trash, ledger and journals inside
/// it, scripted delegates, fake cloud facts, volumes and processes.
final class EngineHarness: @unchecked Sendable {
    let directory: TemporaryDirectory
    let root: URL
    let hooks = IOHooks()
    let interaction = ScriptedInteraction()
    let ubiquity = FakeUbiquity()
    let volumeMonitor = FakeVolumeMonitor()
    let openFiles = FakeOpenFiles()
    let progressProbe = FakeProgressProbe()
    let publisher = RecordingProgressPublisher()
    let trashFolder: URL
    let ledger: TrashLedger
    let journals: OperationJournalStore
    var settings: AppSettings
    private(set) var services: OperationServices
    private(set) var engine: FileOperationEngine

    /// - Parameters:
    ///   - adjust: pretend the temporary folder's volume lacks capabilities (placeholder and
    ///     backup methods on APFS).
    ///   - trash: a Trash provider; the default is a ``FolderTrash`` in the temporary folder.
    init(
        adjust: (@Sendable (inout VolumeCapability) -> Void)? = nil,
        settings: AppSettings = AppSettings(),
        trash: (any TrashProviding)? = nil,
        durability: DurabilityPolicy = .standard,
        unavailableTrash: (@Sendable (URL) -> Bool)? = nil,
        descriptorBudget: DescriptorBudget? = nil
    ) throws {
        directory = try TemporaryDirectory(prefix: "ExplorerOperationsTests")
        root = directory.url
        trashFolder = root.appending(component: "Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trashFolder, withIntermediateDirectories: true)
        ledger = TrashLedger(fileURL: root.appending(component: "Support/trash-ledger.json"))
        journals = OperationJournalStore(directory: root.appending(component: "Support/Operations", directoryHint: .isDirectory))
        self.settings = settings
        let home = root.appending(component: "Home", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home.appending(component: "Desktop"), withIntermediateDirectories: true)
        let trashProvider = trash ?? FolderTrash(folder: trashFolder, unavailable: unavailableTrash ?? { _ in false })
        services = OperationServices(
            trash: trashProvider, ledger: ledger, journals: journals, volumes: VolumeCapabilities(adjust: adjust), volumeMonitor: volumeMonitor,
            ubiquity: ubiquity, openFiles: openFiles, progressProbe: progressProbe, progressPublisher: publisher, hooks: hooks,
            descriptorBudget: descriptorBudget, homeDirectory: home, durability: durability,
            retries: RetryPolicy(readRetryDelay: .milliseconds(10), descriptorRetryDelays: [.milliseconds(5), .milliseconds(10), .milliseconds(20)],
                                 networkWait: .milliseconds(300), changedSourceRetryDelay: .milliseconds(10),
                                 providerRetryDelays: [.milliseconds(5)], busyStability: .milliseconds(200))
        )
        let interaction = interaction
        let current = settings
        engine = FileOperationEngine(
            services: services,
            interaction: OperationInteraction(conflicts: interaction, errors: interaction, questions: interaction, privileged: interaction),
            settings: { current }
        )
    }

    /// Rebuilds the engine with new settings (and optionally changed services).
    func rebuild(settings: AppSettings? = nil, change: ((inout OperationServices) -> Void)? = nil) {
        if let settings { self.settings = settings }
        change?(&services)
        let current = self.settings
        engine = FileOperationEngine(
            services: services,
            interaction: OperationInteraction(conflicts: interaction, errors: interaction, questions: interaction, privileged: interaction),
            settings: { current }
        )
    }

    // MARK: Files

    func url(_ path: String) -> URL { directory.url(path) }

    @discardableResult
    func file(_ path: String, _ contents: String = "", modified: Date? = nil) throws -> URL {
        try directory.createFile(path, contents: contents, modified: modified)
    }

    @discardableResult
    func folder(_ path: String) throws -> URL { try directory.createFolder(path) }

    func exists(_ path: String) -> Bool {
        var info = stat()
        return lstat(url(path).path, &info) == 0
    }

    func contents(_ path: String) -> String? {
        (try? Data(contentsOf: url(path))).map { String(decoding: $0, as: UTF8.self) }
    }

    func names(_ path: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url(path).path)) ?? []).sorted()
    }

    func inode(_ path: String) -> UInt64? {
        var info = stat()
        return lstat(url(path).path, &info) == 0 ? UInt64(info.st_ino) : nil
    }

    func flags(_ path: String) -> UInt32 {
        var info = stat()
        return lstat(url(path).path, &info) == 0 ? info.st_flags : 0
    }

    // MARK: Running

    func run(_ job: any OperationJob) async throws -> OperationOutcome {
        try await engine.perform(job)
    }

    func copy(_ sources: [String], to destination: String) async throws -> OperationOutcome {
        try await run(TransferJob(mode: .copy, sources: sources.map(url), destination: url(destination), services: services))
    }

    func move(_ sources: [String], to destination: String) async throws -> OperationOutcome {
        try await run(TransferJob(mode: .move, sources: sources.map(url), destination: url(destination), services: services))
    }
}

/// Settings with one value changed.
func settings(_ change: (inout AppSettings) -> Void) -> AppSettings {
    var settings = AppSettings()
    change(&settings)
    return settings
}

/// The temporary folder's volume without swap and exclusive renaming (the placeholder and
/// backup methods of OPS-G006, OPS-G007 on APFS).
let withoutAtomicRenames: @Sendable (inout VolumeCapability) -> Void = { capability in
    capability.supportsSwapRenaming = false
    capability.supportsExclusiveRenaming = false
}

/// The temporary folder's volume without clones (real data copies).
let withoutClones: @Sendable (inout VolumeCapability) -> Void = { capability in
    capability.supportsCloning = false
}


// MARK: - Gates

/// A gate that a blocking worker thread waits at (inside an ``IOHooks`` action) until the test
/// opens it. `hasArrived` tells the test that the worker reached the gate.
final class BlockingGate: Sendable {
    private let state = Mutex<(arrived: Int, isOpen: Bool)>((0, false))
    private let semaphore = DispatchSemaphore(value: 0)

    var arrivals: Int { state.withLock { $0.arrived } }
    var hasArrived: Bool { arrivals > 0 }

    /// Called by the worker: records the arrival and blocks until the gate opens (at most 60 s,
    /// so a failing test never hangs; the whole package's tests share the machine, so waits get
    /// generous limits).
    func arriveAndWait() {
        let open = state.withLock { state -> Bool in
            state.arrived += 1
            return state.isOpen
        }
        guard !open else { return }
        _ = semaphore.wait(timeout: .now() + 60)
        semaphore.signal()
    }

    /// Opens the gate for every present and future arrival.
    func open() {
        state.withLock { $0.isOpen = true }
        semaphore.signal()
    }
}

/// A gate that async delegates wait at until the test opens it.
final class AsyncGate: Sendable {
    private let state = Mutex<(arrived: Int, isOpen: Bool, waiters: [CheckedContinuation<Void, Never>])>((0, false, []))

    var hasArrived: Bool { state.withLock { $0.arrived > 0 } }

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resume = state.withLock { state -> Bool in
                state.arrived += 1
                if state.isOpen { return true }
                state.waiters.append(continuation)
                return false
            }
            if resume { continuation.resume() }
        }
    }

    func open() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.isOpen = true
            let waiters = state.waiters
            state.waiters = []
            return waiters
        }
        for waiter in waiters { waiter.resume() }
    }
}

/// Collects the engine's updates in the background.
final class UpdateRecorder: Sendable {
    private final class Store: Sendable {
        let updates = Mutex<[OperationUpdate]>([])
    }

    private let store = Store()
    private let task: Task<Void, Never>

    init(_ stream: AsyncStream<OperationUpdate>) {
        let store = store
        task = Task {
            for await update in stream { store.updates.withLock { $0.append(update) } }
        }
    }

    deinit { task.cancel() }

    var all: [OperationUpdate] { store.updates.withLock { $0 } }

    /// The progress snapshots of one job.
    func progress(of id: UUID) -> [OperationProgress] {
        all.compactMap { update in
            if case .progress(let progress, _) = update, progress.id == id { return progress }
            return nil
        }
    }

    /// The status details of one job, in order.
    func details(of id: UUID) -> [OperationStatusDetail?] {
        all.compactMap { update in
            if case .progress(let progress, let detail) = update, progress.id == id { return .some(detail) }
            return nil
        }
    }

    /// The phases one job went through (consecutive duplicates removed).
    func phases(of id: UUID) -> [OperationProgress.Phase] {
        var result: [OperationProgress.Phase] = []
        for update in all where update.jobID == id {
            let phase: OperationProgress.Phase
            switch update {
            case .submitted(let progress), .progress(let progress, _), .finished(let progress, _), .failed(let progress, _): phase = progress.phase
            }
            if result.last != phase { result.append(phase) }
        }
        return result
    }
}

extension EngineHarness {
    /// Submits a job and returns its identifier.
    func submit(_ job: any OperationJob) async -> UUID {
        await engine.submit(job)
    }

    /// Waits for a submitted job.
    func outcome(of id: UUID) async throws -> OperationOutcome {
        try await engine.outcome(of: id)
    }

    /// A copy job.
    func copyJob(_ sources: [String], to destination: String) -> TransferJob {
        TransferJob(mode: .copy, sources: sources.map(url), destination: url(destination), services: services)
    }

    /// A move job.
    func moveJob(_ sources: [String], to destination: String) -> TransferJob {
        TransferJob(mode: .move, sources: sources.map(url), destination: url(destination), services: services)
    }

    /// The journals left in the store.
    var journalFiles: [URL] { journals.journalURLs() }

    /// Creates a file of `size` bytes with a repeating pattern.
    @discardableResult
    func bigFile(_ path: String, size: Int) throws -> URL {
        var bytes = [UInt8](repeating: 0, count: size)
        for index in 0..<size { bytes[index] = UInt8(truncatingIfNeeded: index &* 31 &+ 7) }
        return try directory.createFile(path, data: Data(bytes))
    }

    /// Reads an extended attribute of an item.
    func xattr(_ path: String, _ name: String) -> Data? {
        let size = getxattr(url(path).path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard size >= 0 else { return nil }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(url(path).path, name, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        return read >= 0 ? data.prefix(read) : nil
    }

    /// Writes an extended attribute on an item.
    func setXattr(_ path: String, _ name: String, _ value: Data) {
        _ = value.withUnsafeBytes { setxattr(url(path).path, name, $0.baseAddress, value.count, 0, XATTR_NOFOLLOW) }
    }

    /// Every entry of the harness root (relative paths, folders end in "/"), excluding the
    /// harness's own support folders.
    func listing(_ path: String) -> [String] {
        let base = url(path).path
        guard let enumerator = FileManager.default.enumerator(atPath: base) else { return [] }
        var result: [String] = []
        while let entry = enumerator.nextObject() as? String {
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: (base as NSString).appendingPathComponent(entry), isDirectory: &isDirectory)
            result.append(isDirectory.boolValue ? entry + "/" : entry)
        }
        return result.sorted()
    }
}

/// The English and German texts of a closure.
func texts<T>(_ body: () -> T) -> (en: T, de: T) {
    (LocalizationOverride.withLanguage("en", body), LocalizationOverride.withLanguage("de", body))
}
