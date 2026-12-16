import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G001: after a refresh, a re-sort and an external change, the accessibility element of
/// an unchanged visible item is the same object, so VoiceOver's cursor stays on it; the item
/// containers carry the `fileList` identifier in every language.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ElementIdentityTests {
    private func element(_ controller: BrowserViewController, _ id: ItemID) -> AnyObject? {
        controller.accessibilityElement(for: id) as AnyObject?
    }

    /// Refreshes, re-sorts and changes the folder externally; `id`'s element must stay.
    private func expectStableElement(_ fixture: BrowserFixture, _ controller: BrowserViewController, layout: String) async throws {
        let id = fixture.rowID("b.txt")
        let original = try #require(element(controller, id), "\(layout)")
        // Refresh (⌘R).
        fixture.tab.refresh()
        try await fixture.waitUntilLoaded(fixture.tab)
        await fixture.settle()
        #expect(element(controller, id) === original, "\(layout): refresh")
        // Re-sort.
        fixture.tab.updateView { $0.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: false)] }
        try await eventuallyOnMain { fixture.tab.contents.snapshot.items.first?.name == "c.txt" }
        await fixture.settle()
        #expect(element(controller, id) === original, "\(layout): re-sort")
        // An external change of another item.
        let folder = fixture.home + "/Documents"
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: folder) > 0 }
        let added = fixture.fileSystem.addFile(folder + "/d.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [added.url]), in: folder)
        try await eventuallyOnMain { fixture.tab.contents.snapshot.count == 4 }
        await fixture.settle()
        #expect(element(controller, id) === original, "\(layout): external change")
    }

    @Test func detailsRowsKeepTheirElements() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        try await expectStableElement(fixture, controller, layout: "details")
    }

    @Test func iconItemsKeepTheirElements() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let controller = try #require(fixture.controller)
        try await expectStableElement(fixture, controller, layout: "large icons")
    }

    @Test func theItemContainersCarryTheFileListIdentifier() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        #expect(fixture.outline.accessibilityIdentifier() == AccessibilityIdentifier.fileList)
        try await fixture.switchLayout(.largeIcons)
        #expect(fixture.grid?.collectionView.accessibilityIdentifier() == AccessibilityIdentifier.fileList)
        #expect(AccessibilityIdentifier.fileList == "fileList")
    }
}
