import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Properties ▸ General and the apply pipeline (PANE-108 … PANE-119, PANE-135, PANE-136,
/// PANE-142, DEV-187).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PropertiesModelTests {
    private func general(_ controller: PropertiesWindowController) throws -> GeneralTab {
        try #require(controller.tab(.general) as? GeneralTab)
    }

    // MARK: Type, rows, sizes, dates

    @Test func typeTextsFollowTheWindowsRules() {
        func entry(_ path: String, kind: ItemKind, type: String) -> PropertiesEntry {
            var entry = PropertiesEntry(url: URL(filePath: path))
            entry.item = FileItem(url: URL(filePath: path), kind: kind, typeDescription: type)
            return entry
        }
        withLanguage("en") {
            #expect(GeneralTab.typeText(for: entry("/a/notes.txt", kind: .file, type: "Plain Text Document")) == "Plain Text Document (.txt)")
            #expect(GeneralTab.typeText(for: entry("/a/README", kind: .file, type: "Document")) == "File")
            #expect(GeneralTab.typeText(for: entry("/a/data.xyz123", kind: .file, type: "")) == "XYZ123 File (.xyz123)")
            #expect(GeneralTab.typeText(for: entry("/a/Folder", kind: .folder, type: "Folder")) == "Folder")
            #expect(GeneralTab.typeText(for: entry("/a/x alias", kind: .alias, type: "Alias")) == "Alias")
        }
        withLanguage("de") {
            #expect(GeneralTab.typeText(for: entry("/a/README", kind: .file, type: "Dokument")) == "Datei")
            #expect(GeneralTab.typeText(for: entry("/a/link", kind: .symlink, type: "")) == "Symbolischer Link")
            #expect(GeneralTab.typeText(for: entry("/a/data.xyz123", kind: .file, type: "")) == "XYZ123-Datei (.xyz123)")
        }
    }

    @Test func rowsAppearInWindowsOrderWithDetailedSizes() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt", size: 1_573_376, typeDescription: "Plain Text Document")
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try general(controller)
        let order = tab.form.visibleRowIdentifiers.filter { !$0.hasPrefix("separator") && $0 != "header" && $0 != "tags" }
        #expect(Array(order.prefix(9)) == ["type", "opensWith", "changeAll", "location", "size", "sizeOnDisk", "created", "modified", "moreDates"])
        #expect(order.contains("attributes"))
        #expect(tab.typeValue.stringValue == "Plain Text Document (.txt)")
        #expect(tab.sizeValue.stringValue == "1.50 MB (1,573,376 bytes)")
        #expect(tab.locationValue.stringValue == URL(filePath: fixture.path("Documents")).dialogPath)
        inLanguageSync("de") { tab.reload() }
        #expect(tab.sizeValue.stringValue == "1,50 MB (1.573.376 Bytes)")
    }

    @Test func datesUseTheLongPropertiesFormatAndMoreDatesAddsTheRest() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/notes.txt")
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try general(controller)
        let date = Date(timeIntervalSinceReferenceDate: 812_000_000)
        let expected = DateFormatterStyle.propertiesString(from: date, locale: Locale(identifier: "en"), timeZone: .autoupdatingCurrent)
        #expect(tab.createdValue.stringValue == expected)
        #expect(!tab.form.isShown("dateAdded"))
        tab.moreDates.isExpanded = true
        #expect(tab.form.isShown("moreDates"))
    }

    @Test func folderShowsLiveContainsAndStopsTheSpinner() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder("Projects")
        fixture.dataSource.holdSizeStreams()
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try general(controller)
        #expect(controller.model.isCalculatingSize)
        fixture.dataSource.sendSize(FolderSizeSnapshot(fileCount: 10, folderCount: 2, logicalSize: 2_048, allocatedSize: 4_096), for: url)
        try await eventuallyOnMain("first snapshot") { controller.model.liveSize?.fileCount == 10 }
        fixture.dataSource.sendSize(FolderSizeSnapshot(fileCount: 1_000, folderCount: 50, logicalSize: 1_048_576, allocatedSize: 1_052_672,
                                                       unreadableFolderCount: 1, isComplete: true), for: url, finish: true)
        try await eventuallyOnMain("walk finished") { !controller.model.isCalculatingSize }
        inLanguageSync("en") { tab.reload() }
        #expect(tab.containsValue.stringValue == "1,000 Files, 50 Folders")
        #expect(tab.sizeValue.stringValue == "1.00 MB (1,048,576 bytes)")
        #expect(tab.form.isShown("unreadable"))
        inLanguageSync("de") { tab.reload() }
        #expect(tab.containsValue.stringValue == "1.000 Dateien, 50 Ordner")
        #expect(withLanguage("en") { loc("properties.counts \(1) \(1)") } == "1 File, 1 Folder")
    }

    // MARK: Rename (PANE-108)

    @Test func okRenamesWithTheInlineRules() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/draft.txt")
        let controller = try await fixture.open([url])
        let tab = try general(controller)
        tab.nameField.stringValue = "final.txt"
        tab.commitEditing()
        #expect(controller.model.changes.name == "final.txt")
        #expect(await controller.ok() == .applied)
        try await fixture.waitForIntents(1)
        #expect(fixture.intents.map(\.summary) == ["rename draft.txt → final.txt"])
    }

    @Test func extensionChangeAsksAndKeepUsesTheOldExtension() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/draft.txt")
        let controller = try await fixture.open([url])
        controller.model.setName("draft.md")
        let task = Task { await controller.apply() }
        try await fixture.answerAlert("keepOld", of: controller.model)
        #expect(await task.value == .applied)
        #expect(fixture.intents.isEmpty)
    }

    @Test func extensionChangeUseNewRenames() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/draft.txt")
        let controller = try await fixture.open([url])
        controller.model.setName("notes.md")
        let task = Task { await controller.apply() }
        try await fixture.answerAlert("useNew", of: controller.model)
        #expect(await task.value == .applied)
        #expect(fixture.intents.map(\.summary) == ["rename draft.txt → notes.md"])
        let message = try #require(controller.model.currentAlert?.content.message)
        #expect(message == NameValidator.Issue.extensionChange(from: "txt", to: "md").localizedDescription)
    }

    @Test func extensionChangeKeepAppliesTheNewBaseNameWithTheOldExtension() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/draft.txt")
        let controller = try await fixture.open([url])
        controller.model.setName("notes.md")
        let task = Task { await controller.apply() }
        try await fixture.answerAlert("keepOld", of: controller.model)
        #expect(await task.value == .applied)
        #expect(fixture.intents.map(\.summary) == ["rename draft.txt → notes.txt"])
    }

    @Test func escapeOnTheExtensionQuestionKeepsTheWindow() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/draft.txt")
        let controller = try await fixture.open([url])
        controller.model.setName("notes.md")
        let task = Task { await controller.ok() }
        try await fixture.answerAlert("cancel", of: controller.model)
        #expect(await task.value == .cancelled)
        #expect(!controller.isClosed)
        #expect(fixture.intents.isEmpty)
    }

    @Test func invalidNamesAreRejectedWithTheInlineMessage() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/draft.txt")
        let controller = try await fixture.open([url])
        controller.model.setName("a:b.txt")
        let task = Task { await controller.apply() }
        try await eventuallyOnMain("error alert") { controller.model.currentAlert != nil }
        let rules = fixture.app.nameRules(for: url.deletingLastPathComponent())
        let expected = NameValidator.validate("a:b.txt", rules: rules, isFolder: false, originalName: "draft.txt").errors.first?.localizedDescription
        #expect(controller.model.currentAlert?.content.message == expected)
        try await fixture.answerAlert("ok", of: controller.model)
        #expect(await task.value == .cancelled)
        #expect(fixture.intents.isEmpty)
    }

    @Test func conflictsOfferTheKeepBothName() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/draft.txt")
        fixture.file("Documents/taken.txt")
        let controller = try await fixture.open([url])
        controller.model.setName("taken.txt")
        let task = Task { await controller.apply() }
        try await eventuallyOnMain("conflict alert") { controller.model.currentAlert != nil }
        #expect(controller.model.currentAlert?.content.message == loc("ops.rename.conflict.file"))
        try await fixture.answerAlert(RenameConflictChoice.renameToSuggestion.rawValue, of: controller.model)
        #expect(await task.value == .applied)
        #expect(fixture.intents.map(\.summary) == ["rename draft.txt → taken (2).txt"])
    }

    @Test func caseOnlyRenamesNeedNoConflictQuestion() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/draft.txt")
        let controller = try await fixture.open([url])
        controller.model.setName("Draft.txt")
        #expect(await controller.apply() == .applied)
        #expect(fixture.intents.map(\.summary) == ["rename draft.txt → Draft.txt"])
    }

    // MARK: Attributes (PANE-114, PANE-136, PANE-142)

    @Test func multipleItemsSummarizeCountsTypesAndFolders() async throws {
        let fixture = try await PropertiesFixture.make()
        let a = fixture.file("Documents/a.txt", typeDescription: "Plain Text Document")
        let b = fixture.file("Documents/b.txt", typeDescription: "Plain Text Document")
        let folder = fixture.folder("Documents/Sub")
        let controller = try await inLanguage("en") { try await fixture.open([a, b, folder]) }
        let tab = try general(controller)
        #expect(tab.headerLabel.stringValue == "2 Files, 1 Folder")
        #expect(tab.typeValue.stringValue == "Multiple types")
        #expect(tab.locationValue.stringValue == "All in " + URL(filePath: fixture.path("Documents")).dialogPath)
        inLanguageSync("de") { tab.reload() }
        #expect(tab.headerLabel.stringValue == "2 Dateien, 1 Ordner")
        let same = try await inLanguage("en") { try await fixture.open([a, b]) }
        #expect(try general(same).typeValue.stringValue == "All of type Plain Text Document")
        let other = fixture.file("Downloads/c.txt")
        let various = try await inLanguage("en") { try await fixture.open([a, other]) }
        #expect(try general(various).locationValue.stringValue == "Various folders")
    }

    @Test func mixedHiddenIsTriStateAndCheckingHidesBoth() async throws {
        let fixture = try await PropertiesFixture.make()
        let visible = fixture.file("Documents/a.txt")
        let hidden = fixture.file("Documents/b.txt", flags: .hidden)
        fixture.dataSource.setAttributes(FakePropertiesDataSource.attributes(path: hidden.path, flags: UInt32(UF_HIDDEN)), for: hidden)
        let controller = try await fixture.open([visible, hidden])
        let tab = try general(controller)
        #expect(tab.hiddenBox.allowsMixedState)
        #expect(tab.hiddenBox.state == .mixed)
        tab.hiddenBox.performClick(nil)
        #expect(controller.model.changes.hidden == true)
        #expect(tab.hiddenBox.state == .on)
        #expect(await controller.apply() == .applied)
        #expect(fixture.intents.map(\.summary) == ["attributes attributes.hidden itemsOnly"])
    }

    @Test func dotNamesHaveAFixedHiddenBox() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/.env")
        let controller = try await fixture.open([url])
        let tab = try general(controller)
        #expect(tab.hiddenBox.state == .on)
        #expect(!tab.hiddenBox.isEnabled)
        #expect(tab.hiddenBox.toolTip == AttributeJob.dotNameHiddenToolTip)
    }

    @Test func folderAttributeChangesAskForTheScope() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder("Projects")
        let controller = try await fixture.open([url])
        let tab = try general(controller)
        #expect(tab.readOnlyBox.allowsMixedState)
        controller.model.changes.hidden = true
        let task = Task { await controller.apply() }
        try await eventuallyOnMain("scope question") { controller.model.currentAlert != nil }
        let alert = try #require(controller.model.currentAlert)
        #expect(alert.content.message == AttributeJob.confirmationTitle)
        let choices = try #require(alert.alert.accessoryView as? AttributeScopeSheet.Choices)
        #expect(choices.thisFolderOnly.state == .on)
        choices.enclosedItems.performClick(nil)
        alert.choose("ok")
        #expect(await task.value == .applied)
        #expect(fixture.intents.map(\.summary) == ["attributes attributes.hidden enclosed"])
    }

    @Test func unlockingRunsFirstAndLockingRunsLast() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/locked.txt", flags: .locked)
        fixture.dataSource.setAttributes(FakePropertiesDataSource.attributes(path: url.path, flags: UInt32(UF_IMMUTABLE)), for: url)
        let controller = try await fixture.open([url])
        controller.model.changes.locked = false
        controller.model.changes.comment = "Unlocked"
        let task = Task { await controller.apply() }
        try await fixture.waitForIntents(1)
        #expect(fixture.intents.map(\.summary) == ["attributes attributes.locked itemsOnly"])
        #expect(try await fixture.finishJobs(of: task) == .applied)
        #expect(fixture.intents.map(\.summary) == ["attributes attributes.locked itemsOnly", "write comments"])

        let other = fixture.file("Documents/open.txt")
        let second = try await fixture.open([other])
        second.model.changes.locked = true
        second.model.setName("renamed.txt")
        let secondTask = Task { await second.apply() }
        try await fixture.waitForIntents(3)
        #expect(fixture.intents.last?.summary == "rename open.txt → renamed.txt")
        #expect(try await fixture.finishJobs(of: secondTask) == .applied)
        guard case .setAttributes(let targets, _, _)? = fixture.intents.last else {
            Issue.record("locking is the last step")
            return
        }
        #expect(targets.first?.lastPathComponent == "renamed.txt")
    }

    @Test func readOnlyHelpAndLabelsAreLocalized() {
        withLanguage("en") {
            #expect(loc("properties.attributes.readOnly") == "Read-only")
            #expect(loc("properties.attributes.readOnlyHelp") == "Locked items can’t be changed, renamed or deleted.")
        }
        withLanguage("de") {
            #expect(loc("properties.attributes.readOnly") == "Schreibgeschützt")
            #expect(loc("properties.attributes.hidden") == "Versteckt")
            #expect(loc("properties.attributes.advanced") == "Erweitert\u{00A0}…")
        }
    }

    @Test func triStateClicksNeverReturnToMixedUnlessItStartedMixed() {
        #expect(GeneralTab.normalizedClick(.mixed, initial: .off) == .on)
        #expect(GeneralTab.normalizedClick(.mixed, initial: .mixed) == .mixed)
        #expect(GeneralTab.normalizedClick(.off, initial: .mixed) == .off)
    }

    // MARK: Quarantine and More Info (PANE-118, PANE-119)

    @Test func quarantinedFilesOfferUnblock() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Downloads/setup.pdf", flags: .quarantined)
        let quarantine = QuarantineInfo(agentName: "Safari", dataURL: URL(string: "https://example.com/setup.pdf"),
                                        timestamp: Date(timeIntervalSinceReferenceDate: 812_000_000))
        fixture.dataSource.setAttributes(FakePropertiesDataSource.attributes(path: url.path, quarantine: quarantine), for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try general(controller)
        #expect(tab.form.isShown("security"))
        #expect(tab.securityNote.stringValue == "This file came from another computer and might be blocked to help protect this computer.")
        #expect(tab.whereFromValue.stringValue.hasPrefix("Downloaded by Safari from example.com on "))
        tab.unblockBox.performClick(nil)
        #expect(controller.model.changes.unblock)
        #expect(await controller.apply() == .applied)
        guard case .writeProperties(_, let changes)? = fixture.intents.last else {
            Issue.record("unblock writes the quarantine")
            return
        }
        #expect(changes == [.quarantine(nil)])
        #expect(withLanguage("de") { loc("properties.security.unblock") } == "Zulassen")
    }

    @Test func unquarantinedFilesShowNoSecurityBlock() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await fixture.open([fixture.file("Documents/plain.txt")])
        #expect(try !general(controller).form.isShown("security"))
    }

    @Test func unblockingAnAppWarnsFirst() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Downloads/Tool.app", kind: .package)
        fixture.dataSource.setAttributes(FakePropertiesDataSource.attributes(path: url.path, quarantine: QuarantineInfo(agentName: "Safari")), for: url)
        let controller = try await fixture.open([url])
        #expect(controller.model.kind == .application)
        controller.model.changes.unblock = true
        let task = Task { await controller.apply() }
        try await eventuallyOnMain("app warning") { controller.model.currentAlert != nil }
        #expect(controller.model.currentAlert?.content.message == loc("properties.unblock.appWarning"))
        try await fixture.answerAlert("cancel", of: controller.model)
        #expect(await task.value == .cancelled)
        #expect(fixture.intents.isEmpty)
    }

    @Test func moreInfoShowsAppFactsAndWritesFlags() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Applications/Tool.app", kind: .package)
        fixture.fakes.metadata.setValues([.version: .string("2.1"), .copyright: .string("© Example"), .architecture: .strings(["arm64", "x86_64"])],
                                         for: url.path)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try general(controller)
        tab.moreInfo.isExpanded = true
        #expect(tab.form.isShown("version"))
        #expect(tab.versionValue.stringValue == "2.1")
        #expect(tab.architectureValue.stringValue == "Universal")
        #expect(tab.form.isShown("rosetta"))
        tab.hideExtensionBox.performClick(nil)
        #expect(controller.model.changes.extensionHidden == true)
        #expect(withLanguage("en") { GeneralTab.architectureText(.string("arm64")) } == "Apple silicon")
        #expect(withLanguage("en") { GeneralTab.architectureText(.strings(["x86_64"])) } == "Intel")
    }

    // MARK: Tags (PANE-119, MAC-G026)

    @Test func tagEditsBecomeOneWrite() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/a.txt", tags: [FinderTag(name: "Old", color: .red)])
        let controller = try await fixture.open([url])
        let tab = try general(controller)
        #expect(tab.tagEditor.tokens.map(\.title) == ["Old"])
        tab.tagEditor.add(named: "Work")
        tab.tagEditor.remove("Old")
        #expect(tab.tagEditor.tokens.map(\.title) == ["Work"])
        #expect(await controller.apply() == .applied)
        guard case .writeProperties(_, let changes)? = fixture.intents.last else {
            Issue.record("tags are written")
            return
        }
        #expect(changes == [.tags([FinderTag(name: "Work")])])
    }

    // MARK: Opens with (PANE-110, DEV-187)

    @Test func opensWithListsTheDefaultAndChangesPerFileOrTypeWide() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/a.txt")
        let textEdit = ApplicationInfo(url: URL(filePath: "/System/Applications/TextEdit.app"), bundleIdentifier: "com.apple.TextEdit", name: "TextEdit")
        let code = ApplicationInfo(url: URL(filePath: "/Applications/Code.app"), bundleIdentifier: "com.example.code", name: "Code")
        fixture.dataSource.setDefaultApplication(textEdit, for: url)
        fixture.dataSource.setApplications([textEdit, code], for: url)
        let controller = try await fixture.open([url])
        let tab = try general(controller)
        try await eventuallyOnMain("apps loaded") { tab.opensWithPopUp.itemTitles.contains("Code") }
        #expect(tab.opensWithPopUp.titleOfSelectedItem == "TextEdit")
        #expect(tab.opensWithPopUp.itemTitles.last?.replacingOccurrences(of: "\u{00A0}", with: " ")
            == loc("properties.opensWith.other").replacingOccurrences(of: "\u{00A0}", with: " "))
        tab.opensWithPopUp.selectItem(withTitle: "Code")
        tab.opensWithPopUp.sendAction(tab.opensWithPopUp.action, to: tab.opensWithPopUp.target)
        try await eventuallyOnMain("per-file default") { fixture.dataSource.defaultApplicationChanges.count == 1 }
        #expect(fixture.dataSource.defaultApplicationChanges.first?.typeWide == false)
        #expect(fixture.dataSource.defaultApplicationChanges.first?.app == code.url)

        tab.changeAllButton.performClick(nil)
        try await fixture.answerAlert("continue", of: controller.model)
        try await eventuallyOnMain("type-wide default") { fixture.dataSource.defaultApplicationChanges.count == 2 }
        #expect(fixture.dataSource.defaultApplicationChanges.last?.typeWide == true)
    }
}

/// A synchronous forced-language scope for view updates.
@MainActor
func inLanguageSync(_ language: String, _ body: () -> Void) {
    LocalizationOverride.$language.withValue(language) { body() }
}
