import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import Foundation
import Synchronization
import Testing
@testable import MacExplorer

extension Tag {
    /// The performance and budget tests (VIEWS-G286's "Performance" set, TABS-G16): their budgets
    /// carry `MACEXPLORER_PERF_TOLERANCE` and the build factor; Xcode's test navigator and
    /// `swift test --filter` select them by this tag.
    @Tag static var performance: Self
}

/// Measures how long the main thread is blocked: a private thread posts a ping to the main queue
/// every `interval` and records how late each ping runs. A block of the main thread shows as a
/// late ping (VIEWS-G222, NAV-154, GATE-R1, GATE-R4: "no block > 50 ms").
///
/// Every ping also goes, at the same instant, to a reference queue of the main thread's quality
/// of service that never runs app code. Its delay is what the scheduler alone costs a ready
/// thread of that priority in this process at that moment (other processes on the cores, App
/// Nap, the hosted app's background state). ``longestUnexplainedBlock`` subtracts it per ping,
/// so it separates scheduler noise from the main thread's own blocking; ``longestBlock`` stays
/// the raw figure.
nonisolated final class MainThreadWatchdog: Sendable {
    private struct State {
        var running = false
        var sentPings = 0
        /// The main-thread delay of each answered ping, by ping number.
        var latencies: [Int: Duration] = [:]
        /// The reference queue's delay of each answered ping, by ping number.
        var referenceLatencies: [Int: Duration] = [:]
    }

    private let state = Mutex(State())
    private let interval: Duration
    private let queue = DispatchQueue(label: "de.macexplorer.tests.watchdog")
    private let referenceQueue = DispatchQueue(label: "de.macexplorer.tests.watchdog.reference", qos: .userInteractive)

    /// A watchdog pinging every `interval`.
    init(interval: Duration = .milliseconds(5)) {
        self.interval = interval
    }

    /// Starts pinging.
    func start() {
        state.withLock { $0 = State(running: true) }
        schedulePing()
    }

    /// Stops pinging and returns the longest delay of a ping.
    @discardableResult
    func stop() -> Duration {
        state.withLock { $0.running = false }
        return longestBlock
    }

    /// The longest delay of a ping so far.
    var longestBlock: Duration { state.withLock { $0.latencies.values.max() ?? .zero } }

    /// The longest delay of a ping that the scheduler does not explain: per ping, the main
    /// thread's delay minus the reference queue's delay of the same ping (a ping the reference
    /// has not answered yet counts in full).
    var longestUnexplainedBlock: Duration {
        state.withLock { state in
            state.latencies.map { ping, latency in max(.zero, latency - (state.referenceLatencies[ping] ?? .zero)) }.max() ?? .zero
        }
    }

    /// The longest delay of the reference queue (the scheduler's worst delay during the run).
    var longestReferenceDelay: Duration { state.withLock { $0.referenceLatencies.values.max() ?? .zero } }

    /// The number of pings answered.
    var pings: Int { state.withLock { $0.latencies.count } }

    private func schedulePing() {
        let milliseconds = Int(interval.components.attoseconds / 1_000_000_000_000_000) + Int(interval.components.seconds * 1000)
        queue.asyncAfter(deadline: .now() + .milliseconds(max(milliseconds, 1))) { [self] in
            guard let ping = state.withLock({ state -> Int? in
                guard state.running else { return nil }
                state.sentPings += 1
                return state.sentPings
            }) else { return }
            let sent = ContinuousClock.now
            DispatchQueue.main.async { [self] in
                let latency = ContinuousClock.now - sent
                state.withLock { $0.latencies[ping] = latency }
            }
            let referenceSent = ContinuousClock.now
            referenceQueue.async { [self] in
                let latency = ContinuousClock.now - referenceSent
                state.withLock { $0.referenceLatencies[ping] = latency }
            }
            schedulePing()
        }
    }
}

/// The budgets of the performance tests (D-63, the VIEWS-G222 table) with the machine's
/// tolerance: `MACEXPLORER_PERF_TOLERANCE` (default 1; CI on slow or shared machines raises it,
/// VIEWS-G286).
///
/// The budgets are those of Release builds on the reference machine. `make test` runs the
/// unoptimized, coverage-instrumented Debug build, so every budget also carries ``buildFactor``
/// (3 in Debug, 1 in Release builds of the tests).
enum PerformanceBudget {
    /// The tolerance factor applied to every budget.
    static var tolerance: Double {
        PerformanceSignposts.tolerance()
    }

    /// Whether the tests run in the Performance test plan (`MACEXPLORER_PERF_PLAN=1`, set by the
    /// plan; VIEWS-G286). The plan runs alone on the CI machine in the Release build
    /// (`MacExplorerPerformance` scheme): every budget overrun fails there, also those of
    /// reported defects and on a busy machine, and the scenarios run at full scale.
    nonisolated static var isPerformancePlan: Bool {
        ProcessInfo.processInfo.environment["MACEXPLORER_PERF_PLAN"] == "1"
    }

    /// The allowance of the build the tests run in: unoptimized Debug code with coverage
    /// counters is about three times slower than the Release build the budgets are written for.
    static var buildFactor: Double {
        _isDebugAssertConfiguration() ? 3 : 1
    }

    /// A budget with only the tolerance applied: delays the app waits for on purpose (the
    /// 300 ms before "Working on it…"), which the build does not change.
    static func budget(_ duration: Duration) -> Duration {
        duration * tolerance
    }

    /// A budget in milliseconds with the tolerance and the build factor applied.
    static func allowed(_ milliseconds: Double) -> Double {
        milliseconds * tolerance * buildFactor
    }

    /// A duration budget with the tolerance and the build factor applied.
    static func allowed(_ duration: Duration) -> Duration {
        duration * (tolerance * buildFactor)
    }

    /// Milliseconds of a duration.
    static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
    }

    /// The physical footprint of this process in bytes (`TASK_VM_INFO`, what Activity Monitor's
    /// Memory column and the memory budgets of VIEWS-G280/TABS-G16 count).
    static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }

    /// Waits until the measurement-relevant work of the previous steps has settled: a few run-loop
    /// turns and an autorelease drain, so freed memory and deferred layout do not count against
    /// the next measurement.
    @MainActor
    static func quiesce(_ milliseconds: Int = 300) async {
        for _ in 0..<max(1, milliseconds / 50) {
            autoreleasepool {}
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}

/// The load of the machine the tests run on. `make test` runs every package's tests in parallel
/// with the hosted app tests; while other processes keep the performance cores busy, a
/// wall-clock measurement shows the machine's load rather than the app's work.
nonisolated enum MachineLoad {
    /// The 1-minute load average.
    static var oneMinute: Double {
        var loads = [Double](repeating: 0, count: 3)
        return getloadavg(&loads, 3) > 0 ? loads[0] : 0
    }

    /// The number of performance cores (every core on Macs without performance levels).
    static var performanceCores: Int {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &value, &size, nil, 0) == 0, value > 0 { return Int(value) }
        return ProcessInfo.processInfo.activeProcessorCount
    }

    /// Whether more threads want to run than there are performance cores.
    static var isBusy: Bool { oneMinute > Double(performanceCores) }

    /// A description for issue messages.
    static var summary: String { String(format: "load %.1f on %d performance cores", oneMinute, performanceCores) }
}

/// The committed performance baselines (VIEWS-G286): `AppTests/TestPlans/PerformanceBaselines.json`
/// holds, per reference machine (its hardware model and the build configuration of the tests),
/// the measured milliseconds of every budget check (keyed by the check's description). Besides
/// its absolute budget, a check on a machine with baselines also fails when it is slower than
/// ``regressionFactor`` × its baseline × `MACEXPLORER_PERF_TOLERANCE` and more than half of its
/// budget above the baseline (a regression on the CI machine, even while the absolute budget
/// still holds); machines without baselines, and runs outside the Performance test plan, check
/// the absolute budgets only.
///
/// The Performance test plan runs in the Release build: the `MacExplorerPerformance` scheme
/// (configuration Performance, VIEWS-G286):
/// `xcodebuild -scheme MacExplorerPerformance -destination 'platform=macOS,arch=arm64' ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES test`
/// (the package test targets of the plan need testability, the Swift packages otherwise build
/// both architectures). Its baselines are those of "<model> Release".
///
/// Recording: run the Performance test plan with `TEST_RUNNER_MACEXPLORER_PERF_RECORD_BASELINES=1`
/// on the reference machine; every check writes its value into
/// `build/perf-baselines.json`, whose machine entry is then copied into the committed file.
nonisolated enum PerformanceBaselines {
    /// The baseline document.
    struct Document: Codable {
        /// What the file is.
        var note: String
        /// The baselines by machine key, then by check, in milliseconds.
        var machines: [String: [String: Double]]
    }

    /// How much slower than its baseline a measurement may be (with the tolerance applied).
    static let regressionFactor = 2.0

    /// The repository the tests were built from.
    static var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// The committed baselines.
    static var committedURL: URL {
        repository.appending(components: "AppTests", "TestPlans", "PerformanceBaselines.json")
    }

    /// Where a recording run writes.
    static var recordingURL: URL {
        repository.appending(components: "build", "perf-baselines.json")
    }

    /// The key of this machine: its hardware model (`hw.model`) and whether the tests are a
    /// Debug or a Release build (their speeds differ by ``PerformanceBudget/buildFactor``).
    static var machine: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var bytes = [CChar](repeating: 0, count: max(size, 1))
        let model = sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 ? String(decoding: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) : "unknown"
        return model + " " + configuration
    }

    /// The build configuration of the tests.
    static var configuration: String {
        #if DEBUG
        "Debug"
        #else
        "Release"
        #endif
    }

    /// The baselines of this machine.
    static let current: [String: Double] = {
        guard let data = try? Data(contentsOf: committedURL), let document = try? JSONDecoder().decode(Document.self, from: data) else { return [:] }
        return document.machines[machine] ?? [:]
    }()

    /// Whether this run records baselines.
    static var isRecording: Bool {
        ProcessInfo.processInfo.environment["MACEXPLORER_PERF_RECORD_BASELINES"] == "1"
    }

    /// The key of a check: its description without the measured details in parentheses
    /// ("cold launch (runs: […])" → "cold launch").
    static func key(for check: String) -> String {
        var key = check
        while key.hasSuffix(")"), let open = key.range(of: " (", options: .backwards) {
            key = String(key[..<open.lowerBound])
        }
        return key
    }

    /// Whether the checks compare with the baselines: in the Performance test plan, whose
    /// configurations set `MACEXPLORER_PERF_TOLERANCE` (the CI machine runs it alone), or with
    /// `MACEXPLORER_PERF_BASELINES=1`. The default plan runs every test in parallel with the
    /// package tests, where main-thread maxima vary too much for a regression check; it checks
    /// the absolute budgets only.
    static var comparesWithBaselines: Bool {
        let environment = ProcessInfo.processInfo.environment
        return PerformanceBudget.isPerformancePlan || environment["MACEXPLORER_PERF_TOLERANCE"] != nil || environment["MACEXPLORER_PERF_BASELINES"] == "1"
    }

    /// The baseline of a check on this machine (`nil` outside the Performance plan, see
    /// ``comparesWithBaselines``).
    static func baseline(for check: String) -> Double? {
        guard comparesWithBaselines else { return nil }
        return current[key(for: check)]
    }

    /// Writes a measurement into the recording file (only in a recording run).
    static func record(_ check: String, milliseconds: Double) {
        guard isRecording else { return }
        let url = recordingURL
        var document = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Document.self, from: $0) }
            ?? Document(note: "Measured by a recording run (VIEWS-G286); copy the machine entry into AppTests/TestPlans/PerformanceBaselines.json.", machines: [:])
        document.machines[machine, default: [:]][key(for: check)] = (milliseconds * 10).rounded() / 10
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(document).write(to: url, options: .atomic)
        } catch {
            Issue.record("Recording the baseline of \(check) failed: \(error)")
        }
    }
}

/// Checks a wall-clock measurement against its budget (milliseconds).
///
/// In the Performance test plan (``PerformanceBudget/isPerformancePlan``, VIEWS-G286) every
/// overrun fails: the plan runs alone in the Release build, and a budget exceeded there is a
/// regression, whoever causes it.
///
/// In the default plan (`make test`, the Debug build in parallel with every package's tests) an
/// overrun on a busy machine (``MachineLoad/isBusy``) is recorded as a known issue, because the
/// figure then measures the other processes; `hardLimit` holds under any load and catches real
/// blocking (a stalled `stat` on the main thread shows as seconds, not as a few milliseconds too
/// many). `knownIssue` names a reported defect of another package that keeps the measurement over
/// its budget: in the default plan overruns are then known issues on any machine (still bounded
/// by `hardLimit`), so `make test` stays usable until the owner fixes it; the Performance plan
/// fails on them.
@MainActor
func expectWithinBudget(_ measured: Double, budget: Double, hardLimit: Double, _ what: String, knownIssue: String? = nil,
                        sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(measured <= hardLimit, "\(what): \(measured) ms, more than the hard limit of \(hardLimit) ms", sourceLocation: sourceLocation)
    let strict = PerformanceBudget.isPerformancePlan
    let busy = MachineLoad.isBusy
    let summary = MachineLoad.summary
    let comment = knownIssue.map { "\(what) over budget: \($0)" } ?? "\(what) over budget on a busy machine (\(summary))"
    withKnownIssue(Comment(rawValue: comment), isIntermittent: true, sourceLocation: sourceLocation) {
        #expect(measured <= budget, "\(what): \(measured) ms (budget \(budget) ms; \(summary))", sourceLocation: sourceLocation)
    } when: {
        !strict && (busy || knownIssue != nil)
    }
    // VIEWS-G286: no regression against the committed baseline of this machine.
    PerformanceBaselines.record(what, milliseconds: measured)
    if let baseline = PerformanceBaselines.baseline(for: what) {
        // Short intervals and maxima (the longest block) jitter: a regression is also more than half of
        // the budget above the baseline.
        let limit = max(baseline * PerformanceBaselines.regressionFactor * PerformanceBudget.tolerance, baseline + budget * 0.5)
        withKnownIssue(Comment(rawValue: "\(what) slower than its baseline on a busy machine (\(summary))"), isIntermittent: true, sourceLocation: sourceLocation) {
            #expect(measured <= limit, "\(what): \(measured) ms, a regression against its baseline of \(baseline) ms on \(PerformanceBaselines.machine) (limit \(limit) ms)",
                    sourceLocation: sourceLocation)
        } when: {
            !strict && busy
        }
    }
}

/// Many files created fast for the large-folder and memory tests (plain `open`/`close`, off the
/// main thread).
nonisolated enum ManyFiles {
    /// The name of file `index` (`prefix-000042.dat`; names sort in creation order).
    static func name(_ index: Int, prefix: String = "file") -> String {
        prefix + "-" + String(format: "%06d", index) + ".dat"
    }

    /// Creates `count` empty files in `folder` (created as needed).
    static func create(_ count: Int, in folder: URL, prefix: String = "file") async throws {
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for index in 0..<count {
                let descriptor = open(folder.appending(component: name(index, prefix: prefix)).path, O_CREAT | O_WRONLY | O_CLOEXEC, 0o644)
                guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                close(descriptor)
            }
        }.value
    }
}

nonisolated extension ManyFiles {
    /// The extensions of ``createVaried(_:in:seed:)``: eight kinds (documents, pictures, media,
    /// archives).
    static let variedExtensions = ["txt", "pdf", "png", "jpg", "md", "zip", "mov", "csv"]

    /// Creates `count` files with seeded random names (`Report 4821 kq.pdf`), kinds, sizes (sparse,
    /// up to 64 MB) and modification dates (the last five years) in `folder`, for the re-sort and
    /// grouping scenarios of VIEWS-G286 (plain `open`/`ftruncate`/`futimes`, off the main thread).
    /// The same seed gives the same tree.
    static func createVaried(_ count: Int, in folder: URL, seed: UInt64) async throws {
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var generator = SplitMix64(seed: seed)
            let words = ["Report", "Invoice", "Photo", "Notes", "Budget", "Draft", "Scan", "Clip", "Plan", "Letter"]
            let letters = Array("abcdefghijklmnopqrstuvwxyz")
            let now = Date().timeIntervalSince1970
            for index in 0..<count {
                let word = words[Int(generator.next() % UInt64(words.count))]
                let suffix = String((0..<2).map { _ in letters[Int(generator.next() % UInt64(letters.count))] })
                let pathExtension = variedExtensions[Int(generator.next() % UInt64(variedExtensions.count))]
                // The index keeps every name unique.
                let name = "\(word) \(generator.next() % 10_000) \(suffix) \(index).\(pathExtension)"
                let descriptor = open(folder.path + "/" + name, O_CREAT | O_WRONLY | O_CLOEXEC, 0o644)
                guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                defer { close(descriptor) }
                guard ftruncate(descriptor, off_t(generator.next() % (64 << 20))) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                let modified = now - Double(generator.next() % (5 * 365 * 86_400))
                var times = [timeval(tv_sec: Int(modified), tv_usec: 0), timeval(tv_sec: Int(modified), tv_usec: 0)]
                guard futimes(descriptor, &times) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            }
        }.value
    }
}

/// A seeded random number generator (SplitMix64): the same seed gives the same fixtures.
nonisolated struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// The views of a browser view by class (the item list of a layout: its outline or collection view).
@MainActor
func descendants<View: NSView>(of root: NSView, ofType type: View.Type) -> [View] {
    var result: [View] = []
    var queue = [root]
    while !queue.isEmpty {
        let view = queue.removeFirst()
        if let match = view as? View { result.append(match) }
        queue += view.subviews
    }
    return result
}

// MARK: - A slow network volume

/// A folder that behaves like a share on a slow network (NAV-154, GATE-R4): its items and
/// listings answer only after `delay` (or never, until ``release()``), and its volume reports the
/// network class. Everything else is the real file system.
nonisolated final class SlowVolume: Sendable {
    /// The folder standing in for the share.
    let root: URL
    /// How long a stat or listing below the root waits.
    let delay: Duration
    private let released = Mutex(false)
    private let queue = DispatchQueue(label: "de.macexplorer.tests.slowVolume")

    /// The performance class the volume reports (network: "Connecting…" and the 10 s timeout).
    let volumeClass: VolumeClass

    init(root: URL, delay: Duration, volumeClass: VolumeClass = .network) {
        self.root = root
        self.delay = delay
        self.volumeClass = volumeClass
    }

    /// Whether a URL lies on the slow volume.
    func contains(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path
        return path == base || path.hasPrefix(base + "/")
    }

    /// Ends every wait early.
    func release() {
        released.withLock { $0 = true }
    }

    /// Waits like a blocked `stat` (on a private queue, never on the caller's thread).
    func wait() async {
        let delay = delay
        let start = ContinuousClock.now
        while !released.withLock({ $0 }), ContinuousClock.now - start < delay, !Task.isCancelled {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                queue.asyncAfter(deadline: .now() + .milliseconds(20)) { continuation.resume() }
            }
        }
    }

    /// The volume of the share.
    var volumeInfo: VolumeInfo {
        volumeClass == .network
            ? VolumeInfo(mountPoint: root, name: "Share", fileSystemType: "smbfs", isLocal: false, isInternal: false, volumeClass: .network)
            : VolumeInfo(mountPoint: root, name: "Slow", fileSystemType: "apfs", volumeClass: volumeClass)
    }
}

/// The real file system with a slow network share below ``SlowVolume/root``.
nonisolated final class SlowVolumeFileSystem: FileSystemAccess {
    let base: any FileSystemAccess
    let volume: SlowVolume

    init(base: any FileSystemAccess, volume: SlowVolume) {
        self.base = base
        self.volume = volume
    }

    func enumerate(_ directory: URL, options: DirectoryEnumerationOptions) -> AsyncThrowingStream<[FileItem], any Error> {
        guard volume.contains(directory) else { return base.enumerate(directory, options: options) }
        let base = base
        let volume = volume
        return AsyncThrowingStream { continuation in
            let task = Task {
                await volume.wait()
                do {
                    for try await batch in base.enumerate(directory, options: options) { continuation.yield(batch) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func item(at url: URL) async throws -> FileItem {
        if volume.contains(url) { await volume.wait() }
        return try await base.item(at: url)
    }

    func extendedAttribute(_ name: String, of url: URL) async throws -> Data? {
        if volume.contains(url) { await volume.wait() }
        return try await base.extendedAttribute(name, of: url)
    }

    func extendedAttributeNames(of url: URL) async throws -> [String] {
        if volume.contains(url) { await volume.wait() }
        return try await base.extendedAttributeNames(of: url)
    }

    func readBytes(of url: URL, in range: Range<Int64>) async throws -> Data {
        if volume.contains(url) { await volume.wait() }
        return try await base.readBytes(of: url, in: range)
    }

    func volumeInfo(for url: URL) async throws -> VolumeInfo {
        volume.contains(url) ? volume.volumeInfo : try await base.volumeInfo(for: url)
    }

    func capacity(of url: URL) async throws -> VolumeCapacity {
        if volume.contains(url) { await volume.wait() }
        return try await base.capacity(of: url)
    }

    func watch(_ directory: URL) -> AsyncStream<DirectoryChangeSet> { base.watch(directory) }

    func resolveAlias(at url: URL, allowsMounting: Bool) async throws -> URL {
        try await base.resolveAlias(at: url, allowsMounting: allowsMounting)
    }

    func destinationOfSymbolicLink(at url: URL) async throws -> String {
        try await base.destinationOfSymbolicLink(at: url)
    }
}

/// The real listing with a slow network share below ``SlowVolume/root``.
nonisolated final class SlowVolumeLister: FolderListing {
    let base: any FolderListing
    let volume: SlowVolume

    init(base: any FolderListing, volume: SlowVolume) {
        self.base = base
        self.volume = volume
    }

    func list(_ directory: URL, options: ListingOptions) -> AsyncThrowingStream<ListingBatch, any Error> {
        guard volume.contains(directory) else { return base.list(directory, options: options) }
        let base = base
        let volume = volume
        return AsyncThrowingStream { continuation in
            let task = Task {
                await volume.wait()
                do {
                    for try await batch in base.list(directory, options: options) { continuation.yield(batch) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension AppTestFixture {
    /// A fixture whose folder `relativePath` behaves like a slow network share; `customize`
    /// adjusts the services further (an injected clock).
    static func make(slowVolumeAt relativePath: String, delay: Duration, volumeClass: VolumeClass = .network,
                     customize: @escaping (inout AppServices) -> Void = { _ in }) async throws -> (AppTestFixture, SlowVolume) {
        let box = Mutex<SlowVolume?>(nil)
        let fixture = try await make { configuration in
            let base = configuration.customizeServices
            let root = configuration.storeEnvironment.homeDirectory.appending(path: relativePath, directoryHint: .isDirectory)
            let volume = SlowVolume(root: root, delay: delay, volumeClass: volumeClass)
            box.withLock { $0 = volume }
            configuration.customizeServices = { services in
                base(&services)
                services.fileSystem = SlowVolumeFileSystem(base: services.fileSystem, volume: volume)
                services.lister = SlowVolumeLister(base: services.lister, volume: volume)
                customize(&services)
            }
        }
        let volume = try #require(box.withLock { $0 })
        try FileManager.default.createDirectory(at: volume.root, withIntermediateDirectories: true)
        try Data("remote".utf8).write(to: volume.root.appending(component: "remote.txt"))
        return (fixture, volume)
    }
}
