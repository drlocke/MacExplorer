import Foundation
import Testing
@testable import ExplorerCore

struct NavigationHistoryTests {
    static func folder(_ path: String) -> Location { LocationHierarchyTests.folder(path) }
    let a = folder("/A")
    let b = folder("/A/B")
    let c = folder("/A/B/C")
    let d = folder("/D")

    private func history(_ locations: [Location]) -> NavigationHistory {
        var history = NavigationHistory(location: locations[0])
        for location in locations.dropFirst() { history.push(location) }
        return history
    }

    private func paths(_ entries: [NavigationHistory.Entry]) -> [String] {
        entries.map { $0.location.folderPath ?? $0.location.identityKey }
    }

    // MARK: NAV-080

    @Test func newTabStartsWithAnEmptyHistory() {
        let history = NavigationHistory(location: a)
        #expect(history.back.isEmpty && history.forward.isEmpty)
        #expect(!history.canGoBack && !history.canGoForward)
        #expect(history.location == a)
        #expect(history.limit == 100)
    }

    @Test func pushClearsTheForwardStack() {
        var history = self.history([a, b, c])
        history.goBack(2)
        #expect(paths(history.forward) == ["/A/B", "/A/B/C"])
        #expect(history.push(d) == .pushed)
        #expect(history.forward.isEmpty)
        #expect(paths(history.back) == ["/A"])
        #expect(history.location == d)
    }

    @Test func backAndForwardMoveTheCursorWithoutClearing() {
        var history = self.history([a, b, c])
        #expect(history.goBack()?.location == b)
        #expect(history.goBack()?.location == a)
        #expect(history.goBack() == nil)
        #expect(paths(history.forward) == ["/A/B", "/A/B/C"])
        #expect(history.goForward()?.location == b)
        #expect(history.goForward(5)?.location == c)
        #expect(history.goForward() == nil)
        #expect(paths(history.back) == ["/A", "/A/B"])
    }

    @Test func jumpKeepsBothStacks() throws {
        var history = self.history([a, b, c, d])
        let target = try #require(history.back.first)
        #expect(history.jump(to: target.id)?.location == a)
        #expect(history.back.isEmpty)
        #expect(paths(history.forward) == ["/A/B", "/A/B/C", "/D"])
        let forwardTarget = history.forward[2].id
        #expect(history.jump(to: forwardTarget)?.location == d)
        #expect(paths(history.back) == ["/A", "/A/B", "/A/B/C"])
        #expect(history.jump(to: history.current.id) == nil)
        #expect(history.jump(to: UUID()) == nil)
        #expect(history.jump(byOffset: -2)?.location == b)
        #expect(history.jump(byOffset: 1)?.location == c)
        #expect(history.jump(byOffset: 0) == nil)
    }

    @Test func pushingTheLocationAlreadyShownAddsNothing() {
        var history = self.history([a, b])
        #expect(history.push(b) == .alreadyShown)
        #expect(history.push(Self.folder("/A/B/")) == .alreadyShown)
        #expect(paths(history.back) == ["/A"])
        var tmp = NavigationHistory(location: Self.folder("/tmp/x"))
        #expect(tmp.push(Self.folder("/private/tmp/x")) == .alreadyShown)
    }

    @Test func eachDirectionIsCappedAt100() {
        var history = NavigationHistory(location: Self.folder("/0"))
        for index in 1...150 { history.push(Self.folder("/\(index)")) }
        #expect(history.back.count == 100)
        #expect(history.back.first?.location == Self.folder("/50"), "the oldest entries drop out")
        history.goBack(100)
        #expect(history.forward.count == 100)
        history.setLimit(10)
        #expect(history.forward.count == 10)
    }

    @Test func replaceCurrentTouchesNeitherStack() {
        var history = self.history([a, b, c])
        history.goBack()
        let before = (history.back, history.forward)
        history.replaceCurrent(Self.folder("/A/Renamed"), bookmark: Data([1]), cachedTitle: "Renamed")
        #expect(history.location == Self.folder("/A/Renamed"))
        #expect(history.current.bookmark == Data([1]))
        #expect(history.current.cachedTitle == "Renamed")
        #expect(history.back == before.0 && history.forward == before.1)
    }

    @Test func twoHistoriesAreIndependent() {
        var first = history([a, b])
        let second = history([c, d])
        first.goBack()
        #expect(second.location == d && second.canGoBack)
        #expect(first.location == a)
    }

    @Test func leavingALocationStoresItsViewState() throws {
        var history = NavigationHistory(location: a)
        let state = NavigationHistory.ViewState(
            selection: [ItemID(rawValue: "/A/x")], focusedItem: ItemID(rawValue: "/A/x"),
            scrollAnchor: .init(itemID: ItemID(rawValue: "/A/w"), offset: 12),
            expandedFolders: [ItemID(rawValue: "/A/e")],
            columnFilters: [ColumnFilterSelection(key: .type, selectedBuckets: ["type:public.png"]), ColumnFilterSelection(key: .size)]
        )
        history.push(b, leavingState: state)
        let stepped = history.goBack(leavingState: .selecting(ItemID(rawValue: "/A/B/y")))
        let back = try #require(stepped)
        #expect(back.viewState == state)
        #expect(back.viewState.columnFilters.count == 1, "inactive filters are not stored")
        #expect(history.forward.first?.viewState.selection == [ItemID(rawValue: "/A/B/y")])
    }

    // MARK: NAV-084

    @Test func missingEntriesAreSkippedAndRemoved() {
        var history = self.history([a, b, c, d])
        let step = history.goBack(skippingMissing: { $0.location == c || $0.location == b })
        #expect(step.entry?.location == a)
        #expect(step.removed.map(\.location) == [c, b])
        #expect(history.back.isEmpty)
        #expect(paths(history.forward) == ["/D"])
        let none = history.goForward(skippingMissing: { _ in true })
        #expect(none.entry == nil)
        #expect(history.location == a, "the tab stays where it is")
        #expect(history.forward.isEmpty)
    }

    @Test func removeEntryAndUpdateEntries() {
        var history = self.history([a, b, c])
        let id = history.back[1].id
        history.removeEntry(id: id)
        #expect(paths(history.back) == ["/A"])
        history.updateEntries { entry in
            guard entry.location == a else { return nil }
            var copy = entry
            copy.location = Self.folder("/Moved")
            return copy
        }
        #expect(history.back.first?.location == Self.folder("/Moved"))
    }

    // MARK: NAV-G011

    @Test func rollbackLeavesBothStacksUntouched() {
        var history = self.history([d, a])
        history.goBack()
        history.goForward()
        let back = history.back, forward = history.forward, current = history.current
        history.beginProvisional()
        history.provisionalNavigate(to: b)
        history.provisionalNavigate(to: c)
        #expect(history.isProvisional)
        #expect(history.location == c)
        let origin = history.rollbackProvisional()
        #expect(origin?.location == a)
        #expect(history.back == back && history.forward == forward && history.current == current)
        #expect(!history.isProvisional)
    }

    @Test func commitAddsExactlyOneEntry() throws {
        var history = NavigationHistory(location: a)
        history.beginProvisional(leavingState: .selecting(ItemID(rawValue: "/A/dragged")))
        history.provisionalNavigate(to: b)
        history.provisionalNavigate(to: c)
        let committed = history.commitProvisional()
        let result = try #require(committed)
        #expect(result.addedEntry && result.changedLocation)
        #expect(result.location == c)
        #expect(paths(history.back) == ["/A"], "intermediate hops are dropped")
        #expect(history.back.first?.viewState.selection == [ItemID(rawValue: "/A/dragged")])
        #expect(history.forward.isEmpty)
        // Up from B/C goes to B.
        #expect(NavigationHistory.upTarget(from: history.location, in: LocationHierarchyTests.snapshot)?.location == b)
    }

    @Test func commitAtTheOriginAddsNothing() throws {
        var history = self.history([d, a])
        let back = history.back
        history.beginProvisional()
        history.provisionalNavigate(to: b)
        history.provisionalNavigate(to: a)
        let committed = history.commitProvisional()
        let result = try #require(committed)
        #expect(!result.addedEntry && !result.changedLocation)
        #expect(history.back == back)
        #expect(history.location == a)
    }

    @Test func springBackChainCommitsAsGoBackAndKeepsTheForwardStack() throws {
        var history = self.history([a, b, c, d])
        history.goBack()
        #expect(paths(history.forward) == ["/D"])
        history.beginProvisional()
        history.provisionalGoBack()
        history.provisionalGoBack()
        let committed = history.commitProvisional()
        let result = try #require(committed)
        #expect(!result.addedEntry)
        #expect(history.location == a)
        #expect(paths(history.forward) == ["/A/B", "/A/B/C", "/D"], "the forward stack is kept")
        history.beginProvisional()
        history.provisionalGoForward(2)
        let forwardCommit = history.commitProvisional()
        #expect(forwardCommit?.location == c)
        #expect(paths(history.forward) == ["/D"])
    }

    @Test func mixedChainCommitsAsOnePush() throws {
        var history = self.history([a, b])
        history.beginProvisional()
        history.provisionalGoBack()
        history.provisionalNavigate(to: d)
        let committed = history.commitProvisional()
        let result = try #require(committed)
        #expect(result.addedEntry)
        #expect(paths(history.back) == ["/A", "/A/B"])
        #expect(history.location == d)
        #expect(history.forward.isEmpty)
    }

    @Test func openSpringSessionsAreNotPersisted() throws {
        var history = self.history([a, b])
        history.beginProvisional()
        history.provisionalNavigate(to: c)
        let decoded = try JSONDecoder().decode(NavigationHistory.self, from: JSONEncoder().encode(history))
        #expect(decoded.location == b)
        #expect(!decoded.isProvisional)
        let first = history.commitProvisional()
        let second = history.commitProvisional()
        let rollback = history.rollbackProvisional()
        #expect(first != nil)
        #expect(second == nil)
        #expect(rollback == nil)
    }

    // MARK: NAV-074

    @Test func menusShowAtMost15EntriesPerDirection() {
        var history = NavigationHistory(location: Self.folder("/0"))
        for index in 1...40 { history.push(Self.folder("/\(index)")) }
        history.goBack(20)
        let describe: (NavigationHistory.Entry) -> (title: String, toolTip: String) = { ($0.location.folderPath ?? "", "tip") }
        let back = history.backMenuEntries(describe: describe)
        #expect(back.count == 15)
        #expect(back.first?.title == "/19" && back.first?.offset == -1)
        let forward = history.forwardMenuEntries(describe: describe)
        #expect(forward.count == 15)
        #expect(forward.first?.title == "/21" && forward.first?.offset == 1)
        let all = history.historyMenuEntries(describe: describe)
        #expect(all.count == 31)
        #expect(all.first?.title == "/35")
        #expect(all[15].isCurrent && all[15].title == "/20")
        #expect(all.last?.title == "/5")
    }

    @Test func defaultMenuTexts() {
        let context = BreadcrumbModel.Context(volumes: LocationHierarchyTests.snapshot)
        LocalizationOverride.withLanguage("en") {
            let folderText = NavigationHistory.defaultMenuText(for: .init(location: Self.folder("/Users/alex/Documents")), context: context)
            #expect(folderText.title == "Documents")
            #expect(folderText.toolTip == "/Users/alex/Documents")
            let search = NavigationHistory.Entry(location: .search(SearchRequest(query: "tax", scope: Self.folder("/Users/alex"))))
            let searchText = NavigationHistory.defaultMenuText(for: search, context: context)
            #expect(searchText.title == "tax – Search Results in alex")
            #expect(searchText.toolTip == "“tax” in /Users/alex")
            let trash = NavigationHistory.defaultMenuText(for: .init(location: .trash), context: context)
            #expect(trash.title == "Trash" && trash.toolTip == "Trash")
            #expect(NavigationHistory.defaultMenuText(for: .init(location: .home, cachedTitle: "Cached"), context: context).title == "Cached")
        }
        LocalizationOverride.withLanguage("de") {
            let search = NavigationHistory.Entry(location: .search(SearchRequest(query: "tax", scope: Self.folder("/Users/alex"))))
            #expect(NavigationHistory.defaultMenuText(for: search, context: context).toolTip == "„tax“ in /Users/alex")
        }
    }

    // MARK: NAV-083

    @Test func sessionRestoreTrimsTheHistory() {
        var history = NavigationHistory(location: Self.folder("/0"))
        for index in 1...60 { history.push(Self.folder("/\(index)")) }
        history.goBack(30)
        let trimmed = history.trimmed()
        #expect(trimmed.back.count == 20 && trimmed.forward.count == 20)
        #expect(trimmed.current == history.current)
        #expect(trimmed.back.last == history.back.last)
        #expect(trimmed.forward.first == history.forward.first)
        let only = history.currentOnly()
        #expect(only.back.isEmpty && only.forward.isEmpty && only.current == history.current)
    }

    @Test func codableRoundTrip() throws {
        var history = self.history([a, b, .search(SearchRequest(query: "q", scope: b)), .trash])
        history.goBack()
        history.updateCurrentViewState(.selecting(ItemID(rawValue: "/A/B/f")))
        let decoded = try JSONDecoder().decode(NavigationHistory.self, from: JSONEncoder().encode(history))
        #expect(decoded == history)
        #expect(decoded.current.search?.query == "q")
    }

    // MARK: Up (NAV-072)

    @Test func upSelectsTheChildTheUserCameFrom() {
        let snapshot = LocationHierarchyTests.snapshot
        let up = NavigationHistory.upTarget(from: Self.folder("/Users/alex/Documents"), in: snapshot)
        #expect(up?.location == Self.folder("/Users/alex"))
        #expect(up?.selecting == ItemID(url: URL(filePath: "/Users/alex/Documents")))
        let archiveUp = NavigationHistory.upTarget(from: .archive(archiveURL: URL(filePath: "/x/a.zip"), innerPath: "docs"), in: snapshot)
        #expect(archiveUp?.selecting == ItemID(rawValue: "archive:/x/a.zip#docs"))
        let rootUp = NavigationHistory.upTarget(from: .archive(archiveURL: URL(filePath: "/x/a.zip"), innerPath: ""), in: snapshot)
        #expect(rootUp?.location == Self.folder("/x"))
        #expect(rootUp?.selecting == ItemID(url: URL(filePath: "/x/a.zip")))
        let searchUp = NavigationHistory.upTarget(from: .search(SearchRequest(query: "a", scope: Self.folder("/x"))), in: snapshot)
        #expect(searchUp?.location == Self.folder("/x"))
        #expect(searchUp?.selecting == nil)
        #expect(NavigationHistory.upTarget(from: .home, in: snapshot) == nil)
        #expect(NavigationHistory.upTarget(from: .trash, in: snapshot) == nil)
        #expect(NavigationHistory.upTarget(from: .tag(TagRef(name: "Red")), in: snapshot)?.location == .allTags)
    }
}
