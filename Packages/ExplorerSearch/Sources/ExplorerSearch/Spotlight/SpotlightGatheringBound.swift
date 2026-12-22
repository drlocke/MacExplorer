import ExplorerCore
import Foundation
import Synchronization

/// Bounds the gathering phase of a Spotlight query (SRCH-020, SRCH-022).
///
/// `NSMetadataQuery` normally reports the end of gathering within a second or two, also for
/// scopes Spotlight does not index and for queries without results. When the metadata server is
/// busy or stuck it may report nothing for a very long time, and every consumer that waits for
/// ``SpotlightEvent/finishedGathering(valueLists:)`` (the search engine, Home, suggestions, tag
/// views, index probes) would wait with it. The bound watches the query's events: after
/// `stallTimeout` without any event before gathering finished, it reports gathering as finished
/// with what arrived so far (no value lists). A query that is not live then ends; a live query
/// keeps running, later results still arrive as ``SpotlightEvent/results(_:)``, and the real end
/// of gathering is not reported a second time. A request with
/// ``SpotlightQueryRequest/failsWhenStalled`` ends with a timeout error instead. Time while the
/// query's control pauses updates (hidden tabs, TABS-G12) does not count.
enum SpotlightGatheringBound {
    /// The default time a query may gather without reporting anything.
    static let defaultStallTimeout: Duration = .seconds(30)

    /// `base` with a bounded gathering phase (see the type description); `nil` returns `base`.
    static func bounded(
        _ base: AsyncThrowingStream<SpotlightEvent, any Error>, request: SpotlightQueryRequest, control: SpotlightQueryControl?,
        stallTimeout: Duration?
    ) -> AsyncThrowingStream<SpotlightEvent, any Error> {
        guard let stallTimeout, stallTimeout > .zero else { return base }
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: SpotlightEvent.self, throwing: (any Error).self)
        let state = GatheringState()
        let isLive = request.isLive
        let failsWhenStalled = request.failsWhenStalled
        let forwarding = Task {
            do {
                for try await event in base {
                    let forward = state.mutex.withLock { state -> Bool in
                        state.lastActivity = .now
                        guard case .finishedGathering = event else { return !state.isEnded }
                        // The real end of gathering after the bound reported it: nothing new.
                        defer { state.gatheringFinished = true }
                        return !state.gatheringFinished && !state.isEnded
                    }
                    if forward { continuation.yield(event) }
                }
                state.mutex.withLock { $0.isEnded = true }
                continuation.finish()
            } catch {
                state.mutex.withLock { $0.isEnded = true }
                continuation.finish(throwing: error)
            }
        }
        let watchdog = Task {
            var wait = stallTimeout
            while !Task.isCancelled {
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled else { return }
                let paused = control?.isPaused ?? false
                let action = state.mutex.withLock { state -> WatchdogAction in
                    guard !state.gatheringFinished, !state.isEnded else { return .stop }
                    if paused {
                        state.lastActivity = .now
                        return .wait(stallTimeout)
                    }
                    let quiet = ContinuousClock.now - state.lastActivity
                    guard quiet >= stallTimeout else { return .wait(stallTimeout - quiet) }
                    state.gatheringFinished = true
                    if !isLive || failsWhenStalled { state.isEnded = true }
                    return .reportStall(quiet)
                }
                switch action {
                case .stop:
                    return
                case .wait(let remaining):
                    wait = max(remaining, .milliseconds(10))
                case .reportStall(let quiet) where failsWhenStalled:
                    Log.search.notice("Spotlight query reported nothing for \(quiet.components.seconds, privacy: .public) s while gathering; it failed")
                    forwarding.cancel()
                    continuation.finish(throwing: ExplorerError(.timeout, itemName: "Spotlight"))
                    return
                case .reportStall(let quiet):
                    Log.search.notice("Spotlight query reported nothing for \(quiet.components.seconds, privacy: .public) s while gathering; treated as gathered")
                    continuation.yield(.finishedGathering(valueLists: [:]))
                    if !isLive {
                        forwarding.cancel()
                        continuation.finish()
                    }
                    return
                }
            }
        }
        continuation.onTermination = { _ in
            forwarding.cancel()
            watchdog.cancel()
        }
        return stream
    }

    private enum WatchdogAction {
        case stop
        case wait(Duration)
        case reportStall(Duration)
    }

    private struct State {
        var lastActivity = ContinuousClock.now
        var gatheringFinished = false
        var isEnded = false
    }

    /// The shared state of the forwarding task and the watchdog (a `Mutex` cannot be captured
    /// by escaping closures, so it lives in a class).
    private final class GatheringState: Sendable {
        let mutex = Mutex(State())
    }
}
