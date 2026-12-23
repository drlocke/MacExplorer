import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Comparing (CMP-008, CMP-011, CMP-012): entry points, copying with its preview, options.
@MainActor
@Suite(.timeLimit(.minutes(5)), .limitedConcurrency) struct CompareCommandsTests {
    let directory: TemporaryDirectory
    init() throws { directory = try TemporaryDirectory() }

    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    private func comparison(_ window: WindowModel) -> ComparisonRequest? {
        guard case .comparison(let request)? = window.activeTab?.location else { return nil }
        return request
    }

    @Test func twoSelectedItemsOpenInANewTab() async throws {
        let (fixture, window, tab) = try await setup()
        #expect(!fixture.state(.compareSelection).isEnabled)
        #expect(fixture.state(.compareSelection).unavailableMessage != nil)
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        #expect(fixture.state(.compareSelection).isEnabled)
        #expect(await fixture.perform(.compareSelection) == .performed)
        #expect(window.tabs.count == 2)
        #expect(comparison(window)?.left.lastPathComponent == "a.txt")
        #expect(comparison(window)?.right.lastPathComponent == "b.txt")
    }

    @Test func aRememberedItemIsComparedWithAnother() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(!fixture.state(.compareWithRemembered).isEnabled)
        #expect(await fixture.perform(.compareRemember) == .performed)
        #expect(!fixture.state(.compareWithRemembered).isEnabled, "not with itself")
        try await fixture.select(["Documents/c.txt"], in: tab)
        let state = fixture.state(.compareWithRemembered)
        #expect(state.isEnabled)
        #expect(state.title?.text(for: .compareWithRemembered).contains("a.txt") == true)
        #expect(await fixture.perform(.compareWithRemembered) == .performed)
        #expect(comparison(window)?.left.lastPathComponent == "a.txt")
        #expect(comparison(window)?.right.lastPathComponent == "c.txt")
    }

    @Test func aFolderIsNotComparedWithAFile() {
        let folder = FileItem(url: URL(filePath: "/x/folder"), kind: .folder), file = FileItem(url: URL(filePath: "/x/file"), kind: .file)
        #expect(!CompareCommands.areSameKind(folder, file))
        #expect(CompareCommands.areSameKind(folder, folder))
        #expect(CompareCommands.areSameKind(file, FileItem(url: URL(filePath: "/x/link"), kind: .symlink)))
    }

    @Test func otherTabsAreOfferedOnce() async throws {
        let (fixture, window, tab) = try await setup()
        #expect(!fixture.state(.compareWithTab).isEnabled)
        for folder in ["Downloads", "Downloads", "Documents"] { fixture.attach(window.openTab(at: fixture.location(folder), activate: false)) }
        let context = fixture.app.dispatcher.context(for: window, surface: .menuBar)
        let entries = await DynamicCommandMenus(environment: fixture.environment).entries(for: .comparisonTabs, parent: .compareWithTab, in: context)
        #expect(entries.map(\.title) == ["Downloads"])
        var chosen = context
        chosen.payload = entries.first?.payload
        #expect(await fixture.app.dispatcher.perform(.compareWithTab, in: chosen) == .performed)
        #expect(comparison(window)?.left.commandPath == tab.folderURL?.commandPath)
        #expect(comparison(window)?.right.lastPathComponent == "Downloads")
    }

    @Test func copyingAsksFirstAndSubmitsThePlan() async throws {
        try directory.createFile("A/new.txt", contents: "new")
        try directory.createFile("A/both.txt", contents: "left text")
        try directory.createFile("B/both.txt", contents: "right")
        let (fixture, window, _) = try await setup()
        let tab = window.openTab(at: .comparison(ComparisonRequest(left: directory.url("A"), right: directory.url("B"))))
        let model = try #require(tab.comparison)
        model.activate()
        await model.waitUntilComplete()
        #expect(!fixture.state(.compareCopyToRight).isEnabled)
        #expect(await fixture.perform(.selectAll) == .performed)
        #expect(fixture.state(.compareCopyToRight).isEnabled)
        fixture.dialogs.comparisonCopyConfirmed = false
        #expect(await fixture.perform(.compareCopyToRight) == .cancelled)
        #expect(fixture.lastIntent == nil)
        fixture.dialogs.comparisonCopyConfirmed = true
        #expect(await fixture.perform(.compareCopyToRight) == .performed)
        guard case .comparisonCopy(let items, let replacements)? = fixture.lastIntent else {
            Issue.record("expected a comparison copy")
            return
        }
        #expect(Set(items.map(\.source.lastPathComponent)) == ["new.txt", "both.txt"])
        #expect(replacements.count == 1)
        // One new item needs no question.
        fixture.dialogs.reset()
        model.select(["new.txt"])
        #expect(await fixture.perform(.compareCopyToRight) == .performed)
        #expect(!fixture.dialogs.callNames.contains("confirmComparisonCopy"))
        // Swap Sides replaces the page.
        #expect(await fixture.perform(.compareSwapSides) == .performed)
        #expect(comparison(window)?.left.lastPathComponent == "B")
    }

    @Test func optionsAreToggles() async throws {
        let (fixture, _, _) = try await setup()
        #expect(fixture.state(.compareIgnoreCase).checkState == .off)
        #expect(await fixture.perform(.compareIgnoreCase) == .performed)
        try await eventuallyOnMain("the option is on") { fixture.state(.compareIgnoreCase).checkState == .on }
    }
}
