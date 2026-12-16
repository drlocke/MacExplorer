import ExplorerCore
import Foundation
import Synchronization
@testable import ExplorerSearch

// MARK: - Spotlight

/// A scripted Spotlight runner: returns fixed results (optionally filtered by a predicate
/// closure) and records every request.
final class FakeSpotlightRunner: SpotlightQuerying, Sendable {
    struct Script: Sendable {
        var results: [SpotlightResult] = []
        var valueLists: [String: [SpotlightValueCount]] = [:]
        /// Changes delivered after gathering (live requests only).
        var changes: [SpotlightEvent] = []
        var error: ExplorerError?
    }

    private let state: Mutex<(script: @Sendable (SpotlightQueryRequest) -> Script, requests: [SpotlightQueryRequest])>

    init(_ script: @escaping @Sendable (SpotlightQueryRequest) -> Script) {
        state = Mutex((script, []))
    }

    convenience init(results: [SpotlightResult] = [], valueLists: [String: [SpotlightValueCount]] = [:], changes: [SpotlightEvent] = []) {
        self.init { _ in Script(results: results, valueLists: valueLists, changes: changes) }
    }

    var requests: [SpotlightQueryRequest] { state.withLock { $0.requests } }

    func run(_ request: SpotlightQueryRequest, control: SpotlightQueryControl?) -> AsyncThrowingStream<SpotlightEvent, any Error> {
        let script = state.withLock { state -> Script in
            state.requests.append(request)
            return state.script(request)
        }
        return AsyncThrowingStream { continuation in
            if let error = script.error {
                continuation.finish(throwing: error)
                return
            }
            let results = request.limit.map { Array(script.results.prefix($0)) } ?? script.results
            if !results.isEmpty { continuation.yield(.results(results)) }
            continuation.yield(.finishedGathering(valueLists: script.valueLists))
            if request.isLive {
                for change in script.changes { continuation.yield(change) }
                // Live queries stay open until the consumer cancels.
                continuation.onTermination = { _ in }
                return
            }
            continuation.finish()
        }
    }
}

// MARK: - Processes

/// A process runner with scripted outputs per tool invocation.
final class FakeProcessRunner: ProcessRunning, Sendable {
    private let state: Mutex<(handler: @Sendable (ProcessRequest) -> ProcessResult, requests: [ProcessRequest])>

    init(_ handler: @escaping @Sendable (ProcessRequest) -> ProcessResult) {
        state = Mutex((handler, []))
    }

    var requests: [ProcessRequest] { state.withLock { $0.requests } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        let handler = state.withLock { state -> @Sendable (ProcessRequest) -> ProcessResult in
            state.requests.append(request)
            return state.handler
        }
        return handler(request)
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        let result = state.withLock { state -> ProcessResult in
            state.requests.append(request)
            return state.handler(request)
        }
        return AsyncThrowingStream { continuation in
            continuation.yield(.standardOutput(result.standardOutput))
            continuation.yield(.exited(status: result.exitStatus, terminatedBySignal: false))
            continuation.finish()
        }
    }
}

// MARK: - Directory enumeration

/// An in-memory directory tree for crawler tests: latency injection, error injection and
/// concurrency instrumentation.
final class FakeDirectoryEnumerator: DirectoryEnumerating, Sendable {
    private let tree: [String: [FileItem]]
    private let errors: [String: ExplorerError]
    private let latency: Duration
    final class Counters: Sendable {
        let state = Mutex((current: 0, maximum: 0, calls: 0, paths: [String]()))
    }

    private let counters = Counters()

    init(tree: [String: [FileItem]], errors: [String: ExplorerError] = [:], latency: Duration = .zero) {
        self.tree = tree
        self.errors = errors
        self.latency = latency
    }

    var maximumConcurrency: Int { counters.state.withLock { $0.maximum } }
    var callCount: Int { counters.state.withLock { $0.calls } }
    var listedPaths: [String] { counters.state.withLock { $0.paths } }

    func enumerate(_ directory: URL, options: DirectoryEnumerationOptions) -> AsyncThrowingStream<[FileItem], any Error> {
        let path = SearchPaths.path(of: directory)
        let items = tree[path] ?? []
        let error = errors[path]
        let latency = latency
        let counters = counters
        return AsyncThrowingStream { continuation in
            let task = Task {
                counters.state.withLock { state in
                    state.current += 1
                    state.calls += 1
                    state.maximum = max(state.maximum, state.current)
                    state.paths.append(path)
                }
                defer { counters.state.withLock { $0.current -= 1 } }
                if latency > .zero { try? await Task.sleep(for: latency) }
                if Task.isCancelled {
                    continuation.finish()
                    return
                }
                if let error {
                    continuation.finish(throwing: error)
                    return
                }
                let visible = options.includesHiddenItems ? items : items.filter { !$0.isHidden }
                if !visible.isEmpty { continuation.yield(visible) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// A folder item at `path`.
    static func folder(_ path: String, flags: ItemFlags = []) -> FileItem {
        FileItem(url: URL(fileURLWithPath: path, isDirectory: true), kind: .folder, flags: flags)
    }

    /// A file item at `path`.
    static func file(_ path: String, size: Int64 = 10, modified: Date? = nil) -> FileItem {
        let url = URL(fileURLWithPath: path)
        return FileItem(url: url, kind: .file, contentType: .init(filenameExtension: url.pathExtension), size: size, dateModified: modified)
    }
}

// MARK: - Archives

/// An archive listing with fixed contents.
struct FakeArchiveListing: ArchiveListing {
    var contentsByPath: [String: ArchiveContents]
    var error: ExplorerError?

    func contents(of archive: URL, password: ArchivePassword?) async throws -> ArchiveContents {
        if let error { throw error }
        guard let contents = contentsByPath[archive.standardizedFileURL.path(percentEncoded: false)] else {
            throw ExplorerError(.archiveError(.corrupt), url: archive)
        }
        return contents
    }

    func entryData(_ entryPath: String, in archive: URL, password: ArchivePassword?, maximumSize: Int64?) -> AsyncThrowingStream<Data, any Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

// MARK: - Metadata

/// A Spotlight attribute reader with fixed values that counts its reads.
final class FakeSpotlightAttributeReader: SpotlightAttributeReading, Sendable {
    private let values: [String: [String: SpotlightValue]]
    private let reads = Mutex(0)

    init(_ values: [String: [String: SpotlightValue]]) {
        self.values = values
    }

    var readCount: Int { reads.withLock { $0 } }

    func attributes(_ names: [String], of url: URL) -> [String: SpotlightValue] {
        reads.withLock { $0 += 1 }
        let all = values[url.standardizedFileURL.path(percentEncoded: false)] ?? [:]
        return all.filter { names.contains($0.key) }
    }
}

/// A Spotlight attribute reader that records the dataless policy of the thread it is called on
/// (DEV-067).
final class PolicyRecordingAttributeReader: SpotlightAttributeReading, Sendable {
    private let recorded = Mutex<[DatalessIOPolicy]>([])

    var policies: [DatalessIOPolicy] { recorded.withLock { $0 } }

    func attributes(_ names: [String], of url: URL) -> [String: SpotlightValue] {
        recorded.withLock { $0.append(DatalessIOPolicy.currentThread) }
        return [:]
    }
}

/// A power state provider whose state tests change.
final class FakePowerStateProvider: PowerStateProviding, Sendable {
    private let state: Mutex<PowerState>

    init(_ state: PowerState = PowerState()) {
        self.state = Mutex(state)
    }

    func set(_ newState: PowerState) { state.withLock { $0 = newState } }

    func currentState() -> PowerState { state.withLock { $0 } }
}

// MARK: - Helpers

enum TestSupport {
    /// A fixed Wednesday noon in UTC (2026-06-17 12:00).
    static let now = Date(timeIntervalSince1970: 1_781_697_600)

    static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.firstWeekday = 2
        return calendar
    }

    /// An English parser with a fixed clock.
    static func parse(_ text: String, language: AQSKeywordTable.Language = .english) -> SearchQuery {
        AQSParser(language: language, locale: Locale(identifier: language == .german ? "de_DE" : "en_US"), calendar: utcCalendar, now: now).parse(text)
    }

    /// Settings with the defaults of Appendix B.
    static var settings: SearchSettings { SearchSettings() }

    /// A job for backend tests.
    static func job(
        _ query: String, scope: Location = .folder(URL(fileURLWithPath: "/tmp")), settings: SearchSettings = SearchSettings(),
        options: SearchOptions = SearchOptions(includesSystemFiles: true), plan: SearchPlan = SearchPlan(), home: URL = URL(fileURLWithPath: "/Users/alex", isDirectory: true),
        metadata: MetadataProvider = MetadataProvider(spotlight: FakeSpotlightAttributeReader([:])), archives: ArchiveSearchProvider? = nil, isLive: Bool = false
    ) -> SearchJob {
        SearchJob(
            request: SearchRequest(query: query, scope: scope, options: options), query: parse(query), settings: settings, plan: plan, homeDirectory: home,
            metadata: metadata, contentMatcher: ContentMatcher(settings: settings), phraseVerifier: ContentMatcher(settings: settings, phraseVerificationLimit: 500),
            archives: archives, isLive: isLive
        )
    }

    /// Collects every event of a backend run.
    static func collect(_ stream: AsyncThrowingStream<BackendEvent, any Error>) async throws -> [BackendEvent] {
        var events: [BackendEvent] = []
        for try await event in stream {
            events.append(event)
            if case .gathered = event { break }
        }
        return events
    }

    static func hits(in events: [BackendEvent]) -> [SearchHit] {
        events.flatMap { event -> [SearchHit] in
            if case .hits(let hits) = event { return hits }
            return []
        }
    }

    static func names(_ hits: [SearchHit]) -> [String] {
        hits.map(\.item.name).sorted()
    }

    /// Collects the events of a search until it finishes.
    static func run(_ stream: AsyncThrowingStream<SearchEvent, any Error>) async throws -> (hits: [SearchHit], summary: SearchSummary?, events: [SearchEvent]) {
        var hits: [ItemID: SearchHit] = [:]
        var order: [ItemID] = []
        var summary: SearchSummary?
        var events: [SearchEvent] = []
        for try await event in stream {
            events.append(event)
            switch event {
            case .added(let added):
                for hit in added {
                    if hits[hit.id] == nil { order.append(hit.id) }
                    hits[hit.id] = hit
                }
            case .updated(let updated):
                for hit in updated { hits[hit.id] = hit }
            case .removed(let ids):
                for id in ids { hits.removeValue(forKey: id) }
                order.removeAll { ids.contains($0) }
            case .finished(let finished):
                summary = finished
            case .planned, .progress:
                break
            }
            if summary != nil { break }
        }
        return (order.compactMap { hits[$0] }, summary, events)
    }

    /// A volume table with an indexed boot volume.
    static func bootVolume(indexed: Bool = true) -> SearchVolume {
        SearchVolume(info: VolumeInfo(mountPoint: URL(fileURLWithPath: "/", isDirectory: true), name: "Macintosh HD", fileSystemType: "apfs"), indexStatus: indexed ? .enabled : .disabled)
    }

    static func volume(_ path: String, name: String, status: IndexStatus, isLocal: Bool = true, volumeClass: VolumeClass = .localFast, isInternal: Bool = false) -> SearchVolume {
        SearchVolume(
            info: VolumeInfo(
                mountPoint: URL(fileURLWithPath: path, isDirectory: true), name: name, fileSystemType: isLocal ? "apfs" : "smbfs", isLocal: isLocal,
                isRemovable: !isInternal && isLocal, isEjectable: !isInternal, isInternal: isInternal, volumeClass: volumeClass
            ),
            indexStatus: status
        )
    }
}

/// Writes Finder tags and labels directly as extended attributes (synchronous, no caches).
enum TagFixtures {
    /// Sets `com.apple.metadata:_kMDItemUserTags` ("Name" or "Name\n<colour>" strings).
    static func setTags(_ tags: [String], on url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: tags, format: .binary, options: 0)
        try setAttribute("com.apple.metadata:_kMDItemUserTags", data, on: url)
    }

    /// Sets the Finder label of a label-only file (FinderInfo byte 9, bits 1–3).
    static func setLabel(_ label: Int, on url: URL) throws {
        var info = [UInt8](repeating: 0, count: 32)
        info[9] = UInt8((label & 0x7) << 1)
        try setAttribute("com.apple.FinderInfo", Data(info), on: url)
    }

    static func setAttribute(_ name: String, _ data: Data, on url: URL) throws {
        let result = url.withUnsafeFileSystemRepresentation { path in
            data.withUnsafeBytes { buffer in setxattr(path, name, buffer.baseAddress, data.count, 0, 0) }
        }
        if result != 0 { throw ExplorerError.posix(errno, url: url) }
    }
}
