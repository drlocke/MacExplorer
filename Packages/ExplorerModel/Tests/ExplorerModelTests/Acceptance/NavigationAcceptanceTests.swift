import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Acceptance criteria of the navigation area (CHECK §1) that the model owns.
@MainActor
@Suite("Navigation acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct NavigationAcceptanceTests {
    // MARK: NAV-001

    @Test func everyEntryPointRequestsExactlyOneNavigation() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Music/Albums")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        var requests: [Location] = []
        tab.navigationRequestObserver = { requests.append($0) }
        func expectOneRequest(to expected: Location, _ action: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
            #expect(requests.count == 1, "\(action) requests one navigation", sourceLocation: sourceLocation)
            #expect(requests.first?.isSameLocation(as: expected) == true, "\(action)", sourceLocation: sourceLocation)
            requests.removeAll()
            try await fixture.waitUntilLoaded(tab)
        }

        // The address bar.
        let resolution = await tab.resolveAddress(fixture.home + "/Music")
        #expect(await tab.perform(resolution, recordsHistoryText: fixture.home + "/Music") == .navigated)
        try await expectOneRequest(to: fixture.location("Music"), "the address bar")
        // Back, Forward, Up.
        await tab.goBack()
        try await expectOneRequest(to: fixture.location("Documents"), "Back")
        await tab.goForward()
        try await expectOneRequest(to: fixture.location("Music"), "Forward")
        await tab.goUp()
        try await expectOneRequest(to: fixture.location(""), "Up")
        // A navigation-pane click (always the current tab, TAB-033).
        let resolver = fixture.app.openIntents
        await resolver.perform(resolver.intent(for: fixture.location("Downloads"), gesture: .primary, surface: .navigationPane), in: tab)
        try await expectOneRequest(to: fixture.location("Downloads"), "a navigation-pane click")
        // A Home tile (browse folders in the same window).
        await resolver.open([FileItem.folder(fixture.home + "/Pictures")], surface: .homeTile, in: tab)
        try await expectOneRequest(to: fixture.location("Pictures"), "a Home tile")
        // The Go menu.
        await resolver.perform(resolver.intent(for: fixture.location("Music/Albums"), gesture: .primary, surface: .goMenu), in: tab)
        try await expectOneRequest(to: fixture.location("Music/Albums"), "the Go menu")
        // A history jump (the Back menu).
        let entry = try #require(tab.history.back.first)
        await tab.jump(toEntry: entry.id)
        try await expectOneRequest(to: entry.location, "a Back-menu entry")
    }

    /// NAV-001: an external request (`macexplorer://open`, Terminal `open`, the Dock) ends in
    /// exactly one navigation of the tab that shows the location: the new tab's or the new
    /// window's first navigation. A tab that already shows the folder is only activated.
    @Test func externalOpenRequestsEndInOneNavigationOfTheTabThatShowsThem() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Music/Albums")
        let window = try await fixture.openWindow(at: "Documents")
        var requests: [(tab: UUID, location: Location)] = []
        fixture.app.navigationRequestObserver = { tab, location in requests.append((tab.id, location)) }
        defer { fixture.app.navigationRequestObserver = nil }

        // A folder no tab shows: a new tab in the front window.
        var results = await fixture.app.openRouter.route(.folders([fixture.url("Music/Albums")]))
        guard case .newTab(let tabID)? = results.first else {
            Issue.record("expected a new tab, got \(results)")
            return
        }
        #expect(requests.count == 1, "one navigation request")
        #expect(requests.first?.tab == tabID)
        #expect(requests.first?.location.isSameLocation(as: fixture.location("Music/Albums")) == true)
        #expect(window.activeTab?.id == tabID)

        // A location (a URL-scheme search) and a revealed file: one request each.
        requests.removeAll()
        let search = Location.search(SearchRequest(query: "report", scope: fixture.location("Documents")))
        results = await fixture.app.openRouter.route(.locations([search]))
        #expect(requests.count == 1 && requests.first?.location == search, "\(requests.map(\.location))")
        requests.removeAll()
        let report = fixture.files(["report.txt"], in: "Downloads")[0]
        results = await fixture.app.openRouter.route(.reveal([report.url]))
        #expect(requests.count == 1 && requests.first?.location.isSameLocation(as: fixture.location("Downloads")) == true)

        // With new tabs for external folders off: a new window, whose tab navigates once.
        try await fixture.set(false, for: AppSettings.Keys.generalOpenExternalFoldersInNewTab)
        requests.removeAll()
        results = await fixture.app.openRouter.route(.folders([fixture.url("Pictures")]))
        guard case .newWindow(let windowID)? = results.first, let opened = fixture.app.window(withID: windowID) else {
            Issue.record("expected a new window, got \(results)")
            return
        }
        #expect(requests.count == 1 && requests.first?.tab == opened.activeTab?.id)
        #expect(requests.first?.location.isSameLocation(as: fixture.location("Pictures")) == true)

        // A folder a tab already shows: that tab is activated without navigating again.
        requests.removeAll()
        results = await fixture.app.openRouter.route(.folders([fixture.url("Documents")]))
        #expect(results == [.reusedTab(try #require(window.tabs.first { $0.location.isSameLocation(as: fixture.location("Documents")) }).id)])
        #expect(requests.isEmpty, "activating the tab is no navigation")
    }

    // MARK: NAV-008

    @Test func externalRequestsShowDataVolumePathsInTheirFirmlinkedForm() async throws {
        let fixture = try await ModelFixture.make()
        // The fixture root stands in for a firmlinked folder of the startup disk.
        fixture.app.firmlinks = FirmlinkTable(entries: [FirmlinkTable.Entry(linkPath: fixture.root, dataRelativePath: "FixtureRoot")])
        let report = fixture.files(["report.txt"], in: "Documents")[0]
        let window = try await fixture.openWindow(at: "Music")
        let dataPath = FirmlinkTable.dataVolumeRoot + "/FixtureRoot/Users/alex/Documents/report.txt"

        _ = await fixture.app.openRouter.route(.reveal([URL(filePath: dataPath)]))
        let tab = try #require(window.activeTab)
        #expect(tab.location.folderURL?.modelPath == fixture.home + "/Documents")
        #expect(fixture.app.editText(for: tab.location) == fixture.home + "/Documents")
        #expect(!fixture.app.editText(for: tab.location).contains("/System/Volumes/Data"))
        let breadcrumb = BreadcrumbModel(location: tab.location, context: fixture.app.breadcrumbContext)
        #expect(breadcrumb.segments.last?.title == "Documents")
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain { tab.selection.selectedIDs == [report.id] }

        // Folder requests are normalized the same way; the Data volume itself stays as it is.
        _ = await fixture.app.openRouter.route(.folders([URL(filePath: FirmlinkTable.dataVolumeRoot + "/FixtureRoot/Users/alex/Pictures", directoryHint: .isDirectory)]))
        #expect(window.activeTab?.location.folderURL?.modelPath == fixture.home + "/Pictures")
        _ = await fixture.app.openRouter.route(.folders([URL(filePath: FirmlinkTable.dataVolumeRoot, directoryHint: .isDirectory)]))
        #expect(window.activeTab?.location.folderURL?.modelPath == FirmlinkTable.dataVolumeRoot)
    }

    @Test func searchResultFoldersUnderTheDataVolumeOpenInTheirFirmlinkedForm() async throws {
        let fixture = try await ModelFixture.make()
        fixture.app.firmlinks = FirmlinkTable(entries: [FirmlinkTable.Entry(linkPath: fixture.root, dataRelativePath: "FixtureRoot")])
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Invoices")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        _ = await tab.navigate(to: .search(SearchRequest(query: "invoices", scope: fixture.location("Documents"))))
        let dataPath = FirmlinkTable.dataVolumeRoot + "/FixtureRoot/Users/alex/Documents/Invoices"
        let hit = FileItem(url: URL(filePath: dataPath, directoryHint: .isDirectory), kind: .folder)
        await fixture.app.openIntents.open([hit], in: tab)
        try await eventuallyOnMain("the folder opens") { tab.location.folderURL != nil }
        #expect(tab.location.folderURL?.modelPath == fixture.home + "/Documents/Invoices")
        #expect(!fixture.app.editText(for: tab.location).contains("/System/Volumes/Data"))
    }

    @Test func theStartupDisksFirmlinksMapUsersAndKeepOtherPaths() async throws {
        let fixture = try await ModelFixture.make()
        fixture.app.firmlinks = .builtIn
        let me = URL(filePath: "/System/Volumes/Data/Users/alex", directoryHint: .isDirectory)
        #expect(fixture.app.userFacingURL(me).modelPath == "/Users/alex")
        #expect(fixture.app.userFacingLocation(.folderLocation(me)).folderURL?.modelPath == "/Users/alex")
        let plain = URL(filePath: "/System/Volumes/Data/SomethingElse", directoryHint: .isDirectory)
        #expect(fixture.app.userFacingURL(plain) == plain)
        #expect(fixture.app.userFacingURL(URL(filePath: "/tmp/x")).modelPath == "/tmp/x", "/tmp stays as typed")
        #expect(fixture.app.userFacingLocation(.home) == .home)
    }

    @Test func aliasesToDataVolumePathsNavigateToTheFirmlinkedPath() async throws {
        let fixture = try await ModelFixture.make()
        fixture.app.firmlinks = FirmlinkTable(entries: [FirmlinkTable.Entry(linkPath: fixture.root, dataRelativePath: "FixtureRoot")])
        let window = try await fixture.openWindow(at: "Desktop")
        let tab = try #require(window.activeTab)
        let alias = FileItem.file(fixture.home + "/Desktop/Docs alias", kind: .alias)
        let target = URL(filePath: FirmlinkTable.dataVolumeRoot + "/FixtureRoot/Users/alex/Documents", directoryHint: .isDirectory)
        fixture.fakes.links.setAction(.navigate(target, keepsLinkPath: false), for: alias.url.path)
        #expect(await fixture.app.links.open(alias, in: tab) == .navigated(fixture.location("Documents")))
        #expect(tab.location.folderURL?.modelPath == fixture.home + "/Documents")
    }

    // MARK: NAV-011

    @Test func theLocationIconCreatesAnAliasOrWithOptionACopyAndNeverMoves() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Projects")
        let drag = fixture.app.dragPasteboard
        let source = fixture.url("Documents/Projects")
        fixture.testPasteboard.pasteboard.clearContents()
        fixture.testPasteboard.pasteboard.writeObjects([DragPasteboard.folderReferenceItem(for: source)])
        #expect(DragPasteboard.isFolderReference(fixture.fakes.pasteboard))
        #expect(fixture.fakes.pasteboard.string(forType: .string) == source.path(percentEncoded: false), "text fields get the POSIX path")
        let target = drag.dropTarget(forFolder: fixture.url("Music"))
        let mask: NSDragOperation = [.copy, .link]

        let plain = drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: target, sourceMask: mask, modifierFlags: [])
        #expect(plain.operation == .alias)
        let option = drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: target, sourceMask: mask, modifierFlags: .option)
        #expect(option.operation == .copy)
        for flags: NSEvent.ModifierFlags in [.command, .shift, [.option, .command]] {
            let decision = drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: target, sourceMask: mask, modifierFlags: flags)
            #expect(decision.operation == .alias, "\(flags) never moves the folder")
        }
        // The drop creates the alias.
        _ = await drag.perform(.files([source]), operation: plain.operation, into: fixture.url("Music"),
                               origin: OperationOrigin(windowID: nil, tabID: nil, selectsResults: false))
        guard case .createAliases(let targets, let folder, _)? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected an alias job, got \(fixture.fakes.jobs.intents)")
            return
        }
        #expect(targets == [source])
        #expect(folder?.modelPath == fixture.home + "/Music")
        // The icon dropped into the folder itself is refused.
        let itself = drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: drag.dropTarget(forFolder: source), sourceMask: mask,
                                   modifierFlags: [])
        #expect(itself.isRefused)
    }

    // MARK: NAV-073, VIEW-203

    @Test func refreshShowsFilesCreatedBehindTheWatchersBackAndKeepsTheView() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let browser = RecordingBrowserViewController()
        tab.browserView = browser
        let thumbnails = RecordingThumbnails()
        fixture.app.thumbnails = thumbnails
        browser.scrollAnchor = NavigationHistory.ScrollAnchor(itemID: fixture.id("Documents/b.txt"), offset: 12)
        tab.selection.select(fixture.id("Documents/b.txt"))
        let restores = browser.restoredStates.count
        let history = tab.history

        // The watcher reports nothing: the file appears only through Refresh.
        fixture.fileSystem.addFile(fixture.home + "/Documents/c.txt")
        await fixture.settle()
        #expect(tab.contents.snapshot.row(of: fixture.id("Documents/c.txt")) == nil)
        tab.refresh()
        try await eventuallyOnMain { tab.contents.snapshot.row(of: fixture.id("Documents/c.txt")) != nil }
        #expect(tab.selection.selectedIDs == [fixture.id("Documents/b.txt")])
        #expect(browser.restoredStates.count == restores, "the view keeps its scroll offset")
        #expect(tab.captureViewState().scrollAnchor == browser.scrollAnchor)
        #expect(tab.history.back == history.back && tab.history.forward == history.forward, "no history entry")
        try await eventuallyOnMain { thumbnails.invalidatedFolders.contains(fixture.home + "/Documents") }
    }

    @Test func refreshReadsTheVolumeCapacityAgain() async throws {
        let reader = RecordingCapacityReader()
        let fixture = try await ModelFixture.make { fakes, _ in
            fakes.capacityCache = VolumeCapacityCache(fileURL: nil, reader: reader)
        }
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup)
        let stick = FakeVolumeEvents.volume(name: "Stick", mountPoint: "/Volumes/Stick", uuid: "STICK")
        try await fixture.setVolumes([startup, stick])
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        await fixture.settle()

        // In a folder: its volume is read again.
        let startupReads = reader.reads(of: "/")
        let stickReads = reader.reads(of: "/Volumes/Stick")
        tab.refresh()
        try await eventuallyOnMain("the folder's volume is read") { reader.reads(of: "/") > startupReads }
        try await eventuallyOnMain("the new value is shown") { fixture.app.capacities.cachedCapacity(of: startup)?.capacity.available == 250 * 4_096 }
        #expect(reader.reads(of: "/Volumes/Stick") == stickReads, "other volumes are not read")

        // In This Mac: every volume is read again.
        _ = await tab.navigate(to: .thisMac, origin: .user)
        try await fixture.waitUntilLoaded(tab)
        let before = (reader.reads(of: "/"), reader.reads(of: "/Volumes/Stick"))
        tab.refresh()
        try await eventuallyOnMain("every volume is read") {
            reader.reads(of: "/") > before.0 && reader.reads(of: "/Volumes/Stick") > before.1
        }
        await fixture.app.capacities.flush()
    }

    // MARK: NAV-081

    @Test func backSelectsTheNeighbourOfADeletedSelection() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Sub")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        tab.selection.select(fixture.id("Documents/b.txt"))
        _ = await tab.navigate(to: fixture.location("Documents/Sub"))
        fixture.fileSystem.remove(fixture.home + "/Documents/b.txt")

        _ = await tab.goBack()
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain { tab.selection.selectedIDs == [fixture.id("Documents/c.txt")] }
    }

    // MARK: NAV-084

    @Test func backFollowsARenamedFolderAndShowsItsNewName() async throws {
        let fixture = try await ModelFixture.make()
        // History entries carry bookmarks of real folders.
        let old = try fixture.temp.createFolder("root/Users/alex/Projects")
        fixture.fileSystem.addFolder(fixture.home + "/Projects")
        let window = try await fixture.openWindow(at: "Projects")
        let tab = try #require(window.activeTab)
        _ = await tab.navigate(to: fixture.location("Documents"))
        try await eventuallyOnMain("the first entry gets its bookmark") { tab.history.back.first?.bookmark != nil }

        let renamed = old.deletingLastPathComponent().appending(component: "Projects 2026", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: old, to: renamed)
        fixture.fileSystem.move(fixture.home + "/Projects", to: fixture.home + "/Projects 2026")

        #expect(await tab.goBack() == .committed)
        #expect(tab.location.folderURL?.lastPathComponent == "Projects 2026")
        #expect(tab.titleInfo.baseTitle == "Projects 2026")
        #expect(tab.history.current.cachedTitle == "Projects 2026")
        #expect(tab.history.forward.count == 1)
    }

    @Test func anEntryOnAnUnmountedShareIsKeptAndOffersReconnect() async throws {
        let fixture = try await ModelFixture.make()
        let remount = try #require(URL(string: "smb://nas.local/share"))
        let share = FakeVolumeEvents.volume(name: "share", mountPoint: fixture.root + "/Volumes/share", kind: .network, fileSystemType: "smbfs",
                                            remountURL: remount, volumeClass: .network)
        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [share])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        let folder = fixture.root + "/Volumes/share/Projects"
        fixture.fileSystem.addFolder(folder)
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        _ = await tab.navigate(to: .folderLocation(URL(filePath: folder, directoryHint: .isDirectory)))
        _ = await tab.navigate(to: fixture.location("Music"))

        // The share goes away.
        fixture.fakes.volumes.send(.volumesChanged(VolumeList()))
        try await eventuallyOnMain { fixture.app.volumes.volumes.isEmpty }
        fixture.fileSystem.setListingError(ExplorerError(.notFound, url: URL(filePath: folder)), for: folder)
        fixture.fileSystem.setItemError(ExplorerError(.notFound), for: folder)

        let outcome = await tab.goBack()
        guard case .rolledBack = outcome else {
            Issue.record("expected the Location-not-available sheet, got \(outcome)")
            return
        }
        #expect(tab.location.isSameLocation(as: fixture.location("Music")), "the cursor does not move")
        #expect(tab.history.back.contains { $0.location.folderPath == folder }, "the entry is kept")
        let request = try #require(fixture.dialogs.calls.compactMap { call -> LocationUnavailableRequest? in
            if case .showLocationUnavailable(let request, _) = call { return request }
            return nil
        }.last)
        #expect(request.offersReconnect)
        #expect(request.remountURL == remount)
    }

    // MARK: NAV-150

    @Test func reconnectRemountsTheShareAndThenNavigates() async throws {
        let fixture = try await ModelFixture.make()
        let remount = try #require(URL(string: "smb://nas.local/share"))
        let mountPoint = fixture.root + "/Volumes/share"
        let share = FakeVolumeEvents.volume(name: "share", mountPoint: mountPoint, kind: .network, fileSystemType: "smbfs",
                                            remountURL: remount, volumeClass: .network)
        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [share])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        let folder = mountPoint + "/Projects"
        fixture.fileSystem.addFolder(folder)
        fixture.fileSystem.setListingError(ExplorerError(.network(.unreachable), url: URL(filePath: folder)), for: folder)
        fixture.fakes.mounter.setMountPoint(URL(filePath: mountPoint, directoryHint: .isDirectory), for: remount)
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        fixture.dialogs.locationUnavailableChoice = .reconnect
        fixture.dialogs.onCall = { call in
            guard case .showLocationUnavailable = call else { return }
            // Reconnecting makes the share reachable again.
            fixture.fileSystem.setListingError(nil, for: folder)
        }

        let target = Location.folderLocation(URL(filePath: folder, directoryHint: .isDirectory))
        _ = await tab.navigate(to: target)
        try await eventuallyOnMain { tab.location.isSameLocation(as: target) && tab.directory?.loadState == .loaded }
        #expect(fixture.fakes.mounter.mounted == [remount])
        #expect(fixture.dialogs.callNames.filter { $0 == "showLocationUnavailable" }.count == 1)
        #expect(tab.history.back.count == 1)
    }

    // MARK: NAV-120

    @Test func aCustomStartFolderOpensAndFallsBackToHomeOnceDeleted() async throws {
        let fixture = try await ModelFixture.make()
        let folder = try fixture.temp.createFolder("root/Users/alex/Work")
        fixture.fileSystem.addFolder(fixture.home + "/Work")
        let bookmark = fixture.app.bookmarks.bookmark(for: folder)
        #expect(bookmark.hasBookmarkData)
        try await fixture.set(.custom, for: AppSettings.Keys.generalStartLocation)
        try await fixture.set(Optional(bookmark), for: AppSettings.Keys.generalStartLocationFolder)
        let resolution = await fixture.app.startLocations.resolve()
        #expect(!resolution.didFallBack)
        #expect(resolution.location.folderURL?.lastPathComponent == "Work")
        let window = await fixture.app.openWindow()
        #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Work")

        try FileManager.default.removeItem(at: folder)
        fixture.fileSystem.remove(fixture.home + "/Work")
        #expect(await fixture.app.startLocations.resolve() == .init(location: .home, didFallBack: true))
    }

    // MARK: NAV-155

    @Test func brokenAliasesAndSymlinksUseTheNAV155Messages() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Desktop")
        let tab = try #require(window.activeTab)
        let alias = FileItem.file(fixture.home + "/Desktop/Report alias", kind: .alias)
        fixture.fakes.links.setAction(.broken(rawTarget: "/Volumes/Gone/Report.pdf"), for: alias.url.path)
        let link = FileItem.file(fixture.home + "/Desktop/notes", kind: .symlink)
        fixture.fakes.links.setAction(.broken(rawTarget: "/Users/alex/Old/notes.txt"), for: link.url.path)
        _ = await fixture.app.links.open(alias, in: tab)
        _ = await fixture.app.links.open(link, in: tab)
        let requests = fixture.dialogs.calls.compactMap { call -> BrokenAliasRequest? in
            if case .showBrokenAlias(let request) = call { return request }
            return nil
        }
        #expect(requests.count == 2)
        #expect(requests.first?.isAlias == true, "aliases offer Fix Alias… and Delete Alias")
        #expect(requests.last?.isAlias == false, "symbolic links offer OK only")
        LocalizationOverride.withLanguage("en") {
            #expect(LinkOpening.brokenMessage(name: "Report alias") == "The alias “Report alias” can’t be opened because the original item can’t be found.")
            #expect(LinkOpening.brokenMessage(for: link, rawTarget: "/Users/alex/Old/notes.txt")
                == "The item “notes” points to “/Users/alex/Old/notes.txt”, which can’t be found.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(LinkOpening.brokenMessage(name: "Report alias") == "Der Alias „Report alias“ kann nicht geöffnet werden, da das Original nicht gefunden wurde.")
            #expect(LinkOpening.brokenMessage(for: link, rawTarget: "/Users/alex/Old/notes.txt")
                == "Das Objekt „notes“ verweist auf „/Users/alex/Old/notes.txt“, das nicht gefunden wurde.")
        }
        #expect(requests.first?.message == LinkOpening.brokenMessage(name: "Report alias"))
        #expect(requests.last?.message == LinkOpening.brokenMessage(for: link, rawTarget: "/Users/alex/Old/notes.txt"))
    }

    // MARK: NAV-G030

    @Test func onlyUserNavigationsPlayTheClick() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.generalSoundsNavigationClick.name: .bool(true)])
        for name in ["A", "B", "Old"] { fixture.fileSystem.addFolder(fixture.home + "/" + name) }
        let window = try await fixture.openWindow(at: "A")
        let tab = try #require(window.activeTab)
        let sounds = fixture.fakes.sounds
        func clicks() -> Int { sounds.sounds.filter { $0 == "click" }.count }
        let opening = clicks()
        #expect(opening == 1, "opening the window's folder plays once")

        _ = await tab.navigate(to: fixture.location("B"))
        #expect(clicks() == opening + 1, "opening a folder plays once")
        _ = await tab.goBack()
        #expect(clicks() == opening + 2, "Back plays once")
        let resolution = await tab.resolveAddress(fixture.home + "/Old")
        _ = await tab.perform(resolution)
        #expect(clicks() == opening + 3, "an address commit plays once")

        tab.refresh()
        _ = await tab.navigate(to: fixture.location("Old"))
        await fixture.settle()
        #expect(clicks() == opening + 3, "Refresh plays nothing")

        try await eventuallyOnMain("watching Old") { fixture.fakes.watcher.identitySubscriptionCount(for: fixture.home + "/Old") >= 1 }
        fixture.fileSystem.move(fixture.home + "/Old", to: fixture.home + "/New")
        fixture.fakes.watcher.sendIdentity(.renamed(fixture.url("New")), for: fixture.home + "/Old")
        try await eventuallyOnMain("following the rename") { tab.location.isSameLocation(as: fixture.location("New")) }
        try await fixture.waitUntilLoaded(tab)
        #expect(clicks() == opening + 3, "following a renamed folder plays nothing")

        let spring = window.spring
        spring.system = { SystemSpringLoading(isEnabled: true, delay: 0.5) }
        spring.pressedMouseButtons = { 1 }
        try await fixture.set(true, for: AppSettings.Keys.filesDragSpringLoadedFolders)
        await spring.activate(.navigate(fixture.location("A")), in: tab)
        spring.cancel()
        try await fixture.waitUntilLoaded(tab)
        #expect(clicks() == opening + 3, "spring hops and their revert play nothing")

        let restored = window.duplicateTab(tab)
        try await fixture.waitUntilLoaded(restored)
        #expect(clicks() == opening + 3, "a restored tab plays nothing")
    }

    @Test func theClickIsOffByDefault() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/A")
        let window = try await fixture.openWindow(at: "Documents")
        _ = await window.activeTab?.navigate(to: fixture.location("A"))
        _ = await window.activeTab?.goBack()
        #expect(!fixture.fakes.sounds.sounds.contains("click"))
    }
}

/// A thumbnail cache that records which folders Refresh dropped.
final class RecordingThumbnails: ThumbnailInvalidating, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var folders: [String] = []

    var invalidatedFolders: [String] { lock.withLock { folders } }

    func invalidate(itemsUnder folder: URL) async {
        lock.withLock { folders.append(folder.modelPath) }
    }
}

/// A capacity reader that counts its reads per mount point (VIEW-203: Refresh reads again).
private nonisolated final class RecordingCapacityReader: VolumeCapacityReading, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var counts: [String: Int] = [:]

    func reads(of mountPoint: String) -> Int { lock.withLock { counts[mountPoint] ?? 0 } }

    func statistics(ofMountPoint path: String) throws -> MountEntry {
        lock.withLock { counts[Location.normalizedPath(path), default: 0] += 1 }
        return MountEntry(mountPoint: path, mountedFrom: "/dev/disk9s1", fileSystemType: "apfs", flags: [.local], blockSize: 4_096,
                          totalBlocks: 1_000, availableBlocks: 250)
    }

    func availableCapacityForImportantUsage(ofVolumeAt mountPoint: URL) throws -> Int64? { nil }
}
