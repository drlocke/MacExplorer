import ExplorerCore
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct UndoCoordinatorTests {
    private func fixtureWithAutoFinish() async throws -> ModelFixture {
        let fixture = try await ModelFixture.make()
        fixture.fakes.runner.setAutoOutcome { job in
            OperationOutcome(undo: undoRecord(job.kind, from: "/inverse/b", to: "/inverse/a"))
        }
        return fixture
    }

    // MARK: OPS-106, OPS-107

    @Test func undoRunsTheInverseAndRedoRestores() async throws {
        let fixture = try await fixtureWithAutoFinish()
        let undo = fixture.app.undo
        undo.register(undoRecord(.rename, from: "/x/a.txt", to: "/x/b.txt"), origin: .none)
        #expect(undo.canUndo)
        #expect(!undo.canRedo)
        // A rename of one item names the item as it is now (NAV-G002).
        LocalizationOverride.withLanguage("en") {
            #expect(undo.undoMenuTitle == "Undo Rename “b.txt”")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(undo.undoMenuTitle == "„Umbenennen“ von „b.txt“ widerrufen")
        }
        let outcome = await undo.undo()
        guard case .performed = outcome else {
            Issue.record("expected an undo job, got \(outcome)")
            return
        }
        #expect(fixture.fakes.undo.builtJobs.count == 1)
        #expect(!undo.canUndo)
        #expect(undo.canRedo)
        // The inverse renamed the item back to "a" (the fake runner's inverse record).
        LocalizationOverride.withLanguage("en") { #expect(undo.redoMenuTitle == "Redo Rename “a”") }
        LocalizationOverride.withLanguage("de") { #expect(undo.redoMenuTitle == "„Umbenennen“ von „a“ wiederholen") }
        _ = await undo.redo()
        #expect(undo.canUndo)
        #expect(!undo.canRedo)
    }

    // MARK: NAV-G002

    @Test func theUndoTitleOfARenameNamesTheItemInItsDisplayForm() async throws {
        let fixture = try await ModelFixture.make()
        let undo = fixture.app.undo
        undo.register(undoRecord(.rename, from: "/x/draft.txt", to: "/x/AC:DC 2.txt"), origin: .none)
        LocalizationOverride.withLanguage("en") {
            #expect(undo.undoMenuTitle == "Undo Rename “AC/DC 2.txt”")
            #expect(undo.undoManager.undoMenuItemTitle == "Undo Rename “AC/DC 2.txt”", "the Edit menu reads the same title")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(undo.undoMenuTitle == "„Umbenennen“ von „AC/DC 2.txt“ widerrufen")
        }
        // Several renamed items and other operations name only the action.
        let batch = UndoRecord(kind: .rename, items: [
            UndoRecord.Item(before: .path(.init(path: "/x/a")), after: .path(.init(path: "/x/b"))),
            UndoRecord.Item(before: .path(.init(path: "/x/c")), after: .path(.init(path: "/x/d"))),
        ], date: Date(timeIntervalSinceReferenceDate: 800_000_000))
        undo.register(batch, origin: .none)
        LocalizationOverride.withLanguage("en") { #expect(undo.undoMenuTitle == "Undo Rename") }
        undo.register(undoRecord(.move, from: "/x/AC:DC 2.txt", to: "/y/AC:DC 2.txt"), origin: .none)
        LocalizationOverride.withLanguage("en") { #expect(undo.undoMenuTitle == "Undo Move") }
    }

    @Test func aNewOperationClearsRedo() async throws {
        let fixture = try await fixtureWithAutoFinish()
        let undo = fixture.app.undo
        undo.register(undoRecord(.rename, from: "/a", to: "/b"), origin: .none)
        _ = await undo.undo()
        #expect(undo.canRedo)
        undo.register(undoRecord(.copy, from: "/c", to: "/d"), origin: .none)
        #expect(!undo.canRedo)
    }

    @Test func plainTitlesWhenEmptyAndUndoManagerFacade() async throws {
        let fixture = try await ModelFixture.make()
        let undo = fixture.app.undo
        LocalizationOverride.withLanguage("en") {
            #expect(undo.undoMenuTitle == "Undo")
            #expect(undo.redoMenuTitle == "Redo")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(undo.undoMenuTitle == "Widerrufen")
            #expect(undo.undoManager.undoMenuTitle(forUndoActionName: "In den Papierkorb legen") == "„In den Papierkorb legen“ widerrufen")
        }
        #expect(!undo.undoManager.canUndo)
        undo.register(undoRecord(.moveToTrash, from: "/a", to: "/trash/a"), origin: .none)
        #expect(undo.undoManager.canUndo)
        LocalizationOverride.withLanguage("de") {
            #expect(undo.undoManager.undoMenuItemTitle == "„In den Papierkorb legen“ widerrufen")
        }
    }

    // MARK: OPS-108

    @Test func actionNamesFollowTheKinds() {
        let pairs: [(FileOperationKind, String)] = [(.rename, "Rename"), (.move, "Move"), (.copy, "Copy"), (.moveToTrash, "Move to Trash"),
                                                    (.newFolder, "New Folder"), (.duplicate, "Duplicate")]
        LocalizationOverride.withLanguage("en") {
            for (kind, name) in pairs {
                #expect(undoRecord(kind, from: "/a", to: "/b").actionName == name, "\(kind)")
            }
        }
    }

    @Test func multiRenameOverridesTheActionName() async throws {
        let fixture = try await ModelFixture.make()
        let origin = OperationOrigin(undoActionOverride: .rename)
        let id = try #require(await fixture.app.operations.submit(.batchRename([BatchRenameEntry(url: URL(filePath: "/a"), newName: "b")]), origin: origin))
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(undo: undoRecord(.batchRename, from: "/a", to: "/b")))
        _ = await fixture.app.operations.completion(of: id)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.app.undo.undoActionName == "Rename")
        }
    }

    // MARK: OPS-111

    @Test func depthIsLimitedByTheSetting() async throws {
        let fixture = try await ModelFixture.make()
        let undo = fixture.app.undo
        try await fixture.set(10, for: AppSettings.Keys.filesUndoLevels)
        #expect(undo.levels == 10)
        for index in 0..<11 { undo.register(undoRecord(.rename, from: "/a\(index)", to: "/b\(index)"), origin: .none) }
        #expect(undo.undoStack.count == 10)
        #expect(undo.undoStack.first?.record.items.first?.before.state?.path == "/a1")
        undo.levels = 5_000
        #expect(undo.levels == 1_000)
    }

    // MARK: DEVICES-G9

    @Test func disconnectedVolumesOfferOKAndSkipThisStep() async throws {
        let fixture = try await fixtureWithAutoFinish()
        let undo = fixture.app.undo
        let older = undoRecord(.copy, from: "/o/a", to: "/o/b")
        let record = undoRecord(.moveToTrash, from: "/Volumes/K/a", to: "/Volumes/K/.Trashes/a", volume: "K-UUID")
        undo.register(older, origin: .none)
        undo.register(record, origin: .none)
        fixture.fakes.undo.setValidation(.volumeDisconnected(name: "KINGSTON"), for: record)
        undo.volumeDidUnmount(uuid: "K-UUID", name: "KINGSTON")
        #expect(undo.canUndo)
        LocalizationOverride.withLanguage("en") { #expect(undo.undoMenuTitle == "Undo Move to Trash") }

        fixture.dialogs.undoProblemChoice = .keep
        #expect(await undo.undo() == .kept)
        #expect(undo.undoStack.count == 2)
        guard case .showUndoProblem(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the sheet")
            return
        }
        #expect(request.kind == .volumeDisconnected)

        fixture.dialogs.undoProblemChoice = .skipStep
        #expect(await undo.undo() == .discarded)
        #expect(undo.undoStack.count == 1)
        #expect(!undo.canRedo)
        #expect(fixture.fakes.undo.builtJobs.isEmpty)
        undo.volumeDidMount(uuid: "K-UUID")
        #expect(undo.disconnectedVolumes.isEmpty)
    }

    @Test func partlyDisconnectedEntriesUndoTheRemainingItems() async throws {
        let fixture = try await fixtureWithAutoFinish()
        let undo = fixture.app.undo
        let record = undoRecord(.moveToTrash, from: "/a", to: "/t/a")
        undo.register(record, origin: .none)
        fixture.fakes.undo.setValidation(.volumePartlyDisconnected(name: "KINGSTON", remaining: [0]), for: record)
        fixture.dialogs.undoProblemChoice = .proceed
        guard case .performed = await undo.undo() else {
            Issue.record("expected the remaining items to be undone")
            return
        }
        #expect(fixture.fakes.undo.builtJobs.first?.onlyItems == [0])
    }

    @Test func impossibleEntriesAreDiscarded() async throws {
        let fixture = try await fixtureWithAutoFinish()
        let undo = fixture.app.undo
        let record = undoRecord(.rename, from: "/a", to: "/b")
        undo.register(record, origin: .none)
        fixture.fakes.undo.setValidation(.impossible, for: record)
        #expect(await undo.undo() == .discarded)
        #expect(!undo.canUndo)
        #expect(await undo.undo() == .nothingToUndo)
    }

    @Test func providerRenamesUpdateTheRecord() async throws {
        let fixture = try await ModelFixture.make()
        let undo = fixture.app.undo
        undo.register(undoRecord(.copy, from: "/src/Report.pdf", to: "/cloud/Report.pdf"), origin: .none)
        undo.itemWasRenamedByProvider(from: URL(filePath: "/cloud/Report.pdf"), to: URL(filePath: "/cloud/Report 2.pdf"))
        #expect(undo.undoStack.last?.record.items.first?.after.state?.path == "/cloud/Report 2.pdf")
    }
}
