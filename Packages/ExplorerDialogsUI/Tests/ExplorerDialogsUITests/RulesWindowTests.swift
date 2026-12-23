import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The Automatic Rules window (RULE-001, RULE-003, RULE-007, RULE-008).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct RulesWindowTests {
    /// Answers the questions of the window and keeps them.
    private final class Asker {
        var answers: [AlertResult] = []
        var asked: [AlertContent] = []

        func ask(_ content: AlertContent) async -> AlertResult {
            asked.append(content)
            return answers.isEmpty ? AlertResult(buttonID: content.escapeID ?? "") : answers.removeFirst()
        }
    }

    private func makeModel(_ fixture: CoordinatorFixture) -> (RulesWindowModel, Asker) {
        let model = RulesWindowModel(app: fixture.base.app)
        let asker = Asker()
        model.actions.ask = { await asker.ask($0) }
        return (model, asker)
    }

    private func ruleID(_ model: RulesWindowModel) throws -> UUID {
        guard case .rule(let id) = model.selection else { throw ExplorerError(.unsupported) }
        return id
    }

    @Test func theCoordinatorShowsOneWindowAndOffersTheFolder() async throws {
        let fixture = try await CoordinatorFixture.make()
        fixture.coordinator.showAutomaticRules(newRuleFor: nil)
        let window = try #require(fixture.coordinator.rulesWindow)
        #expect(window.isShown)
        #expect(window.model.selection == .gallery, "without rules the templates come first")
        let folder = fixture.base.app.homeDirectory.appending(component: "Scans", directoryHint: .isDirectory)
        fixture.coordinator.showAutomaticRules(newRuleFor: folder)
        #expect(fixture.coordinator.rulesWindow === window)
        window.model.add(.sortPDFs)
        let rule = try #require(window.model.selectedRule)
        #expect(RuleSentence.folderName(rule.folderPath) == "Scans")
        #expect(!rule.isEnabled)
    }

    @Test func aRuleThatIsOffIsSavedAtOnceAndOneThatIsOnOnlyWithApply() async throws {
        let fixture = try await CoordinatorFixture.make()
        let (model, asker) = makeModel(fixture)
        model.add(.sortPDFs)
        let id = try ruleID(model)
        model.edit { $0.includesSubfolders = true }
        #expect(model.center.rule(id)?.includesSubfolders == true)
        #expect(model.drafts.isEmpty)

        #expect(model.center.turnOn(id, includingExistingItems: false))
        model.edit { $0.includesSubfolders = false }
        #expect(model.center.rule(id)?.includesSubfolders == true, "a rule that is on goes on as before")
        #expect(model.hasDraft(id))
        model.edit { $0.name = "Papers" }
        #expect(model.center.rule(id)?.name == "Papers", "the name needs no Apply")
        #expect(model.applyDraft(id))
        #expect(model.center.rule(id)?.includesSubfolders == false)
        #expect(model.center.rule(id)?.isEnabled == true)

        model.edit { $0.actions = [] }
        #expect(!model.applyDraft(id), "an incomplete rule cannot be applied")
        asker.answers = [AlertResult(buttonID: "cancel"), AlertResult(buttonID: "discard")]
        #expect(await !model.confirmClose())
        #expect(await model.confirmClose())
        #expect(model.drafts.isEmpty)
        #expect(asker.asked.first?.buttons.contains { $0.id == "apply" } == false)
    }

    @Test func turningOnNamesWhatIsMissing() async throws {
        let fixture = try await CoordinatorFixture.make()
        let (model, asker) = makeModel(fixture)
        model.add(.empty)
        let id = try ruleID(model)
        await model.setOn(id, true)
        #expect(model.center.rule(id)?.isEnabled == false)
        #expect(asker.asked.first?.informativeText == RuleIssue.incompleteAction(id).message)
    }

    @Test func deletingAsksAndSelectsTheNextRule() async throws {
        let fixture = try await CoordinatorFixture.make()
        let (model, asker) = makeModel(fixture)
        model.add(.sortPDFs)
        model.add(.tidyModels)
        let first = model.center.rules[0].id, second = model.center.rules[1].id
        model.select(.rule(first))
        await model.delete(first)
        #expect(model.center.rules.count == 2, "⎋ keeps the rule")
        asker.answers = [AlertResult(buttonID: "delete")]
        await model.delete(first)
        #expect(model.center.rules.map(\.id) == [second])
        #expect(model.selection == .rule(second))
        model.duplicate(second)
        #expect(model.center.rules.count == 2)
        model.move(model.center.rules[1].id, by: -1)
        #expect(model.center.rules[1].id == second)
    }

    /// The keys of the … menu work while it is closed (RULE-012).
    @Test func theKeysDuplicateAndMoveTheSelectedRule() async throws {
        let fixture = try await CoordinatorFixture.make()
        let controller = fixture.coordinator.makeRulesWindow()
        let model = controller.model
        model.add(.sortPDFs)
        func press(_ characters: String, _ modifiers: NSEvent.ModifierFlags) throws -> Bool {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                                      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0))
            return controller.window.performKeyEquivalent(with: event)
        }
        #expect(try press("d", .command))
        #expect(model.center.rules.count == 2)
        let copy = try ruleID(model)
        #expect(try press("\u{F700}", [.command, .option]))
        #expect(model.center.rules.first?.id == copy)
        #expect(try press("\u{F701}", [.command, .option]))
        #expect(model.center.rules.last?.id == copy)
        model.select(.activity)
        #expect(try !press("d", .command))
    }

    @Test func rulesGoIntoAFileAndBack() async throws {
        let fixture = try await CoordinatorFixture.make()
        let (model, asker) = makeModel(fixture)
        model.add(.unpackArchives)
        let file = fixture.base.temp.url("rules.json")
        model.actions.chooseExportFile = { _ in file }
        model.actions.chooseImportFile = { file }
        await model.export([try ruleID(model)])
        await model.importRules()
        #expect(model.center.rules.count == 2)
        try Data("[]".utf8).write(to: file)
        await model.importRules()
        #expect(asker.asked.count == 1, "a file without rules is explained")
        #expect(model.center.rules.count == 2)
    }

    /// Every page of the window lays out in both languages at its smallest size.
    @Test(arguments: ["en", "de"]) func everyPageRendersInANarrowWindow(_ language: String) async throws {
        let fixture = try await CoordinatorFixture.make()
        await LocalizationOverride.withLanguage(language) {
            let controller = fixture.coordinator.makeRulesWindow()
            controller.window.setContentSize(RulesWindowController.minimumSize)
            controller.model.add(.tidyModels)
            for selection in [controller.model.selection, .gallery, .activity] {
                controller.model.select(selection)
                await controller.model.waitForPreview()
                controller.window.contentView?.layoutSubtreeIfNeeded()
                #expect(controller.window.contentView?.fittingSize.width ?? 0 <= RulesWindowController.minimumSize.width)
            }
        }
    }
}
