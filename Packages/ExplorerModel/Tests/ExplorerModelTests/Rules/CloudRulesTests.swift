import ExplorerCore
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Automatic rules in cloud folders: they never download a file (RULE-014) and can free space
/// (RULE-013). Over fakes, because "only in the cloud" cannot be set on a real file.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct CloudRulesTests {
    private struct Setup {
        let fixture: ModelFixture
        var rules: RulesCenter { fixture.app.rules }
        var space: FakeCloudSpace { fixture.fakes.cloudSpace }
        var cloud: String { fixture.home + "/Library/CloudStorage/OneDrive-Personal" }
        var jobs: Int { fixture.fakes.runner.submittedJobs.count }

        /// Adds a file to the cloud, on this Mac or only listed.
        func add(_ name: String, isCloudOnly: Bool = false, obstacle: CloudSpaceObstacle? = nil) {
            let path = cloud + "/" + name
            fixture.fileSystem.addFile(path, modified: fixture.scheduler.date.addingTimeInterval(-86_400), flags: isCloudOnly ? [.dataless] : [])
            if !isCloudOnly { space.addFile(path, obstacle: obstacle) }
        }

        func rule(_ actions: [RuleAction], conditions: [RuleCondition] = [], trigger: RuleTrigger = RuleTrigger(.manual)) -> FileRule {
            FileRule(name: "Rule", trigger: trigger, folderPath: cloud, conditions: RuleConditionGroup(.all, conditions), actions: actions)
        }
    }

    private func make() async throws -> Setup {
        let fixture = try await ModelFixture.make()
        let setup = Setup(fixture: fixture)
        fixture.fileSystem.addFolder(setup.cloud)
        fixture.fakes.cloudSpace.setClouds([FakeCloudSpace.oneDrive(home: URL(filePath: fixture.home, directoryHint: .isDirectory))])
        return setup
    }

    // MARK: Never downloading (RULE-014)

    @Test func aRuleLeavesCloudOnlyFilesAloneWhenItWouldReadThem() async throws {
        let setup = try await make()
        setup.add("here.pdf")
        setup.add("listed.pdf", isCloudOnly: true)
        setup.fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome() }
        let id = setup.rules.add(setup.rule([RuleAction(.compress)]))
        let preview = await setup.rules.preview(of: try #require(setup.rules.rule(id)))
        #expect(preview.items.map(\.plan.item.name) == ["here.pdf", "listed.pdf"])
        #expect(preview.items.map { $0.obstacle != nil } == [false, true], "the preview says what is left alone")
        #expect(await setup.rules.runNow(id) == 1)
        #expect(setup.jobs == 1)
    }

    @Test func whatWorksOnTheEntryAloneStillRuns() async throws {
        let setup = try await make()
        setup.add("listed.pdf", isCloudOnly: true)
        setup.fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome() }
        let id = setup.rules.add(setup.rule([RuleAction(.addTags, tags: [FinderTag(name: "Red")])]))
        let preview = await setup.rules.preview(of: try #require(setup.rules.rule(id)))
        #expect(preview.items.first?.obstacle == nil)
        #expect(await setup.rules.runNow(id) == 1)
    }

    @Test(arguments: [RuleCondition.Comparison.contains, .doesNotContain]) func contentsOfCloudOnlyFilesAreUnknown(_ comparison: RuleCondition.Comparison) async throws {
        let setup = try await make()
        setup.add("listed.txt", isCloudOnly: true)
        let preview = await setup.rules.preview(of: setup.rule([RuleAction(.moveToTrash)], conditions: [RuleCondition(.contents, comparison, text: "tax")]))
        #expect(preview.problem == nil)
        #expect(preview.itemCount == 1)
        #expect(preview.matchCount == 0)
    }

    // MARK: Freeing space (RULE-013)

    @Test func aRuleFreesSpaceAndSaysWhatStays() async throws {
        let setup = try await make()
        setup.add("a.pdf")
        setup.add("b.pdf", obstacle: .keptOnDevice)
        setup.add("c.pdf", isCloudOnly: true)
        let id = setup.rules.add(setup.rule([RuleAction(.freeUpSpace)]))
        let preview = await setup.rules.preview(of: try #require(setup.rules.rule(id)))
        #expect(preview.items.map(\.plan.item.name) == ["a.pdf", "b.pdf"], "nothing is left to do for a file that is only in the cloud")
        #expect(preview.items[0].obstacle == nil)
        #expect(preview.items[1].obstacle?.contains(CloudSpaceObstacle.keptOnDevice.text) == true)
        #expect(await setup.rules.runNow(id) == 1)
        #expect(setup.space.freed == [setup.cloud + "/a.pdf"])
        #expect(setup.rules.activities.map(\.itemName) == ["a.pdf"], "a file that stays is no news")
        #expect(setup.jobs == 0, "no file operation has a part in it")
        setup.space.addFile(setup.cloud + "/a.pdf") // the user downloaded it again
        #expect(await setup.rules.runNow(id) == 1, "the rule looks at every file on every run")
    }

    @Test func outsideACloudFolderTheActionCannotBeTurnedOn() async throws {
        let setup = try await make()
        var rule = setup.rule([RuleAction(.freeUpSpace)])
        rule.folderPath = setup.fixture.home + "/Downloads"
        let id = setup.rules.add(rule)
        #expect(!setup.rules.turnOn(id, includingExistingItems: false))
    }

    @Test func aRuleAboutNewFilesFreesThemOnceTheyAreUploaded() async throws {
        let setup = try await make()
        setup.add("a.pdf", obstacle: .notUploaded)
        let id = setup.rules.add(setup.rule([RuleAction(.freeUpSpace)], trigger: RuleTrigger(.itemAdded)))
        #expect(await setup.rules.runNow(id) == 1)
        #expect(setup.space.freed.isEmpty)
        #expect(setup.fixture.app.stores.cloudSpace.queue.tickets.map(\.origin) == [.rule])
        #expect(setup.rules.activities.first?.steps == [RuleActivity.Step(.freeUpSpace(afterUpload: true))])
    }

    @Test func aRuleStopsWhenTheCloudRefuses() async throws {
        let setup = try await make()
        for index in 0..<10 { setup.add("\(index).pdf") }
        setup.space.refuse(.refused("No"))
        let id = setup.rules.add(setup.rule([RuleAction(.freeUpSpace)]))
        await setup.rules.runNow(id)
        #expect(setup.space.freed.count == CloudSpaceQueue.refusalLimit)
        #expect(setup.rules.activities.allSatisfy { $0.failure != nil })
        #expect(setup.rules.turnOn(id, includingExistingItems: true))
        let status = setup.rules.status(of: try #require(setup.rules.rule(id)))
        guard case .cloudRefuses = status else {
            Issue.record("\(status)")
            return
        }
        #expect(status.needsAttention)
    }
}
