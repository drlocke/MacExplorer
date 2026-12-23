import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The Servers section of the navigation pane (SRV-001, SRV-002, SRV-008).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneServersTests {
    private static let commands: [CommandID] = [.serverOpen, .serverOpenInNewTab, .serverNew, .serverRename, .serverRemove, .serverEdit, .serverCheckAgain]
    private let office = ServerGroup(name: "Office")
    private let home = ServerGroup(name: "Home")
    private let nas: ServerEntry
    private let box: ServerEntry
    private let web: ServerEntry

    init() {
        nas = ServerEntry(name: "NAS", address: "nas.local", system: .nas, groupID: office.id, ways: [ServerWay(kind: .smb, path: "media"), ServerWay(kind: .ssh)])
        box = ServerEntry(name: "Box", address: "box.local", system: .linux, groupID: office.id, ways: [ServerWay(kind: .ssh)])
        web = ServerEntry(name: "Web", address: "web1", system: .linux, ways: [ServerWay(kind: .ssh)])
    }

    private func setup() async throws -> (ChromeFixture, WindowModel, NavigationPaneViewController) {
        let fixture = try await ChromeFixture.make()
        let list = ServerList(groups: [office, home], servers: [nas, box, web])
        fixture.app.servers.update(.importServers) { $0 = list }
        let log = fixture.log
        fixture.app.commands.register(BlockCommandHandler(Self.commands, state: { _, _ in .enabled }, perform: { command, context in
            log.record(command, context: context)
            return .performed
        }))
        let (window, pane) = try await fixture.navigationPane(at: "Documents")
        _ = try await pane.waitForVisibleNode(kind: .server, title: "NAS")
        return (fixture, window, pane)
    }

    private func click(_ pane: NavigationPaneViewController, _ node: NavigationNode) throws {
        let row = try pane.visibleRow(of: node)
        pane.notePointerSelection()
        pane.outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }

    @Test func aClickConnectsAndTheSelectionStaysOnTheFolder() async throws {
        let (fixture, _, pane) = try await setup()
        try click(pane, try pane.visibleNode(kind: .server, title: "NAS"))
        try await eventuallyOnMain("server.open") { fixture.log.last(.serverOpen) != nil }
        #expect(fixture.log.last(.serverOpen)?.items.first.flatMap(ServerItems.target) == .server(nas.id))
        #expect(pane.selectedNode?.kind != .server)
        #expect(fixture.fakes.serverChecker.checks.isEmpty, "the pane itself checks nothing")
    }

    @Test func theArrowKeysNeverConnect() async throws {
        let (fixture, _, pane) = try await setup()
        pane.outlineView.selectRowIndexes(IndexSet(integer: try pane.visibleRow(of: try pane.visibleNode(kind: .server, title: "NAS"))), byExtendingSelection: false)
        fixture.scheduler.advance(by: NavigationPaneViewController.keyboardNavigationDelay * 2)
        await fixture.settle()
        #expect(fixture.log.last(.serverOpen) == nil)
    }

    @Test func theChevronShowsTheWays() async throws {
        let (fixture, window, pane) = try await setup()
        let server = try pane.visibleNode(kind: .server, title: "NAS")
        window.navigationTree.expand(server.id)
        let way = try await pane.waitForVisibleNode(kind: .serverWay)
        #expect(way.title == nas.title(of: nas.ways[0]))
        try click(pane, way)
        try await eventuallyOnMain("the way") { fixture.log.last(.serverOpen) != nil }
        #expect(fixture.log.last(.serverOpen)?.items.first.flatMap(ServerItems.target) == .way(nas.ways[0].id, server: nas.id))
    }

    @Test func aClickOnAGroupShowsItsOverview() async throws {
        let (_, window, pane) = try await setup()
        try click(pane, try pane.visibleNode(kind: .serverGroup, title: "Office"))
        try await eventuallyOnMain("the overview") { window.activeTab?.location == .servers(group: office.id) }
    }

    @Test func thePlusButtonStartsANewServer() async throws {
        let (fixture, _, pane) = try await setup()
        let heading = try pane.visibleNode(kind: .heading(.servers))
        let view = try #require(pane.outlineView.view(atColumn: 0, row: try pane.visibleRow(of: heading), makeIfNecessary: true) as? NavigationHeadingView)
        #expect(!view.addButton.isHidden)
        #expect(view.addButton.accessibilityLabel()?.isEmpty == false)
        view.addButton.performClick(nil)
        try await eventuallyOnMain("server.new") { fixture.log.last(.serverNew) != nil }
        let other = try pane.visibleNode(kind: .heading(.workspaces))
        let otherView = try #require(pane.outlineView.view(atColumn: 0, row: try pane.visibleRow(of: other), makeIfNecessary: true) as? NavigationHeadingView)
        #expect(otherView.addButton.isHidden, "only the servers have one")
    }

    @Test func aCheckedServerShowsASymbolAndSpeaksItsStatus() async throws {
        try await withLanguage("en") {
            let (fixture, _, pane) = try await setup()
            fixture.fakes.serverChecker.set(.answers, host: "nas.local", port: 445)
            _ = await fixture.app.servers.finishedStatus(of: nas)
            try await eventuallyOnMain("the status is spoken") {
                fixture.scheduler.advance(by: 1)
                return ((try? pane.cell(of: pane.visibleNode(kind: .server, title: "NAS")))?.accessibilityValue() as? String)?.contains("Reachable") == true
            }
            let cell = try pane.cell(of: try pane.visibleNode(kind: .server, title: "NAS"))
            #expect(!cell.statusGlyph.isHidden && cell.statusGlyph.image != nil)
            #expect(try pane.cell(of: pane.visibleNode(kind: .server, title: "Web")).statusGlyph.isHidden, "nobody asked for this one")
        }
    }

    @Test func renamingInTheRowSendsTheNewName() async throws {
        let (fixture, _, pane) = try await setup()
        let node = try pane.visibleNode(kind: .serverGroup, title: "Office")
        #expect(pane.perform(.serverRename, on: node, surface: .contextMenu))
        let field = try #require(pane.activeRenameField)
        #expect(field.stringValue == "Office")
        pane.fileNameTextField(field, didEndEditing: "Work", with: .commit)
        try await eventuallyOnMain("server.rename") { fixture.log.last(.serverRename) != nil }
        #expect(fixture.log.last(.serverRename)?.payload == .string("Work"))
    }

    // MARK: Drag and drop

    @Test func serversMoveWithinAndBetweenGroups() async throws {
        let (_, _, pane) = try await setup()
        let heading = try pane.visibleNode(kind: .heading(.servers))
        let first = try pane.visibleNode(kind: .serverGroup, title: "Office"), second = try pane.visibleNode(kind: .serverGroup, title: "Home")
        let on = NSOutlineViewDropOnItemIndex
        let dragged = "server:" + nas.id.uuidString
        #expect(pane.serverDropPlan(dragged, onto: second, childIndex: on) == .moveServer(nas.id, group: home.id, index: 0))
        #expect(pane.serverDropPlan(dragged, onto: first, childIndex: 2) == .moveServer(nas.id, group: office.id, index: 2))
        #expect(pane.serverDropPlan(dragged, onto: first, childIndex: 1) == .refused, "its own place")
        #expect(pane.serverDropPlan(dragged, onto: heading, childIndex: 3) == .moveServer(nas.id, group: nil, index: 1))
        #expect(pane.serverDropPlan(dragged, onto: heading, childIndex: 1) == .refused, "the groups come first")
        #expect(pane.serverDropPlan(dragged, onto: try pane.visibleNode(kind: .thisMac), childIndex: on) == .refused)
        let group = "group:" + home.id.uuidString
        #expect(pane.serverDropPlan(group, onto: heading, childIndex: 0) == .moveServerGroup(home.id, index: 0))
        #expect(pane.serverDropPlan(group, onto: heading, childIndex: 1) == .refused)
        #expect(pane.serverDropPlan(group, onto: first, childIndex: on) == .refused, "groups do not nest")
        #expect(pane.serverDropPlan("server:nonsense", onto: first, childIndex: on) == .refused)
    }

    @Test func filesDropOnlyOnServersWithMountedFiles() async throws {
        let (fixture, window, pane) = try await setup()
        let file = try fixture.temp.createFile("notes.txt", contents: "x")
        let pasteboard = TestPasteboard()
        let info = FakeDraggingInfo.files([file], pasteboard: pasteboard.pasteboard)
        func plan(_ title: String) throws -> NavigationPaneViewController.DropPlan {
            pane.dropPlan(for: info, item: pane.rowObject(try pane.visibleNode(kind: .server, title: title).id), childIndex: NSOutlineViewDropOnItemIndex)
        }
        #expect(try plan("NAS") == .refused, "nothing is mounted during a drag")
        fixture.fileSystem.addFolder("/Volumes/media")
        let volume = FakeVolumeEvents.volume(name: "media", mountPoint: "/Volumes/media", uuid: "MEDIA", kind: .network, fileSystemType: "smbfs",
                                             remountURL: URL(string: "smb://nas.local/media"), volumeClass: .network)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [volume])))
        try await eventuallyOnMain("volume listed") { fixture.app.volumes.volumes.contains { $0.name == "media" } }
        window.navigationTree.serversChanged()
        guard case .onto = try plan("NAS") else {
            Issue.record("a mounted server takes files, got \(try plan("NAS"))")
            return
        }
        #expect(try plan("Web") == .refused, "Terminal takes no files")
        #expect(fixture.fakes.mounter.mounted.isEmpty)
    }
}
