import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G102: the Gallery scrubber follows *Show scroll bars* — always visible with "Always",
/// otherwise while the grid scrolls or the pointer is over it; a change of the setting applies
/// at once, and a faded scrubber stays in the accessibility tree.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct GalleryScrubberVisibilityTests {
    private func openGallery(_ fixture: BrowserFixture) async throws -> GalleryViewController {
        // Several months, taller than the viewport, so the scrubber is needed.
        let items = (0..<240).map { index in
            fixture.picture(String(format: "IMG_%04d.jpg", index), taken: BrowserFixture.date(2026, 1 + index % 9, 1 + index % 27))
        }
        fixture.serve(.gallery, items: items)
        try await fixture.open(location: .gallery, size: NSSize(width: 900, height: 500))
        try await eventuallyOnMain("the gallery shows the items") { fixture.gallery?.items.count == items.count }
        await fixture.settle()
        let gallery = try #require(fixture.gallery)
        try await eventuallyOnMain("the scrubber is needed") { !gallery.scrubber.isHidden }
        return gallery
    }

    private func setStyle(_ style: NSScroller.Style, _ fixture: BrowserFixture) async {
        fixture.scrollerSource.style = style
        fixture.environment.scrollerStyle.refresh()
        await fixture.settle()
    }

    @Test func automaticallyShowsTheScrubberOnlyWhileScrollingOrHovered() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture)
        let scrubber = gallery.scrubber
        try await eventuallyOnMain("idle, the scrubber fades") { !scrubber.isRevealed }
        #expect(!scrubber.isHidden, "a faded scrubber stays in the accessibility tree")
        #expect(scrubber.isAccessibilityElement())
        // The pointer over it shows it.
        scrubber.setPointerInside(true)
        #expect(scrubber.isRevealed)
        scrubber.setPointerInside(false)
        #expect(!scrubber.isRevealed)
        // Scrolling shows it; it fades a moment after the scrolling ends.
        gallery.setLiveScrolling(true)
        #expect(scrubber.isRevealed)
        gallery.setLiveScrolling(false)
        #expect(scrubber.isRevealed)
        try await eventuallyOnMain("it fades after scrolling") { !scrubber.isRevealed }
    }

    @Test func alwaysKeepsTheScrubberVisibleAndTheChangeAppliesAtOnce() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture)
        let scrubber = gallery.scrubber
        try await eventuallyOnMain("idle, the scrubber fades") { !scrubber.isRevealed }
        await setStyle(.legacy, fixture)
        try await eventuallyOnMain("with Always it shows") { scrubber.isRevealed }
        #expect(scrubber.alphaValue == 1)
        // It stays after scrolling and hovering end.
        gallery.setLiveScrolling(true)
        gallery.setLiveScrolling(false)
        scrubber.setPointerInside(true)
        scrubber.setPointerInside(false)
        try await Task.sleep(for: GalleryViewController.scrubberLingerDuration + .milliseconds(300))
        #expect(scrubber.isRevealed)
        // Back to Automatically: it fades again.
        await setStyle(.overlay, fixture)
        try await eventuallyOnMain("back to Automatically") { !scrubber.isRevealed }
    }

    @Test func reduceTransparencyGivesTheScrubberAnOpaqueBacking() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture)
        let scrubber = gallery.scrubber
        #expect(!scrubber.usesOpaqueBackground)
        fixture.accessibilitySource.change { $0.reduceTransparency = true }
        try await eventuallyOnMain("the backing turns opaque") { scrubber.usesOpaqueBackground }
        // Drawn alone (shown, the pointer is over it), its backing is opaque, not transparent.
        scrubber.setPointerInside(true)
        scrubber.alphaValue = 1
        let rep = try #require(scrubber.bitmapImageRepForCachingDisplay(in: scrubber.bounds))
        scrubber.cacheDisplay(in: scrubber.bounds, to: rep)
        let colour = try #require(rep.colorAt(x: 3, y: rep.pixelsHigh / 2))
        #expect(colour.alphaComponent > 0.99)
        fixture.accessibilitySource.change { $0.reduceTransparency = false }
        try await eventuallyOnMain("back to transparent") { !scrubber.usesOpaqueBackground }
    }
}
