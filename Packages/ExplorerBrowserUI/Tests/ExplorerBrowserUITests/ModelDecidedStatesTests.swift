import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// SEARCH-G014, DEV-030, DEV-052, VIEW-029, VIEWS-G285: what the views show for states and texts
/// the Model decides (a tag no longer used, a phone in MTP mode, a server that stopped
/// responding, folder sizes being measured) and the signpost of a released tab view.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ModelDecidedStatesTests {
    // MARK: SEARCH-G014

    @Test func aTagNoLongerUsedSaysSoAndOffersShowAllTags() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fakes.tagUsage.set([.init(name: "Red", itemCount: 1)])
        let controller = try await fixture.open("Documents")
        let tab = fixture.tab
        Task { await tab.navigate(to: .tag(TagRef(name: "Red", color: .red))) }
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        let item = FileItem(url: URL(filePath: fixture.home + "/Documents/a.pdf"), kind: .file, tags: [FinderTag(name: "Red")])
        fixture.fakes.search.send(.added([.init(item: item, sources: [.spotlight])]))
        fixture.fakes.search.send(.finished(.init(hitCount: 1)))
        try await eventuallyOnMain("the tagged item is shown") { tab.contents.snapshot.count == 1 && controller.contentState.showsItems }

        // The tag is removed from its last item elsewhere: the view says the tag is no longer
        // used instead of "There are no items with the tag …".
        fixture.fakes.tagUsage.set([])
        fixture.fakes.search.send(.removed([item.id]))
        try await eventuallyOnMain("the no-longer-used state") {
            if case .pageEmpty(let title, _, _, _) = controller.stateView.state { return title == tab.tagNoLongerUsedMessage }
            return false
        }
        let message = try #require(tab.tagNoLongerUsedMessage)
        #expect(message == TagLocationProvider.noLongerUsedMessage(tagName: "Red"))
        #expect(controller.stateView.state.actions == [.showAllTags])
        #expect(controller.stateView.emptyStateView?.content.title == message)
        LocalizationOverride.$language.withValue("en") {
            #expect(TagLocationProvider.noLongerUsedMessage(tagName: "Red") == "The tag “Red” is no longer used on this Mac.")
            #expect(ContentStateAction.showAllTags.title() == "Show All Tags")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(TagLocationProvider.noLongerUsedMessage(tagName: "Rot") == "Das Tag „Rot“ wird auf diesem Mac nicht mehr verwendet.")
            #expect(ContentStateAction.showAllTags.title() == TagLocationProvider.showAllTagsTitle)
        }

        // Show All Tags opens All Tags.
        let button = try #require(controller.stateView.firstButton)
        button.performClick(nil)
        try await eventuallyOnMain("All Tags opens") { tab.location == .allTags }
    }

    // MARK: DEV-030

    @Test func aPhoneInMTPModeExplainsHowToSwitchToPTP() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.app.devices.activate()
        // The phone is reported once the device browser runs (its events reach the model).
        try await eventuallyOnMain("the phone is known") {
            if fixture.app.devices.mtpDevices.isEmpty {
                fixture.fakes.deviceBrowser.setMTPDevices([.init(id: "0x14200000", name: "Pixel 9", vendorID: 0x18D1, productID: 0x4EE1)])
            }
            return !fixture.app.devices.mtpDevices.isEmpty
        }
        let phone = try #require(fixture.app.devices.mtpDevices.first)
        let id = DevicesModel.deviceID(of: phone)
        let controller = try await fixture.open(location: .device(id, innerPath: ""))
        let message = try #require(fixture.tab.deviceEmptyStateMessage)
        try await eventuallyOnMain("the MTP message replaces “This folder is empty.”") {
            if case .pageEmpty(let title, _, _, _) = controller.stateView.state { return title == message }
            return false
        }
        #expect(controller.stateView.emptyStateView?.content.title == message)
        #expect(controller.stateView.state.content.symbol == DevicesModel.phoneSymbol)
        #expect(controller.stateView.state.actions.isEmpty)
        let tab = fixture.tab
        LocalizationOverride.$language.withValue("en") {
            #expect(tab.deviceEmptyStateMessage == "Switch your phone to “Transfer photos (PTP)” to see its photos here, or use a file transfer app.")
            #expect(BrowserContentState.pageEmptyState(of: tab)?.content.title == tab.deviceEmptyStateMessage)
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(tab.deviceEmptyStateMessage
                == "Stelle dein Telefon auf „Fotos übertragen (PTP)“ um, um seine Fotos hier zu sehen, oder verwende eine App zur Dateiübertragung.")
        }
    }

    // MARK: DEV-052

    @Test func aServerThatStoppedRespondingOffersTryAgainAndDisconnect() async throws {
        let fixture = try await BrowserFixture.make()
        let share = FakeVolumeEvents.volume(name: "Projects", mountPoint: "/Volumes/Projects", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/Projects"), volumeClass: .network)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [share])))
        try await eventuallyOnMain("the share is mounted") { fixture.app.volumes.volumes.contains { $0.name == "Projects" } }
        fixture.fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: "/Volumes/Projects", directoryHint: .isDirectory), name: "Projects",
                                                fileSystemType: "smbfs", isLocal: false, volumeClass: .network))
        fixture.fileSystem.addFolder("/Volumes/Projects/Plans")
        fixture.fileSystem.holdListing(of: "/Volumes/Projects/Plans")
        defer { fixture.fileSystem.releaseHold(of: "/Volumes/Projects/Plans") }
        let recorder = fixture.record([.driveEject])

        let window = await fixture.app.openWindow(at: .folder(URL(filePath: "/Volumes/Projects/Plans", directoryHint: .isDirectory)))
        let controller = try await fixture.present(window)
        let tab = fixture.tab
        try await eventuallyOnMain("the folder answers its stat") { fixture.fileSystem.callCount("volumeInfo") > 0 }
        await fixture.settle()
        let configuration = LocationLoadConfiguration()
        fixture.fakes.scheduler.advance(by: configuration.networkTimeout + 1)
        await fixture.settle()
        fixture.fakes.scheduler.advance(by: configuration.listingTimeout)
        try await eventuallyOnMain("the not-responding placeholder") {
            if case .placeholder(_, _, let actions, _) = controller.stateView.state { return actions.count == 2 }
            return false
        }
        guard case .placeholder(let title, _, let actions, _) = controller.stateView.state else {
            Issue.record("no placeholder: \(controller.stateView.state)")
            return
        }
        #expect(title.contains("nas.local"))
        let mountPoint = try #require(tab.unresponsiveServerVolume?.mountPoint)
        #expect(actions == [.tryAgain, .disconnect(mountPoint)])
        let titles = controller.stateView.emptyStateView?.buttons.map(\.title) ?? []
        #expect(titles == [NavigationTexts.tryAgainTitle, CommandCatalog.title(of: .networkDisconnect)])
        LocalizationOverride.$language.withValue("en") {
            #expect(ContentStateAction.disconnect(mountPoint).title() == "Disconnect")
            #expect(ContentStateAction.tryAgain.title(placeholderTitle: NavigationTexts.tryAgainTitle) == "Try Again")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(ContentStateAction.disconnect(mountPoint).title() == "Trennen")
        }

        // [Disconnect] ejects the share.
        let disconnect = try #require(controller.stateView.emptyStateView?.buttons.last)
        disconnect.performClick(nil)
        try await eventuallyOnMain("Eject runs for the share") { recorder.commands == [.driveEject] }
        let context = try #require(recorder.performed.first?.1)
        #expect(context.items.isEmpty)
        #expect(context.clickedLocation?.folderURL?.browserPath == "/Volumes/Projects")
    }

    // MARK: VIEW-029

    /// The Size cell of a row of the open Details view.
    private func sizeCell(_ fixture: BrowserFixture, _ name: String) -> ValueCellView? {
        guard let details = fixture.details, let row = details.tree.firstRow(of: fixture.rowID(name)),
              let column = fixture.outline.tableColumns.firstIndex(where: { $0.identifier.rawValue == PropertyKey.size.rawValue }) else { return nil }
        return fixture.outline.view(atColumn: column, row: row, makeIfNecessary: true) as? ValueCellView
    }

    @Test func theSizeCellSaysCalculatingWhileAPackageIsMeasuredAndShowsADashForDatalessFolders() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewCalculateFolderSizes.name: .bool(true)])
        let documents = fixture.home + "/Documents"
        fixture.fileSystem.add(FileItem(url: URL(filePath: documents + "/Tool.app", directoryHint: .isDirectory), kind: .package, typeDescription: "Application"))
        fixture.fileSystem.addFile(documents + "/Tool.app/Contents/MacOS/Tool", size: 2_097_152)
        fixture.fileSystem.addFolder(documents + "/Cloud", flags: [.dataless])
        fixture.fileSystem.addFile(documents + "/note.txt", size: 100)
        let gate = fixture.fakes.folderSizes.hold(documents + "/Tool.app")
        defer { gate.open() }
        try await fixture.open("Documents")
        #expect(fixture.details != nil)

        try await eventuallyOnMain("the package says Calculating…") { self.sizeCell(fixture, "Tool.app")?.label.stringValue == SizeFormatter.calculatingText }
        let tool = try #require(sizeCell(fixture, "Tool.app"))
        #expect(tool.accessibilityLabel() == AccessibleControlLabel.removingEllipsis(SizeFormatter.calculatingText))
        #expect(tool.accessibilityLabel()?.contains("…") == false)
        try await eventuallyOnMain("the dataless folder shows a dash") { self.sizeCell(fixture, "Cloud")?.label.stringValue == ValueFormatter.unavailableText }
        let cloud = try #require(sizeCell(fixture, "Cloud"))
        #expect(cloud.accessibilityLabel() == loc("details.accessibility.sizeUnavailable"))
        #expect(!fixture.fakes.folderSizes.startedWalks.contains(fixture.id("Documents/Cloud").rawValue))
        LocalizationOverride.$language.withValue("en") {
            #expect(SizeFormatter.calculatingText == "Calculating…")
            #expect(ValueFormatter.unavailableText == "—")
            #expect(loc("details.accessibility.sizeUnavailable") == "Not available")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(SizeFormatter.calculatingText.replacingOccurrences(of: "\u{00A0}", with: " ") == "Wird berechnet …")
            #expect(loc("details.accessibility.sizeUnavailable") == "Nicht verfügbar")
        }

        // Once measured, the cell shows the package's size.
        gate.open()
        try await eventuallyOnMain("the measured size") {
            guard let text = self.sizeCell(fixture, "Tool.app")?.label.stringValue else { return false }
            return !text.isEmpty && text != SizeFormatter.calculatingText
        }
        #expect(fixture.tab.folderSizes.placeholderText(for: fixture.id("Documents/Tool.app")) == nil)
    }

    // MARK: VIEWS-G285

    @Test func releasingABackgroundTabsViewsEmitsTabViewReleased() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents", size: NSSize(width: 600, height: 200))
        let window = try #require(fixture.window)
        let recorder = ModelSignposts.recorder
        recorder.isRecording = true
        defer { recorder.isRecording = false }
        var tabs = [fixture.tab]
        for _ in 1..<(BrowserViewCache.backgroundLimit + 4) {
            tabs.append(window.openTab(at: fixture.location("Documents"), policy: .end, activate: true))
        }
        let cache = fixture.environment.viewCache
        for tab in tabs {
            try await fixture.waitUntilLoaded(tab)
            window.select(tab)
            _ = cache.controller(for: tab, environment: fixture.environment)
            cache.activate(tab)
        }
        let released = tabs.filter { !cache.liveTabIDs.contains($0.id) }
        #expect(!released.isEmpty)
        let events = recorder.entries.filter { $0.hasPrefix("event \(PerformanceSignposts.Event.tabViewReleased.rawValue) ") }
        for tab in released {
            #expect(events.contains { $0.contains(tab.id.uuidString) }, "no TabViewReleased for \(tab.id)")
        }
        #expect(PerformanceSignposts.Event.tabViewReleased.rawValue == "TabViewReleased")
    }
}
