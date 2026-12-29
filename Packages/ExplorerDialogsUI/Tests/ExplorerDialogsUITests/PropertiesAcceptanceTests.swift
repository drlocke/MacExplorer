import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerSearch
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Properties ▸ General rows: hard links, the APFS quota, the iCloud Desktop & Documents row
/// and the editable icon (DEV-179, DEV-023, PANE-150, PANE-141, DEV-026).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PropertiesGeneralRowsTests {
    @Test func aFileWithThreeHardLinksShowsLinksThree() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/shared.txt")
        var attributes = FakePropertiesDataSource.attributes(path: url.dialogPath)
        attributes.linkCount = 3
        fixture.dataSource.setAttributes(attributes, for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        #expect(tab.form.isShown("links"))
        #expect(tab.linksValue.stringValue == "3")
        #expect(withLanguage("en") { loc("properties.general.links") } == "Links:")
        #expect(withLanguage("de") { loc("properties.general.links") } == "Harte Links:")

        let single = fixture.file("Documents/single.txt")
        let other = try await fixture.open([single])
        let otherTab = try #require(other.tab(.general) as? GeneralTab)
        #expect(!otherTab.form.isShown("links"), "one link shows no row")
    }

    @Test func anAPFSQuotaAppearsReadOnlyOnlyWhenSet() async throws {
        let fixture = try await PropertiesFixture.make()
        let volume = VolumePropertiesTests.volume()
        try await fixture.setVolumes([volume])
        fixture.fileSystem.addFolder("/Volumes/Photos")
        fixture.dataSource.setQuota(VolumeQuotaReserve(quota: 50_000_000_000, reserve: 10_000_000_000), for: volume)
        let controller = try await inLanguage("en") { try await fixture.open([volume.mountPoint]) }
        let tab = try #require(controller.tab(.general) as? VolumeGeneralTab)
        await tab.pendingQuotaLoad?.value
        #expect(tab.form.isShown("quota"))
        let sizes = SizeFormatter(units: .binary, locale: Locale(identifier: "en"))
        let expected = withLanguage("en") {
            VolumeGeneralTab.quotaText(VolumeQuotaReserve(quota: 50_000_000_000, reserve: 10_000_000_000).unsafelyUnwrapped, sizes: sizes)
        }
        #expect(expected.hasPrefix("Volume quota: ") && expected.contains(" · Reserve: "))
        #expect(!tab.quotaValue.isEditable)
        #expect(withLanguage("de") {
            VolumeGeneralTab.quotaText(VolumeQuotaReserve(quota: 50_000_000_000, reserve: nil).unsafelyUnwrapped, sizes: sizes)
        }.hasSuffix("Reserve: Keine"))
        #expect(!controller.tabIDs.contains { $0.rawValue.lowercased().contains("quota") }, "no Quota tab")

        let plain = try await PropertiesFixture.make()
        try await plain.setVolumes([volume])
        plain.fileSystem.addFolder("/Volumes/Photos")
        let withoutQuota = try await plain.open([volume.mountPoint])
        let plainTab = try #require(withoutQuota.tab(.general) as? VolumeGeneralTab)
        await plainTab.pendingQuotaLoad?.value
        #expect(!plainTab.form.isShown("quota"), "volumes without quota show none")
        #expect(VolumeQuotaReserve(quota: 0, reserve: 0) == nil)
    }

    @Test func documentsShowsTheICloudDesktopAndDocumentsRowAndNoLocationTab() async throws {
        let fixture = try await PropertiesFixture.make()
        let documents = fixture.folder("Documents")
        let controller = try await inLanguage("en") { try await fixture.open([documents]) }
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        #expect(tab.form.isShown("iCloudDocuments"))
        #expect(tab.iCloudDocumentsValue.stringValue == "Stored on this Mac")
        #expect(!controller.tabIDs.contains { $0.rawValue.lowercased().contains("location") }, "no Location tab")
        controller.cancel()

        fixture.fakes.cloudRoots.set(roots: [Location.VolumeSnapshot.CloudRoot(path: documents.path(percentEncoded: false), name: "iCloud Drive")],
                                     iCloudDrive: nil)
        fixture.app.refreshCloudRoots()
        try await eventuallyOnMain("Documents syncs with iCloud") { fixture.app.isCloudFolder(documents) }
        let synced = try await inLanguage("en") { try await fixture.open([documents]) }
        let syncedTab = try #require(synced.tab(.general) as? GeneralTab)
        #expect(syncedTab.iCloudDocumentsValue.stringValue == "Stored in iCloud Drive")
        synced.cancel()
        let german = try await inLanguage("de") { try await fixture.open([documents]) }
        let germanTab = try #require(german.tab(.general) as? GeneralTab)
        #expect(germanTab.iCloudDocumentsValue.stringValue == "In iCloud Drive gespeichert")

        let other = try await fixture.open([fixture.folder("Projects")])
        let otherTab = try #require(other.tab(.general) as? GeneralTab)
        #expect(!otherTab.form.isShown("iCloudDocuments"), "only Desktop and Documents have the row")
    }

    @Test(arguments: ["Desktop", "Documents"])
    func desktopAndDocumentsLinkToICloudSettingsInBothLanguages(folder: String) async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder(folder)
        let english = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(english.tab(.general) as? GeneralTab)
        let link = tab.iCloudSettingsLink
        #expect(tab.form.isShown("iCloudDocuments"))
        #expect(!link.isHiddenOrHasHiddenAncestor)
        #expect(link.title == "Sync Desktop and Documents with iCloud…")
        #expect(link.accessibilityLabel() == link.title, "VoiceOver reads the link's title")
        #expect(link.accessibilityRole() == .link)
        #expect(link.toolTip == withLanguage("en") { CloudStatusService.desktopAndDocumentsSettingsHelp })
        #expect(link.accessibilityHelp() == link.toolTip)
        #expect(link.canBecomeKeyView && link.acceptsFirstResponder, "Tab reaches the link")
        link.performClick(nil)
        #expect(fixture.openedURLs == [CloudStatusService.desktopAndDocumentsSettingsURL], "the link opens iCloud settings")
        english.cancel()
        let german = try await inLanguage("de") { try await fixture.open([url]) }
        let germanTab = try #require(german.tab(.general) as? GeneralTab)
        #expect(germanTab.iCloudSettingsLink.title == "Schreibtisch und Dokumente mit iCloud synchronisieren\u{00A0}…")
        #expect(germanTab.iCloudSettingsLink.accessibilityLabel() == germanTab.iCloudSettingsLink.title)
    }

    @Test func otherFoldersHaveNoICloudSettingsLink() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await fixture.open([fixture.folder("Projects")])
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        #expect(tab.iCloudSettingsLink.isHiddenOrHasHiddenAncestor, "the link belongs to Desktop and Documents only")
        let file = try await fixture.open([fixture.file("Documents/notes.txt")])
        let fileTab = try #require(file.tab(.general) as? GeneralTab)
        #expect(fileTab.iCloudSettingsLink.isHiddenOrHasHiddenAncestor)
    }

    @Test func pastingAnImageOnTheIconSetsTheCustomIconAndDeleteRemovesIt() async throws {
        let fixture = try await PropertiesFixture.make()
        let volume = VolumePropertiesTests.volume()
        try await fixture.setVolumes([volume])
        fixture.fileSystem.addFolder("/Volumes/Photos")
        let controller = try await fixture.open([volume.mountPoint])
        let tab = try #require(controller.tab(.general) as? VolumeGeneralTab)
        let image = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        let pasteboard = fixture.base.testPasteboard.pasteboard
        pasteboard.clearContents()
        #expect(tab.iconView.pasteboard === pasteboard)
        tab.iconView.paste(nil)
        #expect(fixture.base.refusals.count == 1, "an empty clipboard is reported")
        pasteboard.writeObjects([image])
        tab.iconView.paste(nil)
        guard case .set(let data)? = controller.model.changes.customIcon else {
            Issue.record("the pasted image becomes the custom icon")
            return
        }
        #expect(NSImage(data: data) != nil)
        #expect(await controller.apply() == .applied)
        guard case .job(let job)? = fixture.intents.last, let icon = job as? CustomIconJob else {
            Issue.record("a CustomIconJob for the volume root")
            return
        }
        #expect(icon.target.dialogPath == volume.mountPoint.dialogPath)
        #expect(icon.image != nil)

        fixture.dataSource.setCustomIcon(true, for: volume.mountPoint)
        await controller.model.load()
        tab.iconView.keyDown(with: keyEvent("\u{7f}", keyCode: 51))
        #expect(controller.model.changes.customIcon == .remove)
        #expect(tab.iconView.accessibilityRole() == .image)
        #expect(tab.iconView.acceptsFirstResponder)
    }
}

/// Properties ▸ Details ▸ Custom (PANE-134).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PropertiesCustomSectionTests {
    @Test func officeCustomPropertiesAppearReadOnlyUnderCustom() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/Contract.docx")
        fixture.dataSource.setCustomProperties([CustomDocumentProperty(name: "Client", valueType: "lpwstr", value: .string("Example Ltd")),
                                                CustomDocumentProperty(name: "Revision", valueType: "i4", value: .integer(7))], for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(controller.tab(.details) as? DetailsTab)
        await inLanguage("en") { await tab.pendingLoad?.value }
        let headingIndex = try #require(tab.rows.firstIndex { $0.kind == .customHeading })
        #expect(tab.rows[headingIndex].title == withLanguage("en") { loc("properties.details.section.custom") })
        #expect(withLanguage("de") { loc("properties.details.section.custom") } == "Benutzerdefiniert")
        let custom = tab.rows.filter { if case .custom = $0.kind { true } else { false } }
        #expect(custom.map(\.title) == ["Client", "Revision"])
        #expect(custom.map(\.value) == ["Example Ltd", "7"])
        #expect(custom.allSatisfy { $0.field == nil }, "custom values are read-only")
        #expect(tab.tableView(tab.tableView, isGroupRow: headingIndex))

        let plain = fixture.file("Documents/Plain.docx")
        let other = try await fixture.open([plain])
        let otherTab = try #require(other.tab(.details) as? DetailsTab)
        await otherTab.pendingLoad?.value
        #expect(!otherTab.rows.contains { $0.kind == .customHeading }, "no Custom heading without custom properties")
    }
}

/// The editable Target of a symbolic link and URL of an Internet shortcut, and the alias icon
/// (PANE-154, DEV-177, PANE-158, PANE-156).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct LinkTabTests {
    @Test func editingASymlinkTargetRecreatesTheLinkOnOK() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/latest", kind: .symlink)
        fixture.dataSource.setSymbolicLinkDestination("../Archive/2026", for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(controller.tab(.alias) as? AliasTab)
        #expect(tab.targetField.stringValue == "../Archive/2026")
        #expect(!tab.form.isShown("original"))
        tab.type("")
        #expect(controller.model.inputProblem != nil, "an empty target is refused")
        #expect(!controller.okButton.isEnabled)
        tab.type("../Archive/2027")
        #expect(controller.model.inputProblem == nil)
        #expect(controller.okButton.isEnabled)
        #expect(await controller.ok() == .applied)
        try await fixture.waitForIntents(1)
        guard case .retargetSymbolicLink(let link, let target)? = fixture.intents.last else {
            Issue.record("the link is re-created")
            return
        }
        #expect(link.dialogPath == url.dialogPath)
        #expect(target.dialogPath == fixture.base.url("Archive/2027").dialogPath, "the relative text resolves from the link's folder")
        #expect(controller.isClosed)
    }

    @Test func aRelativeTargetStaysRelativeWhenTheLinkIsRewritten() throws {
        let temp = try TemporaryDirectory(prefix: "LinkTabTests")
        let folder = try temp.createFolder("Docs")
        let link = folder.appending(component: "latest")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "../Archive/2026")
        let text = SymbolicLinkRetargetJob.linkText(for: temp.url("Archive/2027"), link: link, previousText: "../Archive/2026")
        #expect(text == "../Archive/2027")
        #expect(SymbolicLinkRetargetJob.linkText(for: temp.url("Archive/2027"), link: link, previousText: "/abs") == temp.url("Archive/2027").standardizedFileURL.path)
    }

    @Test func anInvalidURLDisablesApplyAndOK() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Desktop/Site.webloc")
        let link = try #require(URL(string: "https://example.com/docs"))
        fixture.dataSource.setInternetShortcut(InternetShortcutReader.Shortcut(url: link), for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(controller.tab(.alias) as? AliasTab)
        #expect(tab.urlField.stringValue == "https://example.com/docs")
        inLanguageSync("en") { tab.type("not a url") }
        #expect(withLanguage("en") { controller.model.inputProblem } == "Enter a valid URL.")
        #expect(withLanguage("de") { controller.model.inputProblem } == "Gib eine gültige URL ein.")
        #expect(tab.form.isShown("problem"))
        #expect(!controller.applyButton.isEnabled)
        #expect(!controller.okButton.isEnabled)
        #expect(await controller.apply() == .cancelled)
        #expect(fixture.intents.isEmpty)
        tab.type("https://example.org/new")
        #expect(controller.applyButton.isEnabled)
        #expect(!tab.form.isShown("problem"))
        #expect(await controller.apply() == .applied)
        guard case .updateInternetShortcut(let file, let address)? = fixture.intents.last else {
            Issue.record("the shortcut is rewritten")
            return
        }
        #expect(file.dialogPath == url.dialogPath)
        #expect(address.absoluteString == "https://example.org/new")
    }

    @Test func noNetworkRequestHappensUntilLoadIconIsClicked() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Desktop/Site.webloc")
        let link = try #require(URL(string: "https://example.com/docs"))
        fixture.dataSource.setInternetShortcut(InternetShortcutReader.Shortcut(url: link), for: url)
        let icon = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            NSColor.systemGreen.setFill()
            rect.fill()
            return true
        }
        fixture.dataSource.setFavicon(IconPickerSheet.pngData(of: icon))
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.alias) as? AliasTab)
        #expect(!fixture.dataSource.callLog.contains("favicon"), "opening the tab fetches nothing")
        #expect(!tab.loadIconButton.isHidden)
        #expect(tab.loadIconButton.isEnabled)
        #expect(withLanguage("de") { loc("properties.link.loadIcon") } == "Symbol laden")
        tab.loadIconButton.performClick(nil)
        await tab.pendingIconLoad?.value
        #expect(fixture.dataSource.callLog.filter { $0 == "favicon" }.count == 1)
        guard case .set? = controller.model.changes.customIcon else {
            Issue.record("the site icon becomes the shortcut's icon")
            return
        }
    }

    @Test func changeIconOnAnAliasChangesOnlyTheAliasFile() async throws {
        let fixture = try await PropertiesFixture.make()
        let alias = fixture.file("Desktop/Report alias", kind: .alias)
        let original = fixture.file("Documents/Report.pdf")
        fixture.dataSource.setAlias(AliasFacts(original: original, info: LinkResolver.AliasTargetInfo(targetPath: original.path), needsMount: false),
                                    for: alias)
        let controller = try await fixture.open([alias])
        let tab = try #require(controller.tab(.alias) as? AliasTab)
        #expect(!tab.changeIconButton.isHidden)
        tab.changeIconButton.performClick(nil)
        let sheet = try await fixture.base.waitForPresentation(count: 2)
        let sources = sheet.window.contentView?.allSubviews.compactMap { $0 as? NSSegmentedControl }.first
        #expect(sources?.segmentCount == 5, "the icon sheet of PANE-140 (Images, Symbols, Emoji, Apps, Paste)")
        #expect(deliver(Keys.escape, to: sheet.window))
        let png = try #require(IconPickerSheet.pngData(of: NSImage(size: NSSize(width: 8, height: 8))))
        controller.model.changes.customIcon = .set(png)
        #expect(await controller.apply() == .applied)
        guard case .job(let job)? = fixture.intents.last, let icon = job as? CustomIconJob else {
            Issue.record("a CustomIconJob")
            return
        }
        #expect(icon.target.dialogPath == alias.dialogPath, "the alias file gets the icon, not the original")
        #expect(icon.target.dialogPath != original.dialogPath)
        fixture.dataSource.setCustomIcon(true, for: alias)
        await controller.model.load()
        tab.restoreIconButton.performClick(nil)
        #expect(controller.model.changes.customIcon == .remove)
        #expect(await controller.apply() == .applied)
        let removal = fixture.intents.compactMap { intent -> CustomIconJob? in
            if case .job(let job) = intent { return job as? CustomIconJob }
            return nil
        }.last
        #expect(removal?.image == nil)
        #expect(removal?.target.dialogPath == alias.dialogPath)
    }
}

/// Properties ▸ Previous Versions: date buckets, undoable Restore, Restore To… conflicts
/// (DEV-152).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PreviousVersionsAcceptanceTests {
    private func versions(for url: URL, now: Date) -> FileVersionList {
        let day: TimeInterval = 86_400
        func version(_ id: String, _ age: TimeInterval, _ source: FileVersion.Source) -> FileVersion {
            FileVersion(id: id, itemURL: url, name: url.lastPathComponent, modificationDate: now.addingTimeInterval(-age), size: 10, source: source,
                        contentURL: URL(filePath: "/tmp/\(id)"))
        }
        return FileVersionList(itemURL: url, versions: [
            version("a", 3_600, .document(identifier: Data([1]))),
            version("b", day + 3_600, .timeMachine(backup: URL(filePath: "/Volumes/Backup"), diskName: "Backup")),
            version("c", 400 * day, .localSnapshot(name: "snap")),
        ], notes: [])
    }

    @Test func versionsAreGroupedByDateBuckets() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/Report.txt")
        // Noon in every time zone: an hour earlier is still today.
        let now = Calendar.current.startOfDay(for: Date(timeIntervalSinceReferenceDate: 812_000_000)).addingTimeInterval(43_200)
        fixture.dataSource.setVersions(versions(for: url, now: now), for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url], tab: .previousVersions) }
        let tab = try #require(controller.tab(.previousVersions) as? PreviousVersionsTab)
        await tab.pendingLoad?.value
        tab.now = { now }
        await inLanguage("en") { tab.modelDidChange(.identity) }
        await tab.pendingLoad?.value
        let titles = withLanguage("en") { tab.headingTitles }
        #expect(titles.count == 3)
        #expect(titles.first == withLanguage("en") { GroupBucket.RelativeDate.today.label } || titles.first == GroupBucket.RelativeDate.today.label)
        #expect(tab.rows.count == 6)
        #expect(tab.selectedVersion?.id == "a", "the first version is selected, never a heading")
        #expect(!tab.tableView(tab.tableView, shouldSelectRow: 0))
    }

    @Test func restoreIsUndoable() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/Report.txt")
        let now = Date()
        let list = versions(for: url, now: now)
        fixture.dataSource.setVersions(list, for: url)
        let controller = try await fixture.open([url], tab: .previousVersions)
        let tab = try #require(controller.tab(.previousVersions) as? PreviousVersionsTab)
        await tab.pendingLoad?.value
        let version = list.versions[0]
        let restore = Task { await tab.restore(version) }
        try await fixture.answerAlert("restore", of: controller.model)
        await restore.value
        #expect(fixture.dataSource.restoredVersions.count == 1)
        #expect(fixture.app.undo.canUndo)
        #expect(fixture.app.undo.undoActionName == withLanguage("en") { loc("properties.versions.restoreAction") }
            || fixture.app.undo.undoActionName == loc("properties.versions.restoreAction"))
        _ = await fixture.app.undo.undo()
        #expect(fixture.dataSource.undoneVersionRestores.count == 1)
        #expect(fixture.dataSource.undoneVersionRestores.first?.0.dialogPath == url.dialogPath)
        #expect(fixture.app.undo.canRedo)
        _ = await fixture.app.undo.redo()
        #expect(fixture.dataSource.restoredVersions.count == 2, "Redo restores the version again")
    }

    @Test func restoreToAFolderWithTheSameNameOffersReplaceAndKeepBoth() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/Report.txt")
        let list = versions(for: url, now: Date())
        fixture.dataSource.setVersions(list, for: url)
        let target = fixture.folder("Restored")
        fixture.file("Restored/Report.txt")
        fixture.dataSource.setExistingRestoreTarget(target.appending(component: "Report.txt"))
        let controller = try await fixture.open([url], tab: .previousVersions)
        let tab = try #require(controller.tab(.previousVersions) as? PreviousVersionsTab)
        await tab.pendingLoad?.value
        let version = list.versions[0]

        let keepBoth = Task { await tab.restore(version, into: target) }
        let alert = try await fixture.waitForAlert(of: controller.model)
        #expect(alert.content.buttons.map(\.id) == ["replace", "keepBoth", "cancel"])
        try await fixture.answerAlert("keepBoth", of: controller.model)
        await keepBoth.value
        #expect(fixture.dataSource.restoreToNames.last?.0 == "Report (2).txt")
        #expect(fixture.dataSource.restoreToNames.last?.1 == false)

        let replace = Task { await tab.restore(version, into: target) }
        try await fixture.answerAlert("replace", of: controller.model)
        await replace.value
        #expect(fixture.dataSource.restoreToNames.last?.0 == "Report.txt")
        #expect(fixture.dataSource.restoreToNames.last?.1 == true)
    }
}

/// Tags of a multi-item Properties window (MAC-G026).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PropertiesMultiItemTagsTests {
    private func sevenItems(_ fixture: PropertiesFixture) -> [URL] {
        (1...7).map { index in
            fixture.file("Documents/item\(index).txt", tags: index <= 3 ? [FinderTag(name: "Work"), FinderTag(name: "Shared")] : [FinderTag(name: "Shared")])
        }
    }

    @Test func aMixedTokenOffersAddAndRemoveFromAllItems() async throws {
        let fixture = try await PropertiesFixture.make()
        let urls = sevenItems(fixture)
        let controller = try await inLanguage("en") { try await fixture.open(urls) }
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        let work = try #require(controller.model.effectiveTags.first { $0.tag.name == "Work" })
        #expect(work.isMixed)
        #expect(work.count == 3 && work.total == 7)
        let menu = try #require(withLanguage("en") { tab.tagEditor.menu(for: work) })
        #expect(menu.items.map(\.title) == ["Add to All Items", "Remove from All Items"])
        let german = try #require(withLanguage("de") { tab.tagEditor.menu(for: work) })
        #expect(german.items.map(\.title) == ["Allen Objekten hinzufügen", "Von allen Objekten entfernen"])
        #expect(withLanguage("de") { loc("properties.tags.mixed \(3) \(7)") }.contains("3 von 7"))

        // Add to All Items and OK: one write for all seven items.
        let add = try #require(menu.items.first)
        _ = add.target?.perform(add.action, with: add)
        #expect(fixture.intents.isEmpty, "nothing is written before OK")
        #expect(await controller.ok() == .applied)
        try await fixture.waitForIntents(1)
        guard case .writeProperties(let targets, let changes)? = fixture.intents.last else {
            Issue.record("one property write")
            return
        }
        #expect(targets.count == 7)
        #expect(changes == [.addTags([FinderTag(name: "Work")])])
        #expect(fixture.intents.count == 1, "one job, one undo step")
    }

    @Test func deletingANormalTokenRemovesItFromAllAndCancelWritesNothing() async throws {
        let fixture = try await PropertiesFixture.make()
        let urls = sevenItems(fixture)
        let controller = try await fixture.open(urls)
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        tab.tagEditor.remove("Shared")
        controller.cancel()
        #expect(fixture.intents.isEmpty, "Cancel leaves every item unchanged")

        let again = try await fixture.open(urls)
        let againTab = try #require(again.tab(.general) as? GeneralTab)
        againTab.tagEditor.remove("Shared")
        #expect(await again.apply() == .applied)
        guard case .writeProperties(let targets, let changes)? = fixture.intents.last else {
            Issue.record("one property write")
            return
        }
        #expect(targets.count == 7)
        #expect(changes == [.removeTags(["Shared"])])
    }
}

/// Effective Access limits (PANE-124).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct EffectiveAccessAcceptanceTests {
    @Test func systemLibraryIsLimitedBySystemIntegrityProtection() {
        let attributes = FakePropertiesDataSource.attributes(path: "/System/Library", isDirectory: true, flags: UInt32(SF_RESTRICTED))
        let rows = withLanguage("en") {
            EffectiveAccessRows.rows(access: EffectiveAccess(canRead: true, canWrite: false, canExecute: true, canDelete: false), attributes: attributes,
                                     entries: [], principal: nil, isReadOnlyVolume: false)
        }
        #expect(rows[1].isGranted == false)
        #expect(rows[1].limit == .systemIntegrityProtection)
        #expect(rows[3].limit == .systemIntegrityProtection)
        #expect(withLanguage("en") { EffectiveAccessLimit.systemIntegrityProtection.title } == "System Integrity Protection")
        #expect(withLanguage("de") { EffectiveAccessLimit.systemIntegrityProtection.title } == "Systemintegritätsschutz")
    }

    @Test func aLockedFileIsLimitedByLockedAndTheTCCFootnoteIsShown() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/a.txt")
        let locked = FakePropertiesDataSource.attributes(path: url.dialogPath, flags: UInt32(UF_IMMUTABLE))
        let rows = EffectiveAccessRows.rows(access: EffectiveAccess(canRead: true, canWrite: false, canExecute: false, canDelete: false), attributes: locked,
                                            entries: [], principal: nil, isReadOnlyVolume: false)
        #expect(rows[3].limit == .locked)
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.security) as? SecurityTab)
        let sheet = withLanguage("en") {
            AdvancedSecuritySheet(context: tab.context, url: url, state: SecurityTabTests.state(mode: 0o644, isDirectory: false, entries: []), infos: [],
                                  accounts: nil)
        }
        let footnote = withLanguage("en") { loc("properties.effective.footnote") }
        #expect(sheet.window.allLabelTexts.contains(footnote), "the TCC footnote is shown")
        #expect(footnote.contains("Privacy"))
    }
}

/// Properties of a Trash item (PANE-161).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct TrashItemPropertiesTests {
    /// A fixture whose Trash holds Report.pdf (recorded with its origin) and Photo.jpg (unknown
    /// origin).
    private func makeFixture(originExists: Bool = true) async throws -> (PropertiesFixture, URL, URL) {
        var trashFolder: URL?
        let fixture = try await PropertiesFixture.make { temp, fakes in
            let homeTrash = try temp.createFolder("HomeTrash")
            trashFolder = homeTrash
            _ = try temp.createFile("HomeTrash/Report.pdf", contents: "report")
            _ = try temp.createFile("HomeTrash/Photo.jpg", contents: "photo")
            let root = TrashRoot(url: homeTrash, kind: .home, volumeRoot: URL(filePath: "/"), volumeName: "Macintosh HD", volumeUUID: "BOOT")
            let origin = temp.url("Users/alex/Projects/Report.pdf").path(percentEncoded: false)
            let record = TrashRecord(trashedAbsolutePath: homeTrash.appending(component: "Report.pdf").path(percentEncoded: false), trashVolumeRoot: "/",
                                     trashVolumeUUID: "BOOT", originalAbsolutePath: origin, originalVolumeRoot: "/", originalVolumeUUID: "BOOT",
                                     dateDeleted: Date(timeIntervalSinceReferenceDate: 800_000_000))
            fakes.trash = TrashInventory(locator: FixedTrashRootLocator(ownRoots: [root]), ledger: { [record] }, volumeRootForUUID: { $0 == "BOOT" ? "/" : nil })
        }
        let trash = try #require(trashFolder)
        let report = trash.appending(component: "Report.pdf")
        let photo = trash.appending(component: "Photo.jpg")
        fixture.fileSystem.addFile(report.path(percentEncoded: false))
        fixture.fileSystem.addFile(photo.path(percentEncoded: false))
        if originExists { fixture.folder("Projects") }
        fixture.app.trash.setNeedsRescan()
        try await eventuallyOnMain("the Trash is scanned") {
            fixture.app.trash.trashItem(for: ItemID(url: report)) != nil && fixture.app.trash.trashItem(for: ItemID(url: photo)) != nil
        }
        return (fixture, report, photo)
    }

    @Test func aTrashItemShowsOriginAndDeletedAndARestoreThatClosesTheWindow() async throws {
        let (fixture, report, _) = try await makeFixture()
        let controller = try await inLanguage("en") { try await fixture.open([report]) }
        #expect(controller.model.kind == .trashItem)
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        #expect(tab.form.isShown("origin"))
        #expect(tab.originValue.stringValue.hasSuffix("/Projects"))
        #expect(tab.form.isShown("deleted"))
        #expect(!tab.deletedValue.stringValue.isEmpty)
        #expect(tab.nameField.isHidden, "the name is read-only")
        #expect(tab.headerLabel.stringValue == "Report.pdf")
        #expect(tab.restoreButton.title == withLanguage("en") { loc("properties.trash.restore") } || tab.restoreButton.title == loc("properties.trash.restore"))
        await tab.restoreFromTrash()
        guard case .restore(let items, let destination)? = fixture.intents.last else {
            Issue.record("a restore")
            return
        }
        #expect(destination == nil)
        #expect(items.first?.originalURL?.dialogPath.hasSuffix("/Projects/Report.pdf") == true)
        #expect(controller.isClosed, "Restore closes the window")
    }

    @Test func aMissingOriginFolderIsRecreatedOnlyAfterTheQuestion() async throws {
        let (fixture, report, _) = try await makeFixture(originExists: false)
        let controller = try await fixture.open([report])
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        let cancelled = Task { await tab.restoreFromTrash() }
        let alert = try await fixture.waitForAlert(of: controller.model)
        #expect(alert.content.message.contains("Projects"))
        try await fixture.answerAlert("cancel", of: controller.model)
        await cancelled.value
        #expect(fixture.intents.isEmpty)
        #expect(!controller.isClosed)
        let confirmed = Task { await tab.restoreFromTrash() }
        try await fixture.answerAlert("restore", of: controller.model)
        await confirmed.value
        guard case .restore? = fixture.intents.last else {
            Issue.record("the restore runs and re-creates the folder")
            return
        }
    }

    @Test func aWindowsRecycleBinItemRestoresWithItsInfoFileAndAsksAsAnotherComputersItem() async throws {
        let sid = "S-1-5-21-111-222-333-1001"
        var recycleFile: URL?
        var volumeRoot: URL?
        let fixture = try await PropertiesFixture.make(settings: [AppSettings.Keys.filesTrashShowOtherComputersItems.name: .bool(true)]) { temp, fakes in
            let usb = try temp.createFolder("Volumes/USB")
            volumeRoot = usb
            let bin = try temp.createFolder("Volumes/USB/$RECYCLE.BIN/\(sid)")
            recycleFile = try temp.createFile("Volumes/USB/$RECYCLE.BIN/\(sid)/$RABC123.jpg", contents: "photo")
            let info = RecycleBinInfo(version: 2, size: 5, dateDeleted: Date(timeIntervalSince1970: 1_700_000_000), originalPath: "E:\\Photos\\x.jpg")
            try info.encodedVersion2().write(to: bin.appending(component: "$IABC123.jpg"))
            let windows = TrashRoot(url: bin, kind: .windowsRecycleBin(sid: sid), volumeRoot: usb, volumeName: "USB", volumeUUID: "USB-UUID")
            fakes.trash = TrashInventory(locator: FixedTrashRootLocator(ownRoots: [], otherComputerRoots: [windows]), ledger: { [] },
                                         volumeRootForUUID: { $0 == "USB-UUID" ? usb.path(percentEncoded: false) : nil })
        }
        let item = try #require(recycleFile)
        let usb = try #require(volumeRoot)
        fixture.fileSystem.addFile(item.path(percentEncoded: false))
        fixture.fileSystem.addFolder(usb.appending(component: "Photos").path(percentEncoded: false))
        fixture.app.trash.setNeedsRescan()
        try await eventuallyOnMain("the Recycle Bin is scanned") { fixture.app.trash.trashItem(for: ItemID(url: item)) != nil }
        let controller = try await fixture.open([item])
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        await tab.restoreFromTrash()
        guard case .restore(let items, let destination)? = fixture.intents.last, let restored = items.first else {
            Issue.record("a restore of the Windows item")
            return
        }
        #expect(destination == nil)
        #expect(restored.isFromOtherComputer, "items deleted on other computers ask once before they are restored")
        #expect(restored.windowsInfoURL?.lastPathComponent == "$IABC123.jpg", "the $I file goes along with its $R file")
        #expect(restored.originalURL?.dialogPath == usb.appending(components: "Photos", "x.jpg").dialogPath)
    }

    @Test func anOwnTrashItemIsNotRestoredAsAnotherComputersItem() async throws {
        let (fixture, report, _) = try await makeFixture()
        let controller = try await fixture.open([report])
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        await tab.restoreFromTrash()
        guard case .restore(let items, _)? = fixture.intents.last, let restored = items.first else {
            Issue.record("a restore")
            return
        }
        #expect(!restored.isFromOtherComputer)
        #expect(restored.windowsInfoURL == nil)
    }

    @Test func anUnknownOriginOffersRestoreTo() async throws {
        let (fixture, _, photo) = try await makeFixture()
        let controller = try await inLanguage("en") { try await fixture.open([photo]) }
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        #expect(tab.originValue.stringValue == withLanguage("en") { loc("properties.trash.originUnknown") } || tab.originValue.stringValue == loc("properties.trash.originUnknown"))
        #expect(tab.restoreButton.title == withLanguage("en") { loc("properties.trash.restoreTo") } || tab.restoreButton.title == loc("properties.trash.restoreTo"))
        let target = fixture.folder("Pictures")
        let restore = Task { await tab.restoreFromTrash() }
        try await eventuallyOnMain("the folder picker is shown") { fixture.windows.folderPicker.currentSheet != nil }
        let picker = try #require(fixture.windows.folderPicker.currentSheet)
        await picker.commitPath(target.path(percentEncoded: false))
        try await eventuallyOnMain("the folder is selected") { picker.selectedFolder?.dialogPath == target.dialogPath }
        picker.chooseButton.performClick(nil)
        await restore.value
        guard case .restore(_, let destination)? = fixture.intents.last else {
            Issue.record("a restore into the chosen folder")
            return
        }
        #expect(destination?.dialogPath == target.dialogPath)
    }
}
