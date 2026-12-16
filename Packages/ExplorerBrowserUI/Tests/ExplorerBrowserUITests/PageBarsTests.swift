import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// DEV-042, DEVICES-G1, DEV-110, DEV-028, SRCH-022, SRCH-032, SEARCH-G015, §5.5: the bars of
/// special locations.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct PageBarsTests {
    private func bars(_ fixture: BrowserFixture) throws -> PageBarsController {
        try #require(fixture.controller?.pageBars)
    }

    private func info(_ fixture: BrowserFixture, _ id: String) throws -> InfoBarView? {
        try bars(fixture).views[id] as? InfoBarView
    }

    // MARK: Network (DEV-042, §5.5)

    @Test func theNetworkPageOffersConnectToServer() async throws {
        let fixture = try await BrowserFixture.make()
        let recorder = fixture.record([.networkConnectToServer])
        let controller = try await fixture.open(location: .network)
        try await eventuallyOnMain { (try? self.info(fixture, "network.connectToServer")) != nil }
        let bar = try #require(try info(fixture, "network.connectToServer"))
        #expect(bar.superview === controller.view)
        #expect(bar.frame.minY == 0)
        #expect(bar.buttons.first?.title == CommandCatalog.title(of: .networkConnectToServer))
        bar.buttons.first?.performClick(nil)
        try await eventuallyOnMain { recorder.commands == [.networkConnectToServer] }
        // The items start below the bar.
        let container = try #require(controller.view as? BrowserContainerView)
        #expect(container.itemArea.minY == bar.frame.maxY)
        #expect(container.layoutView?.frame.minY == bar.frame.maxY)
    }

    @Test func deniedLocalNetworkAccessShowsADismissibleBanner() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fakes.networkBrowser.setAccess(.denied)
        try await fixture.open(location: .network)
        try await eventuallyOnMain("the banner appears") { (try? self.info(fixture, "network.localNetwork")) != nil }
        let banner = try #require(try info(fixture, "network.localNetwork"))
        #expect(banner.content.style == .warning)
        #expect(banner.content.text == type(of: fixture.app.network.access).bannerText)
        #expect(banner.accessibilityRole() == .group)
        // A click on the text opens Privacy & Security ▸ Local Network.
        #expect(banner.accessibilityPerformPress())
        try await eventuallyOnMain { fixture.fakes.privacy.openedCategories == [.localNetwork] }
        let close = try #require(banner.closeButton)
        close.performClick(nil)
        #expect(try info(fixture, "network.localNetwork") == nil)
        #expect(try bars(fixture).dismissed.contains("network.localNetwork"))
        // The banner goes away by itself once browsing works.
        fixture.fakes.networkBrowser.setAccess(.granted)
    }

    @Test func aComputerShowsItsHeaderWithStatusAndButtons() async throws {
        do {
            let fixture = try await BrowserFixture.make()
            fixture.fakes.networkBrowser.setHosts([.init(id: "mini", name: "Alex’s Mac mini", category: .computer, symbolName: "macmini",
                                                         hostNames: ["mini.local"], capabilities: .init(screenSharing: true))])
            let host = NetworkHost(name: "Alex’s Mac mini", hostName: "mini.local", serviceTypes: ["_smb._tcp", "_rfb._tcp"])
            let recorder = fixture.record([.networkShareScreen, .networkConnectAs])
            fixture.serve(.networkHost(host), items: [])
            try await fixture.open(location: .networkHost(host))
            let id = "network.host." + host.name.lowercased()
            try await eventuallyOnMain { (try? self.bars(fixture).views[id]) != nil }
            let header = try #require(try bars(fixture).views[id] as? PageHeaderView)
            #expect(header.content.title == "Alex’s Mac mini")
            let status = fixture.app.network.connectionStatus(of: host)
            #expect(header.content.subtitle == status.localizedDescription)
            #expect(header.buttons.map(\.title) == [CommandCatalog.title(of: .networkShareScreen), type(of: status).connectAsTitle])
            #expect(header.buttons.allSatisfy { $0.accessibilityLabel()?.contains("Alex’s Mac mini") == true })
            #expect(header.accessibilityRole() == .group)
            #expect(header.accessibilityLabel()?.hasPrefix("Alex’s Mac mini") == true)
            header.buttons.last?.performClick(nil)
            try await eventuallyOnMain { recorder.commands.contains(.networkConnectAs) }
            #expect(recorder.performed.last?.1.clickedLocation == .networkHost(host))
        }
    }

    // MARK: Libraries and devices (DEV-110, DEV-028)

    @Test func aLibraryShowsHowManyLocationsItIncludes() async throws {
        do {
            let fixture = try await BrowserFixture.make()
            let library = fixture.app.stores.libraries.createLibrary(named: "Projekte")
            let recorder = fixture.record([.toolsManageLibrary])
            fixture.serve(.library(library.id), items: [])
            try await fixture.open(location: .library(library.id))
            let id = "library." + library.id.rawValue
            try await eventuallyOnMain { (try? self.bars(fixture).views[id]) != nil }
            let header = try #require(try bars(fixture).views[id] as? PageHeaderView)
            #expect(header.content.title == "Projekte")
            #expect(header.linkButton?.title == loc("library.header.includes \(0)"))
            #expect(LocalizationOverride.$language.withValue("de") { loc("library.header.includes \(2)") } == "Umfasst: 2 Orte")
            header.linkButton?.performClick(nil)
            try await eventuallyOnMain { recorder.commands == [.toolsManageLibrary] }
        }
    }

    @Test func aCameraShowsItsHeaderWithImport() async throws {
        let fixture = try await BrowserFixture.make()
        let device = DeviceID(rawValue: "cam-1")
        fixture.fakes.deviceBrowser.setDevices([.init(id: device, name: "EOS R6", kind: .camera, isReady: true)])
        fixture.app.devices.activate()
        try await eventuallyOnMain { fixture.app.devices.devices.contains { $0.id == device } }
        fixture.serve(.device(device, innerPath: ""), items: [])
        try await fixture.open(location: .device(device, innerPath: ""))
        try await eventuallyOnMain { (try? self.bars(fixture).views["device." + device.rawValue]) != nil }
        let header = try #require(try bars(fixture).views["device." + device.rawValue] as? PageHeaderView)
        #expect(header.content.title.contains("EOS R6"))
        #expect(header.buttons.first?.title == CommandCatalog.title(of: .driveImportPictures))
        #expect(header.buttons.first?.accessibilityLabel()?.contains("EOS R6") == true)
    }

    // MARK: Tag views (SEARCH-G015)

    /// Mounts a startup volume and a USB drive and shows the Red tag view in the fixture's tab.
    private func openTagView(_ fixture: BrowserFixture, startupIndexed: Bool = true, usbIndexed: Bool = true) async throws {
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: fixture.root + "/Volumes/Macintosh HD", uuid: "BOOT", kind: .startup)
        let usb = FakeVolumeEvents.volume(name: "USB", mountPoint: fixture.root + "/Volumes/USB", uuid: "USB")
        fixture.fakes.indexState.setIndexed(startupIndexed, volumeAt: fixture.root + "/Volumes/Macintosh HD")
        fixture.fakes.indexState.setIndexed(usbIndexed, volumeAt: fixture.root + "/Volumes/USB")
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [startup, usb])))
        try await eventuallyOnMain("the volumes are listed") { fixture.app.volumes.volumes.count == 2 }
        try await fixture.open("Documents")
        let tab = fixture.tab
        Task { await tab.navigate(to: .tag(TagRef(name: "Red", color: .red))) }
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.spotlight], hitCount: 0)))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain("the tag view shows") { if case .tag = tab.location { return !tab.isNavigating } else { return false } }
    }

    @Test func aTagViewListsTheDrivesSpotlightDoesNotIndex() async throws {
        let fixture = try await BrowserFixture.make()
        try await openTagView(fixture, usbIndexed: false)
        try await eventuallyOnMain("the banner appears") { (try? self.info(fixture, "tag.unindexedDrives")) != nil }
        let banner = try #require(try info(fixture, "tag.unindexedDrives"))
        #expect(banner.content.text.contains("USB"))
        #expect(banner.buttons.map(\.title) == [TagViewCoverage.scanDrivesTitle, loc("search.notice.dontShowAgain")])
        // Scan These Drives (slower) adds the drive to the tag view; the banner goes.
        banner.buttons.first?.performClick(nil)
        try await eventuallyOnMain("the drive is scanned") { fixture.context.tagCoverage?.offersDriveScan == false }
        try await eventuallyOnMain("the banner goes") { (try? self.info(fixture, "tag.unindexedDrives")) == nil }
        #expect(fixture.context.tagCoverage?.scannedRoots.map(\.lastPathComponent) == ["USB"])
    }

    @Test func theTagBannerTextsAreLocalized() {
        let usb = FakeVolumeEvents.volume(name: "USB", mountPoint: "/Volumes/USB", uuid: "USB")
        let coverage = TagViewCoverage(unindexedVolumes: [usb])
        LocalizationOverride.$language.withValue("en") {
            #expect(coverage.bannerText == "Tagged items on drives Spotlight doesn’t index aren’t shown: USB.")
            #expect(TagViewCoverage.scanDrivesTitle == "Scan These Drives (slower)")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(coverage.bannerText == "Objekte mit Tags auf Laufwerken, die Spotlight nicht indiziert, werden nicht angezeigt: USB.")
            #expect(TagViewCoverage.scanDrivesTitle == "Diese Laufwerke durchsuchen (langsamer)")
        }
    }

    @Test func aTagViewWithIndexedDrivesShowsNoBanner() async throws {
        let fixture = try await BrowserFixture.make()
        try await openTagView(fixture)
        try await eventuallyOnMain("the coverage is read") { fixture.context.tagCoverage != nil }
        #expect(try info(fixture, "tag.unindexedDrives") == nil)
    }

    @Test func anUnindexedStartupVolumeReplacesTheViewWithAMessage() async throws {
        let fixture = try await BrowserFixture.make()
        try await openTagView(fixture, startupIndexed: false)
        let message = try #require(await fixture.tab.tagViewCoverage()?.startupNotIndexedMessage)
        try await eventuallyOnMain("the message replaces the items") { fixture.controller?.contentState.title == message }
        LocalizationOverride.$language.withValue("en") {
            #expect(TagViewCoverage(isStartupVolumeIndexed: false, startupVolumeName: "Macintosh HD").startupNotIndexedMessage
                == "Tags can’t be shown because Spotlight indexing is turned off for “Macintosh HD”.")
            #expect(ContentStateAction.scanHomeForTag.title() == "Scan Home Folder (slower)")
            #expect(ContentStateAction.openSpotlightSettings.title() == "Spotlight Settings…")
        }
        // Scan Home Folder (slower) makes the tag view crawl the home folder: the message goes.
        let controller = try #require(fixture.controller)
        controller.perform(.scanHomeForTag)
        try await eventuallyOnMain("the message goes") { fixture.controller?.contentState.title != message }
        // Spotlight Settings… opens System Settings ▸ Spotlight.
        controller.perform(.openSpotlightSettings)
        try await eventuallyOnMain { fixture.fakes.applications.openedAddresses.contains { $0.absoluteString.contains("Spotlight") } }
    }

    // MARK: Search (SRCH-022, SRCH-032)

    private func search(_ fixture: BrowserFixture, _ query: String = "invoice") async throws {
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        await fixture.tab.search.search(query, commit: true)
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
    }

    @Test func aSettledSearchOfNonIndexedFoldersShowsTheNotice() async throws {
        do {
            let fixture = try await BrowserFixture.make()
            try await search(fixture)
            let folder = URL(filePath: fixture.home + "/Documents", directoryHint: .isDirectory)
            fixture.fakes.search.send(.finished(.init(nonIndexedRoots: [folder])))
            try await eventuallyOnMain("the notice appears") { (try? self.info(fixture, "search.nonIndexed")) != nil }
            let notice = try #require(try info(fixture, "search.nonIndexed"))
            #expect(notice.content.text == loc("search.notice.nonIndexed \("~/Documents")"))
            #expect(LocalizationOverride.$language.withValue("en") { loc("search.notice.nonIndexed \("~/Documents")") }
                == "Searches might be slow in locations Spotlight doesn’t index: ~/Documents.")
            // Spotlight Settings…, Turn On Indexing for This Volume… (disabled: no command handler
            // is installed here) and Don't Show Again.
            #expect(notice.buttons.count == 3)
            #expect(notice.buttons.dropFirst().first?.isEnabled == false)
            // Don't Show Again turns the notice off.
            notice.buttons.last?.performClick(nil)
            try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.searchNonIndexedNotice] == false }
            try await eventuallyOnMain { (try? self.info(fixture, "search.nonIndexed")) == nil }
        }
    }

    /// "Turn On Indexing for This Volume…" runs `search.changeIndexedLocations` with the searched
    /// folder (the command asks for administrator rights before `mdutil` runs); the command hides
    /// it for volumes it cannot index (network shares, indexed volumes), and the notice drops it.
    @Test func theNoticeOffersToTurnOnIndexingForTheSearchedVolume() async throws {
        let fixture = try await BrowserFixture.make()
        let folder = URL(filePath: fixture.home + "/Documents", directoryHint: .isDirectory)
        let share = URL(filePath: "/Volumes/Projects", directoryHint: .isDirectory)
        let recorder = CommandRecorder()
        fixture.app.commands.register(BlockCommandHandler([.searchChangeIndexedLocations], state: { _, context in
            guard case .url(let url)? = context.payload, url.path(percentEncoded: false).hasPrefix(fixture.home) else { return .hidden }
            return .enabled
        }, perform: { id, context in
            recorder.performed.append((id, context))
            return .performed
        }))
        try await search(fixture)
        fixture.fakes.search.send(.finished(.init(nonIndexedRoots: [share, folder])))
        try await eventuallyOnMain("the notice appears") { (try? self.info(fixture, "search.nonIndexed")) != nil }
        let notice = try #require(try info(fixture, "search.nonIndexed"))
        #expect(notice.buttons.count == 3)
        let turnOn = try #require(notice.buttons.dropFirst().first)
        // NSButton titles may turn the German U+00A0 before the ellipsis into a plain space.
        #expect(turnOn.title.replacingOccurrences(of: "\u{00A0}", with: " ")
            == loc("search.notice.turnOnIndexing").replacingOccurrences(of: "\u{00A0}", with: " "))
        #expect(turnOn.isEnabled)
        LocalizationOverride.withLanguage("en") {
            #expect(loc("search.notice.turnOnIndexing") == "Turn On Indexing for This Volume…")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(loc("search.notice.turnOnIndexing") == "Indizierung für dieses Volume einschalten\u{00A0}…")
        }
        turnOn.performClick(nil)
        try await eventuallyOnMain("the command runs") { recorder.commands == [.searchChangeIndexedLocations] }
        let context = try #require(recorder.performed.first?.1)
        #expect(context.payload == .url(folder), "the folder on the indexable volume, not the share")
        #expect(context.surface == .pane)
        // A search of locations the command cannot index offers Spotlight Settings… and Don't Show Again only.
        let bars = try bars(fixture)
        #expect(bars.turnOnIndexingAction(roots: [share]) == nil)
    }

    @Test func theNoticeIsNotShownWhileTheIndexIsBypassed() async throws {
        let fixture = try await BrowserFixture.make(settings: ["search.bypassIndex": .bool(true)])
        try await search(fixture)
        fixture.fakes.search.send(.finished(.init(nonIndexedRoots: [URL(filePath: fixture.home + "/Documents")])))
        try await eventuallyOnMain { fixture.tab.search.run?.summary != nil }
        await fixture.settle()
        #expect(try bars(fixture).computeTopBars().isEmpty)
    }

    @Test func skippedFoldersGetAFootnoteWithADisclosure() async throws {
        let fixture = try await BrowserFixture.make()
        try await search(fixture)
        let locked = URL(filePath: fixture.home + "/Documents/Locked", directoryHint: .isDirectory)
        fixture.fakes.search.send(.finished(.init(skippedFolders: [.init(url: locked, reason: .privacyDenied)])))
        try await eventuallyOnMain("the footnote appears") { (try? self.info(fixture, "search.skipped")) != nil }
        let footnote = try #require(try info(fixture, "search.skipped"))
        #expect(footnote.content.detail == nil)
        let container = try #require(fixture.controller?.view as? BrowserContainerView)
        #expect(container.bottomBars.contains { $0 === footnote })
        #expect(footnote.frame.maxY == container.bounds.maxY)
        footnote.buttons.first?.performClick(nil)
        let opened = try #require(try info(fixture, "search.skipped"))
        #expect(opened.content.detail?.contains("~/Documents/Locked") == true)
    }

    // MARK: Info bar view

    @Test func infoBarsGrowWithTheirTextAndKeepTheirButtons() {
        let short = InfoBarView(content: InfoBarContent(id: "a", style: .plain, symbolName: "info.circle", text: "Short",
                                                        actions: [InfoBarAction(title: "Do It") {}]))
        let long = InfoBarView(content: InfoBarContent(id: "b", style: .notice, symbolName: "info.circle",
                                                       text: String(repeating: "A long notice text that wraps. ", count: 12),
                                                       actions: [InfoBarAction(title: "Do It") {}]))
        #expect(short.preferredHeight(forWidth: 600) >= 32)
        #expect(long.preferredHeight(forWidth: 600) > short.preferredHeight(forWidth: 600))
        long.frame = NSRect(x: 0, y: 0, width: 600, height: long.preferredHeight(forWidth: 600))
        long.layoutSubtreeIfNeeded()
        #expect((long.buttons.first?.frame.maxX ?? 0) <= 600)
        #expect(long.accessibilityChildren()?.count == 1)
        #expect(long.accessibilityLabel()?.hasPrefix("A long notice") == true)
    }

    @Test func trashRecordsShowNameOriginalLocationAndDate() async throws {
        let fixture = try await BrowserFixture.make()
        try await fixture.open("")
        let date = BrowserFixture.date(2026, 9, 1)
        let record = TrashRecord(trashedPath: ".Trash/report.pdf", trashVolumeUUID: "V", originalPath: "Users/alex/Documents/report.pdf",
                                 originalVolumeUUID: "V", dateDeleted: date)
        #expect(TrashRecordsPopover.text(of: .name, record: record, context: fixture.context) == "report.pdf")
        #expect(TrashRecordsPopover.text(of: .originalLocation, record: record, context: fixture.context) == "/Users/alex/Documents")
        #expect(!TrashRecordsPopover.text(of: .dateDeleted, record: record, context: fixture.context).isEmpty)
    }
}
