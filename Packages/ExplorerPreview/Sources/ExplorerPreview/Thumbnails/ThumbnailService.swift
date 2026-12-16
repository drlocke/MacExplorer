import CoreGraphics
import ExplorerCore
import Foundation
import Synchronization

/// The memory-pressure levels the model forwards to the caches (VIEWS-G284).
public enum PreviewMemoryPressure: String, Sendable, Hashable, CaseIterable {
    case normal
    /// Trim the thumbnail cache to 50 %, the icon cache to visible icons.
    case warning
    /// Additionally keep thumbnails for visible items only.
    case critical
}

/// Asynchronous thumbnails for every item view, Gallery, the details pane and the preview pane
/// (VIEW-151…VIEW-158, VIEWS-G282, PANE-080).
///
/// - **Never blocks:** generation runs off the main actor; views show the type icon until the
///   thumbnail arrives (VIEW-157).
/// - **In-flight de-duplication:** concurrent requests for the same key share one job.
/// - **Cancellation:** when every requester of a job is cancelled (the item left the visible and
///   prefetch window), the job is removed from the queue or its generation is cancelled
///   (`QLThumbnailGenerator.cancel(_:)`).
/// - **Priorities:** visible items first, then the prefetch window, then background requests;
///   ``reprioritize(visible:prefetch:)`` updates them and cancels everything else.
/// - **Concurrency:** CPU count on local volumes, 2 per network or slow volume, 1 each while the
///   thermal state is serious or critical (VIEWS-G284). Network and slow volumes only generate
///   for visible items and not while live scrolling, until 150 ms after it stopped (VIEW-158).
/// - **Policy:** "Always show icons, never thumbnails" and "Show thumbnails" for network volumes
///   are enforced here, so no request is ever generated while they apply (VIEW-100).
/// - **Cache:** one byte-limited ``ThumbnailCache`` (VIEWS-G282), keyed by item, modification
///   date, size, pixel size and scale; one size per item.
public actor ThumbnailService {
    /// Limits of the service.
    public struct Configuration: Sendable {
        /// The thumbnail cache limit in bytes.
        public var cacheByteLimit: Int
        /// Concurrent generations for local volumes.
        public var localConcurrency: Int
        /// Concurrent generations per network or slow volume.
        public var networkConcurrencyPerVolume: Int
        /// The pause after live scrolling before network generations start.
        public var liveScrollPause: Duration
        /// How long other sizes of an item stay cached after a zoom change.
        public var sizeRetirementDelay: Duration
        /// How many "no thumbnail" results are remembered (so scrolling does not retry them).
        public var negativeCacheCount: Int

        /// Limits; values are clamped to at least one job per lane.
        public init(
            cacheByteLimit: Int, localConcurrency: Int, networkConcurrencyPerVolume: Int = 2,
            liveScrollPause: Duration = .milliseconds(150), sizeRetirementDelay: Duration = .seconds(2), negativeCacheCount: Int = 20_000
        ) {
            self.cacheByteLimit = max(0, cacheByteLimit)
            self.localConcurrency = max(1, localConcurrency)
            self.networkConcurrencyPerVolume = max(1, networkConcurrencyPerVolume)
            self.liveScrollPause = liveScrollPause
            self.sizeRetirementDelay = sizeRetirementDelay
            self.negativeCacheCount = max(0, negativeCacheCount)
        }

        /// The budgets of plan §4.9 for the machine.
        public static func standard(for conditions: PreviewSystemConditions) -> Configuration {
            Configuration(
                cacheByteLimit: PreviewMemoryBudget.thumbnailCacheLimit(physicalMemory: conditions.physicalMemory),
                localConcurrency: conditions.processorCount
            )
        }
    }

    /// Counters for tests, diagnostics and the performance checks of VIEW-100 and VIEW-157.
    public struct Statistics: Sendable, Hashable {
        /// Calls of ``thumbnail(for:)``.
        public var requests = 0
        /// Requests denied by the policy (no generation).
        public var vetoed = 0
        /// Requests served from the cache.
        public var cacheHits = 0
        /// Requests served from the remembered "no thumbnail" results.
        public var negativeHits = 0
        /// Requests joined to an in-flight job.
        public var joined = 0
        /// Generator invocations.
        public var started = 0
        /// Jobs that produced a thumbnail for a requester.
        public var completed = 0
        /// Jobs that ended without a thumbnail.
        public var unavailable = 0
        /// Jobs cancelled before they finished (queued or running).
        public var cancelled = 0
        /// The largest number of generations that ran at once.
        public var peakConcurrency = 0
        /// The largest number of generations that ran at once on one network or slow volume.
        public var peakNetworkConcurrencyPerVolume = 0
    }

    private enum Lane: Hashable {
        case local
        case network(String)
    }

    private struct Job {
        let id: UInt64
        let key: ThumbnailKey
        var request: ThumbnailRequest
        var priority: ThumbnailPriority
        let sequence: UInt64
        let lane: Lane
        var waiters: [UInt64: CheckedContinuation<ThumbnailOutcome, Never>] = [:]
        var task: Task<Void, Never>?
        var isRunning: Bool { task != nil }
    }

    /// The shared cache (also read synchronously by views).
    public nonisolated let cache: ThumbnailCache
    private nonisolated let policyMirror: Mutex<ThumbnailPolicy>
    private let generator: any ThumbnailGenerating
    private let conditions: PreviewSystemConditions
    private let configuration: Configuration
    private let clock = ContinuousClock()

    private var policy: ThumbnailPolicy
    private var jobs: [ThumbnailKey: Job] = [:]
    /// Running jobs whose requesters were all cancelled; they only release their lane slot.
    private var abandoned: [UInt64: Lane] = [:]
    private var jobKeysByWaiter: [UInt64: ThumbnailKey] = [:]
    private var running: [Lane: Int] = [:]
    private var nextIdentifier: UInt64 = 0
    private var cancelledWaiters: Set<UInt64> = []
    private var negativeResults: ByteLimitedCache<ThumbnailKey, ThumbnailUnavailableReason>
    private var liveScrolling = false
    private var networkResumeTime: ContinuousClock.Instant?
    private var wakeTask: Task<Void, Never>?
    private var retirementTask: Task<Void, Never>?
    private var stats = Statistics()

    /// Creates the service. `configuration` defaults to the budgets of plan §4.9 for the
    /// machine; tests inject a fake `generator`, fixed `conditions` and a `policy`.
    public init(
        configuration: Configuration? = nil,
        generator: any ThumbnailGenerating = SystemThumbnailGenerator(),
        conditions: PreviewSystemConditions = .live,
        policy: ThumbnailPolicy = ThumbnailPolicy()
    ) {
        let configuration = configuration ?? .standard(for: conditions)
        self.configuration = configuration
        self.cache = ThumbnailCache(limit: configuration.cacheByteLimit, retirementDelay: configuration.sizeRetirementDelay)
        self.generator = generator
        self.conditions = conditions
        self.policy = policy
        self.policyMirror = Mutex(policy)
        self.negativeResults = ByteLimitedCache(limit: configuration.negativeCacheCount)
    }

    // MARK: - Requests

    /// The thumbnail for a request, generated if needed. Returns `.unavailable` when the policy
    /// vetoes thumbnails, no generator supports the format, or the calling task was cancelled.
    public func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome {
        stats.requests += 1
        if let veto = policy.veto(for: request) {
            stats.vetoed += 1
            return .unavailable(veto)
        }
        let key = request.key
        if let image = cache.image(for: key) {
            stats.cacheHits += 1
            return .thumbnail(image)
        }
        if let reason = negativeResults.value(for: key) {
            stats.negativeHits += 1
            return .unavailable(reason)
        }
        if Task.isCancelled { return .unavailable(.cancelled) }
        nextIdentifier += 1
        let waiterID = nextIdentifier
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<ThumbnailOutcome, Never>) in
                if cancelledWaiters.remove(waiterID) != nil || Task.isCancelled {
                    continuation.resume(returning: .unavailable(.cancelled))
                    return
                }
                enqueue(request, key: key, waiterID: waiterID, continuation: continuation)
            }
        } onCancel: {
            Task { await self.cancelWaiter(waiterID) }
        }
    }

    /// The cached thumbnail for a request, without generating (synchronous for cell reuse).
    /// `nil` while the policy vetoes thumbnails.
    public nonisolated func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? {
        guard policyMirror.withLock({ $0.veto(for: request) }) == nil else { return nil }
        return cache.image(for: request.key)
    }

    /// Updates the priorities of queued and running jobs: items in `visible` become visible,
    /// items in `prefetch` prefetch, and jobs of every other item are cancelled (VIEWS-G272).
    public func reprioritize(visible: Set<ItemID>, prefetch: Set<ItemID>) {
        for key in Array(jobs.keys) {
            guard var job = jobs[key] else { continue }
            if visible.contains(key.itemID) {
                job.priority = .visible
            } else if prefetch.contains(key.itemID) {
                job.priority = .prefetch
            } else {
                cancelJob(key)
                continue
            }
            jobs[key] = job
        }
        pump()
    }

    /// Cancels every job of the given items.
    public func cancel(itemIDs: Set<ItemID>) {
        for key in jobs.keys where itemIDs.contains(key.itemID) { cancelJob(key) }
        pump()
    }

    /// Reports live scrolling of a view showing a network or slow volume. Network generations
    /// start only after scrolling has paused for the configured delay (150 ms, VIEW-158).
    public func setLiveScrolling(_ isScrolling: Bool) {
        liveScrolling = isScrolling
        networkResumeTime = isScrolling ? nil : clock.now.advanced(by: configuration.liveScrollPause)
        pump()
    }

    // MARK: - Policy and maintenance

    /// Applies new global settings. Turning on "Always show icons" cancels every queued job.
    public func setPolicy(_ newPolicy: ThumbnailPolicy) {
        policy = newPolicy
        policyMirror.withLock { $0 = newPolicy }
        for (key, job) in jobs where newPolicy.veto(for: job.request) != nil { cancelJob(key) }
        pump()
    }

    /// The current policy.
    public var currentPolicy: ThumbnailPolicy { policy }

    /// Forgets the thumbnails of a file (it changed or was deleted); the next display generates a
    /// new one (VIEW-157).
    public func invalidate(_ url: URL) {
        let itemID = ItemID(url: url)
        cache.removeItem(itemID)
        negativeResults.removeAll { key, _ in key.itemID == itemID }
    }

    /// Forgets the thumbnails of every item inside a folder (Refresh, unmount).
    public func invalidate(itemsUnder folder: URL) {
        cache.removeItems(under: folder)
        let prefix = folder.standardizedFileURL.path + "/"
        negativeResults.removeAll { key, _ in key.itemID.rawValue.hasPrefix(prefix) }
    }

    /// Empties the cache ([Clear Thumbnail Cache], VIEW-157).
    public func clearCache() {
        cache.removeAll()
        negativeResults.removeAll()
    }

    /// The current cache use (Settings ▸ Advanced ▸ Maintenance).
    public nonisolated var cacheUsage: ThumbnailCache.Usage { cache.usage }

    /// Handles memory pressure (VIEWS-G284): warning trims to 50 %, critical keeps only the
    /// thumbnails of `visibleItems` and cancels non-visible jobs.
    public func handleMemoryPressure(_ level: PreviewMemoryPressure, visibleItems: Set<ItemID> = []) {
        switch level {
        case .normal:
            return
        case .warning:
            cache.trim(toFraction: 0.5)
        case .critical:
            cache.retainOnly(visibleItems)
            for (key, job) in jobs where job.priority != .visible { cancelJob(key) }
        }
        Log.preview.notice("Thumbnail cache trimmed for memory pressure \(level.rawValue, privacy: .public)")
        PerformanceSignposts.emit(.memoryPressure, "thumbnails \(level.rawValue)")
        pump()
    }

    /// The counters.
    public var statistics: Statistics { stats }

    /// Resets the counters (tests).
    public func resetStatistics() { stats = Statistics() }

    /// The number of queued and running jobs.
    public var pendingJobCount: Int { jobs.count }

    // MARK: - Scheduling

    private func enqueue(_ request: ThumbnailRequest, key: ThumbnailKey, waiterID: UInt64, continuation: CheckedContinuation<ThumbnailOutcome, Never>) {
        jobKeysByWaiter[waiterID] = key
        if var job = jobs[key] {
            job.waiters[waiterID] = continuation
            if request.priority > job.priority { job.priority = request.priority }
            jobs[key] = job
            stats.joined += 1
        } else {
            nextIdentifier += 1
            let lane: Lane = request.usesNetworkPolicy ? .network(request.volumeID ?? "network") : .local
            var job = Job(id: nextIdentifier, key: key, request: request, priority: request.priority, sequence: nextIdentifier, lane: lane)
            job.waiters[waiterID] = continuation
            jobs[key] = job
        }
        pump()
    }

    private func cancelWaiter(_ waiterID: UInt64) {
        guard let key = jobKeysByWaiter.removeValue(forKey: waiterID) else {
            // The cancellation arrived before the waiter was registered.
            cancelledWaiters.insert(waiterID)
            return
        }
        guard var job = jobs[key], let continuation = job.waiters.removeValue(forKey: waiterID) else { return }
        continuation.resume(returning: .unavailable(.cancelled))
        jobs[key] = job
        if job.waiters.isEmpty { cancelJob(key) }
        pump()
    }

    /// Cancels a job and resumes its waiters with `.cancelled`. A running job keeps its lane
    /// slot until its generation returns.
    private func cancelJob(_ key: ThumbnailKey) {
        guard let job = jobs.removeValue(forKey: key) else { return }
        for (waiterID, continuation) in job.waiters {
            jobKeysByWaiter[waiterID] = nil
            continuation.resume(returning: .unavailable(.cancelled))
        }
        stats.cancelled += 1
        PerformanceSignposts.emit(.jobCancelled, "thumbnail")
        if let task = job.task {
            abandoned[job.id] = job.lane
            task.cancel()
        }
    }

    private func capacity(of lane: Lane) -> Int {
        let constrained = conditions.isThermallyConstrained
        switch lane {
        case .local: return constrained ? 1 : configuration.localConcurrency
        case .network: return constrained ? 1 : configuration.networkConcurrencyPerVolume
        }
    }

    /// Whether network lanes may start jobs now; schedules a wake-up otherwise.
    private func networkMayStart() -> Bool {
        if liveScrolling { return false }
        guard let resume = networkResumeTime else { return true }
        let now = clock.now
        if now >= resume {
            networkResumeTime = nil
            return true
        }
        scheduleWake(after: resume - now)
        return false
    }

    private func scheduleWake(after delay: Duration) {
        guard wakeTask == nil else { return }
        wakeTask = Task {
            try? await Task.sleep(for: delay)
            self.wakeTask = nil
            self.pump()
        }
    }

    /// Starts every job that fits the lane capacities, highest priority first.
    private func pump() {
        let pending = jobs.values.filter { !$0.isRunning }
        guard !pending.isEmpty else { return }
        let networkOpen = pending.contains { if case .network = $0.lane { return true }; return false } ? networkMayStart() : false
        let ordered = pending.sorted { lhs, rhs in
            lhs.priority != rhs.priority ? lhs.priority > rhs.priority : lhs.sequence < rhs.sequence
        }
        for job in ordered {
            if case .network = job.lane {
                // Network and slow volumes: visible items only, never during live scrolling.
                guard networkOpen, job.priority == .visible else { continue }
            }
            guard running[job.lane, default: 0] < capacity(of: job.lane) else { continue }
            start(job.key)
        }
    }

    private func start(_ key: ThumbnailKey) {
        guard var job = jobs[key] else { return }
        running[job.lane, default: 0] += 1
        stats.started += 1
        stats.peakConcurrency = max(stats.peakConcurrency, running.values.reduce(0, +))
        if case .network = job.lane {
            stats.peakNetworkConcurrencyPerVolume = max(stats.peakNetworkConcurrencyPerVolume, running[job.lane, default: 0])
        }
        let request = job.request
        let generator = generator
        let jobID = job.id
        job.task = Task {
            let token = PerformanceSignposts.begin(.thumbnailJob, request.volumeClass.rawValue)
            let outcome = await Self.generate(generator, request)
            PerformanceSignposts.end(token)
            self.finish(key, jobID: jobID, outcome: outcome)
        }
        jobs[key] = job
    }

    private nonisolated static func generate(_ generator: any ThumbnailGenerating, _ request: ThumbnailRequest) async -> ThumbnailOutcome {
        do {
            return .thumbnail(try await generator.makeThumbnail(for: request))
        } catch let error as ThumbnailGenerationError {
            switch error {
            case .noThumbnail: return .unavailable(.noThumbnail)
            case .cloudOnly: return .unavailable(.cloudOnly)
            case .failed(let failure): return .unavailable(.failed(failure))
            }
        } catch is CancellationError {
            return .unavailable(.cancelled)
        } catch {
            let failure = ExplorerError(error, url: request.url)
            if case .cancelled = failure.kind { return .unavailable(.cancelled) }
            return .unavailable(.failed(failure))
        }
    }

    private func finish(_ key: ThumbnailKey, jobID: UInt64, outcome: ThumbnailOutcome) {
        if let lane = abandoned.removeValue(forKey: jobID) {
            running[lane, default: 1] -= 1
            // A thumbnail that finished despite the cancellation is still worth keeping.
            if case .thumbnail(let image) = outcome {
                cache.insert(image, for: key)
                scheduleRetirementPurge()
            }
            pump()
            return
        }
        guard let job = jobs[key], job.id == jobID else { return }
        jobs[key] = nil
        running[job.lane, default: 1] -= 1
        switch outcome {
        case .thumbnail(let image):
            cache.insert(image, for: key)
            scheduleRetirementPurge()
            stats.completed += 1
        case .unavailable(let reason):
            switch reason {
            case .noThumbnail, .cloudOnly:
                negativeResults.insert(reason, for: key, cost: 1)
            case .failed(let error):
                Log.preview.debug("Thumbnail failed for \(job.request.url.path, privacy: .private): \(error.kind.classID, privacy: .public)")
            default:
                break
            }
            stats.unavailable += 1
        }
        for (waiterID, continuation) in job.waiters {
            jobKeysByWaiter[waiterID] = nil
            continuation.resume(returning: outcome)
        }
        pump()
    }

    private func scheduleRetirementPurge() {
        guard retirementTask == nil, cache.hasRetiredSizes else { return }
        let delay = configuration.sizeRetirementDelay
        retirementTask = Task {
            try? await Task.sleep(for: delay)
            self.cache.purgeRetiredSizes()
            self.retirementTask = nil
            self.scheduleRetirementPurge()
        }
    }
}
