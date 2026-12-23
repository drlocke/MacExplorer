import Foundation
import Testing
@testable import ExplorerCore

/// The rule model: coding, conditions, plans, readiness and loop protection (RULE-001 … RULE-010).
@Suite struct RuleModelTests {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private func item(_ path: String, kind: ItemKind = .file, size: Int64 = 10, modified: Date? = nil, added: Date? = nil, tags: [FinderTag] = []) -> FileItem {
        FileItem(url: URL(filePath: path), kind: kind, size: size, dateCreated: modified ?? now, dateModified: modified ?? now, dateAdded: added, tags: tags)
    }

    private func rule(when conditions: [RuleCondition] = [], _ actions: [RuleAction]) -> FileRule {
        FileRule(folderPath: "/Users/alex/Downloads", conditions: RuleConditionGroup(.all, conditions), actions: actions)
    }

    private func matches(_ group: RuleConditionGroup, _ item: FileItem) -> Bool {
        let query = RuleQueryCompiler(now: now, calendar: calendar).query(for: group)
        return AQSEvaluator(query: query).matches(RuleQueryCompiler.prepared(item))
    }

    // MARK: Coding

    @Test func aRuleSurvivesCoding() throws {
        var rule = rule(when: [RuleCondition(.kind, .is, kind: .model3D), RuleCondition(.size, .isLargerThan, size: 1.5, sizeUnit: .megabytes)],
                        [RuleAction(.move, folderPath: "/Users/alex/Projects"), RuleAction(.addTags, tags: [FinderTag(name: "3D", color: .blue)])])
        rule.conditions.nodes.append(.group(RuleConditionGroup(.any, [RuleCondition(.name, .contains, text: "a"), RuleCondition(.name, .contains, text: "b")])))
        rule.turnOn(at: now, includingExistingItems: true)
        let decoded = try JSONDecoder().decode(FileRule.self, from: JSONEncoder().encode(rule))
        #expect(decoded.behavesLike(rule))
        #expect(decoded.isEnabled)
        #expect(decoded.includesExistingItems)
        #expect(decoded.actions[0].message == RuleAction().message, "another action starts with the usual suggestion")
        #expect(decoded.conditions.allConditions[0].age == RuleCondition().age)
        var edited = decoded
        edited.actions[0].folderPath = "/Users/alex/Other"
        #expect(!edited.behavesLike(rule))
    }

    @Test func partsOfANewerVersionAreKeptAndTurnTheRuleOff() throws {
        let json = """
        {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Future","isEnabled":true,"activeSince":1000,"folder":"/Users/alex/Downloads","color":"red",
         "trigger":{"event":"itemAdded"},"conditions":{"mode":"all","nodes":[{"subject":"mood","comparison":"is","text":"good"}]},
         "actions":[{"kind":"teleport","where":"moon"}]}
        """
        let rule = try JSONDecoder().decode(FileRule.self, from: Data(json.utf8))
        #expect(!rule.isEnabled, "leaving out a condition would match more than the user wanted")
        #expect(rule.issues(homeDirectory: "/Users/alex").contains(.unsupportedPart))
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(rule)) as? [String: Any])
        #expect(object["color"] as? String == "red")
        let action = try #require((object["actions"] as? [[String: Any]])?.first)
        #expect(action["where"] as? String == "moon")
        #expect(RuleQueryCompiler(now: now).query(for: rule.conditions) == .nothing)
    }

    // MARK: Conditions

    @Test func conditionsMatchWithTheSearch() {
        let old = item("/Users/alex/Downloads/Report 2025.pdf", size: 3 << 20, modified: now.addingTimeInterval(-40 * 86_400))
        #expect(matches(RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .pdf), RuleCondition(.dateModified, .isOlderThan, age: 30)]), old))
        #expect(!matches(RuleConditionGroup(.all, [RuleCondition(.dateModified, .isWithinLast, age: 30)]), old))
        #expect(matches(RuleConditionGroup(.all, [RuleCondition(.size, .isLargerThan, size: 2)]), old))
        #expect(matches(RuleConditionGroup(.all, [RuleCondition(.name, .endsWith, text: "2025")]), old), "the name is compared without its extension")
        #expect(matches(RuleConditionGroup(.all, [RuleCondition(.fileExtension, .is, text: "docx, .PDF")]), old))
        #expect(!matches(RuleConditionGroup(.none, [RuleCondition(.kind, .is, kind: .pdf)]), old))
        #expect(matches(RuleConditionGroup(.any, [RuleCondition(.kind, .is, kind: .image), RuleCondition(.name, .contains, text: "report")]), old))
        #expect(matches(RuleConditionGroup(.all, [RuleCondition(.search, .matches, text: "size:>1MB")]), old))
        #expect(matches(RuleConditionGroup(), old), "no condition means every item")
        #expect(!matches(RuleConditionGroup(.all, [RuleCondition(.name, .contains)]), old), "an unfinished condition matches nothing")
    }

    @Test func kindsUseEverydayWords() {
        #expect(matches(RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .model3D)]), item("/a/vase.3mf")))
        #expect(matches(RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .archive)]), item("/a/x.zip")))
        #expect(!matches(RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .archive)]), item("/a/x.dmg")))
        #expect(matches(RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .folder)]), item("/a/x", kind: .folder)))
    }

    // MARK: Plans

    @Test func actionsWorkOnWhatTheOnesBeforeLeft() {
        let date = Date(timeIntervalSince1970: 1_772_366_400) // 2026-03-01 12:00 UTC
        let rule = rule([
            RuleAction(.sortIntoSubfolder, folderPath: "/Users/alex/Pictures", subfolder: .yearAndMonth),
            RuleAction(.rename, renameStyle: .addBefore, text: "scan "), RuleAction(.addTags, tags: [FinderTag(name: "New"), FinderTag(name: "old")]),
        ])
        let plan = RulePlanner(rule: rule, calendar: calendar).plan(for: item("/Users/alex/Downloads/a.png", modified: date, tags: [FinderTag(name: "Old")]))
        #expect(plan.steps == [.move(folder: "/Users/alex/Pictures/2026/03"), .rename(name: "scan a.png"), .addTags([FinderTag(name: "New")])])
        #expect(plan.result.path == "/Users/alex/Pictures/2026/03/scan a.png")
    }

    @Test func anItemThatIsInItsPlaceAlreadyIsLeftAlone() {
        let rule = rule([RuleAction(.sortIntoSubfolder, subfolder: .fileExtension)])
        let planner = RulePlanner(rule: rule, calendar: calendar)
        #expect(planner.plan(for: item("/Users/alex/Downloads/a.pdf")).steps == [.move(folder: "/Users/alex/Downloads/pdf")])
        #expect(planner.plan(for: item("/Users/alex/Downloads/pdf/a.pdf")).isEmpty)
    }

    @Test func valuesNeverLeadOutOfTheTargetFolder() {
        let values = RulePattern.Values(name: "../../x", date: now, tag: "..")
        #expect(!RulePattern("{name}/{tag}").folderComponents(values, calendar: calendar).contains { $0 == ".." || $0.contains("/") })
    }

    @Test func placeholdersAreShownInTheLanguageOfTheApp() {
        LocalizationOverride.withLanguage("de") {
            #expect(RulePattern.yearAndMonth.displayText == "{Jahr}/{Monat}")
            #expect(RulePattern(displayText: "{jahr}/{Monat}") == .yearAndMonth)
        }
    }

    @Test func foldersHaveTheNamesFinderShows() {
        LocalizationOverride.withLanguage("de") {
            #expect(RuleSentence.folderName("/Users/alex/Desktop/") == "Schreibtisch")
            #expect(RuleSentence.folderName("/Users/alex/Projects/Desktop") == "Desktop")
            #expect(RuleSentence.folderName("/Users/alex/Library/Mobile Documents/com~apple~CloudDocs") == "iCloud Drive")
        }
    }

    // MARK: What cannot run

    @Test(arguments: ["/", "/System/Library", "/Library", "/Applications", "/Users/alex/Library/Mail", "/Users/alex/.Trash", "/Volumes"])
    func systemFoldersAreRefused(_ path: String) {
        #expect(RuleFolderPolicy.isProtected(path, homeDirectory: "/Users/alex"))
    }

    @Test(arguments: ["/Users/alex", "/Users/alex/Downloads", "/Volumes/Stick/Photos", "/Users/alex/Library/Mobile Documents/com~apple~CloudDocs/Inbox"])
    func theFoldersOfTheUserAreAllowed(_ path: String) {
        #expect(!RuleFolderPolicy.isProtected(path, homeDirectory: "/Users/alex"))
    }

    @Test func whatIsMissingIsNamed() {
        var rule = FileRule()
        #expect(rule.issues(homeDirectory: "/Users/alex") == [.noFolder, .noActions])
        let move = RuleAction(.move), tag = RuleAction(.addTags, tags: [FinderTag(name: "x")])
        rule = self.rule([move, RuleAction(.moveToTrash), tag])
        #expect(rule.issues(homeDirectory: "/Users/alex") == [.incompleteAction(move.id), .actionAfterTrash(tag.id)])
        rule = self.rule([tag])
        rule.trigger = RuleTrigger(.driveConnected)
        #expect(rule.issues(homeDirectory: "/Users/alex") == [.folderNotOnDrive])
    }

    @Test func templatesAreComplete() {
        let folders = RuleTemplate.Folders(homeDirectory: "/Users/alex")
        for template in RuleTemplate.allCases {
            let rule = template.makeRule(folders: folders, folder: "/Users/alex/Inbox")
            #expect(!rule.isEnabled)
            #expect(rule.folderPath == "/Users/alex/Inbox")
            #expect(rule.issues(homeDirectory: "/Users/alex").isEmpty == (template != .empty), "\(template)")
        }
    }

    // MARK: Cloud files (RULE-013, RULE-014)

    /// A OneDrive at /c, everything else is on this Mac only.
    private func cloudRoot(_ path: String) -> String? { path == "/c" || path.hasPrefix("/c/") ? "OneDrive" : nil }

    private func cloudOnly(_ path: String) -> FileItem {
        FileItem(url: URL(filePath: path), kind: .file, size: 10, dateModified: now, flags: [.dataless])
    }

    @Test func freeingSpaceWorksOnFilesOfThisMac() {
        let planner = RulePlanner(rule: rule([RuleAction(.freeUpSpace)]))
        #expect(planner.plan(for: item("/c/a.pdf")).steps == [.freeUpSpace(afterUpload: false)])
        #expect(planner.plan(for: cloudOnly("/c/a.pdf")).isEmpty, "there is nothing left to free")
        #expect(planner.plan(for: item("/c/folder", kind: .folder)).isEmpty, "the conditions say nothing about what is in a folder")
        let moving = RulePlanner(rule: rule([RuleAction(.move, folderPath: "/c/Scans"), RuleAction(.freeUpSpace)]))
        #expect(moving.plan(for: item("/a/a.pdf")).steps == [.move(folder: "/c/Scans"), .freeUpSpace(afterUpload: true)])
    }

    @Test(arguments: [
        (RuleAction(.copy, folderPath: "/c/Other"), true), (RuleAction(.move, folderPath: "/a/Other"), true), (RuleAction(.compress), true),
        (RuleAction(.move, folderPath: "/c/Other"), false), (RuleAction(.addTags, tags: [FinderTag(name: "Red")]), false), (RuleAction(.moveToTrash), false),
    ]) func aPlanKnowsWhetherItWouldDownload(_ action: RuleAction, _ downloads: Bool) {
        let planner = RulePlanner(rule: rule([action]))
        #expect(planner.plan(for: cloudOnly("/c/a.pdf")).downloadsItem(cloudRoot: cloudRoot) == downloads)
        #expect(!planner.plan(for: item("/c/a.pdf")).downloadsItem(cloudRoot: cloudRoot), "a file of this Mac is never downloaded")
    }

    @Test func freeingSpaceNeedsACloudFolder() {
        let free = RuleAction(.freeUpSpace)
        #expect(rule([free]).issues(homeDirectory: "/Users/alex") { _ in false } == [.notInCloud(free.id)])
        #expect(rule([free]).issues(homeDirectory: "/Users/alex") { _ in true }.isEmpty)
        let moving = rule([RuleAction(.move, folderPath: "/c/Scans"), free])
        #expect(moving.issues(homeDirectory: "/Users/alex") { cloudRoot($0) != nil }.isEmpty, "the file is in the cloud when its space is freed")
    }

    @Test func theLeanCloudTemplateLooksAtEveryFileAgain() {
        let rule = RuleTemplate.leanCloud.makeRule(folders: RuleTemplate.Folders(homeDirectory: "/Users/alex", cloud: "/c/"))
        #expect(rule.folderPath == "/c")
        #expect(rule.looksAgain)
        #expect(rule.includesSubfolders)
        #expect(RuleTemplate.leanCloud.makeRule(folders: RuleTemplate.Folders(homeDirectory: "/Users/alex")).folderPath.isEmpty, "without a cloud the user chooses")
        var onArrival = rule
        onArrival.trigger = RuleTrigger(.itemAdded)
        #expect(!onArrival.looksAgain)
    }

    @Test func contentsNobodyCanReadMatchNothing() {
        let content = SearchQuery.restriction(SearchQuery.Restriction(property: .content, comparison: .contains, value: .text("tax", isPhrase: false)))
        let term = SearchQuery.term(SearchQuery.Term("tax"))
        #expect(content.withoutContents() == .nothing)
        #expect(SearchQuery.not(content).withoutContents() == .not(.all), "“does not contain” is not true for a file nobody read")
        #expect(SearchQuery.not(.not(content)).withoutContents() == .not(.not(.nothing)))
        #expect(term.withoutContents() == term)
        #expect(SearchQuery.not(term).withoutContents(termsMatchContents: true) == .not(.all))
    }

    // MARK: Readiness

    @Test func unfinishedDownloadsAreSkipped() {
        let folder = "/Users/alex/Downloads/"
        let items = ["a.pdf.crdownload", "b.zip.part", "c.download", "d.tmp", "~$letter.docx", "done.pdf"].map { item(folder + $0) }
            + [item(folder + "b.zip", size: 0)]
        #expect(RuleReadiness.finishedItems(in: items).map(\.name) == ["done.pdf"])
    }

    @Test func anItemIsCompleteWhenItStopsChanging() {
        var settling = RuleSettling()
        let growing = item("/a/film.mp4", size: 10, added: now), done = item("/a/film.mp4", size: 20, added: now)
        // The size changes between the first two looks.
        let looks = [(growing, 0.0), (done, 3), (done, 4), (done, 5.1)].map { settling.isSettled($0.0, now: now.addingTimeInterval($0.1)) }
        #expect(looks == [false, false, false, true])
        let isOldSettled = settling.isSettled(item("/a/old.pdf", modified: now.addingTimeInterval(-600), added: now.addingTimeInterval(-600)), now: now)
        #expect(isOldSettled)
    }

    // MARK: Loop protection

    @Test func aRuleSeesOnlyWhatComesAfterItWasTurnedOn() {
        var rule = rule([RuleAction(.moveToTrash)])
        rule.turnOn(at: now, includingExistingItems: false)
        let old = item("/Users/alex/Downloads/a", added: now.addingTimeInterval(-60)), new = item("/Users/alex/Downloads/b", added: now.addingTimeInterval(60))
        #expect(!rule.isTriggered(by: old, baseline: RuleBaseline()))
        #expect(rule.isTriggered(by: new, baseline: RuleBaseline()))
        // Without a date added the baseline decides.
        let undated = item("/Users/alex/Downloads/c")
        var baseline = RuleBaseline()
        #expect(rule.isTriggered(by: undated, baseline: baseline))
        baseline.update(with: [undated], event: .itemAdded)
        #expect(!rule.isTriggered(by: undated, baseline: baseline))
        rule.turnOn(at: now, includingExistingItems: true)
        #expect(rule.isTriggered(by: old, baseline: baseline))
    }

    @Test func aFolderThatCouldNotBeReadAtTheStartKeepsItsItems() {
        var rule = rule([RuleAction(.moveToTrash)])
        rule.turnOn(at: now, includingExistingItems: false)
        // FAT drives have no date added. The drive was missing when the rule was turned on.
        let undated = item("/Users/alex/Downloads/a"), later = item("/Users/alex/Downloads/b")
        let baseline = rule.firstBaseline(for: [undated])
        #expect(!rule.isTriggered(by: undated, baseline: baseline))
        #expect(rule.isTriggered(by: later, baseline: baseline))
        rule.turnOn(at: now, includingExistingItems: true)
        #expect(rule.isTriggered(by: undated, baseline: rule.firstBaseline(for: [undated])))
    }

    @Test func aChangeCountsOnlyForKnownItems() {
        var rule = rule([RuleAction(.notify)])
        rule.trigger = RuleTrigger(.itemChanged)
        rule.turnOn(at: now, includingExistingItems: false)
        let before = item("/Users/alex/Downloads/a", size: 1, modified: now.addingTimeInterval(-60))
        let after = item("/Users/alex/Downloads/a", size: 2, modified: now.addingTimeInterval(60))
        var baseline = RuleBaseline()
        #expect(!rule.isTriggered(by: after, baseline: baseline), "a new item did not change")
        baseline.update(with: [before], event: .itemChanged)
        #expect(!rule.isTriggered(by: before, baseline: baseline))
        #expect(rule.isTriggered(by: after, baseline: baseline))
        var next = RuleBaseline()
        next.update(with: [after], event: .itemChanged)
        next.keep(from: baseline, for: [RuleItemKey(after).path])
        #expect(next == baseline, "an unfinished item keeps its known version")
    }

    @Test func theLedgerRemembersEveryRuleThatHadAPart() throws {
        var ledger = RuleLedger()
        let first = UUID(), second = UUID(), key = RuleItemKey(item("/a/b", added: now))
        ledger.record(key, rules: [first])
        ledger.record(key, rules: [second])
        #expect(ledger.rules(for: key) == [first, second])
        var decoded = try JSONDecoder().decode(RuleLedger.self, from: JSONEncoder().encode(ledger))
        #expect(decoded.hasHandled(key, rule: first, event: .itemAdded))
        decoded.forget(rule: first)
        #expect(!decoded.hasHandled(key, rule: first, event: .itemChanged))
        #expect(decoded.hasHandled(key, rule: second, event: .itemChanged))
    }

    @Test func theLedgerDoesNotGrowForever() {
        var ledger = RuleLedger()
        let id = UUID()
        for index in 0..<(RuleLedger.capacity / 2 + 10) { ledger.record(RuleItemKey(item("/a/\(index)", added: now)), rules: [id]) }
        #expect(ledger.count <= RuleLedger.capacity)
        #expect(ledger.hasHandled(RuleItemKey(item("/a/\(RuleLedger.capacity / 2 + 9)", added: now)), rule: id, event: .itemAdded))
    }

    @Test func aRuleThatActsFarTooOftenPauses() {
        var guardian = RuleRateGuard()
        let key = RuleItemKey(item("/a/b", added: now))
        let reasons = (0...RuleRateGuard.sameItemLimit).map { _ in guardian.record(key, at: now) }
        #expect(reasons.dropLast().allSatisfy { $0 == nil })
        #expect(reasons.last == .sameItem)
        let later = guardian.record(key, at: now.addingTimeInterval(RuleRateGuard.interval + 1))
        #expect(later == nil)
        guardian = RuleRateGuard()
        for index in 0..<RuleRateGuard.itemLimit { _ = guardian.record(RuleItemKey(item("/a/\(index)", added: now)), at: now) }
        let last = guardian.record(key, at: now)
        #expect(last == .tooManyItems)
    }

    // MARK: Schedule

    @Test func aMissedTimeIsCaughtUpOnce() {
        let schedule = RuleSchedule(interval: .day, hour: 9)
        let noon = calendar.date(from: DateComponents(year: 2_026, month: 3, day: 2, hour: 12))!
        #expect(schedule.isDue(lastRun: noon.addingTimeInterval(-3 * 86_400), now: noon, calendar: calendar))
        #expect(!schedule.isDue(lastRun: noon.addingTimeInterval(-3_600), now: noon, calendar: calendar))
        #expect(schedule.next(after: noon, calendar: calendar) == noon.addingTimeInterval(21 * 3_600))
    }
}
