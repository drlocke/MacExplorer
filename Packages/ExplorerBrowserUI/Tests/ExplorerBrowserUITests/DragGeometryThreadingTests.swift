import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import os
import Testing
@testable import ExplorerBrowserUI

/// OPS-036: starting a drag must not trap. `beginDraggingSession(with:event:source:)` converts the
/// dragging items' frames concurrently on worker threads, and the conversion reads `isFlipped` of
/// every view up to the window. A main-actor `isFlipped` override trapped there in the Swift 6
/// isolation check (`BrowserContainerView`, crash report of 2026-12-10). The test reads the
/// property the way AppKit does, through the Objective-C getter on background threads, for every
/// view from a Details row to the window's content view.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DragGeometryThreadingTests {
    @Test func viewsAboveADraggedRowAnswerIsFlippedOffTheMainThread() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        try await fixture.open("Documents")
        let outline = fixture.outline
        outline.layoutSubtreeIfNeeded()
        let cell = try #require(outline.view(atColumn: 0, row: 0, makeIfNecessary: true))
        var chain: [NSView] = []
        var view: NSView? = cell
        while let current = view {
            chain.append(current)
            view = current.superview
        }
        #expect(chain.contains { $0 is BrowserContainerView }, "the chain of the crash passes the browser's container view")
        let expected = chain.map(\.isFlipped)
        let views = chain
        let read: [Bool] = await Task.detached(priority: .userInitiated) {
            let flags = OSAllocatedUnfairLock(initialState: [Bool](repeating: false, count: views.count))
            DispatchQueue.concurrentPerform(iterations: views.count) { index in
                let flipped = (views[index].value(forKey: "flipped") as? Bool) ?? false
                flags.withLock { $0[index] = flipped }
            }
            return flags.withLock { $0 }
        }.value
        #expect(read == expected)
    }
}
