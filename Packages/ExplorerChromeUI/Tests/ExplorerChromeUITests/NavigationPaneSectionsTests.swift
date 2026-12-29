import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// PANE-169: the order of the navigation pane's sections by drag and drop, menu and VoiceOver, and
/// their folding.
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneSectionsTests {
    private static let headings: [String: SettingValue] = [AppSettings.Keys.navigationPaneSectionStyle.name: .string("headings")]

    private func heading(_ pane: NavigationPaneViewController, _ section: NavigationSection) throws -> (row: Int, view: NavigationHeadingView) {
        let row = try pane.visibleRow(of: try pane.visibleNode(kind: .heading(section)))
        return (row, try #require(pane.outlineView.view(atColumn: 0, row: row, makeIfNecessary: true) as? NavigationHeadingView))
    }

    /// A drag of a section's heading, with what the pane itself puts on the pasteboard.
    private func drag(_ section: NavigationSection, in pane: NavigationPaneViewController, pasteboard: TestPasteboard) throws -> FakeDraggingInfo {
        let row = try #require(pane.rowObject(NavigationTreeModel.nodeID(of: section)))
        let writer = try #require(pane.outlineView(pane.outlineView, pasteboardWriterForItem: row))
        pasteboard.pasteboard.clearContents()
        #expect(pasteboard.pasteboard.writeObjects([writer]))
        return FakeDraggingInfo(pasteboard: pasteboard.pasteboard)
    }

    /// Points at a part of a row: 0 is its top edge, 1 its bottom edge.
    private func point(_ info: FakeDraggingInfo, at row: Int, part: CGFloat, in pane: NavigationPaneViewController) {
        let rect = pane.outlineView.rect(ofRow: row)
        info.draggingLocation = pane.outlineView.convert(NSPoint(x: rect.midX, y: rect.minY + rect.height * part), to: nil)
    }

    private func sections(_ pane: NavigationPaneViewController) -> [NavigationSection] { pane.tree.sectionSpans.map(\.section) }

    /// The outline shows exactly the model's rows, expanded alike.
    private func showsModel(_ pane: NavigationPaneViewController) -> Bool {
        func rows(_ nodes: [NavigationNode]) -> [String] {
            nodes.flatMap { [$0.id] + (pane.tree.isExpanded($0.id) ? rows(pane.tree.children(of: $0.id)) : []) }
        }
        return pane.visibleNodeIDs == rows(pane.tree.rootNodes)
    }

    // MARK: Drag and drop

    @Test func aDraggedHeadingLandsBetweenTheSections() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane()
        let outline = pane.outlineView, pasteboard = TestPasteboard()
        let info = try drag(.servers, in: pane, pasteboard: pasteboard)
        let pins = pane.pinNodes
        // The upper half of the pins: above them, wherever AppKit proposes the drop.
        let firstPin = try pane.visibleRow(of: try #require(pins.first))
        point(info, at: firstPin + 1, part: 0.5, in: pane)
        for (item, index) in [(pane.rowObject(pins[1].id), NSOutlineViewDropOnItemIndex), (nil, 4)] as [(NavigationRow?, Int)] {
            #expect(pane.dropPlan(for: info, item: item, childIndex: index) == .moveSection(.servers, gap: 0))
        }
        #expect(pane.outlineView(outline, validateDrop: info, proposedItem: pane.rowObject(pins[1].id), proposedChildIndex: NSOutlineViewDropOnItemIndex) == .move)
        // The lower half: below them, above the separator.
        point(info, at: firstPin + pins.count - 1, part: 0.9, in: pane)
        #expect(pane.dropPlan(for: info, item: nil, childIndex: 3) == .moveSection(.servers, gap: 1))
        // Its own place and the gap below it take nothing.
        let own = try heading(pane, .servers).row
        for part in [0.1, 0.9] {
            point(info, at: own, part: part, in: pane)
            #expect(pane.outlineView(outline, validateDrop: info, proposedItem: pane.rowObject(NavigationTreeModel.serversHeadingID),
                                     proposedChildIndex: NSOutlineViewDropOnItemIndex) == [])
        }
        #expect(pane.springOptions(forRow: try pane.visibleRow(of: pins[0]), info: info) == [], "no row springs open under it")
        point(info, at: firstPin, part: 0.1, in: pane)
        #expect(pane.outlineView(outline, acceptDrop: info, item: nil, childIndex: 0))
        #expect(sections(pane) == [.servers, .quickAccess, .locations, .tags, .workspaces])
        #expect(showsModel(pane))
        #expect(fixture.app.stores.settings.settings.navigation.paneSectionOrder == ["cloud", "servers", "quickAccess", "locations", "tags", "workspaces"])
        #expect(pane.pinNodes.map(\.id) == pins.map(\.id), "no pin moved")
        #expect(fixture.app.servers.list.isEmpty)
    }

    @Test func everySectionWithAHeadingIsDraggedAndNothingElse() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane()
        let type = NavigationPaneViewController.sectionPasteboardType
        func writer(_ id: String) throws -> NSPasteboardItem? {
            pane.outlineView(pane.outlineView, pasteboardWriterForItem: try #require(pane.rowObject(id))) as? NSPasteboardItem
        }
        #expect(try writer(NavigationTreeModel.workspacesHeadingID)?.string(forType: type) == "workspaces")
        #expect(try writer(NavigationTreeModel.workspacesHeadingID)?.types == [type], "no other target takes it")
        #expect(try writer(NavigationTreeModel.RootID.tags) == nil && writer("separator:1") == nil)
        #expect(try writer(try #require(pane.pinNodes.first).id)?.string(forType: type) == nil)
        let styled = try await ChromeFixture.make(settings: Self.headings)
        let (_, second) = try await styled.navigationPane()
        for section in [NavigationSection.quickAccess, .locations, .tags, .workspaces, .servers] {
            let row = try #require(second.rowObject(NavigationTreeModel.nodeID(of: section)))
            #expect((second.outlineView(second.outlineView, pasteboardWriterForItem: row) as? NSPasteboardItem)?.string(forType: type) == section.rawValue)
        }
    }

    /// A pin over a heading is no section, and a section over the pins is no pin.
    @Test func pinsAndServersAreNotTakenForSections() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane()
        let pasteboard = TestPasteboard()
        let pin = try #require(pane.pinNodes.first?.pinID)
        pasteboard.pasteboard.clearContents()
        pasteboard.pasteboard.setString(pin.uuidString, forType: NavigationPaneViewController.pinPasteboardType)
        let info = FakeDraggingInfo(pasteboard: pasteboard.pasteboard)
        let serversIndex = try #require(pane.tree.rootNodes.firstIndex { $0.kind == .heading(.servers) })
        #expect(pane.dropPlan(for: info, item: nil, childIndex: serversIndex) == .refused)
        #expect(pane.dropPlan(for: info, item: pane.rowObject(NavigationTreeModel.serversHeadingID), childIndex: NSOutlineViewDropOnItemIndex) == .refused)
        pasteboard.pasteboard.clearContents()
        pasteboard.pasteboard.setString("server:" + UUID().uuidString, forType: NavigationPaneViewController.serverPasteboardType)
        #expect(pane.dropPlan(for: info, item: nil, childIndex: serversIndex) == .refused)
    }

    /// Without the glide of the sections (Reduce Motion) the rows are the same.
    @Test(arguments: [false, true])
    func theRowsFollowTheOrderInPlace(reducesMotion: Bool) async throws {
        let fixture = try await ChromeFixture.make(settings: Self.headings)
        fixture.accessibility.change { $0.reduceMotion = reducesMotion }
        let (_, pane) = try await fixture.navigationPane()
        pane.tree.expand(NavigationTreeModel.serversHeadingID)
        try await eventuallyOnMain("unfolded") { showsModel(pane) }
        #expect(pane.tree.moveSection(.servers, by: -1) != nil && showsModel(pane))
        #expect(pane.tree.moveSection(.quickAccess, toGap: pane.tree.sectionSpans.count) && showsModel(pane))
        #expect(sections(pane) == [.locations, .tags, .servers, .workspaces, .quickAccess])
        // In the other style the separators change with the order.
        let plain = try await ChromeFixture.make()
        plain.accessibility.change { $0.reduceMotion = reducesMotion }
        let (_, second) = try await plain.navigationPane()
        for gap in [0, 3, 2, 5] {
            second.tree.moveSection(.workspaces, toGap: gap)
            #expect(showsModel(second), "gap \(gap)")
        }
    }

    // MARK: Menu and VoiceOver

    @Test func theMenuOfAHeadingMovesItsSection() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane()
        let servers = try pane.visibleNode(kind: .heading(.servers))
        pane.showContextMenu(for: servers, invocation: nil)
        let menu = try #require(pane.lastContextMenu)
        #expect(menu.item(forCommand: .navMoveSectionUp)?.isEnabled == true)
        #expect(menu.item(forCommand: .navMoveSectionDown)?.isEnabled == false, "dimmed at the end")
        #expect(menu.item(forCommand: .navResetSectionOrder)?.isEnabled == false)
        #expect(try #require(pane.lastContextMenuSource).perform(.navMoveSectionUp, commandPayload: nil))
        try await eventuallyOnMain("moved") { sections(pane) == [.quickAccess, .locations, .tags, .servers, .workspaces] }
        #expect(fixture.log.last(.navMoveSectionUp)?.payload == .string(NavigationTreeModel.serversHeadingID))
        pane.showContextMenu(for: servers, invocation: nil)
        #expect(pane.lastContextMenu?.item(forCommand: .navMoveSectionDown)?.isEnabled == true)
        #expect(pane.lastContextMenu?.item(forCommand: .navResetSectionOrder)?.isEnabled == true)
        // Rows that share a heading's menu have no order.
        for node in [try pane.visibleNode(kind: .tags), try pane.visibleNode(kind: .thisMac)] {
            pane.showContextMenu(for: node, invocation: nil)
            #expect(pane.lastContextMenu?.item(forCommand: .navMoveSectionUp) == nil, "\(node.id)")
        }
    }

    @Test func voiceOverMovesASection() async throws {
        let fixture = try await ChromeFixture.make(settings: Self.headings)
        let (_, pane) = try await fixture.navigationPane()
        let up = CommandCatalog.title(of: .navMoveSectionUp), down = CommandCatalog.title(of: .navMoveSectionDown)
        /// The names of the actions without the last one, which shows the menu.
        func moves(_ section: NavigationSection) throws -> [String] {
            try heading(pane, section).view.accessibilityCustomActions()?.dropLast().map(\.name) ?? []
        }
        #expect(try moves(.quickAccess) == [down])
        #expect(try moves(.tags) == [up, down])
        #expect(try moves(.servers) == [up])
        let action = try #require(try heading(pane, .servers).view.accessibilityCustomActions()?.first)
        #expect(action.handler?() == true)
        try await eventuallyOnMain("moved") { sections(pane) == [.quickAccess, .locations, .tags, .servers, .workspaces] }
        #expect(try moves(.servers) == [up, down], "the actions follow the new place")
        #expect(try moves(.workspaces) == [up])
    }

    // MARK: Folding

    @Test func aFoldedSectionShowsOnlyItsHeadingAndKeepsThePlusButton() async throws {
        let fixture = try await ChromeFixture.make()
        let log = fixture.log
        fixture.app.commands.register(BlockCommandHandler([.serverNew], state: { _, _ in .enabled }, perform: { command, context in
            log.record(command, context: context)
            return .performed
        }))
        let (_, pane) = try await fixture.navigationPane()
        let id = NavigationTreeModel.serversHeadingID
        #expect(!pane.visibleNodeIDs.contains { $0.hasPrefix(id + "/") })
        let view = try heading(pane, .servers).view
        #expect(!view.isAccessibilityExpanded() && !view.addButton.isHidden)
        view.addButton.performClick(nil)
        try await eventuallyOnMain("server.new") { fixture.log.last(.serverNew) != nil }
        // The chevron shows without the pointer and does not lie on the + button.
        view.layoutSubtreeIfNeeded()
        #expect(!view.disclosureButton.isHidden && view.disclosureButton.alphaValue == 1)
        #expect(!view.disclosureButton.frame.intersects(view.addButton.frame) && !view.titleField.frame.intersects(view.addButton.frame))
        // A click unfolds the section, and the choice is saved.
        view.disclosureButton.performClick(nil)
        try await eventuallyOnMain("New Server… shows") { pane.visibleNodeIDs.contains { $0.hasPrefix(id + "/") } }
        #expect(fixture.app.isNavigationSectionExpanded(.servers) && view.isAccessibilityExpanded())
        view.disclosureButton.performClick(nil)
        #expect(!fixture.app.isNavigationSectionExpanded(.servers))
        // A title that fits needs no tooltip, one that is cut off shows in full.
        #expect(view.titleField.toolTip == nil)
        let long = String(repeating: "Workspaces ", count: 20)
        view.configure(title: long, isExpanded: false)
        view.layoutSubtreeIfNeeded()
        #expect(view.titleField.toolTip == long)
    }

    @Test func aDragThatHoversOverAFoldedSectionSavesNothing() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane()
        let row = try heading(pane, .servers).row
        let pasteboard = TestPasteboard()
        let info = FakeDraggingInfo.files([try fixture.temp.createFile("notes.txt", contents: "x")], pasteboard: pasteboard.pasteboard)
        _ = pane.springOptions(forRow: row, info: info)
        pane.springActivate(row: row)
        try await eventuallyOnMain("sprung open") { pane.tree.isExpanded(NavigationTreeModel.serversHeadingID) }
        #expect(!fixture.app.isNavigationSectionExpanded(.servers))
        pane.dragEnded()
        #expect(!pane.tree.isExpanded(NavigationTreeModel.serversHeadingID))
        try await eventuallyOnMain("folded again") { showsModel(pane) }
    }
}
