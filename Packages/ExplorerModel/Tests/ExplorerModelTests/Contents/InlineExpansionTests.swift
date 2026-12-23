import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// VIEWS-G230 … VIEWS-G235: inline expansion of folder rows in Details, per-level arrangement
/// and selection across levels.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct InlineExpansionTests {
    /// Documents: Alpha/ (a.txt 20 B, b.txt 10 B, Sub/deep.txt), Beta/, z.txt, Tool.app, Link.
    private func setup(settings: [String: SettingValue] = [:]) async throws -> (ModelFixture, TabModel) {
        let fixture = try await ModelFixture.make(settings: settings)
        let docs = fixture.home + "/Documents"
        fixture.fileSystem.addFolder(docs + "/Alpha")
        fixture.fileSystem.addFile(docs + "/Alpha/a.txt", size: 20)
        fixture.fileSystem.addFile(docs + "/Alpha/b.txt", size: 10)
        fixture.fileSystem.addFolder(docs + "/Alpha/Sub")
        fixture.fileSystem.addFile(docs + "/Alpha/Sub/deep.txt", size: 5)
        fixture.fileSystem.addFolder(docs + "/Beta")
        fixture.fileSystem.addFile(docs + "/z.txt", size: 1)
        fixture.fileSystem.addFile(docs + "/Tool.app", kind: .package)
        fixture.fileSystem.addFile(docs + "/Link", kind: .symlink, flags: [.linkTargetIsDirectory])
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, try #require(window.activeTab))
    }

    private func names(_ rows: [InlineRow]) -> [String] {
        rows.map { row in
            switch row.kind {
            case .item(let item): String(repeating: "  ", count: row.depth) + item.name + (row.isDimmed ? " (dimmed)" : "")
            case .loading: String(repeating: "  ", count: row.depth) + "<loading>"
            case .message(let text): String(repeating: "  ", count: row.depth) + "<" + text + ">"
            }
        }
    }

    private func expandAndWait(_ expansion: InlineExpansion, _ ids: [ItemID], until condition: @escaping @MainActor () -> Bool) async throws {
        expansion.expand(ids)
        try await eventuallyOnMain("children load") { condition() }
    }

    @Test func expandingAFolderShowsItsChildrenSortedBelowIt() async throws {
        let (fixture, tab) = try await setup()
        let expansion = tab.inlineExpansion
        #expect(expansion.isAvailable)
        let alpha = fixture.id("Documents/Alpha")
        let before = expansion.revision
        try await expandAndWait(expansion, [alpha]) { expansion.children(of: alpha).count == 3 }
        #expect(tab.expandedFolders == [alpha])
        #expect(expansion.isExpanded(alpha))
        #expect(expansion.revision > before)
        #expect(names(expansion.rows) == ["Alpha", "  Sub", "  a.txt", "  b.txt", "Beta", "Link", "Tool.app", "z.txt"])
        #expect(expansion.depth(of: fixture.id("Documents/Alpha/a.txt")) == 1)
        #expect(expansion.parent(of: fixture.id("Documents/Alpha/a.txt")) == alpha)
        #expect(expansion.rows.first?.isExpanded == true && expansion.rows.first?.isExpandable == true)
        // The tab's sort applies at every level (folders stay on top).
        tab.contents.settings.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: false)]
        #expect(names(expansion.children(of: alpha)) == ["  Sub", "  a.txt", "  b.txt"])
        tab.contents.settings.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: true)]
        #expect(names(expansion.children(of: alpha)) == ["  Sub", "  b.txt", "  a.txt"])
        #expect(expansion.destinationFolder(forRow: alpha)?.modelPath == fixture.home + "/Documents/Alpha")
        #expect(expansion.destinationFolder(forRow: fixture.id("Documents/z.txt"))?.modelPath == fixture.home + "/Documents")
    }

    @Test func onlyRealFoldersExpand() async throws {
        let (fixture, tab) = try await setup()
        let expansion = tab.inlineExpansion
        let rows = expansion.rows
        let byName = Dictionary(uniqueKeysWithValues: rows.compactMap { row in row.item.map { ($0.name, row) } })
        #expect(byName["Alpha"]?.isExpandable == true)
        #expect(byName["Tool.app"]?.isExpandable == false, "packages never expand")
        #expect(byName["Link"]?.isExpandable == false, "symbolic links never expand")
        #expect(byName["z.txt"]?.isExpandable == false)
        expansion.expand([fixture.id("Documents/Tool.app"), fixture.id("Documents/z.txt")])
        #expect(tab.expandedFolders.isEmpty)
    }

    @Test func flatLocationsAndTheSettingTurnExpansionOff() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("a", commit: true)
        #expect(!tab.inlineExpansion.isAvailable, "search results stay flat")
        await tab.search.close()
        #expect(tab.inlineExpansion.isAvailable)
        try await fixture.set(false, for: AppSettings.Keys.viewDetailsDisclosureTriangles)
        #expect(!tab.inlineExpansion.isAvailable)
        #expect(!tab.inlineExpansion.isExpandable(FileItem.folder(fixture.home + "/Documents/Alpha")))
    }

    @Test func collapsingHidesTheRowsAndPrunesTheirSelection() async throws {
        let (fixture, tab) = try await setup()
        let expansion = tab.inlineExpansion
        let alpha = fixture.id("Documents/Alpha")
        let child = fixture.id("Documents/Alpha/b.txt")
        try await expandAndWait(expansion, [alpha]) { expansion.children(of: alpha).count == 3 }
        tab.selection.select(child)
        #expect(tab.selection.selectedIDs == [child], "a child row can be selected")
        #expect(tab.selection.focusedItem?.name == "b.txt")
        expansion.collapse([alpha])
        #expect(!expansion.isExpanded(alpha))
        #expect(names(expansion.rows).first == "Alpha")
        #expect(!names(expansion.rows).contains("  b.txt"))
        #expect(tab.selection.selectedIDs.isEmpty, "rows that disappear leave the selection")
    }

    @Test func recursiveExpansionOpensEveryLevelAndCollapsesThemAgain() async throws {
        let (fixture, tab) = try await setup()
        let expansion = tab.inlineExpansion
        let alpha = fixture.id("Documents/Alpha")
        let sub = fixture.id("Documents/Alpha/Sub")
        let result = try #require(await expansion.expandRecursively([alpha]))
        #expect(!result.reachedLimit && !result.wasCancelled)
        try await eventuallyOnMain("every level shows") { names(expansion.rows).contains("    deep.txt") }
        #expect(Set(tab.expandedFolders) == [alpha, sub])
        expansion.collapseRecursively([alpha])
        #expect(tab.expandedFolders.isEmpty, "⌥← forgets the descendants' expansion")
        let limited = try #require(await expansion.expandRecursively([alpha], rowLimit: 2))
        #expect(limited.reachedLimit)
        #expect(expansion.limitMessage != nil)
        #expect(await expansion.expandRecursively([fixture.id("Documents/z.txt")]) == nil)
    }

    @Test func selectionSpansLevelsInDisplayOrder() async throws {
        let (fixture, tab) = try await setup()
        let expansion = tab.inlineExpansion
        let alpha = fixture.id("Documents/Alpha")
        try await expandAndWait(expansion, [alpha]) { expansion.children(of: alpha).count == 3 }
        let selection = tab.selection
        selection.select(fixture.id("Documents/Alpha/a.txt"))
        selection.extend(to: fixture.id("Documents/Beta"))
        #expect(selection.selectedItems.map(\.name) == ["a.txt", "b.txt", "Beta"], "⇧-ranges follow the display order across levels")
        selection.selectAll()
        #expect(selection.count == 8, "Select All covers every visible row at every level (5 + 3)")
        #expect(selection.selectedItems.first?.name == "Alpha")
        let normalized = selection.normalizedItems.map(\.name)
        #expect(!normalized.contains("a.txt") && normalized.contains("Alpha"), "children of a selected folder are dropped before operations")
        #expect(selection.summary.count == selection.count)
        selection.select(alpha)
        let found = selection.typeAhead("b")
        #expect(found == fixture.id("Documents/Alpha/b.txt"), "type-ahead searches the visible rows across levels")
    }

    @Test func unreadableFoldersExpandToAnErrorRow() async throws {
        let (fixture, tab) = try await setup()
        let locked = fixture.home + "/Documents/Locked"
        fixture.fileSystem.addFolder(locked)
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: URL(filePath: locked)), for: locked)
        tab.refresh()
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("the folder is listed") { tab.contents.snapshot.contains(fixture.id("Documents/Locked")) }
        let expansion = tab.inlineExpansion
        let id = fixture.id("Documents/Locked")
        try await expandAndWait(expansion, [id]) { !expansion.children(of: id).isEmpty }
        let rows = expansion.children(of: id)
        #expect(rows.count == 1)
        guard case .message(let text) = rows.first?.kind else {
            Issue.record("expected the error row")
            return
        }
        #expect(text == DirectoryTree.accessDeniedText)
    }

    @Test func aRestoredExpansionLeavesACloudOnlyFolderInTheCloud() async throws {
        let fixture = try await ModelFixture.make()
        let path = fixture.home + "/Documents/Cloud"
        fixture.fileSystem.addCloudOnlyFolder(path)
        fixture.fileSystem.addFile(path + "/a.txt")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let expansion = tab.inlineExpansion
        let cloud = fixture.id("Documents/Cloud")
        tab.expandedFolders = [cloud]
        let message = ExplorerError(.notDownloaded).message
        try await eventuallyOnMain("the row says where the folder is") { names(expansion.children(of: cloud)) == ["  <\(message)>"] }
        #expect(fixture.fileSystem.isCloudOnly(path))
        // Collapsing and expanding it by hand loads the listing.
        expansion.collapse([cloud])
        try await expandAndWait(expansion, [cloud]) { names(expansion.children(of: cloud)) == ["  a.txt"] }
        #expect(fixture.fileSystem.loadedCloudFolderPaths == [path])
    }

    @Test func filtersKeepParentsWithMatchingChildrenDimmed() async throws {
        let (fixture, tab) = try await setup()
        let expansion = tab.inlineExpansion
        let alpha = fixture.id("Documents/Alpha")
        try await expandAndWait(expansion, [alpha]) { expansion.children(of: alpha).count == 3 }
        tab.contents.settings.kindFilter = [.document]
        try await eventuallyOnMain("the filter applies") { !tab.contents.snapshot.contains(alpha) }
        let shown = names(expansion.rows)
        #expect(shown.contains("Alpha (dimmed)"), "an expanded folder with matching children stays, dimmed")
        #expect(shown.contains("  a.txt") && shown.contains("  b.txt"))
        #expect(!shown.contains("Beta"), "folders without matching children are filtered")
        #expect(shown.contains("z.txt"))
    }

    @Test func theExpansionIsRememberedPerFolder() async throws {
        // VIEWS-G237: new tabs on the folder reopen it expanded; the setting turns it off.
        let (fixture, tab) = try await setup()
        try await eventuallyOnMain("the view resolves") { tab.resolvedView.resolution != nil }
        if tab.viewSettings.layout != .details { tab.updateView { $0.layout = .details } }
        let alpha = fixture.id("Documents/Alpha")
        let sub = fixture.id("Documents/Alpha/Sub")
        tab.expandedFolders = [alpha, sub]
        fixture.scheduler.advance(by: TabModel.expansionRecordingDelay)
        let window = try #require(tab.window)
        let second = window.openTab(at: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(second)
        try await eventuallyOnMain("the remembered expansion returns") { second.expandedFolders == [alpha, sub] }
        #expect(ViewSettingsService.expandedEntries([alpha, sub, fixture.id("Downloads/x")], in: fixture.url("Documents")).map(\.relativePath)
            == ["Alpha", "Alpha/Sub"], "stored relative to the folder, other folders left out")
        #expect(ViewSettingsService.expandedIDs([.init(relativePath: "Alpha"), .init(relativePath: "Alpha/Sub")], in: fixture.url("Documents"),
                                                levelOneOnly: true) == [alpha], "network volumes restore level 1 only")
        try await fixture.set(false, for: AppSettings.Keys.viewDetailsRememberExpandedFolders)
        let third = window.openTab(at: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(third)
        try await eventuallyOnMain("the view resolves") { third.resolvedView.resolution != nil }
        await fixture.settle()
        #expect(third.expandedFolders.isEmpty, "not restored while the setting is off")
    }

    @Test func backRestoresTheEntrysOwnExpansion() async throws {
        let (fixture, tab) = try await setup()
        let alpha = fixture.id("Documents/Alpha")
        tab.expandedFolders = [alpha]
        _ = await tab.navigate(to: fixture.location("Downloads"), origin: .user)
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.expandedFolders.isEmpty)
        _ = await tab.goBack()
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("Back restores the expansion") { tab.expandedFolders == [alpha] }
    }

    /// SRCH-020, GATE-R1: while no folder row is expanded the rows are the contents' own, so a
    /// contents change leaves ``InlineExpansion/revision`` alone (the views rebuild their rows
    /// once, from the contents change) and the rows still follow the contents; with an expanded
    /// folder every contents change is reported, and so is the change that collapses the last one.
    @Test func contentsChangesAreReportedOnlyWhileFolderRowsAreExpanded() async throws {
        let (fixture, tab) = try await setup()
        let expansion = tab.inlineExpansion
        let docs = fixture.home + "/Documents"
        // Changes are sent only once the folder is watched (earlier ones would be lost).
        try await eventuallyOnMain(timeout: .seconds(30), "the folder is watched") { fixture.fakes.watcher.contentSubscriptionCount(for: docs) >= 1 }
        await fixture.settle()
        let flat = expansion.revision
        #expect(!expansion.hasExpandedRows)

        // A new file and a re-sort without expanded rows: no report, the rows follow.
        fixture.fileSystem.addFile(docs + "/new.txt", size: 3)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [fixture.url("Documents/new.txt")]), in: docs)
        try await eventuallyOnMain(timeout: .seconds(30), "the new file is listed") { tab.contents.snapshot.contains(fixture.id("Documents/new.txt")) }
        let generation = tab.contents.snapshot.generation
        tab.contents.settings.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: false)]
        try await eventuallyOnMain(timeout: .seconds(30), "the new order applies") { !tab.contents.isArranging && tab.contents.snapshot.generation != generation }
        #expect(expansion.revision == flat, "contents changes without expanded rows are not reported again")
        #expect(names(expansion.rows) == tab.contents.snapshot.items.map(\.name), "the rows are the contents' rows in their order")
        #expect(expansion.isSelectable(fixture.id("Documents/new.txt")))

        // With an expanded folder, contents changes re-arrange every level and are reported.
        let alpha = fixture.id("Documents/Alpha")
        try await expandAndWait(expansion, [alpha]) { expansion.children(of: alpha).count == 3 }
        let expanded = expansion.revision
        #expect(expanded > flat)
        fixture.fileSystem.addFile(docs + "/newer.txt", size: 2)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [fixture.url("Documents/newer.txt")]), in: docs)
        try await eventuallyOnMain(timeout: .seconds(30), "the change is reported") { expansion.revision > expanded && names(expansion.rows).contains("newer.txt") }
        #expect(names(expansion.rows).contains("  a.txt"))

        // Collapsing the last expanded folder is reported; later changes are not.
        expansion.collapse([alpha])
        let collapsed = expansion.revision
        #expect(collapsed > expanded && !names(expansion.rows).contains("  a.txt"))
        fixture.fileSystem.remove(docs + "/newer.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [fixture.url("Documents/newer.txt")]), in: docs)
        try await eventuallyOnMain(timeout: .seconds(30), "the file is gone") { !tab.contents.snapshot.contains(fixture.id("Documents/newer.txt")) }
        await fixture.settle()
        #expect(expansion.revision == collapsed)
        #expect(!names(expansion.rows).contains("newer.txt"))
    }

    /// GATE-R1: Details always has an inline expansion; while no folder row is expanded the
    /// selection does not build its rows. Ranges, Select All, type-ahead and the selected items
    /// follow the contents (collapsed groups left out) exactly as without a source, and pruning
    /// after a removal applies the next-item rule.
    @Test func withoutExpandedRowsTheSelectionFollowsTheContents() async throws {
        let (fixture, tab) = try await setup()
        let expansion = tab.inlineExpansion
        let selection = tab.selection
        #expect(!expansion.hasExpandedRows)
        let order = tab.contents.snapshot.items.map(\.id)
        selection.select(order[1])
        selection.extend(to: order[3])
        #expect(selection.selectedItems.map(\.id) == Array(order[1...3]), "a ⇧-range in display order")
        selection.selectAll()
        #expect(selection.count == order.count)
        #expect(selection.selectedItems.map(\.id) == order)
        selection.select(order[0])
        #expect(selection.typeAhead("z") == fixture.id("Documents/z.txt"))
        // The selected file goes to the Trash: the next item takes the selection.
        let z = fixture.id("Documents/z.txt")
        let zIndex = try #require(order.firstIndex(of: z))
        let docs = fixture.home + "/Documents"
        try await eventuallyOnMain(timeout: .seconds(30), "the folder is watched") { fixture.fakes.watcher.contentSubscriptionCount(for: docs) >= 1 }
        fixture.fileSystem.remove(docs + "/z.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [fixture.url("Documents/z.txt")]), in: docs)
        try await eventuallyOnMain(timeout: .seconds(30), "the file leaves the contents") { !tab.contents.snapshot.contains(z) }
        let expected = zIndex + 1 < order.count ? order[zIndex + 1] : order[zIndex - 1]
        #expect(selection.selectedIDs == [expected])
        // Grouped with a collapsed group: Select All includes its items, a range skips them.
        tab.contents.settings.groupBy = .type
        try await eventuallyOnMain(timeout: .seconds(30), "the groups apply") { !tab.contents.isArranging && !tab.contents.snapshot.groups.isEmpty }
        let groups = tab.contents.snapshot.groups
        try #require(groups.count >= 2)
        tab.contents.collapsedGroups = [groups[0].id]
        let displayed = tab.contents.displayedRows.map { tab.contents.snapshot.id(atRow: $0) }
        selection.select(try #require(displayed.first))
        selection.extend(to: try #require(displayed.last))
        #expect(Set(selection.selectedIDs) == Set(displayed), "a range covers the displayed rows only")
        selection.selectAll()
        #expect(selection.count == tab.contents.snapshot.count, "Select All includes collapsed groups")
    }

    @Test func aRestoredExpansionOpensGrandchildrenOnceTheirFolderLoads() async throws {
        let (fixture, tab) = try await setup()
        let alpha = fixture.id("Documents/Alpha")
        let sub = fixture.id("Documents/Alpha/Sub")
        tab.expandedFolders = [alpha, sub]
        let expansion = tab.inlineExpansion
        try await eventuallyOnMain("both levels show") { names(expansion.rows).contains("    deep.txt") }
        _ = await tab.navigate(to: fixture.location("Downloads"), origin: .user)
        try await fixture.waitUntilLoaded(tab)
        #expect(!names(expansion.rows).contains("Alpha"))
    }
}
