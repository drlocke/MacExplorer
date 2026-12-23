import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `RulesStore` (RULE-001, RULE-007).
@Suite(.timeLimit(.minutes(3)))
struct RulesStoreTests {
    private func rule(_ name: String) -> FileRule {
        FileRule(name: name, folderPath: "/tmp/" + name, actions: [RuleAction(.moveToTrash)])
    }

    private func activity(_ name: String, rule: UUID) -> RuleActivity {
        RuleActivity(date: Date(timeIntervalSince1970: 1_780_000_000), ruleID: rule, ruleTitle: "Rule", sourcePath: "/tmp/" + name, steps: [.init(.moveToTrash)])
    }

    @Test func rulesAndHistorySurviveARestart() async throws {
        let fixture = try StoreFixture()
        let store = await RulesStore.open(fixture.environment)
        #expect(store.rules.isEmpty)
        let first = rule("First"), second = rule("Second")
        store.updateRules { $0 = [first, second] }
        store.updateHistory { $0.add([activity("a", rule: first.id), activity("b", rule: first.id)]) }
        await store.flush()
        let reopened = await RulesStore.open(fixture.environment)
        #expect(reopened.rules.map(\.name) == ["First", "Second"])
        #expect(reopened.history.activities.map(\.itemName) == ["b", "a"], "newest first")
        reopened.clearActivity()
        #expect(reopened.history.activities.isEmpty)
        #expect(reopened.rules.count == 2)
    }

    @Test func aRuleThatCannotBeReadDoesNotTakeTheOthersAlong() async throws {
        let fixture = try StoreFixture()
        let json = """
        {"version":1,"rules":[{"name":"Good","folder":"/tmp/a","actions":[{"kind":"moveToTrash"}],"conditions":{"mode":"all","nodes":[]}},7]}
        """
        try fixture.folder("store")
        try Data(json.utf8).write(to: fixture.directory.fileURL(StoreFileName.rules))
        let store = await RulesStore.open(fixture.environment)
        #expect(store.rules.map(\.name) == ["Good"])
        #expect(store.rules.first?.isEnabled == false)
        #expect(store.rules.first?.trigger.event == .manual, "a missing trigger never starts by itself")
    }

    @Test func aDamagedHistoryKeepsTheRules() async throws {
        let fixture = try StoreFixture()
        let store = await RulesStore.open(fixture.environment)
        store.updateRules { $0 = [rule("Kept")] }
        await store.flush()
        try Data("not json".utf8).write(to: fixture.directory.fileURL(StoreFileName.ruleHistory))
        let reopened = await RulesStore.open(fixture.environment)
        #expect(reopened.rules.map(\.name) == ["Kept"])
        #expect(reopened.history.activities.isEmpty)
    }
}
