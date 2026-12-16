import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Spring-loading acceptance criteria (NAV-G010, NAV-G011, NAV-G014).
@MainActor
@Suite("Spring-loading acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct SpringAcceptanceTests {
    private func prepare(_ fixture: ModelFixture) async throws -> (WindowModel, TabModel, SpringSessionCoordinator) {
        fixture.files(["dragged.txt"], in: "A")
        fixture.fileSystem.addFolder(fixture.home + "/A/B/C")
        try await fixture.set(true, for: AppSettings.Keys.filesDragSpringLoadedFolders)
        let window = try await fixture.openWindow(at: "A")
        let tab = try #require(window.activeTab)
        tab.selection.select(fixture.id("A/dragged.txt"))
        let spring = window.spring
        spring.system = { SystemSpringLoading(isEnabled: true, delay: 0.5) }
        spring.pressedMouseButtons = { 1 }
        return (window, tab, spring)
    }

    // MARK: NAV-G010

    @Test func aDragReleasedOverARefusingFolderReverts() async throws {
        let fixture = try await ModelFixture.make()
        let (_, tab, spring) = try await prepare(fixture)
        await spring.activate(.navigate(fixture.location("A/B")), in: tab)
        await spring.activate(.navigate(fixture.location("A/B/C")), in: tab)
        try await fixture.waitUntilLoaded(tab)
        // B/C turned out to be read-only: the drop is refused there.
        let target = DropTarget.folder(fixture.url("A/B/C"), volumeID: "/", isReadOnly: false, accessClass: .readOnly)
        let sources = fixture.app.dragPasteboard.dropSources(for: [fixture.url("A/dragged.txt")], target: target)
        let decision = fixture.app.dragPasteboard.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: target, sourceMask: .every,
                                                           modifierFlags: [], sources: sources)
        #expect(decision.isRefused)
        spring.dragEnded(acceptedIn: decision.isRefused ? nil : tab)
        #expect(tab.location.isSameLocation(as: fixture.location("A")))
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain { tab.selection.selectedIDs == [fixture.id("A/dragged.txt")] }
        #expect(tab.history.back.isEmpty && tab.history.forward.isEmpty)
    }

    @Test func anAcceptedDropWhoseConflictsAreCancelledStaysInTheSprungFolder() async throws {
        let fixture = try await ModelFixture.make()
        let (window, tab, spring) = try await prepare(fixture)
        fixture.fileSystem.addFile(fixture.home + "/A/B/C/dragged.txt")
        await spring.activate(.navigate(fixture.location("A/B")), in: tab)
        await spring.activate(.navigate(fixture.location("A/B/C")), in: tab)
        let target = fixture.app.dragPasteboard.dropTarget(forFolder: fixture.url("A/B/C"))
        let sources = fixture.app.dragPasteboard.dropSources(for: [fixture.url("A/dragged.txt")], target: target)
        let decision = fixture.app.dragPasteboard.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: target, sourceMask: .every,
                                                           modifierFlags: [], sources: sources)
        #expect(decision.operation == .move)
        spring.dragEnded(acceptedIn: tab)
        let origin = OperationOrigin(windowID: window.id, tabID: tab.id, selectsResults: true)
        let job = try #require(await fixture.app.dragPasteboard.perform(.files([fixture.url("A/dragged.txt")]), operation: decision.operation,
                                                                        into: fixture.url("A/B/C"), origin: origin))
        // The conflict dialog is cancelled: the job ends cancelled, the tab stays in B/C.
        let runnerJob = try #require(fixture.fakes.runner.submittedJobs.last)
        fixture.fakes.runner.finish(runnerJob.id, outcome: OperationOutcome(wasCancelled: true))
        _ = await fixture.app.operations.completion(of: job)
        #expect(tab.location.isSameLocation(as: fixture.location("A/B/C")))
        #expect(tab.history.back.count == 1)
        #expect(!spring.isActive)
    }

    // MARK: NAV-G011

    @Test func aCommittedSessionRecordsOnlyTheFinalFolderOnce() async throws {
        let fixture = try await ModelFixture.make()
        // The recent-items store bookmarks real folders.
        try fixture.temp.createFolder("root/Users/alex/A/B/C")
        let (_, tab, spring) = try await prepare(fixture)
        await fixture.settle()
        fixture.scheduler.advance(by: TabModel.visitDwell + 0.1)
        let recent = fixture.app.stores.recentItems
        await spring.activate(.navigate(fixture.location("A/B")), in: tab)
        await spring.activate(.navigate(fixture.location("A/B/C")), in: tab)
        // Hops record nothing.
        fixture.scheduler.advance(by: TabModel.visitDwell + 0.1)
        await fixture.settle()
        let hopping = await recent.recentFolders().map { $0.url.modelPath }
        #expect(!hopping.contains(fixture.home + "/A/B"))
        #expect(!hopping.contains(fixture.home + "/A/B/C"))

        spring.dragEnded(acceptedIn: tab)
        let sprung = fixture.home + "/A/B/C"
        try await eventuallyAsyncOnMain("recent folders") { await recent.recentFolders().contains { $0.url.modelPath == sprung } }
        fixture.scheduler.advance(by: TabModel.visitDwell + 0.1)
        try await eventuallyOnMain("frequent folders") {
            recent.rankedFrequentFolders(limit: 20).contains { $0.url.modelPath == sprung }
        }
        await fixture.settle()
        let folders = await recent.recentFolders().map { $0.url.modelPath }
        #expect(folders.filter { $0 == fixture.home + "/A/B/C" }.count == 1)
        #expect(!folders.contains(fixture.home + "/A/B"))
        let frequent = recent.rankedFrequentFolders(limit: 20)
        #expect(frequent.first { $0.url.modelPath == fixture.home + "/A/B/C" }?.visitCount == 1)
        #expect(!frequent.contains { $0.url.modelPath == fixture.home + "/A/B" })
    }

    // MARK: NAV-G014

    @Test func writeOnlyAndNoAccessFoldersNeverSpringButStillAcceptDrops() async throws {
        let fixture = try await ModelFixture.make()
        let (_, _, spring) = try await prepare(fixture)
        let dropBox = FileItem(url: URL(filePath: fixture.home + "/A/DropBox", directoryHint: .isDirectory), kind: .folder, flags: .unreadable)
        let locked = FileItem(url: URL(filePath: fixture.home + "/A/Locked", directoryHint: .isDirectory), kind: .folder, flags: .unreadable)
        #expect(spring.action(for: .item(dropBox)) == .none)
        #expect(spring.action(for: .item(locked)) == .none)
        #expect(spring.action(for: .item(FileItem.folder(fixture.home + "/A/B"))) == .navigate(fixture.location("A/B")))

        // A shown write-only folder knows its access class: its breadcrumb segment and node never spring.
        fixture.fileSystem.addFolder(fixture.home + "/Drop")
        fixture.fileSystem.setAccessClass(.writeOnly, for: fixture.home + "/Drop")
        let window = try await fixture.openWindow(at: "Drop")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain { tab.directory?.accessClass == .writeOnly }
        #expect(!spring.isSpringTarget(fixture.location("Drop")))
        #expect(spring.action(for: .breadcrumbSegment(fixture.location("Drop"))) == .none)
        #expect(!tab.capabilities.isSpringTarget)
        #expect(spring.isSpringTarget(fixture.location("A/B")))

        // The drop box still accepts the drop, with the warning (NAV-G022).
        let target = DropTarget.folder(fixture.url("Drop"), volumeID: "/", isReadOnly: false, accessClass: .writeOnly)
        let decision = DropPolicy.decide(sources: [DropSource(url: fixture.url("A/dragged.txt"), isFolder: false, volumeID: "/")],
                                         target: target, modifiers: [])
        #expect(decision.operation == .move)
        #expect(decision.needsDropBoxWarning)
        for access: FolderAccessClass in [.noAccess, .traverseOnly, .readOnly] {
            let refused = DropPolicy.decide(sources: [DropSource(url: fixture.url("A/dragged.txt"), isFolder: false, volumeID: "/")],
                                            target: .folder(fixture.url("Drop"), volumeID: "/", isReadOnly: false, accessClass: access), modifiers: [])
            #expect(refused.isRefused, "\(access)")
        }
    }
}
