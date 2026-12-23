import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Two folders side by side (TAB-083) and Copy / Move to the Other Side (TAB-084).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct TwoFoldersCommandsTests {
    private func setup(other: String = "Downloads") async throws -> (CommandFixture, WindowModel, TabModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let companion = try #require(window.openSplit(at: fixture.location(other)))
        fixture.attach(companion)
        try await fixture.waitUntilLoaded(companion)
        return (fixture, window, tab, companion)
    }

    @Test func theToggleOpensAndClosesTheSecondFolder() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        #expect(fixture.state(.viewTwoFolders).checkState == .off)
        #expect(!fixture.state(.viewSwapSides).isEnabled)
        #expect(!fixture.state(.editCopyToOtherSide).isEnabled)
        #expect(await fixture.perform(.viewTwoFolders) == .performed)
        #expect(window.isSplit)
        #expect(fixture.state(.viewTwoFolders).checkState == .on)
        #expect(fixture.state(.viewSwapSides).isEnabled)
        #expect(await fixture.perform(.viewTwoFolders) == .performed)
        #expect(!window.isSplit)
    }

    @Test func copyAndMoveGoToTheOtherSideAndClearTheSelection() async throws {
        let (fixture, _, tab, _) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(await fixture.perform(.editCopyToOtherSide) != .unavailable)
        guard case .copy(let sources, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy")
            return
        }
        #expect(sources.map(\.lastPathComponent) == ["a.txt"])
        #expect(destination.commandPath == fixture.folderURL("Downloads").commandPath)
        #expect(tab.selection.isEmpty)
        try await fixture.select(["Documents/b.txt"], in: tab)
        await fixture.perform(.editMoveToOtherSide)
        guard case .move(let moved, _)? = fixture.lastIntent else {
            Issue.record("expected a move")
            return
        }
        #expect(moved.map(\.lastPathComponent) == ["b.txt"])
    }

    @Test func theDirectionFollowsTheActiveSide() async throws {
        let (fixture, window, _, companion) = try await setup()
        fixture.files(["c.txt"], in: "Downloads")
        companion.refresh()
        #expect(await fixture.perform(.viewOtherSide) == .performed)
        #expect(window.activeTab === companion)
        try await fixture.select(["Downloads/c.txt"], in: companion)
        await fixture.perform(.editCopyToOtherSide)
        guard case .copy(_, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy")
            return
        }
        #expect(destination.commandPath == fixture.folderURL("Documents").commandPath)
    }

    @Test func withoutASelectionAHintSaysWhatToDo() async throws {
        let (fixture, window, _, _) = try await setup()
        #expect(fixture.state(.editCopyToOtherSide).isEnabled)
        await fixture.perform(.editCopyToOtherSide)
        #expect(fixture.jobs.intents.isEmpty)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.selectItemsForOtherSide(moving: false))
    }

    @Test func theSameFolderOnBothSidesDisablesTheTransfer() async throws {
        let (fixture, _, tab, _) = try await setup(other: "Documents")
        try await fixture.select(["Documents/a.txt"], in: tab)
        let state = fixture.state(.editMoveToOtherSide)
        #expect(!state.isEnabled)
        #expect(state.unavailableMessage == CommandTexts.sidesShowSameFolder)
    }

    @Test func swapExchangesTheSides() async throws {
        let (fixture, _, tab, companion) = try await setup()
        #expect(await fixture.perform(.viewSwapSides) == .performed)
        #expect(tab.sides.map(\.id) == [companion.id, tab.id])
    }
}
