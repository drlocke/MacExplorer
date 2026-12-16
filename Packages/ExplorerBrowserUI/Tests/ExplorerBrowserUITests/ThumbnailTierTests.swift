import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import ExplorerBrowserUI

/// Thumbnails that wait until they are released or cancelled; counts started, running and
/// cancelled requests per file name.
nonisolated final class GatedThumbnailProvider: ItemImageProviding {
    private struct State {
        var started: [String: Int] = [:]
        var running: [String: Int] = [:]
        var cancelled = 0
        var released = false
    }

    private let state = Mutex(State())
    private static let image: CGImage = {
        let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        return context?.makeImage() ?? { preconditionFailure("image") }()
    }()

    /// All thumbnail requests that reached the provider.
    var startedCount: Int { state.withLock { $0.started.values.reduce(0, +) } }
    /// The requests running now.
    var runningCount: Int { state.withLock { $0.running.values.reduce(0, +) } }
    /// The running requests of one file.
    func running(_ name: String) -> Int { state.withLock { $0.running[name] ?? 0 } }
    /// The requests cancelled while they ran.
    var cancelledCount: Int { state.withLock { $0.cancelled } }

    /// Lets every request (running or later) finish with a thumbnail.
    func release() { state.withLock { $0.released = true } }

    func placeholderIcon(for request: IconRequest) -> IconImage? { IconImage(cgImage: Self.image, pointSize: request.pointSize, scale: request.scale) }
    func icon(for request: IconRequest) async -> IconImage? { IconImage(cgImage: Self.image, pointSize: request.pointSize, scale: request.scale) }
    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? { nil }

    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome {
        let name = request.url.lastPathComponent
        state.withLock {
            $0.started[name, default: 0] += 1
            $0.running[name, default: 0] += 1
        }
        defer { state.withLock { $0.running[name, default: 0] -= 1 } }
        while !Task.isCancelled, !state.withLock({ $0.released }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        if Task.isCancelled {
            state.withLock { $0.cancelled += 1 }
            return .unavailable(.cancelled)
        }
        return .thumbnail(ThumbnailImage(cgImage: Self.image, scale: request.scale, source: .quickLook))
    }

    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? { nil }
    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? { nil }
}

/// TABS-G12: a tab that is not in the foreground requests no thumbnails and stops the ones in
/// flight; they continue when the tab is shown again.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ThumbnailTierTests {
    @Test func aWarmTabRequestsNoThumbnailsAndStopsTheOnesInFlight() async throws {
        let fixture = try await BrowserFixture.make()
        let provider = GatedThumbnailProvider()
        fixture.environment.imageProvider = provider
        let names = (0..<4).map { "photo-\($0).png" }
        for name in names { fixture.fileSystem.addFile(fixture.home + "/Documents/" + name, typeDescription: "PNG image") }
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let tab = fixture.tab
        let window = try #require(fixture.window)
        let gate = fixture.context.thumbnailGate
        #expect(tab.activityTier == .foreground)
        #expect(gate.isOpen)
        try await eventuallyOnMain("the visible thumbnails load") { names.allSatisfy { provider.running($0) == 1 } }
        let startedWhileShown = provider.startedCount

        // The window is minimized: after the demotion delay the tab is warm (its views stay in
        // the window), the running thumbnails are cancelled and nothing new is requested.
        window.setVisibility(visible: false, miniaturized: true)
        fixture.fakes.scheduler.advance(by: TabActivityController.demotionDelay + 0.1)
        try await eventuallyOnMain("the tab is warm") { tab.activityTier == .warm }
        #expect(fixture.gridView("photo-0.png")?.window != nil, "the views stay in their window")
        try await eventuallyOnMain("the thumbnails in flight are cancelled") { provider.runningCount == 0 }
        #expect(provider.cancelledCount >= names.count)
        try await eventuallyOnMain("the gate closes") { !gate.isOpen }
        #expect(gate.stoppedCount >= names.count)
        try await eventuallyOnMain("the loads wait at the gate") { gate.waitingCount >= names.count }
        // Redrawing the items while warm still requests nothing.
        fixture.grid?.invalidateAppearance(of: Set(names.map { fixture.rowID($0) }))
        await fixture.settleGrid()
        try await Task.sleep(for: .milliseconds(100))
        #expect(provider.startedCount == startedWhileShown)
        #expect(provider.runningCount == 0)
        #expect(names.allSatisfy { fixture.gridView($0)?.iconView.showsThumbnail == false })

        // Shown again, the tab is in the foreground at once and the thumbnails load.
        window.setVisibility(visible: true, miniaturized: false)
        try await eventuallyOnMain("the tab is in the foreground") { tab.activityTier == .foreground }
        try await eventuallyOnMain("the gate opens") { gate.isOpen }
        try await eventuallyOnMain("the thumbnails are requested again") { names.allSatisfy { provider.running($0) == 1 } }
        #expect(provider.startedCount == startedWhileShown + names.count)
        provider.release()
        try await eventuallyOnMain("the thumbnails are shown") { names.allSatisfy { fixture.gridView($0)?.iconView.showsThumbnail == true } }
    }

    @Test func aCachedBackgroundTabRequestsNoThumbnails() async throws {
        let fixture = try await BrowserFixture.make()
        let provider = GatedThumbnailProvider()
        fixture.environment.imageProvider = provider
        fixture.fileSystem.addFile(fixture.home + "/Documents/photo.png", typeDescription: "PNG image")
        fixture.fileSystem.addFile(fixture.home + "/Pictures/other.png", typeDescription: "PNG image")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let window = try #require(fixture.window)
        let first = fixture.tab
        try await eventuallyOnMain("the thumbnail loads") { provider.running("photo.png") == 1 }

        // Another tab becomes active: the first tab's view stays cached, its thumbnail stops.
        let second = window.openTab(at: fixture.location("Pictures"), policy: .end, activate: true)
        try await fixture.waitUntilLoaded(second)
        try await eventuallyOnMain("the first tab is in the background") { first.activityTier != .foreground }
        #expect(fixture.environment.viewCache.liveTabIDs.contains(first.id))
        try await eventuallyOnMain("its thumbnail is cancelled") { provider.running("photo.png") == 0 }

        // Back to the first tab: its thumbnail loads again.
        window.select(first)
        try await eventuallyOnMain("the first tab is in the foreground") { first.activityTier == .foreground }
        try await eventuallyOnMain("its thumbnail is requested again") { provider.running("photo.png") == 1 }
        provider.release()
    }

    // MARK: TABS-G15

    @Test func thermalPressureLoadsOneThumbnailAtATime() async throws {
        let fixture = try await BrowserFixture.make()
        let provider = GatedThumbnailProvider()
        fixture.environment.imageProvider = provider
        let names = (0..<6).map { "photo-\($0).png" }
        for name in names { fixture.fileSystem.addFile(fixture.home + "/Documents/" + name, typeDescription: "PNG image") }
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let gate = fixture.context.thumbnailGate
        #expect(gate.limit == ThumbnailGate.defaultLimit)
        try await eventuallyOnMain("four load at once") { provider.runningCount == 4 && gate.waitingCount == 2 }

        // Serious thermal state: the running ones finish, then one at a time.
        fixture.app.resources.handle(thermalState: .serious)
        try await eventuallyOnMain("the limit follows the policy") { gate.limit == 1 }
        #expect(fixture.app.resources.thumbnailConcurrency == 1)
        fixture.app.resources.handle(thermalState: .nominal)
        try await eventuallyOnMain("the limit returns") { gate.limit == 4 }
        provider.release()
        try await eventuallyOnMain("every thumbnail is shown") { names.allSatisfy { fixture.gridView($0)?.iconView.showsThumbnail == true } }
    }

    @Test func theGateRunsAtMostItsLimitInArrivalOrder() async throws {
        let gate = ThumbnailGate()
        gate.setLimit(1)
        let provider = GatedThumbnailProvider()
        let requests = (0..<3).map { ThumbnailRequest(url: URL(filePath: "/tmp/limit-\($0).png"), pointSize: 64, scale: 2) }
        let tasks = requests.map { request in Task { await gate.run { await provider.thumbnail(for: request) } } }
        try await eventuallyOnMain("one runs, two wait") { provider.runningCount == 1 && gate.waitingCount == 2 }
        // A cancelled waiter leaves the queue without taking a slot.
        tasks[2].cancel()
        #expect(await tasks[2].value == .unavailable(.cancelled))
        try await eventuallyOnMain("the cancelled one left") { gate.waitingCount == 1 }
        provider.release()
        for task in tasks.prefix(2) { #expect(await task.value.image != nil) }
        #expect(gate.peakRunningCount == 1)
        #expect(gate.forwardedCount == 2)
        // A higher limit lets several run.
        gate.setLimit(3)
        let more = (0..<3).map { index in Task { await gate.run { await provider.thumbnail(for: ThumbnailRequest(url: URL(filePath: "/tmp/more-\(index).png"), pointSize: 64, scale: 2)) } } }
        for task in more { #expect(await task.value.image != nil) }
        #expect(gate.runningCount == 0)
    }

    @Test func theGateHoldsRequestsAndCancelledWaitersReturnAtOnce() async throws {
        let gate = ThumbnailGate()
        let provider = GatedThumbnailProvider()
        let request = ThumbnailRequest(url: URL(filePath: "/tmp/held.png"), pointSize: 64, scale: 2)
        gate.setOpen(false)
        let waiting = Task { await gate.run { await provider.thumbnail(for: request) } }
        try await eventuallyOnMain("the request waits") { gate.waitingCount == 1 }
        #expect(provider.startedCount == 0)
        waiting.cancel()
        let outcome = await waiting.value
        #expect(outcome == .unavailable(.cancelled))
        #expect(gate.waitingCount == 0)
        #expect(provider.startedCount == 0)

        let held = Task { await gate.run { await provider.thumbnail(for: request) } }
        try await eventuallyOnMain("the request waits") { gate.waitingCount == 1 }
        gate.setOpen(true)
        try await eventuallyOnMain("it runs once the gate opens") { provider.runningCount == 1 }
        provider.release()
        #expect(await held.value.image != nil)
        #expect(gate.forwardedCount == 1)
    }
}
