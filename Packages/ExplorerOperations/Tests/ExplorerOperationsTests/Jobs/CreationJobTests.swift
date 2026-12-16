import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// New folders and documents (OPS-008, OPS-095, OPS-100) and renames (OPS-090, OPS-091, OPS-094,
/// OPS-118). Aliases and links are in ``AliasCreationTests``.
@Suite(.timeLimit(.minutes(3)))
struct CreationJobTests {
    // MARK: New folder and new documents (OPS-095, OPS-008, OPS-100)

    @Test func newFolderNumbersItsName() async throws {
        let harness = try EngineHarness()
        try harness.folder("A")
        for _ in 0..<3 { _ = try await LocalizationOverride.withLanguage("en") { try await harness.run(NewFolderJob(in: harness.url("A"), services: harness.services)) } }
        #expect(harness.names("A") == ["New folder", "New folder (2)", "New folder (3)"])
        let german = try EngineHarness()
        try german.folder("A")
        let outcome = try await LocalizationOverride.withLanguage("de") { try await german.run(NewFolderJob(in: german.url("A"), services: german.services)) }
        #expect(german.names("A") == ["Neuer Ordner"])
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .newFolder)
        _ = try await german.run(UndoExecutor(services: german.services).job(for: undo))
        #expect(german.names("A").isEmpty)
        #expect(german.names("Trash") == ["Neuer Ordner"], "undo moves the new folder to the Trash")
    }

    @Test func aNewFolderInAnUnwritableFolderFails() async throws {
        let harness = try EngineHarness()
        try harness.folder("RO")
        try harness.directory.setPermissions("RO", 0o555)
        defer { try? harness.directory.setPermissions("RO", 0o755) }
        let outcome = try await harness.run(NewFolderJob(in: harness.url("RO"), services: harness.services))
        #expect(outcome.createdItems.isEmpty)
        #expect(harness.interaction.askedFailures.first?.error.kind == .accessDenied)
    }

    @Test func newDocumentsFromBytesAndTemplates() async throws {
        let harness = try EngineHarness()
        try harness.folder("A")
        let rtf = Data("{\\rtf1}".utf8)
        let first = try await harness.run(NewDocumentJob(in: harness.url("A"), name: "New Rich Text Document.rtf", content: .data(rtf), services: harness.services))
        let second = try await harness.run(NewDocumentJob(in: harness.url("A"), name: "New Rich Text Document.rtf", content: .empty, services: harness.services))
        #expect(first.createdItems.map(\.lastPathComponent) == ["New Rich Text Document.rtf"])
        #expect(second.createdItems.map(\.lastPathComponent) == ["New Rich Text Document (2).rtf"])
        #expect(try Data(contentsOf: harness.url("A/New Rich Text Document.rtf")) == rtf)
        #expect(harness.flags("A/New Rich Text Document.rtf") & UInt32(UF_HIDDEN) == 0)
        #expect(first.undo?.kind == .newDocument)
        try harness.file("Templates/Project/README.md", "# readme")
        try harness.file("Templates/Project/src/main.swift", "print(1)")
        let template = try await harness.run(NewDocumentJob(in: harness.url("A"), name: "Project", content: .template(harness.url("Templates/Project")), services: harness.services))
        #expect(harness.contents("A/Project/src/main.swift") == "print(1)", "folder templates are copied recursively")
        #expect(template.undo?.kind == .newDocument)
        _ = try await harness.run(NewDocumentJob(in: harness.url("A"), name: "Project", content: .template(harness.url("Templates/Project")), services: harness.services))
        #expect(harness.exists("A/Project (2)/README.md"))
        let pasted = try await harness.run(NewDocumentJob(in: harness.url("A"), name: "Pasted Text.txt", content: .data(Data("hi".utf8)), kind: .pasteAsNewFile, services: harness.services))
        #expect(pasted.undo?.kind == .pasteAsNewFile)
        #expect(pasted.undo?.action == .paste, "Undo “Paste” (OPS-108)")
    }

    @Test func newFolderWithSelectionMovesTheItemsAsOneStep() async throws {
        let harness = try EngineHarness()
        let a = try harness.file("A/a.txt", "a")
        let b = try harness.file("A/b.txt", "b")
        try harness.file("A/stays.txt", "s")
        let outcome = try await LocalizationOverride.withLanguage("en") {
            try await harness.run(NewFolderWithSelectionJob(items: [a, b], in: harness.url("A"), services: harness.services))
        }
        #expect(harness.names("A") == ["New Folder With Items", "stays.txt"])
        #expect(harness.names("A/New Folder With Items") == ["a.txt", "b.txt"])
        #expect(outcome.createdItems.first?.lastPathComponent == "New Folder With Items")
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .newFolderWithSelection)
        #expect(undo.items.count == 2)
        #expect(undo.createdContainer != nil)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: undo))
        #expect(harness.names("A") == ["a.txt", "b.txt", "stays.txt"], "the items move back")
        #expect(harness.names("Trash") == ["New Folder With Items"], "the emptied folder goes to the Trash")
        let german = try EngineHarness()
        let c = try german.file("A/c.txt")
        _ = try await LocalizationOverride.withLanguage("de") {
            try await german.run(NewFolderWithSelectionJob(items: [c], in: german.url("A"), services: german.services))
        }
        #expect(german.names("A") == ["Neuer Ordner mit Objekten"])
    }

    // MARK: Renames (OPS-090, OPS-091, OPS-094, OPS-118)

    @Test func renameAndUndo() async throws {
        let harness = try EngineHarness()
        try harness.file("A/old.txt", "o")
        let outcome = try await harness.run(RenameJob(item: harness.url("A/old.txt"), newName: "new.txt", services: harness.services))
        #expect(harness.names("A") == ["new.txt"])
        #expect(outcome.affectedItems.map(\.lastPathComponent) == ["new.txt"])
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .rename)
        guard case .rename = undo.inverseSteps.first else {
            Issue.record("undo renames back")
            return
        }
        let undone = try await harness.run(UndoExecutor(services: harness.services).job(for: undo))
        #expect(harness.names("A") == ["old.txt"])
        let redo = try #require(undone.undo)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: redo))
        #expect(harness.names("A") == ["new.txt"], "redo renames again")
    }

    @Test func caseOnlyRenamesWorkOnCaseInsensitiveVolumes() async throws {
        let harness = try EngineHarness()
        try harness.file("A/report.txt", "r")
        _ = try await harness.run(RenameJob(item: harness.url("A/report.txt"), newName: "Report.txt", services: harness.services))
        #expect(harness.names("A") == ["Report.txt"])
        #expect(harness.interaction.askedFailures.isEmpty)
    }

    @Test func normalizationOnlyChangesAreNoOps() async throws {
        let harness = try EngineHarness()
        try harness.file("A/Caf\u{E9}.txt", "c")
        let outcome = try await harness.run(RenameJob(item: harness.url("A/Caf\u{E9}.txt"), newName: "Cafe\u{301}.txt", services: harness.services))
        #expect(outcome.undo == nil)
        #expect(outcome.affectedItems.isEmpty)
    }

    @Test func aTakenNameFailsWithAlreadyExists() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.file("A/b.txt", "b")
        let outcome = try await harness.run(RenameJob(item: harness.url("A/a.txt"), newName: "b.txt", services: harness.services))
        #expect(harness.interaction.askedFailures.first?.error.kind == .alreadyExists)
        #expect(harness.contents("A/b.txt") == "b", "never overwritten")
        #expect(outcome.undo == nil)
    }

    @Test func renamingALockedItemAsksAndLocksItAgain() async throws {
        let harness = try EngineHarness()
        try harness.file("A/locked.txt", "l")
        try harness.directory.setLocked("A/locked.txt")
        harness.interaction.answer(["lockedItem": .continue])
        _ = try await harness.run(RenameJob(item: harness.url("A/locked.txt"), newName: "renamed.txt", services: harness.services))
        let text = texts { harness.interaction.askedQuestions.first?.message }
        #expect(text.en == "“locked.txt” is locked. Do you want to rename it anyway?")
        #expect(text.de == "„locked.txt“ ist geschützt. Möchtest du es trotzdem umbenennen?")
        #expect(harness.names("A") == ["renamed.txt"])
        #expect(harness.flags("A/renamed.txt") & UInt32(UF_IMMUTABLE) != 0, "locked again afterwards")
    }

    @Test func batchRenamesSwapNamesAndUndoInOneStep() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.file("A/b.txt", "b")
        try harness.file("A/c.txt", "c")
        try harness.directory.setLocked("A/c.txt")
        harness.interaction.answer(["lockedItem": .continue])
        let job = BatchRenameJob(renames: [(harness.url("A/a.txt"), "b.txt"), (harness.url("A/b.txt"), "a.txt"), (harness.url("A/c.txt"), "d.txt")],
                                 services: harness.services)
        let outcome = try await harness.run(job)
        #expect(harness.contents("A/a.txt") == "b" && harness.contents("A/b.txt") == "a", "swaps work in two phases")
        #expect(harness.contents("A/d.txt") == "c")
        #expect(harness.flags("A/d.txt") & UInt32(UF_IMMUTABLE) != 0)
        #expect(CrashSafetyTests.leftovers(harness, "A").isEmpty)
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .batchRename && undo.items.count == 3)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: undo))
        #expect(harness.contents("A/a.txt") == "a" && harness.contents("A/b.txt") == "b" && harness.contents("A/c.txt") == "c")
    }

    @Test func aBatchNameTakenOutsideTheSelectionKeepsTheOriginal() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.file("A/b.txt", "b")
        try harness.file("A/taken.txt", "t")
        let job = BatchRenameJob(renames: [(harness.url("A/a.txt"), "taken.txt"), (harness.url("A/b.txt"), "b2.txt")], services: harness.services)
        let outcome = try await harness.run(job)
        #expect(harness.names("A") == ["a.txt", "b2.txt", "taken.txt"])
        #expect(outcome.skippedItems.map(\.lastPathComponent) == ["a.txt"])
        #expect(outcome.undo?.items.count == 1)
    }

    @Test func renamePlansProposeTheNames() throws {
        let harness = try EngineHarness()
        let items = try ["x.jpg", "y.jpg"].map { try harness.file("A/\($0)") }
        let plan = RenamePlan(rules: [.addText(RenamePlan.AddText(text: "-new"))])
        let renames = try BatchRenameJob.renames(for: plan, items: items)
        #expect(renames.map(\.name) == ["x-new.jpg", "y-new.jpg"])
    }

    @Test(.enabled(if: DiskImage.isSupported)) func batchRenamesOnExFAT() async throws {
        let image = try await DiskImage.make(.exfat)
        try image.file("one.txt", "1")
        try image.file("two.txt", "2")
        let harness = try EngineHarness()
        _ = try await harness.run(BatchRenameJob(renames: [(image.url("one.txt"), "two.txt"), (image.url("two.txt"), "one.txt")], services: harness.services))
        #expect(try String(contentsOf: image.url("one.txt"), encoding: .utf8) == "2")
        #expect(try String(contentsOf: image.url("two.txt"), encoding: .utf8) == "1")
        #expect(harness.interaction.askedFailures.isEmpty)
    }
}
