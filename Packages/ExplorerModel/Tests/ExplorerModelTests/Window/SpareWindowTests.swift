import ExplorerCore
import ExplorerFileSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// VIEWS-G220, VIEWS-G221: the spare window of a fast ⌘N is prepared unseen, stays current and
/// becomes an ordinary window when it is shown.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct SpareWindowTests {
    @Test func aSpareWindowLoadsUnseenStaysCurrentAndIsAdoptedWithoutReloading() async throws {
        let fixture = try await ModelFixture.make()
        _ = fixture.files(["a.txt"], in: "Documents")
        var opened: [UUID] = []
        fixture.app.onWindowOpened = { opened.append($0.id) }
        let front = try await fixture.openWindow(at: "Downloads")
        opened.removeAll()

        let spare = await fixture.app.makeSpareWindow(at: fixture.location("Documents"))
        let tab = try #require(spare.activeTab)
        try await fixture.waitUntilLoaded(tab)
        #expect(spare.isSpare)
        #expect(fixture.app.spareWindows.map(\.id) == [spare.id])
        #expect(fixture.app.windows.map(\.id) == [front.id], "not registered")
        #expect(opened.isEmpty, "the app is not told about it")
        #expect(!fixture.app.stores.session.session.windows.map(\.id).contains(spare.id), "not in the session")
        #expect(fixture.app.tab(withID: tab.id) == nil)
        #expect(tab.activityTier == .warm, "loaded and current, without foreground work")
        #expect(tab.contents.snapshot.count == 1)

        // It stays current through the normal folder watching.
        let folder = fixture.home + "/Documents"
        try await eventuallyOnMain("the folder is watched") { fixture.fakes.watcher.contentSubscriptionCount(for: folder) > 0 }
        let added = fixture.fileSystem.addFile(folder + "/b.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [added.url]), in: folder)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the change arrives") { tab.contents.snapshot.count == 2 }

        // Shown at its prepared location: no reload, no new history entry, no second "opened".
        let listings = fixture.fileSystem.listedFolderPaths.count
        await fixture.app.adoptSpare(spare, at: fixture.location("Documents"))
        #expect(!spare.isSpare && fixture.app.spareWindows.isEmpty)
        #expect(fixture.app.windows.first?.id == spare.id, "in front of the other windows")
        #expect(spare.zOrder == 0 && front.zOrder == 1)
        #expect(opened.isEmpty)
        #expect(tab.history.back.isEmpty)
        #expect(fixture.fileSystem.listedFolderPaths.count == listings, "the listing is not repeated")
        try await eventuallyOnMain("foreground once shown") { tab.activityTier == .foreground }
        fixture.app.saveSessionSynchronously()
        #expect(fixture.app.stores.session.session.windows.map(\.id).contains(spare.id))
    }

    @Test func aSpareAdoptedElsewhereReplacesItsLocationAndADiscardedOneIsReleased() async throws {
        let fixture = try await ModelFixture.make()
        _ = try await fixture.openWindow(at: "Downloads")
        let spare = await fixture.app.makeSpareWindow(at: fixture.location("Documents"))
        let tab = try #require(spare.activeTab)
        try await fixture.waitUntilLoaded(tab)
        await fixture.app.adoptSpare(spare, at: fixture.location("Pictures"))
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.location.isSameLocation(as: fixture.location("Pictures")))
        #expect(tab.history.back.isEmpty, "Back does not lead to the prepared location")

        let discarded = await fixture.app.makeSpareWindow(at: fixture.location("Music"))
        let discardedTab = try #require(discarded.activeTab)
        try await fixture.waitUntilLoaded(discardedTab)
        #expect(fixture.app.directoryModels.existingModel(for: fixture.location("Music")) != nil)
        let reopenable = fixture.app.closedItems.next
        fixture.app.discardSpare(discarded)
        #expect(fixture.app.spareWindows.isEmpty)
        #expect(discarded.closeReason == .system)
        #expect(fixture.app.closedItems.next == reopenable, "nothing goes onto the reopen stack")
        try await eventuallyOnMain("the directory model is released") {
            fixture.app.directoryModels.existingModel(for: fixture.location("Music")) == nil
        }
        await fixture.app.adoptSpare(discarded)
        #expect(!fixture.app.windows.contains { $0 === discarded }, "a discarded spare cannot be adopted")
    }

    /// Every way of opening a window (Services, reveal, Go and drive commands, links) shows the
    /// prepared spare: openWindow hands the resolved target and selection to the source, and
    /// opens a new window only when the source has none.
    @Test func openingAWindowTakesThePreparedSpare() async throws {
        let fixture = try await ModelFixture.make()
        let report = fixture.files(["report.txt"], in: "Pictures")[0]
        _ = try await fixture.openWindow(at: "Downloads")
        let spare = await fixture.app.makeSpareWindow(at: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(spare.activeTab)
        var requests: [(Location, [ItemID], NavigationOrigin)] = []
        fixture.app.spareWindowSource = { [weak app = fixture.app] location, selecting, origin in
            requests.append((location, selecting, origin))
            guard let app, let next = app.spareWindows.first else { return nil }
            await app.adoptSpare(next, at: location, selecting: selecting, origin: origin)
            // A window the source opens itself does not ask again.
            _ = await app.openWindow(at: location, origin: .programmatic)
            return next
        }
        let window = await fixture.app.openWindow(at: fixture.location("Pictures"), selecting: [report.id], origin: .external)
        #expect(window === spare, "the spare is shown")
        #expect(requests.count == 1)
        #expect(requests.first?.0.isSameLocation(as: fixture.location("Pictures")) == true)
        #expect(requests.first?.1 == [report.id] && requests.first?.2 == .external)
        let tab = try #require(window.activeTab)
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.location.isSameLocation(as: fixture.location("Pictures")))
        try await eventuallyOnMain("the item is selected") { tab.selection.selectedIDs == [report.id] }
        #expect(fixture.app.spareWindows.isEmpty)
        #expect(fixture.app.windows.count == 3, "the source's own window opened without a spare")

        // Without a spare a new window opens as before.
        let plain = await fixture.app.openWindow(at: fixture.location("Music"))
        #expect(plain !== spare && !plain.isSpare)
        #expect(requests.count == 2)
        fixture.app.spareWindowSource = nil
    }
}
