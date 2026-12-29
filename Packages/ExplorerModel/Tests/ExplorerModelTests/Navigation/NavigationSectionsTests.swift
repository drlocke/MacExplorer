import ExplorerCore
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// PANE-169: the order of the navigation pane's sections and whether they are folded.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct NavigationSectionsTests {
    typealias Keys = AppSettings.Keys

    private nonisolated static let headings: [String: SettingValue] = [Keys.navigationPaneSectionStyle.name: .string("headings")]

    private func makeFixture(settings: [String: SettingValue] = [:]) async throws -> ModelFixture {
        try await ModelFixture.make(settings: settings) { _, root in
            for name in NavigationTreeModelTests.standardFolders {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + name, withIntermediateDirectories: true)
            }
        }
    }

    private func openTree(_ fixture: ModelFixture) async throws -> (WindowModel, NavigationTreeModel) {
        let window = try await fixture.openWindow(at: "Documents")
        window.navigationTree.activate()
        await window.navigationTree.waitUntilReady()
        return (window, window.navigationTree)
    }

    private func sections(_ tree: NavigationTreeModel) -> [NavigationSection] { tree.sectionSpans.map(\.section) }

    private func isExpanded(_ tree: NavigationTreeModel, _ section: NavigationSection) -> Bool { tree.isExpanded(NavigationTreeModel.nodeID(of: section)) }

    private func stored(_ fixture: ModelFixture) -> [String] { fixture.app.stores.settings.settings[Keys.navigationPaneSectionOrder] }

    /// What the spans promise: they name exactly the rows of their sections, in order.
    private func checkSpans(_ tree: NavigationTreeModel, sourceLocation: SourceLocation = #_sourceLocation) {
        for span in tree.sectionSpans {
            let rows = tree.rootNodes[span.rows]
            #expect(!rows.isEmpty && !rows.contains { $0.kind == .separator }, "\(span)", sourceLocation: sourceLocation)
            #expect(span.hasHeading == (rows.first?.kind == .heading(span.section)), "\(span)", sourceLocation: sourceLocation)
            #expect(span.hasSeparator == (span.rows.lowerBound > 0 && tree.rootNodes[span.rows.lowerBound - 1].kind == .separator), "\(span)", sourceLocation: sourceLocation)
        }
        #expect(tree.sectionSpans.last.map(\.rows.upperBound) == tree.rootNodes.count, sourceLocation: sourceLocation)
    }

    // MARK: Order

    @Test(arguments: [
        [:], NavigationSectionsTests.headings, [Keys.navigationPaneShowAllFolders.name: .bool(true)], [Keys.navigationPaneLayout.name: .string("windows10")],
    ] as [[String: SettingValue]])
    func workspacesAndServersStandAtTheBottomInEveryStyle(settings: [String: SettingValue]) async throws {
        let (_, tree) = try await openTree(try await makeFixture(settings: settings))
        #expect(sections(tree).suffix(2) == [.workspaces, .servers])
        #expect(tree.rootNodes.suffix(2).map(\.kind) == [.heading(.workspaces), .heading(.servers)])
        #expect(!isExpanded(tree, .workspaces) && !isExpanded(tree, .servers))
        checkSpans(tree)
    }

    @Test func aMovedSectionTakesItsRowsAlongAndIsSavedForEveryWindow() async throws {
        let fixture = try await makeFixture()
        let (_, tree) = try await openTree(fixture)
        let (_, other) = try await openTree(fixture)
        #expect(sections(tree) == [.quickAccess, .locations, .tags, .workspaces, .servers])
        #expect(!tree.canMoveSection(.servers, by: 1), "the last one")
        #expect(!tree.canMoveSection(.quickAccess, by: 1), "without a heading there is nothing to take hold of")
        let position = try #require(tree.moveSection(.servers, by: -1))
        #expect(position.index == 3 && position.count == 5)
        #expect(sections(tree) == [.quickAccess, .locations, .tags, .servers, .workspaces], "at once")
        #expect(tree.moveSection(.servers, toGap: 0))
        #expect(tree.rootNodes.prefix(3).map(\.kind) == [.home, .gallery, .heading(.servers)])
        #expect(!tree.canMoveSection(.servers, by: -1) && !tree.moveSection(.servers, toGap: 1), "its own place")
        checkSpans(tree)
        try await eventuallyOnMain("the other window follows") { sections(other) == [.servers, .quickAccess, .locations, .tags, .workspaces] }
        #expect(stored(fixture) == ["cloud", "servers", "quickAccess", "locations", "tags", "workspaces"])
        let (_, new) = try await openTree(fixture)
        #expect(sections(new) == sections(tree))
        fixture.app.stores.settings.reset(Keys.navigationPaneSectionOrder)
        try await eventuallyOnMain("the default order returns") { sections(tree) == [.quickAccess, .locations, .tags, .workspaces, .servers] }
    }

    @Test func aMovePassesTheHiddenAndEmptySections() async throws {
        var settings = Self.headings
        settings[Keys.navigationPaneShowTags.name] = .bool(false)
        let fixture = try await makeFixture(settings: settings)
        let (_, tree) = try await openTree(fixture)
        #expect(sections(tree) == [.quickAccess, .locations, .workspaces, .servers], "no cloud, tags are off")
        #expect(tree.moveSection(.workspaces, by: -1) != nil)
        #expect(sections(tree) == [.quickAccess, .workspaces, .locations, .servers], "one step is always visible")
        try await fixture.set(true, for: Keys.navigationPaneShowTags)
        try await fixture.advance(until: "the tags return to their place") { sections(tree) == [.quickAccess, .workspaces, .locations, .tags, .servers] }
        #expect(tree.moveSection(.quickAccess, by: 1) != nil, "with headings every section moves")
        #expect(stored(fixture) == ["cloud", "workspaces", "quickAccess", "locations", "tags", "servers"])
    }

    @Test func theTrashFollowsTheLowerOneOfPlacesAndTags() async throws {
        let fixture = try await makeFixture(settings: [Keys.navigationPaneSectionOrder.name: ["tags", "servers", "locations"].settingValue])
        let (_, tree) = try await openTree(fixture)
        #expect(tree.rootNodes.filter { $0.kind != .pin && $0.kind != .separator }.map(\.kind) == [
            .home, .gallery, .tags, .heading(.workspaces), .heading(.servers), .thisMac, .network, .trash,
        ])
        checkSpans(tree)
    }

    /// Pins are dropped between the root rows: the area follows the section.
    @Test func thePinsAreaFollowsTheOrder() async throws {
        let orders: [[String]] = [
            [], ["workspaces", "servers", "quickAccess"], ["locations", "tags", "workspaces", "servers", "quickAccess"], ["locations", "quickAccess", "servers", "tags"],
        ]
        for order in orders {
            for style in ["separators", "headings"] {
                let fixture = try await makeFixture(settings: [Keys.navigationPaneSectionOrder.name: order.settingValue, Keys.navigationPaneSectionStyle.name: .string(style)])
                let (_, tree) = try await openTree(fixture)
                checkSpans(tree)
                if style == "headings" {
                    #expect(tree.pinInsertionIndex(parentID: NavigationTreeModel.nodeID(of: .quickAccess), childIndex: 7) == 7)
                    #expect(tree.pinInsertionIndex(parentID: nil, childIndex: 3) == nil, "\(order)")
                } else {
                    let first = try #require(tree.rootNodes.firstIndex { $0.kind == .pin })
                    #expect(tree.pinInsertionIndex(parentID: nil, childIndex: first) == 0, "\(order)")
                    #expect(tree.pinInsertionIndex(parentID: nil, childIndex: first + 7) == 7, "\(order)")
                    #expect(tree.pinInsertionIndex(parentID: nil, childIndex: first - 1) == nil && tree.pinInsertionIndex(parentID: nil, childIndex: first + 8) == nil)
                }
            }
        }
    }

    @Test func theFirstPinGoesWhereItsSectionStands() async throws {
        let fixture = try await makeFixture(settings: [Keys.navigationPaneSectionOrder.name: ["locations", "quickAccess", "tags"].settingValue])
        for pin in fixture.app.stores.quickAccess.pins { fixture.app.stores.quickAccess.unpin(id: pin.id) }
        let (_, tree) = try await openTree(fixture)
        try await eventuallyOnMain("no pins") { !tree.rootNodes.contains { $0.kind == .pin } }
        let tags = try #require(tree.rootNodes.firstIndex { $0.kind == .tags })
        #expect(tree.pinInsertionIndex(parentID: nil, childIndex: tags) == 0)
        try await fixture.set(false, for: Keys.navigationPaneShowQuickAccess)
        try await fixture.advance(until: "no place for a pin that would not show") { tree.pinInsertionIndex(parentID: nil, childIndex: tags) == nil }
    }

    // MARK: Folding

    @Test func theFoldingIsSavedAndAppliesInEveryWindow() async throws {
        let fixture = try await makeFixture(settings: Self.headings)
        let (window, tree) = try await openTree(fixture)
        let (_, other) = try await openTree(fixture)
        #expect(NavigationSection.allCases.filter { $0 != .cloud && isExpanded(tree, $0) } == [.quickAccess, .locations, .tags])
        tree.expand(NavigationTreeModel.serversHeadingID)
        tree.collapse(NavigationTreeModel.nodeID(of: .tags))
        try await eventuallyOnMain("the other window follows") { isExpanded(other, .servers) && !isExpanded(other, .tags) }
        let saved = fixture.app.stores.settings.settings.ui.navigationPaneExpandedSections
        #expect(saved["servers"] == true && saved["tags"] == false && saved["workspaces"] == false && saved["quickAccess"] == true)
        #expect(window.activeTab?.navigationPaneExpansion.contains { $0.hasPrefix("heading:") } == false, "the settings keep it, not the tab")
        let (_, new) = try await openTree(fixture)
        #expect(isExpanded(new, .servers) && !isExpanded(new, .tags))
        tree.refresh()
        #expect(isExpanded(tree, .servers) && !isExpanded(tree, .tags))
    }

    /// A tab saved by an earlier version names headings and groups; the settings win.
    @Test func switchingTabsLeavesTheSectionsAlone() async throws {
        let fixture = try await makeFixture()
        let group = ServerGroup(name: "Office", isCollapsed: true)
        let nas = ServerEntry(name: "NAS", address: "nas.local", system: .nas, groupID: group.id, ways: [])
        fixture.app.stores.servers.update { list in
            list.groups = [group]
            list.servers = [nas]
        }
        try await eventuallyOnMain("listed") { !fixture.app.servers.list.isEmpty }
        let (window, tree) = try await openTree(fixture)
        let first = try #require(window.activeTab)
        let groupID = try #require(tree.nodeID(of: .group(group.id)))
        // The second tab is there first: a new tab takes over the expansion of the open one.
        let second = window.openTab(at: fixture.location("Downloads"), activate: true)
        try await fixture.waitUntilLoaded(second)
        first.navigationPaneExpansion = [NavigationTreeModel.serversHeadingID, NavigationTreeModel.workspacesHeadingID, groupID, NavigationTreeModel.RootID.thisMac]
        window.select(first)
        try await eventuallyOnMain("the first tab's expansion returns") { tree.isExpanded(NavigationTreeModel.RootID.thisMac) }
        #expect(!isExpanded(tree, .servers) && !isExpanded(tree, .workspaces))
        #expect(!tree.isExpanded(groupID) && fixture.app.servers.list.group(group.id)?.isCollapsed == true)
        tree.expand(NavigationTreeModel.serversHeadingID)
        window.select(second)
        try await eventuallyOnMain("the second tab is adopted") { !tree.isExpanded(NavigationTreeModel.RootID.thisMac) }
        #expect(isExpanded(tree, .servers))
    }

    @Test func dragsAndRevealsUnfoldASectionOnlyForNow() async throws {
        let fixture = try await makeFixture()
        let group = ServerGroup(name: "Office")
        fixture.app.stores.servers.update { $0.groups = [group] }
        try await eventuallyOnMain("listed") { !fixture.app.servers.list.isEmpty }
        let (_, tree) = try await openTree(fixture)
        tree.expandForDrag(NavigationTreeModel.serversHeadingID)
        #expect(isExpanded(tree, .servers))
        #expect(!fixture.app.isNavigationSectionExpanded(.servers))
        tree.endDrag()
        #expect(!isExpanded(tree, .servers))
        #expect(await tree.reveal(.servers(group: group.id)) == tree.nodeID(of: .group(group.id)))
        #expect(isExpanded(tree, .servers), "the revealed row can be seen")
        #expect(!fixture.app.isNavigationSectionExpanded(.servers))
        tree.workspacesChanged()
        #expect(isExpanded(tree, .servers), "a live update keeps it")
        let (_, new) = try await openTree(fixture)
        #expect(!isExpanded(new, .servers))
        tree.collapse(NavigationTreeModel.serversHeadingID)
        tree.workspacesChanged()
        #expect(!isExpanded(tree, .servers))
    }

    /// With headings the places are rows of a section: a reveal finds them there and unfolds it.
    @Test func aRevealUnfoldsTheSectionOfTheRow() async throws {
        let fixture = try await makeFixture(settings: Self.headings)
        let (_, tree) = try await openTree(fixture)
        for section in [NavigationSection.locations, .quickAccess] { tree.collapse(NavigationTreeModel.nodeID(of: section)) }
        #expect(await tree.reveal(.trash) == NavigationTreeModel.RootID.trash)
        #expect(isExpanded(tree, .locations) && !fixture.app.isNavigationSectionExpanded(.locations))
        let pin = try #require(await tree.reveal(fixture.location("Downloads")))
        #expect(tree.node(pin)?.kind == .pin && isExpanded(tree, .quickAccess), "no other row shows the folder")
    }

    @Test func aNewServerGroupOrWorkspaceUnfoldsItsSection() async throws {
        let fixture = try await makeFixture()
        let (window, tree) = try await openTree(fixture)
        let group = ServerGroup(name: "Office", isCollapsed: true)
        fixture.app.servers.update(.addGroup) { $0.groups.append(group) }
        tree.serversChanged()
        #expect(isExpanded(tree, .servers) && fixture.app.isNavigationSectionExpanded(.servers))
        tree.collapse(NavigationTreeModel.serversHeadingID)
        fixture.app.servers.rename(.group(group.id), to: "Work")
        tree.serversChanged()
        #expect(!isExpanded(tree, .servers), "only something new unfolds it")
        let pc = ServerEntry(name: "PC", address: "pc", system: .windows, groupID: group.id, ways: [])
        fixture.app.servers.update(.addServer) { $0.save(pc) }
        tree.serversChanged()
        #expect(isExpanded(tree, .servers))
        #expect(tree.isExpanded(try #require(tree.nodeID(of: .group(group.id)))), "the group of the new server unfolds too")
        #expect(!isExpanded(tree, .workspaces))
        window.saveWorkspace()
        tree.workspacesChanged()
        #expect(isExpanded(tree, .workspaces))
    }

    /// ⌥-click on a triangle expands everything below; a heading has no folder behind it.
    @Test func expandingEverythingBelowAHeadingUnfoldsIt() async throws {
        let (_, tree) = try await openTree(try await makeFixture())
        #expect(await tree.expandRecursively(NavigationTreeModel.serversHeadingID) == nil)
        #expect(isExpanded(tree, .servers))
    }
}
