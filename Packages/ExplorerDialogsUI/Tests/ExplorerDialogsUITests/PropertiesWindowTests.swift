import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The Properties window framework (PANE-107, CMD-451, CMD-452, A11Y-G015, D-48).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PropertiesWindowTests {
    @Test func fileWindowHasTheFileTabsAndTitle() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/Report.txt", typeDescription: "Plain Text Document")
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        #expect(controller.tabIDs == [.general, .security, .details, .previousVersions])
        #expect(controller.window?.title == withLanguage("en") { loc("properties.title \("Report.txt")") })
        #expect(withLanguage("en") { loc("properties.title \("Report.txt")") } == "Report.txt Properties")
        #expect(withLanguage("de") { loc("properties.title \("Report.txt")") } == "Eigenschaften von Report.txt")
        let presentation = try #require(fixture.host.presentations.last)
        #expect(presentation.placement == .window)
    }

    @Test func folderWindowHasSharingAndCustomizeAndNoDetails() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder("Projects")
        let controller = try await fixture.open([url])
        #expect(controller.tabIDs == [.general, .sharing, .security, .previousVersions, .customize])
    }

    @Test func foldersOnNetworkVolumesHaveNoSharingTab() async throws {
        let fixture = try await PropertiesFixture.make()
        let server = FakeVolumeEvents.volume(name: "Team", mountPoint: "/Volumes/Team", uuid: "SMB-1", kind: .network, fileSystemType: "smbfs",
                                             remountURL: URL(string: "smb://nas.local/Team"), volumeClass: .network)
        try await fixture.setVolumes([server])
        let folder = fixture.fileSystem.addFolder("/Volumes/Team/Plans").url
        let controller = try await fixture.open([folder])
        #expect(!controller.tabIDs.contains(.sharing))
    }

    @Test func volumeWindowUsesTheVolumeGeneralTab() async throws {
        let fixture = try await PropertiesFixture.make()
        let volume = FakeVolumeEvents.volume(name: "Backup", mountPoint: "/Volumes/Backup", uuid: "UUID-1", kind: .usbDrive)
        try await fixture.setVolumes([volume])
        fixture.fileSystem.addFolder("/Volumes/Backup")
        let controller = try await fixture.open([volume.mountPoint])
        #expect(controller.model.kind == .volume)
        // Without a BSD name there is no disk to describe, so the Hardware tab is omitted.
        #expect(controller.tabIDs == [.general, .tools, .sharing, .security, .previousVersions, .customize])
        #expect(controller.tab(.general) is VolumeGeneralTab)
    }

    @Test func localVolumesHaveTheWindowsVolumeTabs() async throws {
        let fixture = try await PropertiesFixture.make()
        var volume = FakeVolumeEvents.volume(name: "Backup", mountPoint: "/Volumes/Backup", uuid: "UUID-3", kind: .usbDrive)
        volume.bsdName = "disk6s1"
        try await fixture.setVolumes([volume])
        fixture.fileSystem.addFolder("/Volumes/Backup")
        let controller = try await inLanguage("de") { try await fixture.open([volume.mountPoint]) }
        #expect(controller.tabIDs == [.general, .tools, .hardware, .sharing, .security, .previousVersions, .customize])
        #expect(controller.tabTitles == ["Allgemein", "Tools", "Hardware", "Freigabe", "Sicherheit", "Vorgängerversionen", "Anpassen"])
        #expect(!controller.tabTitles.contains { $0.contains("Kontingent") || $0.contains("ReadyBoost") })
    }

    @Test func networkVolumesHaveNoDiskOrSharingTabs() async throws {
        let fixture = try await PropertiesFixture.make()
        var server = FakeVolumeEvents.volume(name: "Team", mountPoint: "/Volumes/Team", uuid: "SMB-2", kind: .network, fileSystemType: "smbfs",
                                             remountURL: URL(string: "smb://nas.local/Team"), volumeClass: .network)
        server.bsdName = nil
        try await fixture.setVolumes([server])
        fixture.fileSystem.addFolder("/Volumes/Team")
        let controller = try await fixture.open([server.mountPoint])
        #expect(controller.tabIDs == [.general, .security, .previousVersions])
    }

    @Test func exFATVolumesHaveNoSecurityTab() async throws {
        let fixture = try await PropertiesFixture.make()
        let volume = FakeVolumeEvents.volume(name: "Stick", mountPoint: "/Volumes/Stick", uuid: "UUID-2", fileSystemType: "exfat")
        try await fixture.setVolumes([volume])
        fixture.fileSystem.addFolder("/Volumes/Stick")
        let controller = try await fixture.open([volume.mountPoint])
        #expect(!controller.tabIDs.contains(.security))
    }

    @Test func multipleItemsShowGeneralSecurityAndDetails() async throws {
        let fixture = try await PropertiesFixture.make()
        let a = fixture.file("Documents/a.txt")
        let b = fixture.file("Documents/b.txt")
        let controller = try await fixture.open([a, b])
        #expect(controller.model.kind == .multiple)
        #expect(controller.tabIDs == [.general, .security, .details])
        let other = fixture.file("Downloads/c.txt")
        let mixed = try await fixture.open([a, other])
        #expect(mixed.tabIDs == [.general, .details])
    }

    @Test func applyIsDisabledUntilSomethingChanges() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt")
        let controller = try await fixture.open([url])
        #expect(!controller.applyButton.isEnabled)
        #expect(controller.okButton.isEnabled)
        #expect(controller.okButton.keyEquivalent == "\r")
        #expect(controller.cancelButton.keyEquivalent == "\u{1b}")
        controller.model.changes.hidden = true
        #expect(controller.applyButton.isEnabled)
        controller.model.changes = PropertiesChanges()
        #expect(!controller.applyButton.isEnabled)
    }

    @Test func okAppliesAndClosesCancelDiscards() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt")
        let controller = try await fixture.open([url])
        controller.model.changes.hidden = true
        let outcome = await controller.ok()
        #expect(outcome == .applied)
        try await fixture.waitForIntents(1)
        #expect(fixture.intents.map(\.summary) == ["attributes attributes.hidden itemsOnly"])
        #expect(controller.isClosed)
        #expect(fixture.windows.controllers.isEmpty)

        let second = try await fixture.open([url])
        second.model.changes.locked = true
        second.cancel()
        #expect(second.isClosed)
        #expect(fixture.intents.count == 1)
    }

    @Test func applyKeepsTheWindowOpenAndClearsTheEdits() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt")
        let controller = try await fixture.open([url])
        controller.model.changes.comment = "Draft"
        let outcome = await controller.apply()
        #expect(outcome == .applied)
        #expect(!controller.isClosed)
        #expect(!controller.model.hasPendingChanges)
        #expect(fixture.intents.map(\.summary) == ["write comments"])
        #expect(fixture.base.announcements.contains { $0.0 == loc("accessibility.properties.changesApplied") })
    }

    @Test func commandWWithPendingChangesAsksToDiscard() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt")
        let controller = try await fixture.open([url])
        controller.model.changes.stationery = true
        #expect(controller.handle(.close))
        try await fixture.answerAlert("cancel", of: controller.model)
        try await Task.sleep(for: .milliseconds(20))
        #expect(!controller.isClosed)
        #expect(controller.handle(.close))
        try await fixture.answerAlert("discard", of: controller.model)
        try await eventuallyOnMain("closed") { controller.isClosed }
        #expect(fixture.intents.isEmpty)
    }

    @Test func commandWWithoutChangesClosesAtOnce() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await fixture.open([fixture.file("Documents/notes.txt")])
        let event = keyEvent("w", keyCode: 13, modifiers: .command)
        #expect(controller.window?.performKeyEquivalent(with: event) == true)
        #expect(controller.isClosed)
    }

    @Test func tabKeysSwitchTabsAndWrap() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await fixture.open([fixture.file("Documents/notes.txt")])
        let window = try #require(controller.window as? PropertiesWindow)
        #expect(controller.selectedTab == .general)
        #expect(window.performKeyEquivalent(with: keyEvent("}", keyCode: 30, modifiers: [.command, .shift])))
        #expect(controller.selectedTab == .security)
        #expect(window.performKeyEquivalent(with: keyEvent("{", keyCode: 33, modifiers: [.command, .shift])))
        #expect(controller.selectedTab == .general)
        #expect(controller.handle(.previousTab))
        #expect(controller.selectedTab == .previousVersions)
        #expect(controller.handle(.nextTab))
        #expect(controller.selectedTab == .general)
        #expect(window.performKeyEquivalent(with: keyEvent("2", keyCode: 19, modifiers: .command)))
        #expect(controller.selectedTab == .security)
        // ⌘9 with four tabs does nothing but is still consumed (never reaches the browser tabs).
        #expect(window.performKeyEquivalent(with: keyEvent("9", keyCode: 25, modifiers: .command)))
        #expect(controller.selectedTab == .security)
    }

    @Test func controlTabIsRecognized() {
        #expect(PropertiesWindowKey(keyEvent("\t", keyCode: 48, modifiers: .control)) == .nextTab)
        #expect(PropertiesWindowKey(keyEvent("\u{19}", keyCode: 48, modifiers: [.control, .shift])) == .previousTab)
        #expect(PropertiesWindowKey(keyEvent("\t", keyCode: 48)) == nil)
        #expect(PropertiesWindowKey(keyEvent("1", keyCode: 18, modifiers: .command)) == .selectTab(1))
        #expect(PropertiesWindowKey(keyEvent("0", keyCode: 29, modifiers: .command)) == nil)
    }

    @Test func requestedTabIsSelected() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await fixture.open([fixture.file("Documents/notes.txt")], tab: .previousVersions)
        #expect(controller.selectedTab == .previousVersions)
    }

    @Test func openingTheSameItemsAgainReusesTheWindow() async throws {
        let fixture = try await PropertiesFixture.make()
        let a = fixture.file("Documents/a.txt")
        let b = fixture.file("Documents/b.txt")
        let first = try await fixture.open([a, b])
        let second = try await fixture.open([b, a], tab: .details)
        #expect(first === second)
        #expect(second.selectedTab == .details)
        #expect(fixture.windows.controllers.count == 1)
        #expect(PropertiesWindows.key(for: [a, b]) == PropertiesWindows.key(for: [b, a]))
    }

    @Test func renameUpdatesTheTitleAndDeletionDisablesApply() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/old.txt")
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        try await eventuallyOnMain("identity watched") { fixture.fakes.watcher.identitySubscriptionCount(for: url.path(percentEncoded: false)) == 1 }
        let renamed = fixture.file("Documents/new.txt")
        await controller.model.handle(.renamed(renamed))
        #expect(controller.window?.title.contains("new.txt") == true)
        await controller.model.handle(.deleted)
        #expect(controller.model.itemNoLongerExists)
        #expect(!controller.okButton.isEnabled)
        #expect(!controller.applyButton.isEnabled)
        #expect(!controller.missingBanner.isHidden)
        #expect(withLanguage("de") { loc("properties.itemNoLongerExists") } == "Das Objekt existiert nicht mehr.")
    }

    @Test func closingStopsTheLiveSizeWalkAndTheWatch() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder("Big")
        fixture.dataSource.holdSizeStreams()
        let controller = try await fixture.open([url])
        try await eventuallyOnMain("size stream open") { fixture.dataSource.hasOpenSizeStream(for: url) }
        #expect(controller.model.isCalculatingSize)
        controller.cancel()
        try await eventuallyOnMain("size stream released") { !fixture.dataSource.hasOpenSizeStream(for: url) }
        #expect(!controller.model.isSizeWalkActive)
    }

    @Test func thisMacOpensTheAboutWindowAndTrashOpensSettings() async throws {
        let fixture = try await PropertiesFixture.make()
        var trashSettings = 0
        fixture.windows.showTrashSettings = { trashSettings += 1 }
        #expect(await fixture.windows.open(PropertiesRequest(items: [], location: .trash)) == nil)
        #expect(trashSettings == 1)
        #expect(await fixture.windows.open(PropertiesRequest(items: [], location: .thisMac)) == nil)
        let about = try #require(fixture.windows.aboutThisMac)
        await about.pendingLoad?.value
        #expect(about.content != nil)
    }

    @Test func tabTitlesAreLocalized() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder("Projects")
        let controller = try await inLanguage("de") { try await fixture.open([url]) }
        #expect(controller.tabTitles == ["Allgemein", "Freigabe", "Sicherheit", "Vorgängerversionen", "Anpassen"])
        #expect(controller.tabView.tabViewItems.map(\.label) == controller.tabTitles)
    }
}
