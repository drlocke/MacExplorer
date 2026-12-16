import ExplorerCore
import Foundation

/// Waits for a volume to (re)appear (OPS-048 network shares, OPS-G032 removed devices,
/// DEVICES-G10). Production polls the mounted volumes; tests inject a fake that "reconnects"
/// on demand.
public protocol VolumeMonitoring: Sendable {
    /// Waits until a volume with `uuid` is mounted. Returns its root URL, or `nil` when
    /// `timeout` passed first. Throws `CancellationError` when the task is cancelled.
    func waitForVolume(uuid: String, timeout: Duration?) async throws -> URL?
}

/// Polls `mountedVolumeURLs` once per second on a private queue.
public struct PollingVolumeMonitor: VolumeMonitoring {
    /// The polling interval.
    public var interval: Duration
    private let queue = JobQueue(label: "volume-monitor")

    public init(interval: Duration = .seconds(1)) {
        self.interval = interval
    }

    public func waitForVolume(uuid: String, timeout: Duration?) async throws -> URL? {
        let start = ContinuousClock.now
        while true {
            try Task.checkCancellation()
            let found = await queue.run { Self.mountedVolume(uuid: uuid) }
            if let found { return found }
            if let timeout, ContinuousClock.now - start >= timeout { return nil }
            try await Task.sleep(for: interval)
        }
    }

    static func mountedVolume(uuid: String) -> URL? {
        let keys: [URLResourceKey] = [.volumeUUIDStringKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: []) ?? []
        return volumes.first { (try? $0.resourceValues(forKeys: Set(keys)))?.volumeUUIDString == uuid }
    }
}
