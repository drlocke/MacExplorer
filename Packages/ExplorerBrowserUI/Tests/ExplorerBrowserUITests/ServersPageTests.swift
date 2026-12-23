import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// The overview of servers (SRV-004) and their status there (SRV-008).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(3))) struct ServersPageTests {
    private let office = ServerGroup(name: "Office")
    private let shell = ServerWay(kind: .ssh)

    private var nas: ServerEntry {
        ServerEntry(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!, name: "NAS", address: "nas.local", system: .nas, groupID: office.id,
                    ways: [ServerWay(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AB")!, kind: .smb), ServerWay(id: shell.id, kind: .ssh)])
    }

    private var web: ServerEntry {
        ServerEntry(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000BB")!, name: "Web", address: "web.example.com", system: .linux,
                    ways: [ServerWay(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000BC")!, kind: .ssh)])
    }

    private func open(_ location: Location, list: ServerList, size: NSSize = NSSize(width: 980, height: 500)) async throws -> (BrowserFixture, ServersPageController) {
        let fixture = try await BrowserFixture.make()
        fixture.app.servers.update(.importServers) { $0 = list }
        fixture.fakes.serverChecker.set(.answers, host: "nas.local", port: 445)
        fixture.fakes.serverChecker.set(.refused, host: "nas.local", port: 22)
        let controller = try await fixture.open(location: location, size: size)
        let page = try #require(controller.activeLayout as? ServersPageController)
        await fixture.settle()
        return (fixture, page)
    }

    private func rowView(_ page: ServersPageController, _ row: Int) throws -> ServerRowView {
        let view = try #require(page.table.view(atColumn: 0, row: row, makeIfNecessary: true) as? ServerRowView)
        view.layoutSubtreeIfNeeded()
        return view
    }

    @Test func allServersStandBelowTheirGroups() async throws {
        let (fixture, page) = try await open(.servers(group: nil), list: ServerList(groups: [office], servers: [web, nas]))
        #expect(page.rows == [.group(office), .server(nas), .group(nil), .server(web)])
        #expect(page.numberOfRows(in: page.table) == 4)
        #expect(page.message.isHidden)
        #expect(!page.tableView(page.table, shouldSelectRow: 0), "a heading is no server")
        page.table.selectRowIndexes([3], byExtendingSelection: false)
        #expect(fixture.tab.selection.selectedIDs == [ServerListIDs.server(web.id)])
    }

    @Test func aRowNamesTheStatusInWords() async throws {
        try await ReviewRendering.inLanguage("en") {
            let (fixture, page) = try await open(.servers(group: office.id), list: ServerList(groups: [office], servers: [nas, web]))
            #expect(page.rows == [.server(nas)])
            #expect(Set(fixture.fakes.serverChecker.checks) == ["nas.local:445", "nas.local:22"], "only the servers of the page")
            try await eventuallyOnMain("the status") { (try? rowView(page, 0))?.statusLabel.stringValue == "Reachable" }
            let view = try rowView(page, 0)
            #expect(view.detailLabel.stringValue == "Terminal doesn’t answer")
            #expect(view.accessibilityValue() as? String == "Reachable, Terminal doesn’t answer")
            #expect(view.accessibilityLabel() == "NAS, nas.local")
            #expect(view.wayButtons.map(\.title) == ["Files", "Terminal"])
            #expect(view.wayButtons.map(\.tintProminence) == [.secondary, .none], "the default way is emphasised")
            #expect(view.wayButtons.allSatisfy { !$0.isHidden } && view.moreButton.isHidden)
        }
    }

    @Test func thePageChecksOnceAndNeverByItself() async throws {
        let (fixture, page) = try await open(.servers(group: office.id), list: ServerList(groups: [office], servers: [nas]))
        try await eventuallyOnMain("checked") { fixture.fakes.serverChecker.checks.count == 2 }
        page.viewSettingsDidChange()
        fixture.fakes.scheduler.advance(by: 7_200)
        fixture.app.servers.rename(.server(nas.id), to: "Storage")
        await fixture.settle()
        #expect(fixture.fakes.serverChecker.checks.count == 2)
        fixture.app.servers.update(.addServer) { $0.save(ServerEntry(name: "PC", address: "pc", system: .windows, groupID: office.id, ways: [ServerWay(kind: .remoteDesktop)])) }
        try await eventuallyOnMain("only the new one") { fixture.fakes.serverChecker.checks.count == 3 }
        #expect(fixture.fakes.serverChecker.checks.last == "pc:3389")
    }

    @Test func buttonsConnectOverTheirWayAndReturnOverTheDefault() async throws {
        let (fixture, page) = try await open(.servers(group: office.id), list: ServerList(groups: [office], servers: [nas]))
        let recorder = fixture.record([.serverOpen, .serverRemove, .serverRename])
        try rowView(page, 0).wayButtons[1].performClick(nil)
        try await eventuallyOnMain("the button") { recorder.performed.count == 1 }
        #expect(recorder.performed[0].1.clickedItem.flatMap(ServerItems.target) == .way(shell.id, server: nas.id))
        page.table.selectRowIndexes([0], byExtendingSelection: false)
        page.table.keyDown(with: fixture.key(36, "\r"))
        try await eventuallyOnMain("Return") { recorder.performed.count == 2 }
        #expect(recorder.performed[1].1.clickedItem.flatMap(ServerItems.target) == .server(nas.id))
        page.table.keyDown(with: fixture.key(117, "\u{F728}"))
        try await eventuallyOnMain("Forward Delete") { recorder.commands.last == .serverRemove }
        #expect(page.makeWaysMenu(of: nas).items.map(\.title) == nas.usableWays.map(nas.title(of:)))
    }

    @Test func theMenuOfARowIsTheOneOfAServer() async throws {
        let (fixture, page) = try await open(.servers(group: nil), list: ServerList(groups: [office], servers: [nas]))
        let row = page.table.rect(ofRow: 1)
        page.table.onMenu?(1, fixture.mouse(.rightMouseDown, at: NSPoint(x: row.midX, y: row.midY), in: page.table))
        try await eventuallyOnMain("the menu") { fixture.popper.lastMenu != nil }
        let titles = fixture.popper.lastMenu?.items.map { plain($0.title) } ?? []
        #expect(titles.contains(plain(CommandCatalog.title(of: .serverEdit))))
        #expect(!titles.contains(CommandCatalog.title(of: .editPaste)))
    }

    @Test func anEmptyListOffersTheFirstSteps() async throws {
        let (fixture, page) = try await open(.servers(group: nil), list: ServerList())
        #expect(!page.message.isHidden && page.scrollView.isHidden)
        #expect(page.message.content.actions.map(\.title) == [CommandCatalog.title(of: .serverNew), CommandCatalog.title(of: .serverImportSSH)])
        #expect(fixture.fakes.serverChecker.checks.isEmpty)
        fixture.app.servers.update(.addGroup) { $0.groups.append(office) }
        try await eventuallyOnMain("the group") { page.message.isHidden && page.rows == [.group(office)] }
    }

    @Test func narrowRowsKeepTheSymbolAndOfferEveryWay() async throws {
        #expect(ServerRowView.visibleButtons(widths: [80, 90, 100], available: 282, gap: 6, more: 30) == 3)
        #expect(ServerRowView.visibleButtons(widths: [80, 90, 100], available: 281, gap: 6, more: 30) == 2)
        #expect(ServerRowView.visibleButtons(widths: [80, 90, 100], available: 116, gap: 6, more: 30) == 1)
        #expect(ServerRowView.visibleButtons(widths: [80], available: 40, gap: 6, more: 30) == 0)
        #expect(ServerRowView.visibleButtons(widths: [], available: 0, gap: 6, more: 30) == 0)
        let (fixture, page) = try await open(.servers(group: office.id), list: ServerList(groups: [office], servers: [nas]), size: NSSize(width: 420, height: 300))
        let view = try rowView(page, 0)
        #expect(view.statusLabel.isHidden)
        #expect(!(view.accessibilityValue() as? String ?? "").isEmpty, "the status is still spoken")
        #expect(view.wayButtons.contains { !$0.isHidden } || !view.moreButton.isHidden)
        withExtendedLifetime(fixture) {}
    }
}
