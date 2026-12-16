import ExplorerCore
import ExplorerModelTestSupport
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct AddressNavigationTests {
    // MARK: NAV-053

    @Test func driveLettersFollowTheSettingThenMountOrder() async throws {
        let fixture = try await ModelFixture.make()
        let usbUUID = "7C1F8A2E-5B7D-4E61-9A43-0F2D6B8C9E11"
        let backupUUID = "0D4E6F81-2A3B-4C5D-8E9F-102132435465"
        let usb = FakeVolumeEvents.volume(name: "USB", mountPoint: "/Volumes/USB", uuid: usbUUID)
        let backup = FakeVolumeEvents.volume(name: "Backup", mountPoint: "/Volumes/Backup", uuid: backupUUID)
        let card = FakeVolumeEvents.volume(name: "Card", mountPoint: "/Volumes/Card", uuid: nil, kind: .memoryCard)
        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [usb, backup, card])))
        try await eventuallyOnMain { fixture.app.volumes == VolumeList(volumes: [usb, backup, card]) }
        var letters = fixture.app.driveLetters()
        #expect(letters["C"]?.modelPath == "/")
        #expect(letters["D"]?.modelPath == "/Volumes/USB")
        #expect(letters["E"]?.modelPath == "/Volumes/Backup")
        #expect(letters["F"]?.modelPath == "/Volumes/Card")
        try await fixture.set(["C": AppSettings.startupVolumeToken, "K": backupUUID, "D": usbUUID], for: AppSettings.Keys.advancedDriveLetters)
        letters = fixture.app.driveLetters()
        #expect(letters["K"]?.modelPath == "/Volumes/Backup")
        #expect(letters["D"]?.modelPath == "/Volumes/USB")
        #expect(letters["E"]?.modelPath == "/Volumes/Card", "unassigned volumes take the first free letters")
    }

    // MARK: NAV-043

    @Test func providedFoldersAndTheResolverContext() async throws {
        let fixture = try await ModelFixture.make { fakes, root in
            fakes.cloudRoots.set(roots: [Location.VolumeSnapshot.CloudRoot(path: root + "/Users/alex/Library/CloudStorage/OneDrive-Personal", name: "OneDrive")],
                                 iCloudDrive: nil)
        }
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let folders = fixture.app.providedFolders()
        #expect(folders[.sendTo]?.lastPathComponent == "SendTo")
        #expect(folders[.templates]?.lastPathComponent == "Templates")
        #expect(folders[.savedSearches]?.modelPath == fixture.home + "/Library/Saved Searches")
        #expect(folders[.screenshots] != nil)
        try await eventuallyOnMain { fixture.app.cloudRoots.count == 1 }
        #expect(fixture.app.providedFolders()[.oneDrive]?.lastPathComponent == "OneDrive-Personal")
        #expect(fixture.app.providedFolders()[.iCloudDrive] == nil)

        let share = FakeVolumeEvents.volume(name: "share", mountPoint: "/Volumes/share", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/share"), volumeClass: .network)
        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [share])))
        try await eventuallyOnMain { fixture.app.volumes == VolumeList(volumes: [share]) }
        let context = fixture.app.addressContext(for: tab)
        #expect(context.currentLocation.isSameLocation(as: fixture.location("Documents")))
        #expect(context.homeDirectory.modelPath == fixture.home)
        #expect(context.volumes["share"]?.modelPath == "/Volumes/share")
        #expect(context.mountedShares.count == 1)
        #expect(context.computerName == "Test Mac")
        #expect(fixture.app.addressContext(for: nil).currentLocation == .home)
    }

    // MARK: NAV-040 … NAV-052

    @Test func typedPathsNavigateAndAreRecorded() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Projects")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let text = fixture.home + "/Documents/Projects"
        let resolution = await tab.resolveAddress(text)
        guard case .navigate(let location, _, _) = resolution else {
            Issue.record("expected a navigation, got \(resolution)")
            return
        }
        #expect(location.folderURL?.modelPath == text)
        #expect(await tab.perform(resolution, recordsHistoryText: text) == .navigated)
        #expect(tab.location.isSameLocation(as: fixture.location("Documents/Projects")))
        try await eventuallyOnMain { fixture.app.stores.addressHistory.entries.first?.text == text }

        let up = await tab.resolveAddress("..")
        #expect(await tab.perform(up) == .navigated)
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")))
        #expect(await tab.perform(.reload) == .navigated)
    }

    @Test func filesOpenAndUnknownPathsReportNotFound() async throws {
        let fixture = try await ModelFixture.make()
        let file = fixture.files(["Report.pdf"], in: "Documents")[0]
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let opened = await tab.resolveAddress(file.url.path(percentEncoded: false))
        #expect(await tab.perform(opened) == .opened)
        #expect(fixture.fakes.applications.opened == [file.url])

        let missing = await tab.resolveAddress(fixture.home + "/Nowhere/Else")
        guard case .notFound = await tab.perform(missing) else {
            Issue.record("expected the can't-find error for \(missing)")
            return
        }
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")), "the address bar keeps the text; nothing navigates")
    }

    @Test func servicesOutsideTheModelGoToTheHandler() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let terminal = AddressResolution.openTerminal(folder: fixture.url("Documents"))
        #expect(await tab.perform(terminal) == .needsHandler(terminal))
        let web = AddressResolution.openURL(try #require(URL(string: "https://example.com")))
        #expect(await tab.perform(web) == .needsHandler(web))
        #expect(await tab.perform(.newWindow(fixture.location("Music"))) == .navigated)
        #expect(fixture.app.windows.count == 2)
    }
}
