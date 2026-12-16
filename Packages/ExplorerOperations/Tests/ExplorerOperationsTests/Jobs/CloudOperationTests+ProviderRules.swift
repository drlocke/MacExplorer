import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

extension CloudOperationTests {
    /// Declared warnings of third-party File Provider domains (MAC-G045): the jobs evaluate the
    /// rules of the domains they touch before any item changes; a matching rule shows the
    /// provider's alert in its own words, Cancel aborts, and a rule without recovery options
    /// blocks with a single OK.
    @Suite(.timeLimit(.minutes(3)))
    struct ProviderRules {
        /// Domains by root folder and a rule table; every evaluation is recorded.
        final class FakeProviderRules: FileProviderRuleEvaluating {
            typealias Rule = @Sendable (FileProviderRuleInteraction, String) -> FileProviderRuleAlert?

            private let roots: [String: String]
            private let rule: Rule
            private let log = Mutex<[FileProviderRuleCheck.Evaluation]>([])

            init(roots: [String: URL], rule: @escaping Rule) {
                self.roots = roots.mapValues { TrashLedger.canonicalPath($0.path) }
                self.rule = rule
            }

            var evaluations: [FileProviderRuleCheck.Evaluation] { log.withLock { $0 } }

            func domain(containing url: URL) -> String? {
                let path = TrashLedger.canonicalPath(url.path)
                return roots.first { path == $0.value || path.hasPrefix($0.value + "/") }?.key
            }

            func alert(for interaction: FileProviderRuleInteraction, inDomain domain: String) async -> FileProviderRuleAlert? {
                log.withLock { $0.append(FileProviderRuleCheck.Evaluation(domain: domain, interaction: interaction)) }
                return rule(interaction, domain)
            }
        }

        /// Google Drive style: moving items out asks [Continue] [Cancel].
        static let moveOutConfirm = FileProviderRuleAlert(
            title: "Move out of Google Drive?", message: "Others will lose access to these items.", continueTitle: "Continue",
            dismissTitle: "Cancel"
        )
        /// OneDrive style: a restricted action without recovery options.
        static let blocked = FileProviderRuleAlert(title: "This item can’t be moved.", message: "Ask the owner for access.", continueTitle: nil, dismissTitle: "OK")

        static func harness(_ rule: @escaping FakeProviderRules.Rule) throws -> (EngineHarness, FakeProviderRules) {
            let harness = try EngineHarness()
            let rules = FakeProviderRules(roots: ["GoogleDrive-alex": harness.url("GoogleDrive"), "OneDrive-Personal": harness.url("OneDrive")], rule: rule)
            harness.rebuild { $0.providerRules = rules }
            return (harness, rules)
        }

        // MARK: Interactions

        @Test func operationsMapToTheActionsOfTheirDomains() throws {
            let harness = try EngineHarness()
            for folder in ["G/Sub", "O", "Local", "Other"] { try harness.folder(folder) }
            let rules = FakeProviderRules(roots: ["G": harness.url("G"), "O": harness.url("O")]) { _, _ in nil }
            let inG = FileProviderRuleItem(url: harness.url("G/a.txt"), isFolder: false)
            let local = FileProviderRuleItem(url: harness.url("Local/b.txt"), isFolder: false)
            func actions(_ items: [FileProviderRuleItem], _ operation: FileProviderRuleCheck.Operation) -> [String] {
                FileProviderRuleCheck.evaluations(for: items, operation: operation, evaluator: rules).map { "\($0.domain):\($0.interaction.action.rawValue)" }
            }
            #expect(actions([inG], .move(destination: harness.url("G/Sub"))) == ["G:Move"])
            #expect(actions([inG], .move(destination: harness.url("Local"))) == ["G:MoveOut"])
            #expect(actions([inG], .move(destination: harness.url("O"))) == ["G:MoveOut", "O:MoveIn"])
            #expect(actions([local], .move(destination: harness.url("O"))) == ["O:MoveIn"])
            #expect(actions([inG], .copy(destination: harness.url("Local"))) == ["G:Copy"])
            #expect(actions([local], .copy(destination: harness.url("G"))) == ["G:CopyIn"])
            #expect(actions([inG, local], .trash) == ["G:Trash"])
            #expect(actions([inG], .delete) == ["G:Delete"])
            #expect(actions([inG], .rename) == ["G:Rename"])
            #expect(actions([FileProviderRuleItem(url: harness.url("G/New folder"), isFolder: true)], .create(in: harness.url("G"))) == ["G:Create"])
            #expect(actions([local], .move(destination: harness.url("Other"))).isEmpty, "local items are not evaluated")
            let move = try #require(FileProviderRuleCheck.evaluations(for: [inG, local], operation: .move(destination: harness.url("O")), evaluator: rules).last)
            #expect(move.interaction.sourceItems.map(\.url.lastPathComponent) == ["a.txt", "b.txt"], "every item moving in")
            #expect(move.interaction.destination?.url == harness.url("O") && move.interaction.destination?.isFolder == true)
        }

        // MARK: Alerts

        @Test func aMoveOutRuleShowsTheProvidersAlertAndCancelAbortsTheMove() async throws {
            let (harness, rules) = try Self.harness { interaction, domain in
                interaction.action == .moveOut && domain == "GoogleDrive-alex" ? Self.moveOutConfirm : nil
            }
            let file = try harness.file("GoogleDrive/Report.pdf", "r")
            try harness.folder("Local")
            harness.interaction.answer(["providerRule": .cancel])
            let cancelled = try await harness.move(["GoogleDrive/Report.pdf"], to: "Local")
            #expect(cancelled.wasCancelled)
            #expect(harness.exists("GoogleDrive/Report.pdf") && !harness.exists("Local/Report.pdf"), "Cancel aborts the move")
            let question = try #require(harness.interaction.askedQuestions.first)
            #expect(harness.interaction.askedQuestions.count == 1)
            #expect(question.message == "Move out of Google Drive?", "the provider's own title")
            #expect(question.informativeText == "Others will lose access to these items.")
            #expect(question.choices == [.continue, .cancel])
            #expect(question.title(for: .continue) == "Continue" && question.title(for: .cancel) == "Cancel")
            #expect(question.defaultChoice == .continue && question.safeChoice == .cancel)
            #expect(!question.offersApplyToAll)
            #expect(question.items == [file.standardizedFileURL])
            #expect(rules.evaluations.map(\.interaction.action) == [.moveOut])
            harness.interaction.answer(["providerRule": .continue])
            let moved = try await harness.move(["GoogleDrive/Report.pdf"], to: "Local")
            #expect(!moved.wasCancelled)
            #expect(harness.exists("Local/Report.pdf") && !harness.exists("GoogleDrive/Report.pdf"), "Continue completes the move")
        }

        @Test func aRuleWithoutRecoveryOptionsBlocksWithASingleOK() async throws {
            let (harness, _) = try Self.harness { interaction, domain in
                domain == "OneDrive-Personal" && interaction.action == .moveOut ? Self.blocked : nil
            }
            try harness.file("OneDrive/Shared/plan.docx", "p")
            try harness.folder("Local")
            harness.interaction.answer(["providerRule": .ok])
            let outcome = try await harness.move(["OneDrive/Shared/plan.docx"], to: "Local")
            #expect(outcome.wasCancelled)
            #expect(harness.exists("OneDrive/Shared/plan.docx") && !harness.exists("Local/plan.docx"))
            let question = try #require(harness.interaction.askedQuestions.first)
            #expect(question.choices == [.ok])
            #expect(question.defaultChoice == .ok && question.safeChoice == .ok)
            #expect(question.title(for: .ok) == "OK")
            #expect(question.message == "This item can’t be moved.")
            #expect(!question.isDestructive(.ok))
        }

        @Test func providerButtonsKeepTheirOwnLabelsAndDestructiveStyle() {
            let alert = FileProviderRuleAlert(title: "Delete from Dropbox?", continueTitle: "Delete Everywhere", dismissTitle: "Keep", isDestructive: true)
            let question = OperationQuestion(.providerRule(alert))
            #expect(question.title(for: .continue) == "Delete Everywhere")
            #expect(question.title(for: .cancel) == "Keep")
            #expect(question.isDestructive(.continue) && !question.isDestructive(.cancel))
            #expect(question.defaultChoice == .cancel, "a destructive provider action is not the default")
            let plain = OperationQuestion(.trashUnavailable(names: ["a"], count: 1))
            #expect(plain.title(for: .delete) == OperationChoice.delete.title)
            #expect(plain.isDestructive(.delete))
        }

        @Test func trashAndDeleteInADomainAskBeforeAnythingChanges() async throws {
            let (harness, rules) = try Self.harness { interaction, _ in
                interaction.action == .trash || interaction.action == .delete ? Self.moveOutConfirm : nil
            }
            let file = try harness.file("GoogleDrive/a.txt", "a")
            harness.interaction.answer(["providerRule": .cancel])
            let trash = try await harness.run(MoveToTrashJob(items: [file], services: harness.services))
            #expect(trash.wasCancelled)
            #expect(harness.exists("GoogleDrive/a.txt") && harness.names("Trash").isEmpty)
            let delete = try await harness.run(DeletePermanentlyJob(items: [file], services: harness.services))
            #expect(delete.wasCancelled)
            #expect(harness.exists("GoogleDrive/a.txt"))
            #expect(rules.evaluations.map(\.interaction.action) == [.trash, .delete])
            harness.interaction.answer(["providerRule": .continue])
            _ = try await harness.run(MoveToTrashJob(items: [file], services: harness.services))
            #expect(!harness.exists("GoogleDrive/a.txt") && harness.names("Trash") == ["a.txt"])
        }

        @Test func renameAndCreateRulesApplyInTheDomain() async throws {
            let (harness, rules) = try Self.harness { interaction, _ in
                interaction.action == .rename || interaction.action == .create ? Self.blocked : nil
            }
            let file = try harness.file("GoogleDrive/Doc.gdoc", "{}")
            harness.interaction.answer(["providerRule": .ok])
            let rename = try await harness.run(RenameJob(item: file, newName: "Renamed.gdoc", services: harness.services))
            #expect(rename.wasCancelled)
            #expect(harness.exists("GoogleDrive/Doc.gdoc") && !harness.exists("GoogleDrive/Renamed.gdoc"))
            let folder = try await harness.run(NewFolderJob(in: harness.url("GoogleDrive"), services: harness.services))
            #expect(folder.wasCancelled && folder.createdItems.isEmpty)
            let document = try await harness.run(NewDocumentJob(in: harness.url("GoogleDrive"), name: "New Text Document.txt", content: .empty, services: harness.services))
            #expect(document.wasCancelled && document.createdItems.isEmpty)
            #expect(harness.names("GoogleDrive") == ["Doc.gdoc"])
            let created = rules.evaluations.filter { $0.interaction.action == .create }
            #expect(created.count == 2)
            #expect(created.first?.interaction.destination?.url == harness.url("GoogleDrive"))
            #expect(created.first?.interaction.sourceItems.first?.isFolder == true)
            // Outside the domain nothing is evaluated.
            _ = try await harness.run(NewFolderJob(in: try harness.folder("Local"), services: harness.services))
            #expect(rules.evaluations.filter { $0.interaction.action == .create }.count == 2)
            #expect(harness.names("Local").count == 1)
        }

        @Test func noMatchingRuleAndNoEvaluatorAskNothing() async throws {
            let (harness, rules) = try Self.harness { _, _ in nil }
            try harness.file("GoogleDrive/a.txt", "a")
            try harness.folder("Local")
            _ = try await harness.move(["GoogleDrive/a.txt"], to: "Local")
            #expect(harness.exists("Local/a.txt"))
            #expect(harness.interaction.askedQuestions.isEmpty)
            #expect(rules.evaluations.count == 1, "evaluated once per operation")
            let plain = try EngineHarness()
            try plain.file("GoogleDrive/a.txt", "a")
            try plain.folder("Local")
            _ = try await plain.move(["GoogleDrive/a.txt"], to: "Local")
            #expect(plain.interaction.askedQuestions.isEmpty)
            #expect(plain.exists("Local/a.txt"))
        }

        @Test func undoStepsAreNotEvaluated() async throws {
            // Undoing a move out of a domain moves the items back in without the provider's alert,
            // like the iCloud warnings (MAC-G041).
            let (harness, rules) = try Self.harness { interaction, _ in interaction.action == .moveIn ? Self.blocked : nil }
            try harness.file("GoogleDrive/a.txt", "a")
            try harness.folder("Local")
            let moved = try await harness.move(["GoogleDrive/a.txt"], to: "Local")
            #expect(harness.exists("Local/a.txt"))
            let undo = try #require(moved.undo)
            _ = try await harness.run(UndoExecutor(services: harness.services).job(for: undo))
            #expect(harness.exists("GoogleDrive/a.txt"))
            #expect(harness.interaction.askedQuestions.isEmpty)
            #expect(rules.evaluations.map(\.interaction.action) == [.moveOut])
        }
    }
}
