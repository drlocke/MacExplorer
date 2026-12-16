import ExplorerCore
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct RenameCoordinatorTests {
    private struct Setup {
        let fixture: ModelFixture
        let tab: TabModel
        let view: RecordingBrowserViewController
        var rename: RenameCoordinator { tab.rename }
    }

    private func setup(files: [String] = ["Report.pdf"], folders: [String] = [], settings: [String: SettingValue] = [:]) async throws -> Setup {
        let fixture = try await ModelFixture.make(settings: settings)
        fixture.files(files, in: "Documents")
        for folder in folders { fixture.fileSystem.addFolder(fixture.home + "/Documents/" + folder) }
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let view = RecordingBrowserViewController()
        tab.browserView = view
        return Setup(fixture: fixture, tab: tab, view: view)
    }

    private func renames(_ fixture: ModelFixture) -> [(url: URL, name: String)] {
        fixture.fakes.jobs.intents.compactMap { intent in
            if case .rename(let url, let name) = intent { return (url, name) }
            return nil
        }
    }

    // MARK: OPS-084

    @Test func beginSelectsTheStemOfTheFocusedItem() async throws {
        let setup = try await setup()
        #expect(!setup.rename.begin(), "nothing is focused or selected yet")
        setup.tab.selection.select(setup.fixture.id("Documents/Report.pdf"))
        #expect(setup.rename.begin())
        let session = try #require(setup.rename.session)
        #expect(session.initialText == "Report.pdf")
        #expect(session.selectedRange == NSRange(location: 0, length: 6))
        #expect(session.hiddenExtension == nil)
        #expect(!session.isMultiple)
        #expect(setup.view.calls == ["beginRename"])
        #expect(setup.view.renamedItem == setup.fixture.id("Documents/Report.pdf"))
        setup.rename.cancel()
        #expect(!setup.rename.isEditing)
        #expect(setup.view.calls.last == "endRename")
    }

    @Test func folderStemsAreTheWholeName() async throws {
        let setup = try await setup(files: [], folders: ["Photos.2024"])
        #expect(setup.rename.begin(item: setup.fixture.id("Documents/Photos.2024")))
        let session = try #require(setup.rename.session)
        #expect(session.isFolder)
        #expect(session.selectedRange == NSRange(location: 0, length: "Photos.2024".utf16.count))
    }

    // MARK: OPS-092

    @Test func hiddenExtensionsAreAppendedOnce() async throws {
        let setup = try await setup(settings: [AppSettings.Keys.viewShowFileNameExtensions.name: .bool(false)])
        #expect(setup.rename.begin(item: setup.fixture.id("Documents/Report.pdf")))
        let session = try #require(setup.rename.session)
        #expect(session.initialText == "Report")
        #expect(session.hiddenExtension == "pdf")
        #expect(setup.rename.fullName(for: "Summary", session: session) == "Summary.pdf")
        #expect(setup.rename.fullName(for: "Summary.pdf", session: session) == "Summary.pdf")
        try await setup.fixture.set(false, for: AppSettings.Keys.filesAvoidDoubleExtension)
        #expect(setup.rename.fullName(for: "Summary.pdf", session: session) == "Summary.pdf.pdf")
        #expect(await setup.rename.commit("Summary") == .done)
        #expect(renames(setup.fixture).map(\.name) == ["Summary.pdf"])
    }

    // MARK: Committing (OPS-086, OPS-087)

    @Test func commitSubmitsAnUndoableRename() async throws {
        let setup = try await setup()
        setup.rename.begin(item: setup.fixture.id("Documents/Report.pdf"))
        #expect(await setup.rename.commit("Summary.pdf") == .done)
        #expect(!setup.rename.isEditing)
        let rename = try #require(renames(setup.fixture).first)
        #expect(rename.url.lastPathComponent == "Report.pdf")
        #expect(rename.name == "Summary.pdf")
        #expect(setup.view.calls == ["beginRename", "endRename"])
    }

    @Test func unchangedAndEmptyNamesCloseWithoutRenaming() async throws {
        let setup = try await setup()
        setup.rename.begin(item: setup.fixture.id("Documents/Report.pdf"))
        #expect(await setup.rename.commit("Report.pdf") == .done)
        setup.rename.begin(item: setup.fixture.id("Documents/Report.pdf"))
        #expect(await setup.rename.commit("   ") == .done)
        #expect(renames(setup.fixture).isEmpty)
    }

    @Test func invalidNamesKeepTheEditorOpen() async throws {
        let setup = try await setup()
        setup.rename.begin(item: setup.fixture.id("Documents/Report.pdf"))
        guard case .invalid(let message) = await setup.rename.commit("Q1:Q2.pdf") else {
            Issue.record("a colon is rejected on APFS")
            return
        }
        #expect(!message.isEmpty)
        #expect(setup.rename.isEditing)
        #expect(renames(setup.fixture).isEmpty)
    }

    @Test func typingFilterFollowsTheVolumeRules() async throws {
        let setup = try await setup(settings: [AppSettings.Keys.filesWindowsNameRulesEverywhere.name: .bool(true)])
        #expect(setup.rename.filterTyped("a?b").accepted == "a?b", "without a session nothing is filtered")
        setup.rename.begin(item: setup.fixture.id("Documents/Report.pdf"))
        let filtered = setup.rename.filterTyped("a?b*c")
        #expect(filtered.accepted == "abc")
        #expect(filtered.rejected == ["?", "*"])
        #expect(filtered.message != nil)
        #expect(setup.rename.filterTyped("abc").message == nil)
    }

    // MARK: OPS-093

    @Test func leadingDotsAsk() async throws {
        let setup = try await setup()
        setup.rename.begin(item: setup.fixture.id("Documents/Report.pdf"))
        setup.fixture.dialogs.leadingDotConfirmed = false
        #expect(await setup.rename.commit(".Report.pdf") == .returnToEditor)
        #expect(setup.rename.isEditing)
        setup.fixture.dialogs.leadingDotConfirmed = true
        #expect(await setup.rename.commit(".Report.pdf") == .done)
        #expect(setup.fixture.dialogs.callNames == ["confirmLeadingDot", "confirmLeadingDot"])
        #expect(renames(setup.fixture).map(\.name) == [".Report.pdf"])
    }

    // MARK: OPS-088

    @Test func extensionChangesAskUnlessTheWarningIsOff() async throws {
        let setup = try await setup()
        let id = setup.fixture.id("Documents/Report.pdf")
        setup.rename.begin(item: id)
        setup.fixture.dialogs.extensionChoice = .cancel
        #expect(await setup.rename.commit("Summary.txt") == .returnToEditor)
        guard case .confirmExtensionChange(let request)? = setup.fixture.dialogs.calls.last else {
            Issue.record("expected the extension warning")
            return
        }
        #expect(request.oldExtension == "pdf")
        #expect(request.newExtension == "txt")
        LocalizationOverride.withLanguage("en") {
            #expect(RenameCoordinatorTests.keepTitle(old: "pdf") == "Keep “.pdf”")
        }

        setup.fixture.dialogs.extensionChoice = .keepOld
        #expect(await setup.rename.commit("Summary.txt") == .done)
        #expect(renames(setup.fixture).last?.name == "Summary.pdf")

        try await setup.fixture.set(false, for: AppSettings.Keys.filesWarnOnExtensionChange)
        setup.fixture.dialogs.reset()
        setup.rename.begin(item: id)
        #expect(await setup.rename.commit("Summary.txt") == .done)
        #expect(setup.fixture.dialogs.calls.isEmpty)
        #expect(renames(setup.fixture).last?.name == "Summary.txt")
    }

    nonisolated static func keepTitle(old: String) -> String { loc("rename.extension.keep \(old)") }

    // MARK: OPS-089, OPS-063

    @Test func fileConflictsOfferTheKeepBothName() async throws {
        let setup = try await setup(files: ["Report.pdf", "Other.pdf"])
        setup.rename.begin(item: setup.fixture.id("Documents/Report.pdf"))
        #expect(await setup.rename.commit("other.pdf") == .returnToEditor, "the default answer cancels; names collide case-insensitively")
        guard case .resolveRenameConflict(let request)? = setup.fixture.dialogs.calls.last else {
            Issue.record("expected the conflict dialog")
            return
        }
        #expect(request.kind == .file(suggestedName: "other (2).pdf"))
        #expect(request.existingSize == 1_024)
        setup.fixture.dialogs.renameConflictChoice = .renameToSuggestion
        #expect(await setup.rename.commit("other.pdf") == .done)
        #expect(renames(setup.fixture).map(\.name) == ["other (2).pdf"])
    }

    @Test func folderConflictsMerge() async throws {
        let setup = try await setup(files: [], folders: ["A", "B"])
        setup.rename.begin(item: setup.fixture.id("Documents/A"))
        setup.fixture.dialogs.renameConflictChoice = .merge
        #expect(await setup.rename.commit("B") == .done)
        guard case .transfer(let mode, let items)? = setup.fixture.fakes.jobs.intents.last else {
            Issue.record("expected a move-merge job")
            return
        }
        #expect(mode == .move)
        #expect(items.first?.destinationName == "B")
        #expect(renames(setup.fixture).isEmpty)
    }

    @Test func aFileAndAFolderCannotShareAName() async throws {
        let setup = try await setup(files: ["Notes"], folders: ["Archive"])
        setup.rename.begin(item: setup.fixture.id("Documents/Notes"))
        #expect(await setup.rename.commit("Archive") == .returnToEditor)
        guard case .resolveRenameConflict(let request)? = setup.fixture.dialogs.calls.last else {
            Issue.record("expected the type mismatch message")
            return
        }
        #expect(request.kind == .typeMismatch)
        #expect(request.confirmTitle == nil)
    }

    // MARK: OPS-091

    @Test func severalSelectedItemsGetNumberedNames() async throws {
        let setup = try await setup(files: ["a.jpg", "b.png", "c.jpg", "d.txt"])
        let ids = ["a.jpg", "b.png", "c.jpg"].map { setup.fixture.id("Documents/" + $0) }
        setup.tab.selection.setSelection(ids, focus: ids[0])
        #expect(setup.rename.begin(item: ids[0]))
        #expect(setup.rename.session?.isMultiple == true)
        #expect(await setup.rename.commit("Page.jpg") == .done)
        guard case .batchRename(let entries)? = setup.fixture.fakes.jobs.intents.last else {
            Issue.record("expected one batch rename")
            return
        }
        #expect(entries.map(\.newName) == ["Page (1).jpg", "Page (2).png", "Page (3).jpg"])
        #expect(setup.fixture.dialogs.calls.isEmpty, "no extension warning for multiple items")
    }

    // MARK: OPS-085

    @Test func tabContinuesWithTheNextAndPreviousItem() async throws {
        let setup = try await setup(files: ["a.txt", "b.txt", "c.txt"])
        let a = setup.fixture.id("Documents/a.txt")
        let b = setup.fixture.id("Documents/b.txt")
        setup.tab.selection.select(a)
        setup.rename.begin(item: a)
        #expect(await setup.rename.commit("a.txt", then: .next) == .done)
        #expect(setup.rename.session?.itemID == b)
        #expect(setup.tab.selection.selectedIDs == [b])
        #expect(await setup.rename.commit("b.txt", then: .previous) == .done)
        #expect(setup.rename.session?.itemID == a)
        #expect(await setup.rename.commit("a.txt", then: .previous) == .done)
        #expect(setup.rename.session == nil, "there is no item before the first one")
    }
}
