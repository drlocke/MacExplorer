import ExplorerCore
import Foundation

/// An item that could not be uploaded (OPS-G025).
public struct CloudUploadFailure: Sendable, Hashable {
    /// The top-level item that failed to upload.
    public var url: URL
    /// The provider's error text.
    public var message: String
    /// The provider ran out of storage (the notification offers [Manage Storage…]).
    public var isQuotaExceeded: Bool

    public init(url: URL, message: String, isQuotaExceeded: Bool) {
        self.url = url
        self.message = message
        self.isQuotaExceeded = isQuotaExceeded
    }
}

/// An event of the upload monitor.
public enum CloudUploadEvent: Sendable, Hashable {
    /// Items of a job are still being uploaded.
    case pending(job: UUID, items: [URL])
    /// Items of a job failed to upload (the row turns orange).
    case failed(job: UUID, failures: [CloudUploadFailure])
    /// Monitoring of a job ended: everything uploaded, the 30-minute limit passed, or stopped.
    case finished(job: UUID, allUploaded: Bool)
}

/// Watches the top-level items of a copy or move into a cloud destination until they are
/// uploaded (OPS-G025): polls every 5 s, backing off to 60 s, and stops when everything is
/// uploaded, after 30 minutes or at quit. Folders are judged by their own state; children are
/// not polled. Values are read from fresh URLs (cached values cleared).
public actor CloudUploadMonitor {
    /// The first poll interval; it doubles after each poll.
    public static let initialInterval: Duration = .seconds(5)
    /// The longest poll interval.
    public static let maximumInterval: Duration = .seconds(60)
    /// How long a job is watched at most.
    public static let maximumDuration: Duration = .seconds(30 * 60)
    /// `NSUbiquitousFileNotUploadedDueToQuotaError`.
    public static let iCloudQuotaErrorCode = 4354
    /// `NSFileProviderError.insufficientQuota`.
    public static let fileProviderQuotaErrorCode = -1003

    private struct Watch {
        var items: [URL]
        var started: Duration
        var reportedFailures: Set<URL>
        var task: Task<Void, Never>?
    }

    private let access: any CloudResourceAccessing
    private let detector: CloudProviderDetector
    private let clock: any MonitoringClock
    private let hub = DeviceEventHub<CloudUploadEvent>()
    private var watches: [UUID: Watch] = [:]
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.uploads")

    public init(access: any CloudResourceAccessing = SystemCloudResourceReader(), detector: CloudProviderDetector,
                clock: any MonitoringClock = SystemMonitoringClock()) {
        self.access = access
        self.detector = detector
        self.clock = clock
    }

    /// Events from now on.
    public nonisolated func events() -> AsyncStream<CloudUploadEvent> { hub.subscribe() }

    /// The jobs being watched.
    public var watchedJobs: Set<UUID> { Set(watches.keys) }

    /// Starts watching the top-level items a job wrote into a cloud folder. Items outside cloud
    /// folders are ignored; nothing is watched when none is left.
    public func watch(_ items: [URL], job: UUID = UUID()) -> UUID {
        let cloudItems = items.filter(detector.isCloudItem)
        guard !cloudItems.isEmpty else { return job }
        watches[job]?.task?.cancel()
        watches[job] = Watch(items: cloudItems, started: clock.now, reportedFailures: [], task: nil)
        let clock = clock
        watches[job]?.task = Task { [weak self] in
            var interval = Self.initialInterval
            while !Task.isCancelled {
                do { try await clock.sleep(for: interval) } catch { return }
                guard let self, await self.poll(job) else { return }
                interval = min(interval * 2, Self.maximumInterval)
            }
        }
        return job
    }

    /// Stops watching a job.
    public func stop(_ job: UUID) {
        guard let watch = watches.removeValue(forKey: job) else { return }
        watch.task?.cancel()
        hub.publish(.finished(job: job, allUploaded: false))
    }

    /// Stops every watch (at quit).
    public func stopAll() {
        for job in watches.keys { stop(job) }
    }

    /// Polls a job once; returns whether watching continues.
    private func poll(_ job: UUID) async -> Bool {
        guard var watch = watches[job] else { return false }
        let access = access
        let detector = detector
        let items = watch.items
        let snapshots = await queue.perform {
            items.map { url in (url, try? access.snapshot(of: url, domainRoot: detector.root(for: url))) }
        }
        var pending: [URL] = []
        var failures: [CloudUploadFailure] = []
        for (url, snapshot) in snapshots {
            guard let snapshot else { continue }
            if snapshot.isExcludedFromSync { continue }
            if let message = snapshot.uploadingError {
                let code = snapshot.uploadingErrorCode ?? 0
                failures.append(CloudUploadFailure(url: url, message: message,
                                                   isQuotaExceeded: code == Self.iCloudQuotaErrorCode || code == Self.fileProviderQuotaErrorCode))
                continue
            }
            if !snapshot.isUploaded || snapshot.isUploading { pending.append(url) }
        }
        let newFailures = failures.filter { !watch.reportedFailures.contains($0.url) }
        if !newFailures.isEmpty {
            watch.reportedFailures.formUnion(newFailures.map(\.url))
            hub.publish(.failed(job: job, failures: newFailures))
        }
        watch.items = pending
        let timedOut = clock.now - watch.started >= Self.maximumDuration
        if pending.isEmpty || timedOut {
            watches.removeValue(forKey: job)
            hub.publish(.finished(job: job, allUploaded: pending.isEmpty && watch.reportedFailures.isEmpty))
            return false
        }
        watches[job] = watch
        hub.publish(.pending(job: job, items: pending))
        return true
    }

    // MARK: Texts

    /// "%lld items couldn't be uploaded" (the orange row).
    public static func failureSummary(count: Int) -> String { loc("cloud.upload.failed \(count)") }
    /// [Show].
    public static var showTitle: String { loc("cloud.upload.show") }
    /// [Manage Storage…].
    public static var manageStorageTitle: String { loc("cloud.upload.manageStorage") }

    /// The notification posted while MacExplorer is inactive.
    public static func failureNotification(job: UUID, failures: [CloudUploadFailure], providerName: String) -> DeviceNotification {
        var actions: [DeviceNotification.Action] = [DeviceNotification.Action(id: "show", title: showTitle)]
        if failures.contains(where: \.isQuotaExceeded) {
            actions.append(DeviceNotification.Action(id: "manageStorage", title: manageStorageTitle))
        }
        return DeviceNotification(id: "upload.\(job.uuidString)", title: failureSummary(count: failures.count),
                                  body: loc("cloud.upload.failed.body \(providerName)"), categoryIdentifier: "de.macexplorer.upload",
                                  actions: actions, userInfo: ["job": job.uuidString])
    }
}
