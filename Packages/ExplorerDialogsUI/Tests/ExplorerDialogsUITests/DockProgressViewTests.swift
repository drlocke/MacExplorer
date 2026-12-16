import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The Dock tile progress (OPS-045): overall fraction, colours, badge, redraw rate and the Dock
/// bounce for decisions while MacExplorer is inactive.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DockProgressViewTests {
    private func controller(_ fixture: DialogFixture) -> (DockProgressController, RecordingDockTile, () -> Int) {
        let tile = RecordingDockTile()
        var bounces = 0
        let controller = DockProgressController(center: fixture.center, environment: fixture.environment, tile: tile,
                                                applicationIcon: NSImage(size: NSSize(width: 128, height: 128)), requestAttention: { bounces += 1 })
        return (controller, tile, { bounces })
    }

    @Test func theTileShowsTheOverallProgressWhileJobsRun() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, tile, _) = controller(fixture)
        #expect(tile.contentView == nil)
        let id = try await fixture.submit(progress(items: 2, bytes: 1_000, doneBytes: 250))
        try await eventuallyOnMain { controller.state.isVisible }
        #expect(abs(controller.state.fraction - 0.25) < 0.01)
        #expect(controller.state.tint == .accent)
        #expect(tile.contentView is DockProgressView)
        #expect(tile.badgeLabel == nil)
        try await fixture.finish(id)
        try await eventuallyOnMain { !controller.state.isVisible }
        #expect(tile.contentView == nil)
        #expect(tile.badgeLabel == nil)
    }

    @Test func pausedJobsAreOrangeAndDecisionsRedWithABadge() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, tile, _) = controller(fixture)
        let first = try await fixture.submit(progress(items: 2, phase: .paused))
        let second = try await fixture.submit(progress(items: 2, phase: .paused))
        try await eventuallyOnMain { controller.state.tint == .paused }
        try await fixture.report(second) { $0.phase = .waitingForDecision }
        try await eventuallyOnMain { controller.state.tint == .attention }
        #expect(controller.state.waitingCount == 1)
        #expect(tile.badgeLabel == "1")
        try await fixture.report(first) { $0.phase = .running }
        try await eventuallyOnMain { controller.state.tint == .attention }
        #expect(DockProgressView.color(for: .accent) == .controlAccentColor)
        #expect(DockProgressView.color(for: .paused) == .systemOrange)
        #expect(DockProgressView.color(for: .attention) == .systemRed)
    }

    @Test func theTileRedrawsAtMostTwicePerSecond() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, tile, _) = controller(fixture)
        let id = try await fixture.submit(progress(items: 100, bytes: 100))
        try await eventuallyOnMain { controller.state.isVisible }
        let first = tile.displayCount
        for percent in 1...20 {
            try await fixture.report(id) { $0.completedBytes = Int64(percent) }
            controller.update()
        }
        #expect(tile.displayCount <= first + 1, "no second redraw within 0.5 s")
        fixture.scheduler.advance(by: 0.5)
        #expect(tile.displayCount == first + 1)
        #expect(abs(controller.state.fraction - 0.2) < 0.001)
        fixture.scheduler.advance(by: 2)
        #expect(tile.displayCount == first + 1, "nothing changed since")
        #expect(controller.displayCount == tile.displayCount)
    }

    @Test func aDecisionWhileInactiveBouncesTheDockOnce() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _, bounces) = controller(fixture)
        let id = try await fixture.submit(progress(items: 2))
        fixture.isActive = false
        try await fixture.report(id) { $0.phase = .waitingForDecision }
        controller.update()
        #expect(bounces() == 1)
        controller.update()
        #expect(bounces() == 1, "one bounce per decision")
        fixture.isActive = true
        try await fixture.report(id) { $0.phase = .running }
        controller.update()
        let other = try await fixture.submit(progress(items: 2))
        try await fixture.report(other) { $0.phase = .waitingForDecision }
        controller.update()
        #expect(bounces() == 1, "no bounce while MacExplorer is active")
        #expect(controller.attentionRequestCount == 1)
    }

    @Test func theBarLiesAlongTheBottomEdge() {
        let bounds = NSRect(x: 0, y: 0, width: 128, height: 128)
        let bar = DockProgressView.barRect(in: bounds)
        #expect(bar.minX > 0 && bar.maxX < 128)
        #expect(bar.minY < 20)
        #expect(bar.height >= 6)
        let state = DockProgressState(jobs: [])
        #expect(!state.isVisible)
        #expect(state.badge == nil)
    }
}
