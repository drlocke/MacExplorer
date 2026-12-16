import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Opening virtual items: navigation targets, mounts, URLs; virtual items never reach file
/// operations or the pasteboard.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct VirtualOpeningTests {
    @Test func virtualItemsNavigateLikeFolders() async throws {
        let fixture = try await ModelFixture.make()
        let library = VirtualItems.item(id: VirtualItems.id("library", "documents"), target: .location(.library(.documents)), name: "Documents")
        let resolver = fixture.app.openIntents
        #expect(resolver.intent(for: library, gesture: .primary) == .navigate(.library(.documents), selecting: []))
        #expect(resolver.intent(for: library, gesture: .middleClick) == .newTab(.library(.documents), activate: true, selecting: []))
        let leaf = VirtualItems.item(id: VirtualItems.id("x", "y"), target: .openURL(SpecialFolders.systemSettingsURL), name: "System Settings")
        #expect(resolver.intent(for: leaf, gesture: .primary) == .ignore, "URLs open through open(_:)")
    }

    @Test func urlTargetsOpenWithTheirHandlerWithoutNavigating() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let leaf = VirtualItems.item(id: VirtualItems.id("x", "y"), target: .openURL(SpecialFolders.systemSettingsURL), name: "System Settings")
        await fixture.app.openIntents.open([leaf], in: tab)
        #expect(fixture.fakes.applications.openedAddresses == [SpecialFolders.systemSettingsURL])
        #expect(tab.location == fixture.location("Documents"))
    }

    @Test func mountTargetsMountThenOpenThePathBelowTheShare() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let url = URL(string: "smb://nas.local/Media/Movies")!
        fixture.fakes.mounter.setMountPoint(URL(filePath: "/Volumes/Media", directoryHint: .isDirectory), for: url)
        fixture.fileSystem.addFolder("/Volumes/Media")
        fixture.fileSystem.addFolder("/Volumes/Media/Movies")
        let share = VirtualItems.item(id: VirtualItems.id("share", "x"), target: .mount(url), name: "Media", kind: .folder)
        await fixture.app.openIntents.open([share], gesture: .middleClick, in: tab)
        try await eventuallyOnMain("a new tab opens in the mount") { window.tabs.count == 2 }
        #expect(window.tabs.last?.location == .folderLocation(URL(filePath: "/Volumes/Media/Movies")))
    }

    @Test func failedMountsAreReportedAndCancelledOnesAreSilent() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let share = VirtualItems.item(id: VirtualItems.id("share", "x"), target: .mount(URL(string: "smb://gone.local/A")!), name: "A", kind: .folder)
        fixture.fakes.mounter.setFailure(ExplorerError.network(.userCancelled, server: "gone.local"))
        #expect(await fixture.app.openIntents.mountAndLocate(URL(string: "smb://gone.local/A")!, window: window) == nil)
        #expect(fixture.app.feedback.message(for: window.id) == nil)
        fixture.fakes.mounter.setFailure(ExplorerError.network(.unreachable, server: "gone.local"))
        await fixture.app.openIntents.open([share], in: tab)
        #expect(fixture.app.feedback.message(for: window.id) != nil)
        #expect(tab.location == fixture.location("Documents"))
    }

    @Test func virtualItemsHaveNoFileURLsAndSpringOnlyToRealFolders() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let mounted = VirtualItems.item(id: VirtualItems.id("share", "m"), target: .location(.folderLocation(URL(filePath: "/Volumes/Media"))),
                                        name: "Media", kind: .folder)
        let unmounted = VirtualItems.item(id: VirtualItems.id("share", "u"), target: .mount(URL(string: "smb://nas/U")!), name: "U", kind: .folder)
        let host = VirtualItems.item(id: VirtualItems.id("host", "h"), target: .location(.networkHost(NetworkHost(name: "h"))), name: "h")
        #expect(window.spring.springLocation(of: mounted) == .folderLocation(URL(filePath: "/Volumes/Media")))
        #expect(window.spring.springLocation(of: unmounted) == nil)
        #expect(window.spring.springLocation(of: host) == nil)
        var context = fixture.app.dispatcher.context(for: window, surface: .programmatic)
        context.items = [mounted, unmounted, host, FileItem(url: fixture.url("Documents/a.txt"), kind: .file)]
        #expect(context.itemURLs == [fixture.url("Documents/a.txt")])
        context.clickedItem = mounted
        context.targetKind = .folder
        #expect(context.destinationFolder?.modelPath == "/Volumes/Media")
        context.clickedItem = unmounted
        #expect(context.destinationFolder == nil)
        _ = tab
    }
}
