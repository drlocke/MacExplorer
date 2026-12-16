import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The Go menu (NAV-070 … NAV-076, NAV-141, D-33, D-35).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct GoCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.folder("Documents/a")
        fixture.folder("Documents/a/b")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: NAV-070 … NAV-072

    @Test func backForwardAndUpFollowTheHistory() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.goBack).isEnabled)
        #expect(!fixture.state(.goForward).isEnabled)
        await tab.navigate(to: fixture.location("Documents/a/b"))
        #expect(fixture.state(.goBack).isEnabled)
        await fixture.perform(.goBack)
        #expect(tab.location.folderURL?.lastPathComponent == "Documents")
        #expect(fixture.state(.goForward).isEnabled)
        await fixture.perform(.goForward)
        #expect(tab.location.folderURL?.lastPathComponent == "b")
        await fixture.perform(.goUp)
        #expect(tab.location.folderURL?.lastPathComponent == "a")
        #expect(tab.history.back.count == 2, "Up adds one history entry")
    }

    @Test func upIsDisabledOnThisMacHomeAndTrash() async throws {
        let fixture = try await CommandFixture.make()
        for location in [Location.thisMac, .home, .trash] {
            try await fixture.openWindow(at: location)
            #expect(!fixture.state(.goUp).isEnabled, "\(location)")
            #expect(!fixture.state(.goEnclosingInNewTab).isEnabled)
        }
    }

    @Test func enclosingFolderInNewTabSelectsTheChild() async throws {
        let (fixture, window, tab) = try await setup()
        await tab.navigate(to: fixture.location("Documents/a/b"))
        #expect(await fixture.perform(.goEnclosingInNewTab) == .performed)
        #expect(tab.location.folderURL?.lastPathComponent == "b", "the current tab is unchanged")
        let newTab = try #require(window.activeTab)
        #expect(newTab !== tab)
        #expect(newTab.location.folderURL?.lastPathComponent == "a")
        #expect(newTab.history.current.viewState.selection == [fixture.id("Documents/a/b")])
    }

    // MARK: NAV-076, D-33

    @Test func destinationsNavigateTheActiveTab() async throws {
        let (fixture, _, tab) = try await setup()
        let folders: [(CommandID, String)] = [
            (.goDesktop, "Desktop"), (.goDocuments, "Documents"), (.goDownloads, "Downloads"), (.goPictures, "Pictures"),
            (.goMusic, "Music"), (.goMovies, "Movies"), (.goLibrary, "Library"),
        ]
        for (command, name) in folders {
            #expect(await fixture.perform(command) == .performed)
            #expect(tab.location.folderURL?.commandPath == fixture.folderURL(name).commandPath, "\(command)")
        }
        await fixture.perform(.goHomeFolder)
        #expect(tab.location.folderURL?.commandPath == fixture.folderURL("").commandPath)
        let virtual: [(CommandID, Location)] = [
            (.goHome, .home), (.goThisMac, .thisMac), (.goNetwork, .network), (.goTrash, .trash), (.goLibraries, .libraries),
            (.goGallery, .gallery), (.goApplications, .special(.applications)), (.goUtilities, .special(.utilities)), (.goRecents, .home),
            (.goTags, .allTags),
        ]
        for (command, location) in virtual {
            await fixture.perform(command)
            #expect(tab.location == location, "\(command)")
        }
        await fixture.perform(.goTags, payload: .tag(TagRef(name: "Red", color: .red)))
        #expect(tab.location == .tag(TagRef(name: "Red", color: .red)))
    }

    @Test func commandOpensTheDestinationInANewTab() async throws {
        let (fixture, window, tab) = try await setup()
        await fixture.perform(.goDownloads, modifiers: [.command])
        #expect(tab.location.folderURL?.lastPathComponent == "Documents")
        #expect(window.tabs.count == 2)
    }

    @Test func destinationsWithoutAWindowOpenOne() async throws {
        let fixture = try await CommandFixture.make()
        await fixture.perform(.goDownloads, surface: .dockMenu)
        #expect(fixture.app.windows.first?.activeTab?.location.folderURL?.lastPathComponent == "Downloads")
    }

    @Test func iCloudDriveIsDisabledWithoutIt() async throws {
        let (fixture, _, _) = try await setup()
        #expect(!fixture.state(.goICloudDrive).isEnabled)
        #expect(!fixture.state(.goCloudStorage).isEnabled)
    }

    @Test func airDropOpensTheAirDropWindow() async throws {
        let (fixture, _, _) = try await setup()
        await fixture.perform(.goAirDrop)
        #expect(fixture.fakes.applications.opened == [GoCommands.airDropApplication])
    }

    // MARK: NAV-074, NAV-141, NAV-064

    @Test func historyEntriesJumpAndCheckTheCurrentEntry() async throws {
        let (fixture, _, tab) = try await setup()
        await tab.navigate(to: fixture.location("Documents/a"))
        await tab.navigate(to: fixture.location("Documents/a/b"))
        let entries = await fixture.handlers.menus.entries(for: .history, parent: .goHistory, in: fixture.context())
        #expect(entries.count == 3)
        #expect(entries.first?.check == .on, "the current entry is checked (forward entries above it)")
        guard case .historyEntry(let first)? = entries.last?.payload else {
            Issue.record("expected history payloads")
            return
        }
        #expect(fixture.state(.goHistory, payload: .historyEntry(tab.history.current.id)).isChecked)
        await fixture.perform(.goHistory, payload: .historyEntry(first))
        #expect(tab.location.folderURL?.lastPathComponent == "Documents")
    }

    @Test func recentFoldersNavigateAndClearMenuEmptiesThem() async throws {
        let (fixture, _, tab) = try await setup()
        let downloads = fixture.folderURL("Downloads")
        _ = await fixture.app.stores.recentItems.recordNavigation(to: downloads, origin: .user)
        let entries = await fixture.handlers.menus.entries(for: .recentFolders, parent: .goRecentFolders, in: fixture.context())
        #expect(entries.contains { $0.payload == .url(downloads) })
        #expect(entries.last?.command == .goClearRecentFolders)
        await fixture.perform(.goRecentFolders, payload: .url(downloads))
        #expect(tab.location.folderURL?.lastPathComponent == "Downloads")
        await fixture.perform(.goClearRecentFolders)
        #expect(await fixture.app.stores.recentItems.recentFolders().isEmpty)
    }

    @Test func pinnedFoldersListTheQuickAccessPins() async throws {
        let (fixture, _, tab) = try await setup()
        let entries = await fixture.handlers.menus.entries(for: .pinnedFolders, parent: .goPinnedFolders, in: fixture.context())
        #expect(entries.contains { $0.title == "Desktop" })
        let desktop = try #require(entries.first { $0.title == "Desktop" }?.payload)
        await fixture.perform(.goPinnedFolders, payload: desktop)
        #expect(tab.location.folderURL?.lastPathComponent == "Desktop")
    }

    // MARK: D-35

    @Test func goToFolderResolvesTheTypedPath() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.dialogs.goToFolderText = "~/Downloads"
        #expect(await fixture.perform(.goGoToFolder) == .performed)
        guard case .goToFolder(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the sheet")
            return
        }
        #expect(request.currentLocation.folderURL?.lastPathComponent == "Documents")
        #expect(tab.location.folderURL?.lastPathComponent == "Downloads")
        #expect(fixture.app.stores.addressHistory.entries.first?.text == "~/Downloads")
        fixture.dialogs.goToFolderText = nil
        #expect(await fixture.perform(.goGoToFolder) == .cancelled)
        await tab.goBack()
        #expect(await fixture.perform(.goGoToFolder, payload: .string("a")) == .performed, "relative to the current folder")
        #expect(tab.location.folderURL?.lastPathComponent == "a")
    }

    // MARK: DEV-044

    @Test func connectToServerMountsAndOpensTheShare() async throws {
        let (fixture, _, tab) = try await setup()
        let share = try #require(URL(string: "smb://nas/media"))
        fixture.fakes.mounter.setMountPoint(fixture.folderURL("Downloads"), for: share)
        fixture.dialogs.connectToServerResult = ConnectToServerResult(url: share, reconnectsAtLogin: true, usesOtherCredentials: false)
        #expect(fixture.state(.networkConnectToServer).isEnabled)
        #expect(await fixture.perform(.networkConnectToServer) == .performed)
        #expect(fixture.fakes.mounter.mounted == [share])
        #expect(tab.location.folderURL?.lastPathComponent == "Downloads")
        #expect(fixture.app.stores.networkLocations.recentServers.first == share)
        #expect(fixture.app.stores.networkLocations.mappingsToReconnect.first?.url == share)
        fixture.dialogs.connectToServerResult = nil
        #expect(await fixture.perform(.networkConnectToServer) == .cancelled)
        fixture.fakes.mounter.setFailure(ExplorerError.network(.userCancelled))
        fixture.dialogs.connectToServerResult = ConnectToServerResult(url: share, reconnectsAtLogin: false, usesOtherCredentials: false)
        #expect(await fixture.perform(.networkConnectToServer) == .cancelled)
    }

    @Test func connectUsingDifferentCredentialsAsksForThemAgain() async throws {
        // DEV-044: the authentication dialog always appears and a new session opens.
        let (fixture, _, _) = try await setup()
        let share = try #require(URL(string: "smb://nas/media"))
        fixture.fakes.mounter.setMountPoint(fixture.folderURL("Downloads"), for: share)
        fixture.dialogs.connectToServerResult = ConnectToServerResult(url: share, reconnectsAtLogin: false, usesOtherCredentials: false)
        #expect(await fixture.perform(.networkConnectToServer) == .performed)
        #expect(fixture.fakes.mounter.mountedWithDifferentCredentials.isEmpty)
        fixture.dialogs.connectToServerResult = ConnectToServerResult(url: share, reconnectsAtLogin: false, usesOtherCredentials: true)
        #expect(await fixture.perform(.networkConnectToServer) == .performed)
        #expect(fixture.fakes.mounter.mountedWithDifferentCredentials == [share])
    }

    @Test func connectToServerOpensTheFolderBelowTheShare() async throws {
        let (fixture, _, tab) = try await setup()
        let address = try #require(URL(string: "smb://nas/media/Projects/2026"))
        fixture.fakes.mounter.setMountPoint(fixture.folderURL("Downloads"), for: address)
        fixture.folder("Downloads/Projects/2026")
        fixture.dialogs.connectToServerResult = ConnectToServerResult(url: address, reconnectsAtLogin: false, usesOtherCredentials: false)
        #expect(await fixture.perform(.networkConnectToServer) == .performed)
        #expect(tab.location.folderURL?.commandPath == fixture.folderURL("Downloads/Projects/2026").commandPath)
    }

    @Test func connectToServerOpensRemoteAccessAddressesInTheirApp() async throws {
        // DEVICES-G5: vnc://, rdp:// and ssh:// open Screen Sharing, the RDP client or Terminal.
        let (fixture, _, tab) = try await setup()
        let before = tab.location
        for text in ["vnc://studio.local", "ssh://alex@build.local"] {
            let address = try #require(URL(string: text))
            fixture.dialogs.connectToServerResult = ConnectToServerResult(url: address, reconnectsAtLogin: true, usesOtherCredentials: false)
            #expect(await fixture.perform(.networkConnectToServer) == .performed)
        }
        #expect(fixture.network.state.current.openedAddresses.map(\.absoluteString) == ["vnc://studio.local", "ssh://alex@build.local"])
        #expect(fixture.fakes.mounter.mounted.isEmpty, "remote access never mounts")
        #expect(fixture.app.stores.networkLocations.mappedDrives.isEmpty, "and saves no mapping")
        #expect(tab.location == before)
    }
}
