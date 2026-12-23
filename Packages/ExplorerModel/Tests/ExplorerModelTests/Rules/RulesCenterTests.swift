import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The rules center with the real file system and operation engine over a temporary home folder;
/// the Trash is a folder of the fixture (RULE-001 … RULE-012).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct RulesCenterTests {
    /// The fixture with recording rule services and a started center.
    private func makeFixture(starts: Bool = true) async throws -> (LiveModelFixture, FakeRuleServices, RulesCenter) {
        let rules = FakeRuleServices()
        let fixture = try await LiveModelFixture.make { services, _ in services.rules = rules }
        if starts { fixture.app.rules.start() }
        return (fixture, rules, fixture.app.rules)
    }

    /// Writes a file that was last changed an hour ago.
    @discardableResult
    private func write(_ fixture: LiveModelFixture, _ path: String, contents: String = "x") throws -> URL {
        let url = fixture.url(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3_600)], ofItemAtPath: url.path)
        return url
    }

    private func exists(_ fixture: LiveModelFixture, _ path: String) -> Bool {
        FileManager.default.fileExists(atPath: fixture.url(path).path)
    }

    private func path(_ fixture: LiveModelFixture, _ path: String) -> String { fixture.url(path).modelPath }

    /// Reports changes for a while: a new item is complete after two looks that are 2 s apart.
    private func letRulesWork(_ services: FakeRuleServices, _ center: RulesCenter, rounds: Int) async throws {
        for _ in 0..<rounds {
            services.signalChange()
            try await Task.sleep(for: .milliseconds(700))
            await center.waitUntilIdle()
        }
    }

    /// Moves 3MF files from Downloads to Documents/Projects and tags them.
    private func modelRule(_ fixture: LiveModelFixture, conflicts: RuleConflictPolicy = .keepBoth) -> FileRule {
        FileRule(name: "Models", folderPath: path(fixture, "Downloads"),
                 conditions: RuleConditionGroup(.all, [RuleCondition(.fileExtension, .is, text: "3mf")]),
                 actions: [RuleAction(.move, folderPath: path(fixture, "Documents/Projects")), RuleAction(.addTags, tags: [FinderTag(name: "3D")])],
                 conflicts: conflicts)
    }

    @Test func aNewItemIsMovedAndTaggedAndCanBeUndone() async throws {
        let (fixture, services, center) = try await makeFixture()
        try write(fixture, "Downloads/old.3mf")
        try await Task.sleep(for: .milliseconds(2_200)) // the rule starts one second before it is turned on
        let id = center.add(modelRule(fixture))
        #expect(center.turnOn(id, includingExistingItems: false))
        try await eventuallyOnMain(timeout: .seconds(20)) { services.watchedFolders == [path(fixture, "Downloads")] }
        await center.waitUntilIdle()
        #expect(exists(fixture, "Downloads/old.3mf"), "items that were there stay")

        try write(fixture, "Downloads/vase.3mf")
        try write(fixture, "Downloads/notes.txt")
        services.signalChange()
        try await eventuallyOnMain(timeout: .seconds(20)) { center.activities.count == 1 }
        let moved = fixture.url("Documents/Projects/vase.3mf")
        #expect(FileManager.default.fileExists(atPath: moved.path))
        #expect(exists(fixture, "Downloads/notes.txt"))
        #expect(try moved.resourceValues(forKeys: [.tagNamesKey]).tagNames == ["3D"])
        let activity = try #require(center.activities.first)
        #expect(activity.failure == nil)
        #expect(activity.resultPath == moved.modelPath)
        #expect(!fixture.app.undo.canUndo, "a rule never takes the place of the user's own Undo")

        let problem = await center.undo(activity.id)
        #expect(problem == nil, "\(problem ?? "")")
        #expect(exists(fixture, "Downloads/vase.3mf"))
        #expect(center.activities.first?.undoneAt != nil)
        try await letRulesWork(services, center, rounds: 6)
        #expect(exists(fixture, "Downloads/vase.3mf"), "what the user took back stays")
    }

    @Test func existingItemsAreHandledOnlyWhenChosen() async throws {
        let (fixture, _, center) = try await makeFixture()
        try write(fixture, "Downloads/old.3mf")
        let id = center.add(modelRule(fixture))
        let preview = await center.preview(of: try #require(center.rule(id)))
        #expect(preview.matchCount == 1)
        #expect(exists(fixture, "Downloads/old.3mf"), "the preview changes nothing")
        #expect(center.turnOn(id, includingExistingItems: true))
        try await eventuallyOnMain(timeout: .seconds(20)) { exists(fixture, "Documents/Projects/old.3mf") }
    }

    @Test func thePreviewShowsTheNameAnItemGets() async throws {
        let (fixture, _, center) = try await makeFixture(starts: false)
        try write(fixture, "Downloads/vase.3mf")
        try write(fixture, "Documents/Projects/vase.3mf")
        for (policy, expected) in [(RuleConflictPolicy.keepBoth, RulePreview.Conflict.renamed("vase (2).3mf")), (.skip, .skipped), (.replace, .replaces)] {
            let preview = await center.preview(of: modelRule(fixture, conflicts: policy))
            #expect(preview.items.map(\.conflict) == [expected])
        }
    }

    @Test(arguments: RuleConflictPolicy.allCases) func aTakenNameFollowsThePolicy(_ policy: RuleConflictPolicy) async throws {
        let (fixture, _, center) = try await makeFixture(starts: false)
        try write(fixture, "Downloads/vase.3mf", contents: "new")
        try write(fixture, "Documents/Projects/vase.3mf", contents: "old")
        let id = center.add(modelRule(fixture, conflicts: policy))
        #expect(await center.runNow(id) == 1)
        let target = try String(contentsOf: fixture.url("Documents/Projects/vase.3mf"), encoding: .utf8)
        switch policy {
        case .keepBoth:
            #expect(target == "old")
            #expect(exists(fixture, "Documents/Projects/vase (2).3mf"))
        case .skip:
            #expect(target == "old")
            #expect(exists(fixture, "Downloads/vase.3mf"))
        case .replace:
            #expect(target == "new")
            let trash = try FileManager.default.contentsOfDirectory(atPath: fixture.temp.url("Trash").path)
            #expect(trash.contains { $0.hasPrefix("vase") }, "the replaced item is in the Trash")
        }
    }

    @Test func twoRulesThatPushAnItemAroundStopAfterOneRound() async throws {
        let (fixture, services, center) = try await makeFixture()
        func rule(_ from: String, _ to: String) -> FileRule {
            FileRule(name: from, folderPath: path(fixture, from), conditions: RuleConditionGroup(.all, [RuleCondition(.fileExtension, .is, text: "txt")]),
                     actions: [RuleAction(.move, folderPath: path(fixture, to))])
        }
        for id in [center.add(rule("Downloads", "Desktop")), center.add(rule("Desktop", "Downloads"))] {
            #expect(center.turnOn(id, includingExistingItems: false))
        }
        try await eventuallyOnMain(timeout: .seconds(20)) { services.watchedFolders.count == 2 }
        try write(fixture, "Downloads/ball.txt")
        try await letRulesWork(services, center, rounds: 14)
        #expect(center.activities.count == 2)
        #expect(exists(fixture, "Downloads/ball.txt"))
        #expect(center.rules.allSatisfy { $0.isEnabled })
    }

    @Test(arguments: [false, true]) func itemsInSubfoldersCountOnlyWhenIncluded(_ includesSubfolders: Bool) async throws {
        let (fixture, services, center) = try await makeFixture()
        var rule = modelRule(fixture)
        rule.includesSubfolders = includesSubfolders
        #expect(center.turnOn(center.add(rule), includingExistingItems: false))
        try await eventuallyOnMain(timeout: .seconds(20)) { services.watchedFolders.count == 1 }
        try write(fixture, "Downloads/top.3mf")
        try write(fixture, "Downloads/Prints/inner.3mf")
        services.signalChange()
        try await eventuallyOnMain(timeout: .seconds(20)) { exists(fixture, "Documents/Projects/top.3mf") }
        try await letRulesWork(services, center, rounds: 4)
        #expect(exists(fixture, "Documents/Projects/inner.3mf") == includesSubfolders)
        #expect(exists(fixture, "Downloads/Prints/inner.3mf") == !includesSubfolders)
    }

    /// Another app that writes the same file again and again must not fill the target folder.
    @Test func aRuleThatHandlesTheSameItemAgainAndAgainPausesItself() async throws {
        let (fixture, services, center) = try await makeFixture()
        let id = center.add(modelRule(fixture))
        #expect(center.turnOn(id, includingExistingItems: false))
        try await eventuallyOnMain(timeout: .seconds(20)) { services.watchedFolders.count == 1 }
        for count in 1...RuleRateGuard.sameItemLimit {
            try write(fixture, "Downloads/vase.3mf")
            services.signalChange()
            try await eventuallyOnMain(timeout: .seconds(20), "round \(count)") { center.activities.count == count }
            await center.waitUntilIdle()
        }
        try write(fixture, "Downloads/vase.3mf")
        services.signalChange()
        try await eventuallyOnMain(timeout: .seconds(20), "the rule pauses") { center.rule(id)?.isEnabled == false }
        let rule = try #require(center.rule(id))
        guard case .paused(let pause) = center.status(of: rule) else {
            Issue.record("the status is \(center.status(of: rule))")
            return
        }
        #expect(pause.reason == .sameItem)
        #expect(pause.itemName == "vase.3mf")
        #expect(!pause.message.isEmpty)
        #expect(exists(fixture, "Downloads/vase.3mf"), "the item stays")
        #expect(center.activities.count == RuleRateGuard.sameItemLimit)
        #expect(center.turnOn(id, includingExistingItems: false))
        #expect(center.rule(id)?.pause == nil, "turning it on again clears the reason")
    }

    @Test func nothingIsWatchedWithoutAnActiveRuleOrBeforeTheStart() async throws {
        let (fixture, services, center) = try await makeFixture(starts: false)
        let id = center.add(modelRule(fixture))
        #expect(center.turnOn(id, includingExistingItems: true))
        await center.waitUntilIdle()
        #expect(services.watchedFolders.isEmpty, "the center was not started")
        center.turnOff(id)
        center.start()
        await center.waitUntilIdle()
        #expect(services.watchedFolders.isEmpty, "every rule is off")
        #expect(center.turnOn(id, includingExistingItems: false))
        try await eventuallyOnMain(timeout: .seconds(20)) { services.watchedFolders.count == 1 }
        center.turnOff(id)
        try await eventuallyOnMain(timeout: .seconds(20)) { services.watchedFolders.isEmpty }
    }

    @Test func aMissingFolderPausesTheRuleUntilItIsBack() async throws {
        let (fixture, services, center) = try await makeFixture()
        var rule = modelRule(fixture)
        rule.folderPath = path(fixture, "Incoming")
        let id = center.add(rule)
        #expect(center.turnOn(id, includingExistingItems: false))
        try await eventuallyOnMain(timeout: .seconds(20)) { center.rule(id).map(center.status(of:)) == .folderMissing("Incoming") }
        #expect(services.watchedFolders.isEmpty)
        try FileManager.default.createDirectory(at: fixture.url("Incoming"), withIntermediateDirectories: true)
        fixture.app.applicationDidBecomeActive()
        try await eventuallyOnMain(timeout: .seconds(20)) { center.rule(id).map(center.status(of:)) == .active && services.watchedFolders.count == 1 }
    }

    @Test func anUnfinishedDownloadIsLeftAlone() async throws {
        let (fixture, services, center) = try await makeFixture()
        let id = center.add(FileRule(name: "All", folderPath: path(fixture, "Downloads"), actions: [RuleAction(.move, folderPath: path(fixture, "Documents"))]))
        #expect(center.turnOn(id, includingExistingItems: false))
        try await eventuallyOnMain(timeout: .seconds(20)) { services.watchedFolders.count == 1 }
        try write(fixture, "Downloads/film.mp4.crdownload")
        // Written just now: complete only after a quiet time.
        try Data("a".utf8).write(to: fixture.url("Downloads/report.pdf"))
        services.signalChange()
        try await Task.sleep(for: .seconds(1))
        #expect(exists(fixture, "Downloads/report.pdf"))
        try await eventuallyOnMain(timeout: .seconds(30)) { exists(fixture, "Documents/report.pdf") }
        #expect(exists(fixture, "Downloads/film.mp4.crdownload"))
    }

    @Test func aScriptGetsTheItemAndAFailureStopsTheRest() async throws {
        let (fixture, services, center) = try await makeFixture(starts: false)
        try write(fixture, "Downloads/a.txt")
        let id = center.add(FileRule(
            name: "Script", folderPath: path(fixture, "Downloads"),
            actions: [RuleAction(.rename, renameStyle: .addAfter, text: " done"), RuleAction(.runShellScript, script: "echo $1"), RuleAction(.moveToTrash)]
        ))
        services.setFailure(ExplorerError(.unsupported))
        #expect(await center.runNow(id) == 1)
        #expect(services.runs == [.init(kind: "shell", text: "echo $1", path: path(fixture, "Downloads/a done.txt"))])
        let activity = try #require(center.activities.first)
        #expect(activity.failure != nil)
        #expect(activity.steps.count == 2, "the item is not thrown away after the failure")
        #expect(exists(fixture, "Downloads/a done.txt"))
        #expect(center.rule(id).map(center.status(of:)) == .off)
    }

    @Test func newDuplicatedAndImportedRulesAreOff() async throws {
        let (fixture, _, center) = try await makeFixture()
        var rule = modelRule(fixture)
        rule.turnOn(at: Date(), includingExistingItems: true)
        let id = center.add(rule)
        #expect(center.rule(id)?.isEnabled == false)
        #expect(center.turnOn(id, includingExistingItems: false))
        let copy = try #require(LocalizationOverride.withLanguage("en") { center.duplicate(id) })
        #expect(center.rule(copy)?.isEnabled == false)
        #expect(center.rule(copy)?.name == "Models - Copy")
        let data = try #require(center.exportData([id]))
        let imported = try #require(center.importRules(data)?.first)
        #expect(center.rule(imported)?.isEnabled == false)
        #expect(center.rules.count == 3)
        #expect(center.importRules(Data("{}".utf8)) == nil)
    }

    @Test func editingARuleThatIsOnKeepsItOnUnlessSomethingIsMissing() async throws {
        let (fixture, _, center) = try await makeFixture()
        let id = center.add(modelRule(fixture))
        #expect(center.turnOn(id, includingExistingItems: true))
        var rule = try #require(center.rule(id))
        rule.actions.removeLast()
        center.save(rule)
        #expect(center.rule(id)?.isEnabled == true)
        #expect(center.rule(id)?.includesExistingItems == false, "changed actions do not reach the existing items")
        rule.actions = []
        center.save(rule)
        #expect(center.rule(id)?.isEnabled == false)
        #expect(center.rule(id).map(center.status(of:)) == .incomplete(.noActions))
    }

    @Test func aScheduledRuleRunsWhenItsTimeHasCome() async throws {
        let scheduler = ManualScheduler(date: Date())
        let services = FakeRuleServices()
        let fixture = try await LiveModelFixture.make { live, _ in
            live.rules = services
            live.scheduler = scheduler
        }
        let center = fixture.app.rules
        center.start()
        var rule = modelRule(fixture)
        rule.trigger = RuleTrigger(.schedule, schedule: RuleSchedule(interval: .hour, minute: 0))
        try write(fixture, "Downloads/vase.3mf")
        let id = center.add(rule)
        #expect(center.turnOn(id, includingExistingItems: true))
        try await eventuallyOnMain(timeout: .seconds(20)) { scheduler.pendingCount > 0 }
        await center.waitUntilIdle()
        #expect(exists(fixture, "Downloads/vase.3mf"), "it is not time yet")
        #expect(services.watchedFolders.isEmpty, "a schedule needs no watcher")
        // The rule arms its timer in the background, so the clock moves on until the rule ran.
        try await eventuallyOnMain(timeout: .seconds(20), "the rule runs at the full hour") {
            scheduler.advance(by: 900)
            return exists(fixture, "Documents/Projects/vase.3mf")
        }
    }
}
