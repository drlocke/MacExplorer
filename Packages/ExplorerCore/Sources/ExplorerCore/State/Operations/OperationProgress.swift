import Foundation

/// A progress snapshot of one file operation job (OPS-041, OPS-042, A11Y-G012). Jobs publish at
/// most 10 snapshots per second (§4.4); `OperationProgress.Meter` produces them.
public struct OperationProgress: Hashable, Codable, Sendable, Identifiable {
    /// The state of a job.
    public enum Phase: Hashable, Codable, Sendable {
        /// Enumerating the sources ("Discovering items…").
        case discovering
        /// Copying, moving or deleting.
        case running
        /// Paused by the user.
        case paused
        /// Waiting for admission to the destination volume ("Waiting…", OPS-047).
        case waitingForAdmission
        /// A network source or destination was lost ("Waiting for network…", OPS-048).
        case waitingForNetwork
        /// A removable volume disappeared ("Waiting for “KINGSTON”…", DEVICES-G10).
        case waitingForVolume(name: String)
        /// A conflict or error sheet waits for the user.
        case waitingForDecision
        /// Completed.
        case finished
        /// Cancelled by the user.
        case cancelled
        /// Stopped by an error.
        case failed

        /// Whether the job is over.
        public var isTerminal: Bool {
            switch self {
            case .finished, .cancelled, .failed: true
            default: false
            }
        }
    }

    /// One point of the speed graph: percent complete (the x-axis) and throughput (OPS-042).
    public struct SpeedSample: Hashable, Codable, Sendable {
        /// Percent complete, 0…100.
        public var percentComplete: Double
        /// Smoothed throughput in bytes per second.
        public var bytesPerSecond: Double

        /// A sample.
        public init(percentComplete: Double, bytesPerSecond: Double) {
            self.percentComplete = percentComplete
            self.bytesPerSecond = bytesPerSecond
        }
    }

    /// The job identity.
    public var id: UUID
    /// The job kind.
    public var kind: FileOperationKind
    /// The job state.
    public var phase: Phase
    /// Display names for the header ("from “A” to “B”").
    public var sourceName: String?
    /// The destination's display name.
    public var destinationName: String?
    /// Totals; `nil` while discovering.
    public var totalItems: Int?
    /// The byte total (`nil` while discovering).
    public var totalBytes: Int64?
    /// Items done.
    public var completedItems: Int
    /// Bytes done.
    public var completedBytes: Int64
    /// The item in flight ("Name: %@").
    public var currentItemName: String?
    /// When the job started.
    public var startedAt: Date
    /// When the snapshot was taken.
    public var updatedAt: Date
    /// The smoothed throughput, when known.
    public var bytesPerSecond: Double?
    /// The speed graph samples (percent → speed).
    public var speedSamples: [SpeedSample]

    /// A snapshot; a new operation starts in the discovering phase.
    public init(
        id: UUID = UUID(),
        kind: FileOperationKind,
        phase: Phase = .discovering,
        sourceName: String? = nil,
        destinationName: String? = nil,
        totalItems: Int? = nil,
        totalBytes: Int64? = nil,
        completedItems: Int = 0,
        completedBytes: Int64 = 0,
        currentItemName: String? = nil,
        startedAt: Date,
        updatedAt: Date? = nil,
        bytesPerSecond: Double? = nil,
        speedSamples: [SpeedSample] = []
    ) {
        self.id = id
        self.kind = kind
        self.phase = phase
        self.sourceName = sourceName
        self.destinationName = destinationName
        self.totalItems = totalItems
        self.totalBytes = totalBytes
        self.completedItems = completedItems
        self.completedBytes = completedBytes
        self.currentItemName = currentItemName
        self.startedAt = startedAt
        self.updatedAt = updatedAt ?? startedAt
        self.bytesPerSecond = bytesPerSecond
        self.speedSamples = speedSamples
    }

    // MARK: Derived values

    /// The fraction 0…1: by bytes when the byte total is known and non-zero, else by items.
    public var fractionCompleted: Double? {
        if let totalBytes, totalBytes > 0 { return min(max(Double(completedBytes) / Double(totalBytes), 0), 1) }
        if let totalItems, totalItems > 0 { return min(max(Double(completedItems) / Double(totalItems), 0), 1) }
        if totalItems == 0 || totalBytes == 0 { return phase.isTerminal ? 1 : 0 }
        return nil
    }

    /// Whole percent (0…100), rounded down so 100 % means done.
    public var percentComplete: Int? {
        fractionCompleted.map { phase == .finished ? 100 : min(Int(($0 * 100).rounded(.down)), 100) }
    }

    /// Items not processed yet.
    public var remainingItems: Int? { totalItems.map { max($0 - completedItems, 0) } }

    /// Bytes not processed yet.
    public var remainingBytes: Int64? { totalBytes.map { max($0 - completedBytes, 0) } }

    /// The time the estimate needs before it is shown ("Calculating…" for the first 2 s).
    public static let estimateWarmUp: TimeInterval = 2

    /// The estimated time remaining: remaining bytes ÷ smoothed rate. `nil` ("Calculating…")
    /// while discovering, during the first 2 s and without a rate.
    public var estimatedTimeRemaining: TimeInterval? {
        guard phase == .running, updatedAt.timeIntervalSince(startedAt) >= Self.estimateWarmUp,
              let remainingBytes, let bytesPerSecond, bytesPerSecond > 0 else { return nil }
        return Double(remainingBytes) / bytesPerSecond
    }

    // MARK: Texts (OPS-041, OPS-042)

    /// The row header ("Copying 3 items from “A” to “B”").
    public var headline: String {
        kind.headline(itemCount: totalItems ?? completedItems, sourceName: sourceName, destinationName: destinationName)
    }

    /// The status line: "Discovering items…", "45% complete", "Paused – 45% complete",
    /// "Waiting…", "Waiting for network…", "Waiting for “KINGSTON”…".
    /// - Parameter formatPercent: formats a fraction 0…1 with the locale (German „45 %“).
    public func statusText(formatPercent: (Double) -> String = OperationProgress.defaultPercentFormat) -> String {
        switch phase {
        case .discovering: return loc("operation.status.discovering")
        case .waitingForAdmission: return loc("operation.status.waiting")
        case .waitingForNetwork: return loc("operation.status.waitingForNetwork")
        case .waitingForVolume(let name): return loc("operation.status.waitingForVolume \(name)")
        case .paused:
            return loc("operation.status.paused \(formatPercent(fractionCompleted ?? 0))")
        case .running, .waitingForDecision, .finished, .cancelled, .failed:
            guard let fraction = fractionCompleted else { return loc("operation.status.calculating") }
            return loc("operation.status.complete \(formatPercent(fraction))")
        }
    }

    /// "Time remaining: About 2 minutes" or "Time remaining: Calculating…".
    public var timeRemainingText: String {
        let phrase = estimatedTimeRemaining.map(Self.remainingTimePhrase) ?? loc("operation.status.calculating")
        return loc("operation.detail.timeRemaining \(phrase)")
    }

    /// "Items remaining: 42 (3.20 GB)"; the size formatter follows `view.sizeUnits` (D-02).
    public func itemsRemainingText(formatSize: (Int64) -> String) -> String? {
        guard let remainingItems else { return nil }
        return loc("operation.detail.itemsRemaining \(remainingItems) \(formatSize(remainingBytes ?? 0))")
    }

    /// "Speed: 12.3 MB/s".
    public func speedText(formatSize: (Int64) -> String) -> String? {
        guard let bytesPerSecond, bytesPerSecond.isFinite, bytesPerSecond >= 0 else { return nil }
        return loc("operation.detail.speed \(formatSize(Int64(bytesPerSecond.rounded())))")
    }

    /// "Name: report.pdf".
    public var currentItemText: String? {
        currentItemName.map { loc("operation.detail.name \($0)") }
    }

    /// The default percent formatter (the current locale's percent style).
    public static let defaultPercentFormat: @Sendable (Double) -> String = { fraction in
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    /// The window subtitle: "45% complete" for one job, "2 operations – 37% complete" for several
    /// (OPS-041); the overall fraction is weighted by bytes where known.
    public static func windowSubtitle(for jobs: [OperationProgress], formatPercent: (Double) -> String = defaultPercentFormat) -> String? {
        let active = jobs.filter { !$0.phase.isTerminal }
        guard !active.isEmpty else { return nil }
        let fraction = overallFraction(of: active)
        let percent = formatPercent(fraction)
        if active.count == 1 { return loc("operation.status.complete \(percent)") }
        return loc("operation.window.subtitle \(active.count) \(percent)")
    }

    /// The overall progress of several jobs (Dock tile, window subtitle).
    public static func overallFraction(of jobs: [OperationProgress]) -> Double {
        let totalBytes = jobs.compactMap(\.totalBytes).reduce(0, +)
        if totalBytes > 0, jobs.allSatisfy({ $0.totalBytes != nil }) {
            let done = jobs.reduce(Int64(0)) { $0 + min($1.completedBytes, $1.totalBytes ?? 0) }
            return min(max(Double(done) / Double(totalBytes), 0), 1)
        }
        let fractions = jobs.map { $0.fractionCompleted ?? 0 }
        return fractions.isEmpty ? 0 : fractions.reduce(0, +) / Double(fractions.count)
    }

    // MARK: Remaining time phrase (Windows rounding)

    /// "About 5 seconds", "About 2 minutes", "About 1 hour and 5 minutes" (OPS-042): up to
    /// 55 s rounded up to a multiple of 5 s (at least 5 s); below an hour rounded to whole
    /// minutes (at least 1); above as hours and minutes ("and 0 minutes" is dropped).
    public static func remainingTimePhrase(_ seconds: TimeInterval) -> String {
        let seconds = seconds.isFinite ? max(seconds, 0) : 0
        if seconds <= 55 {
            let rounded = max(Int((seconds / 5).rounded(.up)) * 5, 5)
            return loc("operation.timeRemaining.about \(durationPart(seconds: rounded))")
        }
        var totalMinutes = Int((seconds / 60).rounded())
        if totalMinutes < 1 { totalMinutes = 1 }
        if totalMinutes < 60 {
            return loc("operation.timeRemaining.about \(durationPart(minutes: totalMinutes))")
        }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if minutes == 0 {
            return loc("operation.timeRemaining.about \(durationPart(hours: hours))")
        }
        let combined = loc("operation.duration.hoursAndMinutes \(durationPart(hours: hours)) \(durationPart(minutes: minutes))")
        return loc("operation.timeRemaining.about \(combined)")
    }

    private static func durationPart(seconds: Int) -> String { loc("operation.duration.seconds \(seconds)") }
    private static func durationPart(minutes: Int) -> String { loc("operation.duration.minutes \(minutes)") }
    private static func durationPart(hours: Int) -> String { loc("operation.duration.hours \(hours)") }
}

// MARK: - Meter

extension OperationProgress {
    /// Turns the engine's raw counters into throttled snapshots: throughput sampled every 250 ms
    /// from byte deltas and smoothed with an exponential moving average; at most one published
    /// snapshot per 100 ms (OPS-042, §4.4). Time is injected, so the meter is deterministic.
    public struct Meter: Hashable, Sendable {
        /// The sampling interval of the throughput.
        public static let sampleInterval: TimeInterval = 0.25
        /// The minimum interval between published snapshots (10 per second).
        public static let publishInterval: TimeInterval = 0.1
        /// The EMA weight of the newest sample.
        public static let smoothing: Double = 0.3
        /// The most samples kept for the graph.
        public static let maximumSamples = 400

        /// The latest state (also between published snapshots).
        public private(set) var progress: OperationProgress
        private var lastSampleDate: Date
        private var lastSampleBytes: Int64
        private var lastPublishDate: Date?

        /// A meter starting from `progress`.
        public init(progress: OperationProgress) {
            self.progress = progress
            lastSampleDate = progress.startedAt
            lastSampleBytes = progress.completedBytes
            lastPublishDate = nil
        }

        /// Discovery found the totals.
        public mutating func setTotals(items: Int, bytes: Int64, at date: Date) {
            progress.totalItems = max(items, 0)
            progress.totalBytes = max(bytes, 0)
            if progress.phase == .discovering { progress.phase = .running }
            restartSampling(at: date)
            progress.updatedAt = date
        }

        /// Records the counters. Returns a snapshot when one is due (≤ 10 per second).
        @discardableResult
        public mutating func update(completedItems: Int, completedBytes: Int64, currentItemName: String?, at date: Date) -> OperationProgress? {
            progress.completedItems = max(completedItems, 0)
            progress.completedBytes = max(completedBytes, 0)
            progress.currentItemName = currentItemName
            progress.updatedAt = date
            let elapsed = date.timeIntervalSince(lastSampleDate)
            if elapsed >= Self.sampleInterval, progress.phase == .running {
                let rate = Double(max(completedBytes - lastSampleBytes, 0)) / elapsed
                let smoothed = progress.bytesPerSecond.map { $0 + Self.smoothing * (rate - $0) } ?? rate
                progress.bytesPerSecond = smoothed
                if let fraction = progress.fractionCompleted {
                    progress.speedSamples.append(SpeedSample(percentComplete: fraction * 100, bytesPerSecond: smoothed))
                    if progress.speedSamples.count > Self.maximumSamples {
                        progress.speedSamples.removeFirst(progress.speedSamples.count - Self.maximumSamples)
                    }
                }
                lastSampleDate = date
                lastSampleBytes = completedBytes
            }
            return publishIfDue(at: date)
        }

        /// Changes the phase (pause, resume, waiting, finished …); always publishes.
        public mutating func setPhase(_ phase: Phase, at date: Date) -> OperationProgress {
            let resumes = progress.phase != .running && phase == .running
            progress.phase = phase
            progress.updatedAt = date
            if resumes { restartSampling(at: date) }
            lastPublishDate = date
            return progress
        }

        private mutating func restartSampling(at date: Date) {
            lastSampleDate = date
            lastSampleBytes = progress.completedBytes
        }

        private mutating func publishIfDue(at date: Date) -> OperationProgress? {
            if let last = lastPublishDate, date.timeIntervalSince(last) < Self.publishInterval { return nil }
            lastPublishDate = date
            return progress
        }
    }
}
