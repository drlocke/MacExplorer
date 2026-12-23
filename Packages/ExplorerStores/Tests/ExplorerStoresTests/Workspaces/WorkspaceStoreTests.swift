import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `WorkspaceStore` (TAB-085, TAB-086).
@Suite(.timeLimit(.minutes(3)))
struct WorkspaceStoreTests {
    private func tab(_ path: String) -> TabState {
        TabState(history: NavigationHistory(location: .folder(URL(filePath: path, directoryHint: .isDirectory))))
    }

    private func workspace(_ name: String) -> Workspace {
        Workspace(name: name, tabs: [tab("/tmp/" + name), tab("/tmp")], selectedIndex: 1)
    }

    @Test func workspacesSurviveARestartWithTheirOrder() async throws {
        let fixture = try StoreFixture()
        let store = await WorkspaceStore.open(fixture.environment)
        #expect(store.loadStatus == .created)
        #expect(store.workspaces.isEmpty)
        let first = workspace("Taxes"), second = workspace("Website")
        store.save(first)
        store.save(second)
        #expect(store.move(second.id, by: -1) == 0)
        #expect(store.move(second.id, by: -1) == nil, "the first one stays first")
        await store.flush()
        let reopened = await WorkspaceStore.open(fixture.environment)
        #expect(reopened.workspaces == [second, first])
        #expect(reopened.workspace(first.id)?.selectedIndex == 1)
    }

    @Test func savingAgainKeepsThePlace() async throws {
        let store = await WorkspaceStore.open(try StoreFixture().environment)
        let first = workspace("Taxes"), second = workspace("Website")
        store.save(first)
        store.save(second)
        var changed = first
        changed.tabs = [tab("/tmp/new")]
        store.save(changed)
        #expect(store.workspaces.map(\.id) == [first.id, second.id])
        #expect(store.workspaces[0].tabs.count == 1)
        store.save(Workspace(name: "Empty", tabs: []))
        #expect(store.workspaces.count == 2, "a workspace has at least one tab")
    }

    @Test func renamingTrimsAndRefusesAnEmptyName() async throws {
        let store = await WorkspaceStore.open(try StoreFixture().environment)
        let taxes = workspace("Taxes")
        store.save(taxes)
        #expect(store.rename(taxes.id, to: "  Taxes 2026 "))
        #expect(!store.rename(taxes.id, to: "  "))
        #expect(!store.rename(UUID(), to: "Other"))
        store.setSymbol("percent", for: taxes.id)
        #expect(store.workspaces.first?.name == "Taxes 2026")
        #expect(store.workspaces.first?.symbolName == "percent")
        store.remove(taxes.id)
        #expect(store.workspaces.isEmpty)
    }

    @Test func anUnreadableWorkspaceIsDroppedAndTheOthersStay() async throws {
        let fixture = try StoreFixture()
        let seed = await WorkspaceStore.open(fixture.environment)
        seed.save(workspace("Taxes"))
        await seed.flush()
        let url = fixture.directory.fileURL(StoreFileName.workspaces)
        var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        object["workspaces"] = try #require(object["workspaces"] as? [Any]) + [["name": "No identity"], 7]
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let store = await WorkspaceStore.open(fixture.environment)
        #expect(store.workspaces.map(\.name) == ["Taxes"])
    }

    @Test func changesReachEveryObserver() async throws {
        let store = await WorkspaceStore.open(try StoreFixture().environment)
        var stream = store.changes().makeAsyncIterator()
        #expect(await stream.next()?.isEmpty == true)
        store.save(workspace("Taxes"))
        #expect(await stream.next()?.map(\.name) == ["Taxes"])
        store.reset()
        #expect(await stream.next()?.isEmpty == true)
    }
}
