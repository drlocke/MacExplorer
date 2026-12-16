import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Acceptance criteria of the status bar: folders without visible contents (NAV-G023), the drop
/// description (OPS-024), item counts with filters and streaming (PANE-101), the selection with
/// filters (PANE-102), read-only volumes (DEV-012), streaming folders (DEV-060) and libraries
/// (DEV-112).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct StatusBarAcceptanceTests {
    private func statusBar(_ fixture: ChromeFixture, for window: WindowModel) -> StatusBarView {
        let bar = StatusBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 1_000, height: StatusBarView.height))
        bar.update()
        bar.layoutSubtreeIfNeeded()
        return bar
    }

    private func texts(_ bar: StatusBarView, _ language: String) -> (items: String, selection: String, note: String?, activity: String?) {
        LocalizationOverride.withLanguage(language) {
            bar.update()
            return (bar.itemCountLabel.stringValue, bar.selectionLabel.stringValue, bar.noteLabel.isHidden ? nil : bar.noteLabel.stringValue,
                    bar.activityText)
        }
    }

    // MARK: NAV-G023 · Drop boxes and folders without access

    @Test func dropBoxesAndFoldersWithoutAccessSayWhyTheyLookEmpty() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        fixture.folders(["Start", "Inbox", "Locked"])
        fixture.fileSystem.addFile(fixture.home + "/Inbox/hidden.txt")
        fixture.fileSystem.setAccessClass(.writeOnly, for: fixture.home + "/Inbox")
        fixture.fileSystem.setAccessClass(.noAccess, for: fixture.home + "/Locked")
        let window = try await fixture.openWindow(at: "Start")
        let tab = try #require(window.activeTab)
        let bar = statusBar(fixture, for: window)
        await tab.navigate(to: fixture.location("Inbox"))
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("the folder is a drop box") { tab.directory?.accessClass == .writeOnly }
        #expect(texts(bar, "en").items == "Drop box – contents hidden")
        #expect(texts(bar, "de").items == "Briefkasten – Inhalt ausgeblendet")
        #expect(bar.clearFiltersButton.isHidden)
        // The visit is a normal history entry: Back, Forward and ⌘R three times, without an alert.
        #expect(tab.history.back.last?.location.folderURL?.lastPathComponent == "Start")
        _ = await tab.goBack()
        try await fixture.waitUntilLoaded(tab)
        _ = await tab.goForward()
        try await fixture.waitUntilLoaded(tab)
        for _ in 0..<3 {
            tab.refresh()
            try await fixture.waitUntilLoaded(tab)
        }
        #expect(tab.location.folderURL?.lastPathComponent == "Inbox")
        #expect(texts(bar, "en").items == "Drop box – contents hidden")
        #expect(!fixture.dialogs.callNames.contains("showAlert"), "no alert: \(fixture.dialogs.callNames)")
        await tab.navigate(to: fixture.location("Locked"))
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("no access") { tab.directory?.accessClass == .noAccess || tab.placeholder != nil }
        #expect(texts(bar, "en").items == "No access")
        #expect(texts(bar, "de").items == "Kein Zugriff")
        #expect(!fixture.dialogs.callNames.contains("showAlert"))
        // A readable folder shows its count again.
        await tab.navigate(to: fixture.location("Start"))
        try await fixture.waitUntilLoaded(tab)
        #expect(texts(bar, "en").items == "0 items")
    }

    // MARK: OPS-024 · The drop description

    @Test func theStatusBarShowsTheDropDescriptionOfItsWindow() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let file = fixture.fileSystem.addFile(fixture.home + "/Documents/note.txt")
        fixture.folders(["Documents/Sub"])
        let window = try await fixture.openWindow(at: "Documents/Sub")
        let other = try await fixture.openWindow(at: "Documents")
        let bar = statusBar(fixture, for: window)
        let otherBar = statusBar(fixture, for: other)
        let address = AddressBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(address, size: NSSize(width: 900, height: 28))
        address.update()
        address.breadcrumb.layoutSubtreeIfNeeded()
        let documents = try #require(address.breadcrumb.segmentViews.first { $0.segment.title == "Users" })
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        LocalizationOverride.withLanguage("en") {
            #expect(address.breadcrumb.dragEntered(documents, info: info) == .move)
            #expect(texts(bar, "en").selection == "Move to “Users”", "the same text as the HUD")
            #expect(texts(otherBar, "en").selection.isEmpty, "only the window under the drag")
        }
        address.breadcrumb.dragExited(documents)
        #expect(texts(bar, "en").selection.isEmpty, "the selection text returns")
        // Turning the drop description off removes it from the status bar too.
        try await fixture.set(false, for: AppSettings.Keys.filesDragShowDropDescription)
        _ = address.breadcrumb.dragEntered(documents, info: info)
        #expect(texts(bar, "en").selection.isEmpty)
        address.breadcrumb.dragExited(documents)
    }

    // MARK: PANE-101 · Item counts

    @Test func largeCountsUseTheLocalesGrouping() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        for index in 0..<1_234 { fixture.fileSystem.addFile(fixture.home + "/Big/file\(index).txt") }
        let window = try await fixture.openWindow(at: "Big")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("listed") { tab.contents.counts.visible == 1_234 }
        let bar = statusBar(fixture, for: window)
        #expect(texts(bar, "en").items == "1,234 items")
        #expect(texts(bar, "de").items == "1.234 Objekte")
    }

    @Test func aColumnFilterShowsTheFilteredCountAndTheKeyboardClearsIt() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let texts12 = (0..<12).map { fixture.fileSystem.addFile(fixture.home + "/Mixed/t\($0).txt", typeDescription: "Text Document") }
        for index in 0..<8 { fixture.fileSystem.addFile(fixture.home + "/Mixed/p\(index).png", typeDescription: "PNG image") }
        let window = try await fixture.openWindow(at: "Mixed")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("listed") { tab.contents.counts.visible == 20 }
        let bar = statusBar(fixture, for: window)
        #expect(texts(bar, "en").items == "20 items")
        let bucket = try #require(ItemGrouper(key: .type).buckets(for: texts12[0]).first?.id)
        tab.columnFilters = [ColumnFilterSelection(key: .type, selectedBuckets: [bucket])]
        await tab.contents.waitForArrangement()
        try await eventuallyOnMain("filtered") { tab.contents.counts.visible == 12 }
        #expect(texts(bar, "en").items == "12 items (filtered)")
        #expect(texts(bar, "de").items == "12 Objekte (gefiltert)")
        #expect(!bar.clearFiltersButton.isHidden)
        // The × button works from the keyboard (Space on the focused button).
        let host = try #require(bar.window)
        #expect(bar.clearFiltersButton.acceptsFirstResponder)
        #expect(host.makeFirstResponder(bar.clearFiltersButton))
        bar.clearFiltersButton.keyDown(with: Events.key(ChromeKeyCode.space, characters: " ", window: host))
        try await eventuallyOnMain("× clears every filter") { fixture.log.commands.contains(.viewClearFilters) }
        await tab.contents.waitForArrangement()
        try await eventuallyOnMain("unfiltered") { !tab.contents.counts.isFiltered }
        #expect(texts(bar, "en").items == "20 items")
        #expect(bar.clearFiltersButton.isHidden)
        #expect(tab.columnFilters.isEmpty)
        #expect(tab.contents.settings.kindFilter.isEmpty)
        // VoiceOver presses it too.
        tab.contents.settings.kindFilter = [.picture]
        await tab.contents.waitForArrangement()
        try await eventuallyOnMain { tab.contents.counts.isFiltered }
        bar.update()
        #expect(texts(bar, "en").items == "8 items (filtered)")
        _ = bar.clearFiltersButton.accessibilityPerformPress()
        try await eventuallyOnMain("cleared again") { !tab.contents.counts.isFiltered }
    }

    @Test func theCountGrowsWithTheBatchesAndLoadingShowsWhileTheFolderStreams() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let folder = fixture.location("Streaming")
        fixture.folders(["Streaming"])
        let items = (0..<10_000).map { FileItem(url: URL(filePath: fixture.home + "/Streaming/f\($0).txt"), kind: .file, typeDescription: "Text", size: 1) }
        let provider = fixture.serve(folder, items: [], capabilities: .folder(fixture.url("Streaming")))
        provider.deliversOnStart = false
        let window = await fixture.app.openWindow(at: folder)
        let tab = try #require(window.activeTab)
        if !tab.hasStarted { tab.start(origin: .user) }
        try await eventuallyOnMain("the session starts") { provider.session(for: folder)?.isRunning == true }
        let session = try #require(provider.session(for: folder))
        let bar = statusBar(fixture, for: window)
        var shown: [Int] = []
        for (index, start) in stride(from: 0, to: 10_000, by: 2_500).enumerated() {
            let end = start + 2_500
            session.send(.batch(LocationBatch(items: Array(items[start..<end]), isFirst: index == 0, isFinal: end == 10_000)))
            try await eventuallyOnMain("batch \(index) arrives") { tab.contents.counts.visible == end }
            let current = texts(bar, "en")
            shown.append(Int(current.items.filter(\.isNumber)) ?? -1)
            if end < 10_000 {
                #expect(current.activity == "Loading…", "the folder is still streaming")
                #expect(texts(bar, "de").activity == "Wird geladen\u{00A0}…")
            }
        }
        #expect(shown == [2_500, 5_000, 7_500, 10_000], "the count grows with every batch")
        try await eventuallyOnMain("loaded") { tab.directory?.loadState.isLoading == false }
        #expect(texts(bar, "en").items == "10,000 items")
        #expect(texts(bar, "en").activity == nil, "Loading… ends with the listing")
    }

    // MARK: PANE-102 · The selection under a filter

    @Test func filteringKeepsTheVisibleSelectionAndClearingDoesNotReselect() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let textFiles = (0..<12).map { fixture.fileSystem.addFile(fixture.home + "/Sel/t\($0).txt", size: 1_024, typeDescription: "Text Document") }
        for index in 0..<8 { fixture.fileSystem.addFile(fixture.home + "/Sel/p\(index).png", size: 1_024, typeDescription: "PNG image") }
        let window = try await fixture.openWindow(at: "Sel")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("listed") { tab.contents.counts.visible == 20 }
        let bar = statusBar(fixture, for: window)
        try fixture.select(["t0.txt", "t1.txt", "p0.png"], in: tab)
        #expect(texts(bar, "en").selection == "3 items selected  3.00 KB")
        let bucket = try #require(ItemGrouper(key: .type).buckets(for: textFiles[0]).first?.id)
        tab.columnFilters = [ColumnFilterSelection(key: .type, selectedBuckets: [bucket])]
        await tab.contents.waitForArrangement()
        try await eventuallyOnMain("filtered") { tab.contents.counts.visible == 12 }
        try await eventuallyOnMain("the hidden .png leaves the selection") { tab.selection.selectedItems.count == 2 }
        let english = texts(bar, "en")
        #expect(english.selection == "2 items selected  2.00 KB")
        #expect(english.items == "12 items (filtered)")
        #expect(!english.selection.contains("filtered"), "(filtered) only in the count segment")
        let german = texts(bar, "de")
        #expect(german.selection == "2 Objekte ausgewählt  2,00 KB")
        #expect(german.items == "12 Objekte (gefiltert)")
        bar.clearFiltersButton.performClick(nil)
        try await eventuallyOnMain("cleared") { fixture.log.commands.contains(.viewClearFilters) }
        await tab.contents.waitForArrangement()
        try await eventuallyOnMain("unfiltered") { tab.contents.counts.visible == 20 }
        #expect(tab.selection.selectedItems.map(\.name).sorted() == ["t0.txt", "t1.txt"], "the .png stays deselected")
        #expect(texts(bar, "en").selection == "2 items selected  2.00 KB")
    }

    // MARK: DEV-012 · Read-only volumes

    @Test func aReadOnlyVolumeSaysSoInTheStatusBar() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        fixture.folders(["Writable"])
        let mountPoint = fixture.root + "/Volumes/Installer"
        fixture.fileSystem.addFile(mountPoint + "/Setup.pkg")
        let readOnly = FakeVolumeEvents.volume(name: "Installer", mountPoint: mountPoint, uuid: "RO", kind: .diskImage, isReadOnly: true)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [readOnly])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        let window = try await fixture.openWindow(at: .folder(URL(filePath: mountPoint, directoryHint: .isDirectory)))
        let bar = statusBar(fixture, for: window)
        #expect(texts(bar, "en").note == "Read-only volume")
        #expect(texts(bar, "de").note == "Schreibgeschütztes Volume")
        #expect(texts(bar, "en").items == "1 item", "the count stays")
        // Drops onto the read-only volume's segment are refused.
        let address = AddressBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(address, size: NSSize(width: 900, height: 28))
        address.update()
        address.breadcrumb.layoutSubtreeIfNeeded()
        let volumeSegment = try #require(address.breadcrumb.segmentViews.last)
        let file = fixture.fileSystem.addFile(fixture.home + "/Documents/copy-me.txt")
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(address.breadcrumb.dragEntered(volumeSegment, info: info) == [], "the read-only volume takes no drop")
        #expect(!volumeSegment.isDropTarget)
        address.breadcrumb.dragExited(volumeSegment)
        let tab = try #require(window.activeTab)
        await tab.navigate(to: fixture.location("Writable"))
        try await fixture.waitUntilLoaded(tab)
        #expect(texts(bar, "en").note == nil)
    }

    // MARK: DEV-112 · Libraries

    @Test func aLibraryShowsWhereNewItemsAreSaved() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let window = try await fixture.openWindow(at: .library(.documents))
        let library = try #require(fixture.app.virtualProviders.library)
        let expected = try #require(LocalizationOverride.withLanguage("en") { library.savingToText(for: .documents) })
        let bar = statusBar(fixture, for: window)
        #expect(texts(bar, "en").note == expected)
        #expect(expected.hasPrefix("Saving to: ~/"))
        #expect(texts(bar, "de").note?.hasPrefix("Speichern in: ~/") == true)
        fixture.app.stores.libraries.setDefaultSaveLocation(nil, for: .documents)
        try await eventuallyOnMain("no save location") { library.savingToText(for: .documents) == nil }
        #expect(texts(bar, "en").note == nil)
    }
}
