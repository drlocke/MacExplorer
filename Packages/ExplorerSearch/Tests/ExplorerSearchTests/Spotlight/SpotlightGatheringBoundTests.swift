import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerSearch

/// The bounded gathering phase of Spotlight queries: a query that reports nothing is treated as
/// gathered after the stall timeout, so no consumer waits without end (SRCH-020, SRCH-022).
@Suite(.timeLimit(.minutes(3)))
struct SpotlightGatheringBoundTests {
    /// A query whose events the test sends by hand.
    struct ScriptedQuery {
        let stream: AsyncThrowingStream<SpotlightEvent, any Error>
        let continuation: AsyncThrowingStream<SpotlightEvent, any Error>.Continuation
        let terminated = RecordedValues<Bool>()

        init() {
            let (stream, continuation) = AsyncThrowingStream.makeStream(of: SpotlightEvent.self, throwing: (any Error).self)
            self.stream = stream
            self.continuation = continuation
            let terminated = terminated
            continuation.onTermination = { _ in terminated.append(true) }
        }
    }

    static func request(isLive: Bool) -> SpotlightQueryRequest {
        SpotlightQueryRequest(predicate: .queryString("kMDItemFSName == \"x\""), scopes: [.folder(URL(fileURLWithPath: "/tmp"))], isLive: isLive)
    }

    static func result(_ name: String) -> SpotlightResult {
        SpotlightResult(url: URL(fileURLWithPath: "/Users/alex/" + name))
    }

    /// Collects the events of a stream until it ends.
    static func collect(_ stream: AsyncThrowingStream<SpotlightEvent, any Error>) async throws -> [String] {
        var events: [String] = []
        for try await event in stream { events.append(describe(event)) }
        return events
    }

    static func describe(_ event: SpotlightEvent) -> String {
        switch event {
        case .results(let results): "results:" + results.map(\.url.lastPathComponent).joined(separator: ",")
        case .finishedGathering: "gathered"
        case .changes: "changes"
        }
    }

    @Test func aQueryThatReportsNothingEndsAfterTheStallTimeout() async throws {
        let query = ScriptedQuery()
        let bounded = SpotlightGatheringBound.bounded(query.stream, request: Self.request(isLive: false), control: nil,
                                                      stallTimeout: .milliseconds(150))
        let start = ContinuousClock.now
        let events = try await Self.collect(bounded)
        #expect(events == ["gathered"])
        #expect(ContinuousClock.now - start < .seconds(10))
        // The underlying query is stopped.
        try await eventually { !query.terminated.values.isEmpty }
    }

    @Test func resultsGatheredBeforeTheStallAreKept() async throws {
        let query = ScriptedQuery()
        let bounded = SpotlightGatheringBound.bounded(query.stream, request: Self.request(isLive: false), control: nil,
                                                      stallTimeout: .milliseconds(150))
        query.continuation.yield(.results([Self.result("a.txt")]))
        let events = try await Self.collect(bounded)
        #expect(events == ["results:a.txt", "gathered"])
    }

    @Test(arguments: [false, true])
    func aStalledQueryThatShallFailEndsWithATimeout(isLive: Bool) async throws {
        // Folder searches crawl instead of waiting for a silent metadata server (SRCH-099).
        let query = ScriptedQuery()
        var request = Self.request(isLive: isLive)
        request.failsWhenStalled = true
        let bounded = SpotlightGatheringBound.bounded(query.stream, request: request, control: nil, stallTimeout: .milliseconds(150))
        let error = await #expect(throws: ExplorerError.self) { _ = try await Self.collect(bounded) }
        #expect(error?.kind == .timeout)
        try await eventually { !query.terminated.values.isEmpty }
    }

    @Test func steadyReportsAreNotCutOff() async throws {
        // Reports every 250 ms for longer than the 1.5 s bound: the gaps count, not the total.
        let query = ScriptedQuery()
        let bounded = SpotlightGatheringBound.bounded(query.stream, request: Self.request(isLive: false), control: nil,
                                                      stallTimeout: .milliseconds(1_500))
        let feeder = Task {
            for index in 0..<8 {
                try? await Task.sleep(for: .milliseconds(250))
                query.continuation.yield(.results([Self.result("\(index).txt")]))
            }
            query.continuation.yield(.finishedGathering(valueLists: ["kMDItemUserTags": []]))
            query.continuation.finish()
        }
        let events = try await Self.collect(bounded)
        await feeder.value
        #expect(events == (0..<8).map { "results:\($0).txt" } + ["gathered"])
    }

    @Test func aLiveQueryKeepsDeliveringAfterTheBoundAndReportsGatheringOnce() async throws {
        let query = ScriptedQuery()
        let bounded = SpotlightGatheringBound.bounded(query.stream, request: Self.request(isLive: true), control: nil,
                                                      stallTimeout: .milliseconds(150))
        let received = RecordedValues<String>()
        let consumer = Task {
            for try await event in bounded { received.append(Self.describe(event)) }
        }
        try await eventually { received.values == ["gathered"] }
        query.continuation.yield(.results([Self.result("late.txt")]))
        query.continuation.yield(.finishedGathering(valueLists: [:]))
        query.continuation.yield(.changes(added: [Self.result("new.txt")], removed: [], changed: []))
        try await eventually { received.values.count == 3 }
        #expect(received.values == ["gathered", "results:late.txt", "changes"])
        consumer.cancel()
        try await eventually("cancelling the consumer stops the query") { !query.terminated.values.isEmpty }
    }

    @Test func pausedQueriesDoNotCountAsStalled() async throws {
        let query = ScriptedQuery()
        let control = SpotlightQueryControl()
        control.pauseUpdates()
        let bounded = SpotlightGatheringBound.bounded(query.stream, request: Self.request(isLive: false), control: control,
                                                      stallTimeout: .milliseconds(100))
        let received = RecordedValues<String>()
        let consumer = Task {
            for try await event in bounded { received.append(Self.describe(event)) }
        }
        try await Task.sleep(for: .milliseconds(450))
        #expect(received.values.isEmpty, "a hidden tab's paused query is not cut off")
        control.resumeUpdates()
        try await eventually { received.values == ["gathered"] }
        _ = try? await consumer.value
    }

    @Test func aRealEndOfGatheringPassesThroughUnchanged() async throws {
        let query = ScriptedQuery()
        let bounded = SpotlightGatheringBound.bounded(query.stream, request: Self.request(isLive: false), control: nil, stallTimeout: .seconds(30))
        query.continuation.yield(.results([Self.result("a.txt")]))
        query.continuation.yield(.finishedGathering(valueLists: [:]))
        query.continuation.finish()
        let start = ContinuousClock.now
        #expect(try await Self.collect(bounded) == ["results:a.txt", "gathered"])
        #expect(ContinuousClock.now - start < .seconds(5), "the watchdog does not delay a finished query")
    }

    @Test func errorsPassThrough() async throws {
        let query = ScriptedQuery()
        let bounded = SpotlightGatheringBound.bounded(query.stream, request: Self.request(isLive: false), control: nil, stallTimeout: .seconds(30))
        query.continuation.finish(throwing: ExplorerError(.unsupported))
        await #expect(throws: ExplorerError.self) { _ = try await Self.collect(bounded) }
    }

    @Test func theProductionRunnerIsBoundedByDefault() {
        #expect(MetadataQueryRunner().gatheringStallTimeout == .seconds(30))
        #expect(MetadataQueryRunner(gatheringStallTimeout: nil).gatheringStallTimeout == nil)
    }
}

/// A Spotlight runner whose queries never report anything (a stuck metadata server).
final class SilentSpotlightRunner: SpotlightQuerying, Sendable {
    private let state = Mutex<[SpotlightQueryRequest]>([])

    var requests: [SpotlightQueryRequest] { state.withLock { $0 } }

    func run(_ request: SpotlightQueryRequest, control: SpotlightQueryControl?) -> AsyncThrowingStream<SpotlightEvent, any Error> {
        state.withLock { $0.append(request) }
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { _ in }
        }
    }
}

/// Values recorded from several tasks.
final class RecordedValues<Value: Sendable>: Sendable {
    private let state = Mutex<[Value]>([])

    var values: [Value] { state.withLock { $0 } }

    func append(_ value: Value) {
        state.withLock { $0.append(value) }
    }
}
