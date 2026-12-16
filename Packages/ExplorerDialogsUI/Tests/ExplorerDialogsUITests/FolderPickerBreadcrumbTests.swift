import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The Move To/Copy To picker's breadcrumb, typed paths with AutoSuggest and the refusal
/// feedback of a path that cannot be shown (NAV-172, A11Y-G121).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct FolderPickerBreadcrumbTests {
    private func open(_ makeRequest: (PropertiesFixture) -> FolderPickerRequest) async throws
        -> (PropertiesFixture, FolderPickerSheet, Task<URL?, Never>, RecordingDialogHost.Presentation) {
        let fixture = try await PropertiesFixture.make()
        for folder in ["Desktop", "Documents", "Downloads", "Documents/Work", "Documents/Work/2026", "Documents/Archive"] { fixture.folder(folder) }
        fixture.file("Documents/notes.txt")
        let dialog = FolderPickerDialog(app: fixture.app, environment: fixture.base.environment, host: fixture.host)
        let request = makeRequest(fixture)
        let run = Task { await dialog.chooseFolder(request, placement: .applicationModal, itemName: "a.txt") }
        let presentation = try await fixture.base.waitForPresentation()
        guard let sheet = dialog.currentSheet else { throw FixtureError.missingDialog }
        return (fixture, sheet, run, presentation)
    }

    @Test func theBreadcrumbShowsTheSelectedFolderAndAClickSelectsAComponent() async throws {
        let (fixture, sheet, run, presentation) = try await open {
            FolderPickerRequest(purpose: .copyTo, itemCount: 1, initialFolder: $0.base.url("Documents/Work/2026"))
        }
        let selected = fixture.base.url("Documents/Work/2026")
        try await eventuallyOnMain("the initial folder is selected") { sheet.selectedFolder?.dialogPath == selected.dialogPath }
        let titles = sheet.breadcrumb.pathItems.map(\.title)
        #expect(titles.suffix(3) == ["Documents", "Work", "2026"])
        #expect(sheet.breadcrumbFolders.last?.dialogPath == selected.dialogPath)
        #expect(sheet.breadcrumb.accessibilityLabel()?.isEmpty == false)
        #expect((sheet.breadcrumb.accessibilityValue() as? String)?.hasSuffix("Documents › Work › 2026") == true)
        let documents = try #require(sheet.breadcrumbFolders.firstIndex { $0.dialogPath == fixture.base.url("Documents").dialogPath })
        sheet.selectBreadcrumbComponent(at: documents)
        try await eventuallyOnMain("Documents is selected") { sheet.selectedFolder?.dialogPath == fixture.base.url("Documents").dialogPath }
        #expect(sheet.breadcrumb.pathItems.last?.title == "Documents")
        #expect(deliver(Keys.escape, to: presentation.window))
        #expect(await run.value == nil)
    }

    @Test func typedPathsGetAutoSuggestAndTabCompletes() async throws {
        let (fixture, sheet, run, presentation) = try await open { _ in FolderPickerRequest(purpose: .moveTo, itemCount: 2) }
        await sheet.setPathText("~/Docu")
        #expect(sheet.suggestions.map(\.insertionText) == ["~/Documents/"])
        #expect(sheet.suggestionTable.numberOfRows == 1)
        #expect(!(sheet.suggestionTable.enclosingScrollView?.isHidden ?? true), "the list shows under the field")
        let textView = NSTextView()
        #expect(sheet.control(sheet.pathField, textView: textView, doCommandBy: #selector(NSResponder.insertTab(_:))))
        #expect(sheet.pathField.stringValue == "~/Documents/")
        try await eventuallyOnMain("the folder's subfolders are suggested") {
            Set(sheet.suggestions.map(\.insertionText)) == ["~/Documents/Archive/", "~/Documents/Work/"]
        }
        #expect(!sheet.suggestions.contains { $0.kind == .file }, "Move To suggests folders only")
        #expect(sheet.control(sheet.pathField, textView: textView, doCommandBy: #selector(NSResponder.moveDown(_:))))
        let chosen = sheet.pathField.stringValue
        #expect(chosen.hasPrefix("~/Documents/"))
        await sheet.commitPath(chosen)
        let expected = fixture.app.homeDirectory.dialogPath + chosen.dropFirst().dropLast()
        try await eventuallyOnMain("the typed folder is selected") { sheet.selectedFolder?.dialogPath == expected }
        #expect(sheet.suggestionTable.enclosingScrollView?.isHidden == true, "committing hides the suggestions")
        #expect(deliver(Keys.returnKey, to: presentation.window))
        #expect(await run.value?.dialogPath == expected)
    }

    @Test func aPathThatCannotBeShownSaysWhyInsteadOfOnlyBeeping() async throws {
        let (fixture, sheet, run, presentation) = try await open { _ in FolderPickerRequest(purpose: .copyTo, itemCount: 1) }
        await inLanguage("en") { await sheet.commitPath("Documents") }
        #expect(!sheet.problemLabel.isHidden)
        #expect(sheet.problemLabel.stringValue == "Enter a full path that starts with “/” or “~”.")
        #expect(fixture.base.refusals == ["Enter a full path that starts with “/” or “~”."])
        await inLanguage("en") { await sheet.commitPath("~/Missing") }
        #expect(sheet.problemLabel.stringValue == "MacExplorer can’t find “~/Missing”.")
        #expect(fixture.base.refusals.last == "MacExplorer can’t find “~/Missing”.")
        await sheet.setPathText("~/Doc")
        #expect(sheet.problemLabel.isHidden, "typing again hides the problem")
        #expect(deliver(Keys.escape, to: presentation.window))
        #expect(await run.value == nil)
    }
}

/// The VoiceOver announcement of a Properties tab chosen with ⌘1…⌘9 (CMD-452, A11Y-G020).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PropertiesTabAnnouncementTests {
    @Test func commandOneSelectsGeneralAndAnnouncesItsName() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await fixture.open([fixture.file("Documents/notes.txt")], tab: .security)
        let window = try #require(controller.window as? PropertiesWindow)
        #expect(controller.selectedTab == .security)
        fixture.base.navigationAnnouncements.removeAll()
        #expect(window.performKeyEquivalent(with: keyEvent("1", keyCode: 18, modifiers: .command)))
        #expect(controller.selectedTab == .general)
        let general = try #require(controller.tabs.first?.title)
        #expect(fixture.base.navigationAnnouncements.last?.0 == general, "the newly selected tab is announced")
        #expect(fixture.base.navigationAnnouncements.last?.1 == .medium)
        #expect(fixture.base.announcements.allSatisfy { $0.0 != general }, "announcements go through the navigation route, not a direct post")
    }
}
