import ExplorerCore
import Foundation
import Synchronization

/// A ``FileSystemAccess`` for tests that adds a round-trip time per call and counts every call
/// per class, volume, item and thread (VIEWS-G275, VIEWS-G265).
///
/// Volumes are simulated by path prefix: a volume can be slow (round-trip time per call or per
/// call class), sleeping (the first call waits, "Waking disk…"), unreachable (every call waits
/// and then fails with ``ExplorerError/Kind/network(_:)`` `unreachable`) or dataless (content
/// reads of listed items fail and are counted, VIEWS-G274). Enumerations cost one round trip
/// per delivered batch, which is what a network file system does per `getattrlistbulk` batch.
///
/// Time comes from an injectable ``SleepingClock``, so idle phases of many minutes run as
/// accelerated test time (VIEWS-G265).
public final class LatencyInjectingFileSystem: FileSystemAccess, Sendable {
    /// The classes of calls.
    public enum CallClass: String, Sendable, Hashable, CaseIterable, Codable {
        /// One directory batch.
        case directory
        /// One item's attributes.
        case stat
        /// Extended attributes (T2).
        case extendedAttribute
        /// Content reads (T3).
        case readBytes
        case volumeInfo
        case capacity
        case watch
        case resolveAlias
        case readLink
    }

    /// How a simulated volume behaves.
    public struct VolumeBehavior: Sendable, Hashable {
        /// The name in reports ("sleepingHDD", "unreachableNAS").
        public var name: String
        /// The round-trip time of every call.
        public var roundTripTime: Duration
        /// Per-class round-trip times that override ``roundTripTime``.
        public var roundTripTimes: [CallClass: Duration]
        /// A sleeping disk: the first call waits this long (spin-up).
        public var firstCallDelay: Duration?
        /// The server does not answer: calls wait ``unreachableTimeout`` and fail.
        public var isUnreachable: Bool
        public var unreachableTimeout: Duration
        /// Items are dataless cloud placeholders: content reads fail with `notDownloaded`.
        public var isDataless: Bool

        public init(name: String, roundTripTime: Duration = .zero, roundTripTimes: [CallClass: Duration] = [:], firstCallDelay: Duration? = nil,
                    isUnreachable: Bool = false, unreachableTimeout: Duration = .seconds(30), isDataless: Bool = false) {
            self.name = name
            self.roundTripTime = roundTripTime
            self.roundTripTimes = roundTripTimes
            self.firstCallDelay = firstCallDelay
            self.isUnreachable = isUnreachable
            self.unreachableTimeout = unreachableTimeout
            self.isDataless = isDataless
        }

        /// The local startup disk (no added latency).
        public static let local = VolumeBehavior(name: "local")
    }

    /// One recorded call.
    public struct CallRecord: Sendable, Hashable {
        public var callClass: CallClass
        public var path: String
        /// The simulated volume's name.
        public var volume: String
        /// Whether the call started on the main thread.
        public var onMainThread: Bool
        public var time: ContinuousClock.Instant
    }

    private struct Volume: Sendable {
        var root: String
        var behavior: VolumeBehavior
    }

    private struct State {
        var records: [CallRecord] = []
        var awakeVolumes = Set<String>()
    }

    private let base: any FileSystemAccess
    private let volumes: [Volume]
    private let defaultBehavior: VolumeBehavior
    private let clock: any SleepingClock
    private let state = Mutex(State())

    /// Wraps `base`; `volumes` maps path prefixes (volume roots) to behaviours.
    public init(base: any FileSystemAccess = FileSystemService(), volumes: [String: VolumeBehavior] = [:],
                defaultBehavior: VolumeBehavior = .local, clock: any SleepingClock = ContinuousSleepingClock()) {
        self.base = base
        self.volumes = volumes.map { Volume(root: Location.normalizedPath($0.key), behavior: $0.value) }
            .sorted { $0.root.count > $1.root.count }
        self.defaultBehavior = defaultBehavior
        self.clock = clock
    }

    // MARK: Accounting

    /// Every recorded call in order.
    public var records: [CallRecord] { state.withLock { $0.records } }

    /// The number of calls, filtered by class, volume name and start time.
    public func count(_ callClass: CallClass? = nil, volume: String? = nil, since: ContinuousClock.Instant? = nil) -> Int {
        state.withLock { state in
            state.records.filter { record in
                (callClass == nil || record.callClass == callClass) && (volume == nil || record.volume == volume)
                    && since.map { record.time >= $0 } ?? true
            }.count
        }
    }

    /// The calls per item path (T2/T3 budgets of VIEWS-G275).
    public func callsPerItem(_ callClass: CallClass) -> [String: Int] {
        state.withLock { state in
            Dictionary(grouping: state.records.filter { $0.callClass == callClass }, by: \.path).mapValues(\.count)
        }
    }

    /// The audit report since `since` (VIEWS-G265): counts per volume, call class and thread.
    public func report(since: ContinuousClock.Instant? = nil) -> IOAuditReport {
        let records = state.withLock { $0.records }.filter { record in since.map { record.time >= $0 } ?? true }
        var counts: [IOAuditReport.Key: Int] = [:]
        for record in records {
            counts[IOAuditReport.Key(volume: record.volume, callClass: record.callClass, onMainThread: record.onMainThread), default: 0] += 1
        }
        return IOAuditReport(counts: counts)
    }

    /// Forgets every recorded call.
    public func resetRecords() {
        state.withLock { $0.records.removeAll() }
    }

    /// Lets a sleeping volume sleep again (the next call waits ``VolumeBehavior/firstCallDelay``).
    public func sendToSleep(_ volumeName: String) {
        _ = state.withLock { $0.awakeVolumes.remove(volumeName) }
    }

    private func volume(for path: String) -> Volume {
        let path = Location.normalizedPath(path)
        return volumes.first { Location.path(path, isInside: $0.root) } ?? Volume(root: "/", behavior: defaultBehavior)
    }

    /// Records a call and waits its simulated latency; throws for unreachable volumes.
    private func enter(_ callClass: CallClass, path: String) async throws -> Volume {
        let volume = volume(for: path)
        let behavior = volume.behavior
        let record = CallRecord(callClass: callClass, path: Location.normalizedPath(path), volume: behavior.name,
                                onMainThread: pthread_main_np() != 0, time: ContinuousClock.now)
        let wake = state.withLock { state -> Bool in
            state.records.append(record)
            return behavior.firstCallDelay != nil && state.awakeVolumes.insert(behavior.name).inserted
        }
        if behavior.isUnreachable {
            try await clock.sleep(for: behavior.unreachableTimeout)
            throw ExplorerError.network(.unreachable, server: behavior.name, posixCode: ETIMEDOUT)
        }
        if wake, let delay = behavior.firstCallDelay { try await clock.sleep(for: delay) }
        let latency = behavior.roundTripTimes[callClass] ?? behavior.roundTripTime
        if latency > .zero { try await clock.sleep(for: latency) }
        return volume
    }

    // MARK: DirectoryEnumerating

    public func enumerate(_ directory: URL, options: DirectoryEnumerationOptions) -> AsyncThrowingStream<[FileItem], any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: [FileItem].self, throwing: (any Error).self)
        let path = POSIX.path(directory)
        let task = Task { [self] in
            do {
                _ = try await enter(.directory, path: path)
                var first = true
                for try await batch in base.enumerate(directory, options: options) {
                    if !first { _ = try await enter(.directory, path: path) }
                    first = false
                    continuation.yield(batch)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    // MARK: FileSystemAccess

    public func item(at url: URL) async throws -> FileItem {
        _ = try await enter(.stat, path: POSIX.path(url))
        return try await base.item(at: url)
    }

    public func extendedAttribute(_ name: String, of url: URL) async throws -> Data? {
        _ = try await enter(.extendedAttribute, path: POSIX.path(url))
        return try await base.extendedAttribute(name, of: url)
    }

    public func extendedAttributeNames(of url: URL) async throws -> [String] {
        _ = try await enter(.extendedAttribute, path: POSIX.path(url))
        return try await base.extendedAttributeNames(of: url)
    }

    public func readBytes(of url: URL, in range: Range<Int64>) async throws -> Data {
        let volume = try await enter(.readBytes, path: POSIX.path(url))
        if volume.behavior.isDataless {
            throw ExplorerError(.notDownloaded, url: url, itemName: FileNameCodec.display(url.lastPathComponent))
        }
        return try await base.readBytes(of: url, in: range)
    }

    public func volumeInfo(for url: URL) async throws -> VolumeInfo {
        _ = try await enter(.volumeInfo, path: POSIX.path(url))
        return try await base.volumeInfo(for: url)
    }

    public func capacity(of url: URL) async throws -> VolumeCapacity {
        _ = try await enter(.capacity, path: POSIX.path(url))
        return try await base.capacity(of: url)
    }

    public func watch(_ directory: URL) -> AsyncStream<DirectoryChangeSet> {
        let path = POSIX.path(directory)
        let volume = volume(for: path)
        state.withLock { state in
            state.records.append(CallRecord(callClass: .watch, path: Location.normalizedPath(path), volume: volume.behavior.name,
                                            onMainThread: pthread_main_np() != 0, time: ContinuousClock.now))
        }
        return base.watch(directory)
    }

    public func resolveAlias(at url: URL, allowsMounting: Bool) async throws -> URL {
        _ = try await enter(.resolveAlias, path: POSIX.path(url))
        return try await base.resolveAlias(at: url, allowsMounting: allowsMounting)
    }

    public func destinationOfSymbolicLink(at url: URL) async throws -> String {
        _ = try await enter(.readLink, path: POSIX.path(url))
        return try await base.destinationOfSymbolicLink(at: url)
    }
}

/// The call counts of an I/O audit (VIEWS-G265): per simulated volume, call class and thread.
public struct IOAuditReport: Sendable, Hashable, CustomStringConvertible {
    public struct Key: Sendable, Hashable, Comparable {
        public var volume: String
        public var callClass: LatencyInjectingFileSystem.CallClass
        public var onMainThread: Bool

        public static func < (lhs: Key, rhs: Key) -> Bool {
            (lhs.volume, lhs.callClass.rawValue, lhs.onMainThread ? 1 : 0) < (rhs.volume, rhs.callClass.rawValue, rhs.onMainThread ? 1 : 0)
        }
    }

    public var counts: [Key: Int]

    /// The calls that reached a volume.
    public func calls(toVolume volume: String) -> Int {
        counts.filter { $0.key.volume == volume }.values.reduce(0, +)
    }

    /// The calls made on the main thread.
    public var mainThreadCalls: Int { counts.filter(\.key.onMainThread).values.reduce(0, +) }

    public var isEmpty: Bool { counts.isEmpty }

    public var description: String {
        guard !counts.isEmpty else { return "No file-system calls" }
        return counts.keys.sorted().map { key in
            "\(key.volume) \(key.callClass.rawValue) \(key.onMainThread ? "main" : "background"): \(counts[key] ?? 0)"
        }.joined(separator: "\n")
    }
}
