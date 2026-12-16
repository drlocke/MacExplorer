import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-104, VIEW-115, VIEW-170 … VIEW-173, A11Y-G046: info tips.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct InfoTipControllerTests {
    private let date = Date(timeIntervalSince1970: 1_790_000_000)

    private func textFile(_ fixture: BrowserFixture) -> FileItem {
        FileItem(url: URL(filePath: fixture.home + "/Documents/notes.txt"), kind: .file, typeDescription: "Text Document", size: 1_260,
                 dateModified: date)
    }

    @Test func aFileTipListsTypeSizeAndDateInEnglishAndGerman() async throws {
        let fixture = try await BrowserFixture.make()
        let item = textFile(fixture)
        fixture.fileSystem.add(item)
        try await fixture.open("Documents")
        let english = LocalizationOverride.$language.withValue("en") { fixture.context.infoTips.content(for: item, nameIsTruncated: false) }
        #expect(english.lines.count == 3)
        #expect(english.lines[0] == "Type: Text Document")
        #expect(english.lines[1].hasPrefix("Size: 1.23 KB"))
        #expect(english.lines[2].hasPrefix("Date modified: "))
        let german = LocalizationOverride.$language.withValue("de") { fixture.context.infoTips.content(for: item, nameIsTruncated: false) }
        #expect(german.lines[0] == "Typ: Text Document")
        #expect(german.lines[1].hasPrefix("Größe: 1,23 KB"))
        #expect(german.lines[2].hasPrefix("Änderungsdatum: "))
    }

    @Test func aTruncatedNameIsTheFirstLineAndEmptyValuesAreOmitted() async throws {
        let fixture = try await BrowserFixture.make()
        let item = FileItem(url: URL(filePath: fixture.home + "/Documents/long name.txt"), kind: .file, typeDescription: "Text Document")
        fixture.fileSystem.add(item)
        try await fixture.open("Documents")
        let content = fixture.context.infoTips.content(for: item, nameIsTruncated: true)
        #expect(content.lines.first == "long name.txt")
        #expect(content.lines.count == 2)
    }

    @Test func tipsAreOffWithTheSettingAndHideOnEscape() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewShowInfoTips.name: .bool(false)])
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let tips = fixture.context.infoTips
        tips.pointerMoved(over: fixture.rowID("a.txt"), frame: NSRect(x: 0, y: 0, width: 50, height: 20), nameIsTruncated: false)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!tips.isShown)
        try await fixture.set(true, for: AppSettings.Keys.viewShowInfoTips)
        tips.pointerMoved(over: fixture.rowID("a.txt"), frame: NSRect(x: 0, y: 0, width: 50, height: 20), nameIsTruncated: false)
        // The tip waits for the tool-tip delay on a timer; the deadline is only a hang guard,
        // because the main actor's queue is long while many suites run.
        try await eventuallyOnMain(timeout: .seconds(30)) { tips.isShown }
        #expect(tips.itemID == fixture.rowID("a.txt"))
        fixture.focusList()
        fixture.press(0x35, "\u{1B}")
        #expect(!tips.isShown)
    }

    @Test func keyboardFocusShowsTheTipAfterADelayOnlyWithTheSetting() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.accessibilityInfoTipsForKeyboardFocus.name: .bool(false)])
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let tips = fixture.context.infoTips
        tips.focusRested(on: fixture.rowID("a.txt"), frame: NSRect(x: 0, y: 0, width: 50, height: 20), nameIsTruncated: false)
        #expect(tips.itemID == nil)
        try await fixture.set(true, for: AppSettings.Keys.accessibilityInfoTipsForKeyboardFocus)
        tips.focusRested(on: fixture.rowID("a.txt"), frame: NSRect(x: 0, y: 0, width: 50, height: 20), nameIsTruncated: false)
        #expect(tips.itemID == fixture.rowID("a.txt"))
        #expect(!tips.isShown)
        try await eventuallyOnMain(timeout: .seconds(30)) { tips.isShown }
        tips.hide()
    }

    @Test func volumeTipsUseTheCachedCapacity() {
        let volume = FileItem(url: URL(filePath: "/Volumes/Data", directoryHint: .isDirectory), kind: .volume)
        let capacity = VolumeCapacity(total: 500_000_000_000, available: 123_000_000_000)
        let english = LocalizationOverride.$language.withValue("en") {
            InfoTipContent.make(for: volume, in: .thisMac, includesFullName: false, formatter: ValueFormatter(options: ValueFormatter.Options(sizeUnits: .decimal, locale: Locale(identifier: "en_US"))),
                                nameFormatter: DisplayNameFormatter(), context: PropertyValueContext(), value: { _ in nil }, volumeCapacity: capacity)
        }
        let free = LocalizationOverride.$language.withValue("en") { PropertyCatalog.descriptor(for: .freeSpace)?.title ?? "" }
        let total = LocalizationOverride.$language.withValue("en") { PropertyCatalog.descriptor(for: .totalSize)?.title ?? "" }
        #expect(english.lines == ["\(free): 123 GB", "\(total): 500 GB"])
        let none = InfoTipContent.make(for: volume, in: .thisMac, includesFullName: false, formatter: ValueFormatter(), nameFormatter: DisplayNameFormatter(),
                                       context: PropertyValueContext(), value: { _ in nil }, volumeCapacity: nil)
        #expect(none.lines.isEmpty)
    }

    @Test func truncatedNamesInDetailsExpandInPlace() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files([String(repeating: "long ", count: 30) + ".txt"], in: "Documents")
        try await fixture.open("Documents")
        let cell = try #require(fixture.outline.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NameCellView)
        cell.layoutSubtreeIfNeeded()
        #expect(cell.nameLabel.allowsExpansionToolTips)
        #expect(cell.isNameTruncated)
        #expect(fixture.details?.isNameTruncated(fixture.rowID(String(repeating: "long ", count: 30) + ".txt")) == true)
    }

    // MARK: Folder tips (VIEW-171, VIEW-104)

    /// A folder "Projects" in Documents with folders A–G and files, plus the folder item.
    private func projects(_ fixture: BrowserFixture, at parent: String? = nil) -> FileItem {
        let base = parent ?? fixture.home + "/Documents"
        fixture.fileSystem.addFolder(base)
        let folder = fixture.fileSystem.addFolder(base + "/Projects")
        for name in ["A", "B", "C", "D", "E", "F", "G"] { fixture.fileSystem.addFolder(base + "/Projects/" + name) }
        fixture.fileSystem.addFile(base + "/Projects/A/inner.bin", size: 4_000)
        for name in ["notes.txt", "plan.txt"] { fixture.fileSystem.addFile(base + "/Projects/" + name, size: 1_000) }
        return folder
    }

    /// Shows the tip of `item` and waits until its contents summary arrived.
    private func showFolderTip(_ fixture: BrowserFixture, _ item: FileItem) async throws -> InfoTipController {
        let tips = fixture.context.infoTips
        tips.show(for: item.id, anchor: NSRect(x: 100, y: 400, width: 80, height: 20), nameIsTruncated: false)
        try await eventuallyOnMain("the folder summary arrives") { tips.folderSummary(of: item) != nil }
        return tips
    }

    @Test func folderTipsListTheirFoldersAndFilesAndTheSize() async throws {
        let fixture = try await BrowserFixture.make()
        let folder = projects(fixture)
        try await fixture.open("Documents")
        let tips = try await showFolderTip(fixture, folder)
        #expect(tips.isShown)
        let english = LocalizationOverride.$language.withValue("en") { tips.content(for: folder, nameIsTruncated: false) }
        #expect(english.lines.contains("Folders: A, B, C, D, E, …"))
        #expect(english.lines.contains("Files: notes.txt, plan.txt"))
        #expect(english.lines.contains { $0.hasPrefix("Size: ") })
        let german = LocalizationOverride.$language.withValue("de") { tips.content(for: folder, nameIsTruncated: false) }
        #expect(german.lines.contains("Ordner: A, B, C, D, E, …"))
        #expect(german.lines.contains { $0.hasPrefix("Größe: ") })
        // The open tip shows the summary too (it was filled in when the summary arrived).
        #expect(tips.content?.lines.contains { $0.contains("A, B, C, D, E, …") } == true)
        // A second hover lists nothing again.
        tips.hide()
        tips.show(for: folder.id, anchor: NSRect(x: 100, y: 400, width: 80, height: 20), nameIsTruncated: false)
        #expect(tips.folderSummaryRequests == 1)
        tips.hide()
    }

    @Test func anEmptyFolderSaysSoInBothLanguages() async throws {
        let fixture = try await BrowserFixture.make()
        let empty = fixture.fileSystem.addFolder(fixture.home + "/Documents/Empty")
        try await fixture.open("Documents")
        let tips = try await showFolderTip(fixture, empty)
        #expect(LocalizationOverride.$language.withValue("en") { tips.content(for: empty, nameIsTruncated: false).lines.contains("Empty folder") })
        #expect(LocalizationOverride.$language.withValue("de") { tips.content(for: empty, nameIsTruncated: false).lines.contains("Leerer Ordner") })
        tips.hide()
    }

    @Test func withoutFolderTipSizesNoSizeLineAppearsAndNothingIsWalked() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewFolderTipSize.name: .bool(false)])
        let folder = projects(fixture)
        try await fixture.open("Documents")
        fixture.fileSystem.resetCounters()
        let tips = try await showFolderTip(fixture, folder)
        let lines = LocalizationOverride.$language.withValue("en") { tips.content(for: folder, nameIsTruncated: false).lines }
        #expect(!lines.contains { $0.hasPrefix("Size: ") })
        #expect(lines.contains("Folders: A, B, C, D, E, …"))
        // Only the folder itself was listed (its names); no subfolder was walked for a size.
        #expect(fixture.fileSystem.listedFolderPaths.allSatisfy { !$0.hasPrefix(folder.url.path(percentEncoded: false).trimmingSuffix("/") + "/") })
        tips.hide()
    }

    @Test func networkFoldersShowNamesOnlyAndAreNeverWalked() async throws {
        let fixture = try await BrowserFixture.make()
        let share = fixture.root + "/Volumes/share"
        fixture.fileSystem.addFolder(share)
        let folder = projects(fixture, at: share)
        let record = FakeVolumeEvents.volume(name: "share", mountPoint: share, kind: .network, fileSystemType: "smbfs",
                                             remountURL: URL(string: "smb://nas.local/share"), volumeClass: .network)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [record])))
        try await eventuallyOnMain { fixture.app.volumes.volume(mountedAt: URL(filePath: share, directoryHint: .isDirectory)) != nil }
        try await fixture.open(location: .folder(URL(filePath: share, directoryHint: .isDirectory)))
        fixture.fileSystem.resetCounters()
        let tips = try await showFolderTip(fixture, folder)
        let lines = LocalizationOverride.$language.withValue("en") { tips.content(for: folder, nameIsTruncated: false).lines }
        #expect(!lines.contains { $0.hasPrefix("Size: ") })
        #expect(lines.contains("Folders: A, B, C, D, E, …"))
        #expect(fixture.fileSystem.listedFolderPaths.allSatisfy { !$0.hasPrefix(folder.url.path(percentEncoded: false).trimmingSuffix("/") + "/") })
        tips.hide()
    }

    @Test func filesNeverListAnything() async throws {
        let fixture = try await BrowserFixture.make()
        let item = textFile(fixture)
        fixture.fileSystem.add(item)
        try await fixture.open("Documents")
        let tips = fixture.context.infoTips
        tips.show(for: item.id, anchor: NSRect(x: 100, y: 400, width: 80, height: 20), nameIsTruncated: false)
        #expect(tips.folderSummaryRequests == 0)
        tips.hide()
    }

    // MARK: Volume tips (VIEW-172)

    @Test func staleCachedCapacitiesSayWhenTheyWereUpdated() async throws {
        let mountPoint = "/Volumes/Data"
        var cacheFile: URL?
        let fixture = try await BrowserFixture.make { fakes, root in
            // The persisted cache holds a value read seven minutes ago.
            let formatter = ISO8601DateFormatter()
            let updated = formatter.string(from: fakes.scheduler.date.addingTimeInterval(-7 * 60))
            let json = #"{"version":1,"volumes":{"DATA-UUID":{"total":500000000000,"available":123000000000,"updated":"\#(updated)"}}}"#
            let url = URL(filePath: root + "/capacity.json")
            try? Data(json.utf8).write(to: url)
            cacheFile = url
            fakes.capacityCache = .init(fileURL: url)
        }
        #expect(cacheFile != nil)
        let record = FakeVolumeEvents.volume(name: "Data", mountPoint: mountPoint, uuid: "DATA-UUID")
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [record])))
        try await eventuallyOnMain { fixture.app.volumes.volume(mountedAt: URL(filePath: mountPoint, directoryHint: .isDirectory)) != nil }
        try await eventuallyOnMain("the persisted value arrives") { fixture.app.capacities.cachedCapacity(of: record) != nil }
        try await fixture.open("Documents")
        let volume = FileItem(url: URL(filePath: mountPoint, directoryHint: .isDirectory), kind: .volume)
        let english = LocalizationOverride.$language.withValue("en") { fixture.context.infoTips.content(for: volume, nameIsTruncated: false) }
        #expect(english.lines.last == "Updated 7 minutes ago")
        #expect(english.lines.count == 3)
        let german = LocalizationOverride.$language.withValue("de") { fixture.context.infoTips.content(for: volume, nameIsTruncated: false) }
        #expect(german.lines.last == "Vor 7 Minuten aktualisiert")
    }

    @Test func freshCapacitiesAddNoUpdateLine() {
        let volume = FileItem(url: URL(filePath: "/Volumes/Data", directoryHint: .isDirectory), kind: .volume)
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let fresh = VolumeCapacity(total: 500_000_000_000, available: 123_000_000_000, measuredAt: now.addingTimeInterval(-60))
        let stale = VolumeCapacity(total: 500_000_000_000, available: 123_000_000_000, measuredAt: now.addingTimeInterval(-7 * 60))
        LocalizationOverride.$language.withValue("en") {
            let freshTip = InfoTipContent.make(for: volume, in: .thisMac, includesFullName: false, formatter: ValueFormatter(), nameFormatter: DisplayNameFormatter(),
                                               context: PropertyValueContext(), value: { _ in nil }, volumeCapacity: fresh,
                                               capacityUpdated: fresh.updatedText(now: now))
            #expect(freshTip.lines.count == 2)
            let staleTip = InfoTipContent.make(for: volume, in: .thisMac, includesFullName: false, formatter: ValueFormatter(), nameFormatter: DisplayNameFormatter(),
                                               context: PropertyValueContext(), value: { _ in nil }, volumeCapacity: stale,
                                               capacityUpdated: stale.updatedText(now: now))
            #expect(staleTip.lines.last == "Updated 7 minutes ago")
        }
    }
}
