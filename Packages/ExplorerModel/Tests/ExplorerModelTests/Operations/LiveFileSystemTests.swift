import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The model over the real file system and operation engine in a temporary folder.
@MainActor
@Suite("Live file system", .timeLimit(.minutes(3)), .limitedConcurrency) struct LiveFileSystemTests {
    // MARK: NAV-G001

    /// An item whose POSIX name has a colon is shown and edited with a slash; committing the
    /// inline rename writes the colon form, never a path with a new folder.
    @Test func renamingAColonNameWritesTheColonFormAndShowsTheSlashForm() async throws {
        let fixture = try await LiveModelFixture.make()
        _ = try fixture.temp.createFile("Users/alex/Documents/AC:DC.txt", contents: "rock") // posix-name: the on-disk form of “AC/DC.txt”
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let original = try #require(tab.contents.snapshot.items.first { $0.name == "AC:DC.txt" })
        #expect(original.displayName == "AC/DC.txt")

        #expect(tab.rename.begin(item: original.id))
        let session = try #require(tab.rename.session)
        #expect(session.initialText == "AC/DC.txt" || session.initialText == "AC/DC", "the editor shows the display form")
        #expect(await tab.rename.commit("AC/DC Live.txt") == .done)
        let job = try #require(fixture.app.operations.jobs.last?.id)
        let state = await fixture.app.operations.completion(of: job)
        #expect(state?.failure == nil)

        #expect(fixture.temp.exists("Users/alex/Documents/AC:DC Live.txt"), "the colon form is on disk") // posix-name: on-disk form
        #expect(!fixture.temp.exists("Users/alex/Documents/AC"), "no folder “AC”")
        #expect(!fixture.temp.exists("Users/alex/Documents/AC:DC.txt")) // posix-name: on-disk form
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the view shows the new name") {
            tab.contents.snapshot.items.contains { $0.displayName == "AC/DC Live.txt" } && !tab.contents.isArranging
        }
        let renamed = try #require(tab.contents.snapshot.items.first { $0.displayName == "AC/DC Live.txt" })
        #expect(renamed.name == "AC:DC Live.txt") // posix-name: on-disk form
        #expect(tab.contents.snapshot.count == 1)
    }

    // MARK: DEV-060

    /// Browsing, switching layouts, sorting and grouping never write `.DS_Store` files: view
    /// state lives in MacExplorer's own store.
    @Test func browsingAndChangingTheViewWritesNoDSStore() async throws {
        let fixture = try await LiveModelFixture.make()
        for name in ["b.txt", "a.pdf", "c.png"] { _ = try fixture.temp.createFile("Users/alex/Documents/" + name, contents: name) }
        _ = try fixture.temp.createFolder("Users/alex/Documents/Sub")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the view resolves") { tab.resolvedView.resolution != nil }
        for layout in [ViewLayout.largeIcons, .list, .tiles, .content, .details] {
            tab.updateView { $0.layout = layout }
            #expect(tab.viewSettings.layout == layout)
        }
        tab.updateView { $0.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: false)] }
        tab.updateView { $0.groupBy = .type }
        _ = await tab.navigate(to: .folder(fixture.url("Documents/Sub", isDirectory: true)))
        _ = await tab.goBack()
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "back in Documents") {
            tab.location.folderURL?.modelPath == fixture.url("Documents").modelPath && tab.contents.snapshot.count == 4
        }
        // The folder's view resolves again after the listing (asynchronously).
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the view state is remembered") {
            tab.resolvedView.resolution != nil && tab.viewSettings.groupBy == .type
        }
        #expect(fixture.dsStoreFiles().isEmpty, "\(fixture.dsStoreFiles())")
    }

    // MARK: VIEW-193, OPS-075

    /// Moving the selection to the Trash in a watched folder (real folder watching, the
    /// fixture's Trash) selects and focuses the next remaining item.
    @Test(arguments: [false, true])
    func movingTheSelectionToTheTrashSelectsTheNextItem(focusOnFirstSelected: Bool) async throws {
        let fixture = try await LiveModelFixture.make()
        for index in 1...6 { _ = try fixture.temp.createFile("Users/alex/Documents/item\(index).txt", contents: "\(index)") }
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "listed") { tab.contents.snapshot.count == 6 }
        let items = tab.contents.snapshot.items
        let third = try #require(items.first { $0.name == "item3.txt" }), fourth = try #require(items.first { $0.name == "item4.txt" })
        let fifth = try #require(items.first { $0.name == "item5.txt" })
        tab.selection.setSelection([third.id, fourth.id], focus: focusOnFirstSelected ? third.id : fourth.id, anchor: third.id)
        let id = try #require(await fixture.app.operations.moveToTrash([third.url, fourth.url], origin: OperationOrigin(windowID: window.id, tabID: tab.id, selectsResults: false)))
        let state = await fixture.app.operations.completion(of: id)
        #expect(state?.failure == nil)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the trashed items leave the list") {
            tab.contents.snapshot.count == 4 && !tab.contents.isArranging
        }
        try await eventuallyOnMain(timeout: .seconds(2), "the next item is selected") {
            tab.selection.selectedIDs == [fifth.id] && tab.selection.focusedID == fifth.id
        }
        #expect(tab.selection.selectedIDs == [fifth.id], "\(tab.selection.selectedItems.map(\.name))")
        #expect(tab.selection.focusedID == fifth.id)
    }

    // MARK: OPS-102

    /// File ▸ New ▸ Alias…: one alias with the typed name, numbered when the name is taken;
    /// several targets or no name keep the alias style of Create Alias.
    @Test func aNamedAliasGetsTheTypedNameAndANumberWhenTaken() async throws {
        let fixture = try await LiveModelFixture.make()
        let target = try fixture.temp.createFile("Users/alex/Documents/Report.pdf", contents: "pdf")
        let folder = fixture.url("Desktop", isDirectory: true)
        let intent = FileOperationIntent.createAliases(targets: [target], in: folder, kind: .createAlias, name: "Quarterly")
        guard case .createNamedAlias(let named, let destination, let name) = intent else {
            Issue.record("expected a named alias, got \(intent)")
            return
        }
        #expect(named == target && destination == folder && name == "Quarterly")
        #expect(intent.kind == .createAlias && intent.destinationFolder == folder && intent.itemCount == 1)
        guard case .createAliases(let targets, _, .createAlias) = FileOperationIntent.createAliases(targets: [target, target], in: folder,
                                                                                                    kind: .createAlias, name: "Two") else {
            Issue.record("several targets are named in the alias style")
            return
        }
        #expect(targets.count == 2)
        guard case .createAliases = FileOperationIntent.createAliases(targets: [target], in: folder, kind: .createAlias, name: nil) else {
            Issue.record("no name: the alias style")
            return
        }

        for expected in ["Quarterly", "Quarterly (2)"] {
            let id = try #require(await fixture.app.operations.submit(intent, origin: OperationOrigin(selectsResults: false)))
            let state = await fixture.app.operations.completion(of: id)
            #expect(state?.failure == nil)
            #expect(state?.outcome?.createdItems.map(\.lastPathComponent) == [expected])
            #expect(fixture.temp.exists("Users/alex/Desktop/" + expected), "\(expected) is on disk")
        }
    }

    /// File ▸ New ▸ Alias… for addresses (OPS-102): a web address becomes an internet shortcut
    /// with the typed name, a server address a location file; an invalid typed name fails,
    /// and Undo of a location file moves it to the Trash.
    @Test func namedInternetShortcutsAndLocationFilesAreCreatedFromTheirIntents() async throws {
        let fixture = try await LiveModelFixture.make()
        let folder = fixture.url("Desktop", isDirectory: true)
        let web = try #require(URL(string: "https://example.com/docs"))
        let shortcut = FileOperationIntent.createInternetShortcut(link: web, title: "Example", in: folder, name: "Handbook")
        guard case .createNamedInternetShortcut(web, "Example", folder, "Handbook") = shortcut else {
            Issue.record("expected a named internet shortcut, got \(shortcut)")
            return
        }
        #expect(shortcut.kind == .createInternetShortcut && shortcut.destinationFolder == folder && shortcut.itemCount == 1)
        guard case .createInternetShortcut(web, "Example", folder) = FileOperationIntent.createInternetShortcut(link: web, title: "Example", in: folder,
                                                                                                                 name: nil) else {
            Issue.record("no name: the title names it")
            return
        }
        let first = try #require(await fixture.app.operations.submit(shortcut, origin: OperationOrigin(selectsResults: false)))
        let created = await fixture.app.operations.completion(of: first)
        #expect(created?.failure == nil)
        let shortcutName = try #require(created?.outcome?.createdItems.first?.lastPathComponent)
        #expect(shortcutName.hasPrefix("Handbook."), "the typed name: \(shortcutName)")

        let server = try #require(URL(string: "smb://nas.local/Media"))
        let location = FileOperationIntent.createLocationFile(address: server, in: folder, name: "Media Server")
        #expect(location.kind == .createInternetShortcut && location.destinationFolder == folder && location.itemCount == 1)
        let second = try #require(await fixture.app.operations.submit(location, origin: OperationOrigin(selectsResults: false)))
        let state = await fixture.app.operations.completion(of: second)
        #expect(state?.failure == nil)
        #expect(state?.outcome?.createdItems.map(\.lastPathComponent) == ["Media Server.inetloc"])
        let data = try Data(contentsOf: folder.appending(component: "Media Server.inetloc"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
        #expect(plist?["URL"] == server.absoluteString)

        let invalid = try #require(await fixture.app.operations.submit(.createLocationFile(address: server, in: folder, name: "   "),
                                                                       origin: OperationOrigin(selectsResults: false)))
        let refused = await fixture.app.operations.completion(of: invalid)
        #expect(refused?.failure != nil || refused?.outcome?.createdItems.isEmpty == true, "an invalid name writes nothing")

        _ = await fixture.app.undo.undo()
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "Undo moves the location file to the Trash") {
            !fixture.temp.exists("Users/alex/Desktop/Media Server.inetloc")
        }
        #expect(fixture.temp.exists("Users/alex/Desktop/" + shortcutName), "only the last creation is undone")
    }

    // MARK: TAB-022, TABS-G16

    /// A restored background tab of a visible window follows its folder over the real watcher
    /// hub without loading it: a rename on disk retitles it, and selecting it lists the new
    /// folder. Its identity subscription is pulled by the tab itself (no forwarding task).
    @Test func aRestoredBackgroundTabFollowsARenameOnDisk() async throws {
        let fixture = try await LiveModelFixture.make()
        let old = try fixture.temp.createFolder("Users/alex/Documents/Old")
        _ = try fixture.temp.createFile("Users/alex/Documents/Old/inside.txt", contents: "x")
        let window = try await fixture.openWindow(at: "Downloads")
        var state = TabState(location: .folderLocation(old))
        state.cachedTitle = "Old"
        let background = window.insert(state: state, policy: .end, activate: false)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the tab follows its folder") { background.isWatchingDormantIdentity }
        // The watch is armed asynchronously; rename once it is in place.
        try await Task.sleep(for: .milliseconds(300))
        let renamed = fixture.url("Documents/New", isDirectory: true)
        try FileManager.default.moveItem(at: old, to: renamed)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the tab follows the rename") {
            background.location.folderURL?.modelPath == renamed.modelPath
        }
        #expect(background.titleInfo.baseTitle == "New")
        #expect(!background.hasStarted, "nothing is listed before the tab is shown")
        window.select(background)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "the renamed folder lists") {
            background.contents.snapshot.items.map(\.name) == ["inside.txt"]
        }
        #expect(!background.isWatchingDormantIdentity)
    }
}
