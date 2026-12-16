import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Acceptance criteria of the navigation pane: cut folders (OPS-002), the state per tab
/// (PANE-001), node icons and overlays (PANE-016), disclosure triangles (PANE-019), node
/// operations (PANE-025), live renames (PANE-037), Services (MAC-G092) and keyboard menus
/// (A11Y-G045).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneAcceptanceTests {
    // MARK: OPS-002 · Cut folders

    @Test func theNodeOfACutFolderIsGhostedUntilTheCutEnds() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, pane) = try await fixture.navigationPane()
        let downloads = try pane.visibleNode(kind: .pin, title: "Downloads")
        #expect(try pane.cell(of: downloads).iconView.alphaValue == 1)
        let folder = try #require(fixture.fileSystem.storedItem(fixture.home + "/Downloads"))
        #expect(fixture.app.clipboard.cut([folder], windowID: window.id))
        try await eventuallyOnMain("the node is ghosted") { (try? pane.cell(of: downloads).iconView.alphaValue) == 0.5 }
        let value = try #require(try pane.cell(of: downloads).accessibilityValue() as? String)
        #expect(value.contains(ItemSpeechFormatter.State.cut.word))
        let documents = try pane.visibleNode(kind: .pin, title: "Documents")
        #expect(try pane.cell(of: documents).iconView.alphaValue == 1, "only the cut folder")
        // ⎋ cancels the cut (D-45): the node returns.
        #expect(fixture.app.clipboard.cancelCut(windowID: window.id))
        try await eventuallyOnMain("the ghosting ends") { (try? pane.cell(of: downloads).iconView.alphaValue) == 1 }
    }

    // MARK: PANE-001 · Scroll position and expansion per tab

    @Test func eachTabKeepsItsScrollPositionAndNewTabsInheritTheExpansion() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        fixture.folders(["Documents"] + (1...40).map { "Documents/Folder \($0)" })
        let window = try await fixture.openWindow(at: "Documents")
        let first = try #require(window.activeTab)
        let pane = NavigationPaneViewController(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(pane.view, size: NSSize(width: 260, height: 300))
        pane.setActive(true)
        await pane.tree.waitUntilReady()
        let documents = try await pane.waitForVisibleNode(kind: .pin, title: "Documents")
        await pane.tree.expandAndWait(documents.id)
        try await eventuallyOnMain("the children are shown") { pane.outlineView.numberOfRows > 40 }
        pane.outlineView.layoutSubtreeIfNeeded()
        let clip = pane.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: 240))
        pane.scrollView.reflectScrolledClipView(clip)
        #expect(clip.bounds.origin.y == 240)
        // A tab opened from this tab starts with its expansion.
        let second = window.openTab(at: fixture.location("Downloads"), activate: true)
        #expect(second.navigationPaneExpansion == first.navigationPaneExpansion)
        #expect(second.navigationPaneExpansion.contains(documents.id))
        try await fixture.waitUntilLoaded(second)
        try await eventuallyOnMain("the scroll position of the first tab is kept") { first.navigationPaneScroll == 240 }
        clip.scroll(to: NSPoint(x: 0, y: 0))
        pane.scrollView.reflectScrolledClipView(clip)
        #expect(pane.tree.isExpanded(documents.id), "the new tab shows the inherited expansion")
        window.select(first)
        try await eventuallyOnMain("switching back restores it") { pane.scrollView.contentView.bounds.origin.y == 240 }
        #expect(second.navigationPaneScroll == 0)
    }

    // MARK: PANE-016 · Icons, overlays and availability glyphs

    @Test func knownLocationsUseTintedSymbolsOrTheirFileSystemIcons() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane()
        let downloads = try pane.visibleNode(kind: .pin, title: "Downloads")
        let symbol = try pane.cell(of: downloads)
        #expect(symbol.iconView.image?.isTemplate == true)
        #expect(symbol.iconView.contentTintColor == .controlAccentColor)
        try await fixture.set(AppSettings.NavigationPaneIconStyle.fullColor, for: AppSettings.Keys.navigationPaneIconStyle)
        try await eventuallyOnMain("the file-system icon replaces the symbol") {
            (try? pane.cell(of: downloads).iconView.image) === FakeLocationIcons.folderImage
        }
        #expect(try pane.cell(of: downloads).iconView.contentTintColor == nil)
        // Virtual locations keep their symbols in both styles.
        let home = try pane.visibleNode(kind: .home)
        #expect(try pane.cell(of: home).iconView.image?.isTemplate == true)
        try await fixture.set(AppSettings.NavigationPaneIconStyle.symbols, for: AppSettings.Keys.navigationPaneIconStyle)
        try await eventuallyOnMain("the symbol returns") { (try? pane.cell(of: downloads).iconView.image?.isTemplate) == true }
    }

    @Test func encryptedVolumesMissingPinsAndSharedFoldersShowTheirBadges() async throws {
        let fixture = try await ChromeFixture.make()
        // A missing pin: pinned, then deleted.
        let gone = URL(filePath: fixture.home + "/Temporary", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: gone, withIntermediateDirectories: true)
        _ = await fixture.app.stores.quickAccess.pin(gone)
        try FileManager.default.removeItem(at: gone)
        // An encrypted disk image.
        var image = FakeVolumeEvents.volume(name: "Vault", mountPoint: "/Volumes/Vault", uuid: "VAULT", kind: .diskImage)
        image.isEncrypted = true
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [image])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        // A folder shared over SMB from this Mac.
        let sharing = FakeNetworkSharing()
        sharing.folders = [NetworkSharedFolder(path: fixture.home + "/Downloads", name: "Inbox")]
        fixture.dependencies.networkSharing = sharing
        let (_, pane) = try await fixture.navigationPane()
        let missing = try await pane.waitForVisibleNode(kind: .pin, title: "Temporary")
        #expect(!missing.isAvailable)
        #expect(try pane.cell(of: missing).badgeSymbol == "exclamationmark.triangle.fill")
        try await fixture.advance(until: "the drive root") { pane.tree.rootNodes.contains { $0.kind == .volume } }
        let vault = try await pane.waitForVisibleNode(kind: .volume, title: "Vault")
        #expect(try pane.cell(of: vault).badgeSymbol == "lock.fill")
        await pane.waitForNetworkSharing()
        let downloads = try pane.visibleNode(kind: .pin, title: "Downloads")
        try await eventuallyOnMain("the shared badge") { (try? pane.cell(of: downloads).badgeSymbol) == NavigationCellView.sharedBadgeSymbol }
        let value = try #require(try pane.cell(of: downloads).accessibilityValue() as? String)
        #expect(value.contains(loc("navigationPane.accessibility.sharedOnNetwork")))
        #expect(LocalizationOverride.withLanguage("de") { loc("navigationPane.accessibility.sharedOnNetwork") } == "im Netzwerk freigegeben")
        let documents = try pane.visibleNode(kind: .pin, title: "Documents")
        #expect(try pane.cell(of: documents).badgeSymbol == nil)
    }

    @Test func availabilityGlyphsFollowTheAlwaysShowSetting() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.add(FileItem(url: URL(filePath: fixture.home + "/Documents/Online", directoryHint: .isDirectory), kind: .folder, cloudStatus: .cloudOnly))
        fixture.fileSystem.add(FileItem(url: URL(filePath: fixture.home + "/Documents/Local", directoryHint: .isDirectory), kind: .folder, cloudStatus: .downloaded))
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneAlwaysShowAvailabilityStatus)
        let (_, pane) = try await fixture.navigationPane()
        let documents = try pane.visibleNode(kind: .pin, title: "Documents")
        await pane.tree.expandAndWait(documents.id)
        let online = try await pane.waitForVisibleNode(kind: .folder, title: "Online")
        let local = try await pane.waitForVisibleNode(kind: .folder, title: "Local")
        #expect(fixture.app.settings[AppSettings.Keys.navigationPaneAlwaysShowAvailabilityStatus] == false)
        #expect(!(try pane.cell(of: online).statusGlyph.isHidden), "cloud-only always shows")
        #expect(try pane.cell(of: local).statusGlyph.isHidden, "downloaded only on hover")
        let localRow = try pane.visibleRow(of: local)
        pane.outlineView.setHover(row: localRow, inside: true)
        pane.hoveredRowChanged(from: -1, to: localRow)
        #expect(!(try pane.cell(of: local).statusGlyph.isHidden), "hovering shows it")
        pane.outlineView.setHover(row: -1, inside: false)
        pane.hoveredRowChanged(from: localRow, to: -1)
        #expect(try pane.cell(of: local).statusGlyph.isHidden)
        try await fixture.set(true, for: AppSettings.Keys.navigationPaneAlwaysShowAvailabilityStatus)
        try await eventuallyOnMain("always shown") { (try? pane.cell(of: local).statusGlyph.isHidden) == false }
        #expect(!(try pane.cell(of: online).statusGlyph.isHidden))
    }

    // MARK: PANE-019 · Disclosure triangles

    @Test func trianglesShowWhileTheTreeHasFocusAndChangeAtOnceWithReduceMotion() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationPaneDisclosureTriangles.name: .string("onHover")])
        fixture.accessibility.change { $0.reduceMotion = true }
        let (_, pane) = try await fixture.navigationPane()
        let host = try #require(pane.view.window)
        pane.outlineView.layoutSubtreeIfNeeded()
        host.makeFirstResponder(nil)
        pane.hoverOrFocusChanged()
        #expect(!pane.showsDisclosureTriangles)
        var alphas: [CGFloat] = []
        pane.outlineView.enumerateAvailableRowViews { rowView, _ in
            for subview in rowView.subviews where subview.identifier == NSOutlineView.disclosureButtonIdentifier { alphas.append(subview.alphaValue) }
        }
        #expect(alphas == alphas.map { _ in 0 }, "hidden without hover and focus: \(alphas)")
        #expect(pane.disclosureAlpha == 0, "hidden without hover and focus")
        #expect(host.makeFirstResponder(pane.outlineView))
        #expect(pane.showsDisclosureTriangles, "keyboard focus shows them")
        #expect(pane.disclosureAlpha == 1, "at once with Reduce Motion")
        #expect(host.makeFirstResponder(nil))
        #expect(!pane.showsDisclosureTriangles)
        #expect(pane.disclosureAlpha == 0)
    }

    // MARK: PANE-025 · Node operations

    @Test func copyingOrCuttingANodeAndPastingOnAnotherCopiesOrMovesTheFolder() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, pane) = try await fixture.navigationPane()
        // ExplorerCommands' node rule: the commands act on the node, not on the list selection.
        let app = fixture.app
        let origin = OperationOrigin(windowID: window.id, tabID: nil, selectsResults: false, renamesResult: false)
        app.commands.register(BlockCommandHandler([.editCopy, .editCut, .editPaste], perform: { command, context in
            switch command {
            case .editCopy: if let item = context.clickedItem { _ = app.clipboard.copy([item], windowID: window.id) }
            case .editCut: if let item = context.clickedItem { _ = app.clipboard.cut([item], windowID: window.id) }
            default:
                guard let folder = context.clickedLocation?.folderURL else { return .unavailable }
                _ = await app.clipboard.paste(into: folder, origin: origin)
            }
            return .performed
        }))
        let host = try #require(pane.view.window)
        host.makeFirstResponder(pane.outlineView)
        let downloads = try pane.visibleNode(kind: .pin, title: "Downloads")
        let music = try pane.visibleNode(kind: .pin, title: "Music")
        func key(_ characters: String, _ code: UInt16) -> NSEvent {
            Events.key(code, characters: characters, modifiers: [.command], window: host)
        }
        pane.select(nodeID: downloads.id)
        #expect(pane.handleKeyEquivalent(key("c", 0x08)), "⌘C on the node")
        try await eventuallyOnMain("the folder is on the clipboard") { app.clipboard.canPaste }
        pane.select(nodeID: music.id)
        #expect(pane.handleKeyEquivalent(key("v", 0x09)), "⌘V on another node")
        try await eventuallyOnMain("Downloads is copied into Music") {
            fixture.fakes.jobs.intents.contains { intent in
                if case .copy(let sources, let destination) = intent {
                    return sources.map(\.lastPathComponent) == ["Downloads"] && destination.lastPathComponent == "Music"
                }
                return false
            }
        }
        pane.select(nodeID: downloads.id)
        #expect(pane.handleKeyEquivalent(key("x", 0x07)), "⌘X on the node")
        try await eventuallyOnMain("the folder is cut") { app.clipboard.hasPendingCut }
        pane.select(nodeID: music.id)
        #expect(pane.handleKeyEquivalent(key("v", 0x09)))
        try await eventuallyOnMain("Downloads moves into Music") {
            fixture.fakes.jobs.intents.contains { intent in
                if case .move(let sources, let destination) = intent {
                    return sources.map(\.lastPathComponent) == ["Downloads"] && destination.lastPathComponent == "Music"
                }
                return false
            }
        }
    }

    @Test func virtualRootsCannotBeRenamedCutOrTrashed() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationPaneShowLibraries.name: .bool(true),
                                                              AppSettings.Keys.navigationPaneShowNetwork.name: .bool(true)])
        let (_, pane) = try await fixture.navigationPane()
        for kind in [NavigationNodeKind.thisMac, .network, .libraries] {
            let node = try pane.visibleNode(kind: kind)
            pane.showContextMenu(for: node, invocation: nil)
            let menu = try #require(pane.lastContextMenu)
            for command in [CommandID.fileRename, .editCut, .fileMoveToTrash] {
                #expect(menu.item(forCommand: command)?.isEnabled != true, "\(command) is not available on \(kind)")
            }
            // F2 on the row does nothing either.
            _ = pane.perform(.fileRename, on: node, surface: .keyboard)
            #expect(pane.activeRenameField == nil, "no rename field on \(kind)")
        }
    }

    @Test func theTreesRenameFieldExplainsRefusedCharacters() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents/Projects"])
        let (_, pane) = try await fixture.navigationPane()
        let documents = try pane.visibleNode(kind: .pin, title: "Documents")
        await pane.tree.expandAndWait(documents.id)
        let projects = try await pane.waitForVisibleNode(kind: .folder, title: "Projects")
        pane.beginRename(projects)
        let field = try #require(pane.activeRenameField)
        let editor = try #require(field.fileNameEditor)
        LocalizationOverride.withLanguage("en") { editor.insertText(":", replacementRange: editor.selectedRange()) }
        #expect(field.balloon.isShown, "the balloon explains the refused character")
        #expect(field.stringValue == "Projects", "the character is refused")
        let message = try #require(field.balloon.message)
        #expect(message.contains(":"))
        // The next valid key closes it.
        editor.insertText("X", replacementRange: editor.selectedRange())
        #expect(!field.balloon.isShown)
        field.finish(.cancel)
        #expect(pane.activeRenameField == nil)
    }

    @Test func undoAfterANodeOperationIsTheMenuBarsUndo() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane()
        let host = try #require(pane.view.window)
        host.makeFirstResponder(pane.outlineView)
        pane.select(nodeID: try pane.visibleNode(kind: .pin, title: "Downloads").id)
        // ⌘Z is not a node command: the tree leaves it to Edit ▸ Undo, which undoes the last
        // file operation of any surface (the node's rename, move or new folder included).
        #expect(!pane.handleKeyEquivalent(Events.key(0x06, characters: "z", modifiers: [.command], window: host)))
        #expect(!NavigationPaneViewController.nodeCommands.contains(.editUndo))
    }

    // MARK: PANE-037 · Live renames

    @Test func aRenamedSelectedFolderStaysSelectedWithExpansionAndScroll() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents/Old", "Documents/Other"] + (1...30).map { "Documents/Old/Sub \($0)" })
        fixture.installPaneHandlers()
        fixture.folders(["Documents"])
        let window = try await fixture.openWindow(at: "Documents")
        let pane = NavigationPaneViewController(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(pane.view, size: NSSize(width: 260, height: 300))
        pane.setActive(true)
        await pane.tree.waitUntilReady()
        let documents = try await pane.waitForVisibleNode(kind: .pin, title: "Documents")
        await pane.tree.expandAndWait(documents.id)
        let old = try await pane.waitForVisibleNode(kind: .folder, title: "Old")
        await pane.tree.expandAndWait(old.id)
        try await eventuallyOnMain("the subfolders are shown") { pane.outlineView.numberOfRows > 30 }
        pane.select(nodeID: old.id)
        pane.outlineView.layoutSubtreeIfNeeded()
        let clip = pane.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: 120))
        pane.scrollView.reflectScrolledClipView(clip)
        try await eventuallyOnMain("watching") { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents") > 0 }
        fixture.fileSystem.move(fixture.home + "/Documents/Old", to: fixture.home + "/Documents/New")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [fixture.url("Documents/New")], removed: [fixture.url("Documents/Old")]),
                                          in: fixture.home + "/Documents")
        try await fixture.advance(until: "the rename arrives") { pane.tree.children(of: documents.id).map(\.title).contains("New") }
        try await eventuallyOnMain("the renamed row stays selected") { pane.selectedNode?.title == "New" }
        let renamed = try #require(pane.selectedNode)
        // The renamed folder lists its subfolders again; the scroll position comes back with them.
        try await fixture.advance(until: "the subfolders are back") { pane.tree.children(of: renamed.id).count == 30 }
        #expect(pane.tree.isExpanded(renamed.id), "its expansion is kept")
        #expect(pane.outlineView.isItemExpanded(pane.rowObject(renamed.id)))
        #expect(pane.scrollView.contentView.bounds.origin.y == 120, "the scroll position is kept")
        #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Documents", "no navigation")
    }

    // MARK: MAC-G092 · Services

    @Test func folderRowsAreServicesRequestorsAndTheMacAdditionsSwitchGovernsAppKitsServices() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane()
        let outline = pane.outlineView
        let downloads = try pane.visibleNode(kind: .pin, title: "Downloads")
        pane.select(nodeID: downloads.id)
        #expect(outline.validRequestor(forSendType: .fileURL, returnType: nil) as AnyObject? === outline)
        #expect(outline.validRequestor(forSendType: .string, returnType: nil) as AnyObject? === outline)
        #expect(outline.validRequestor(forSendType: .fileURL, returnType: .string) as AnyObject? !== outline, "services that return data are not offered")
        // What a service receives: the folder's URL, its path in the legacy type and as text.
        let pasteboard = fixture.testPasteboard.pasteboard
        #expect(outline.writeSelection(to: pasteboard, types: NavigationOutlineView.servicesSendTypes))
        let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL]
        #expect(urls?.map(\.lastPathComponent) == ["Downloads"])
        #expect((pasteboard.propertyList(forType: NavigationOutlineView.filenamesType) as? [String])?.first?.hasSuffix("/Downloads") == true)
        #expect(pasteboard.string(forType: .string)?.hasSuffix("/Downloads") == true)
        // Virtual rows have no file to hand over.
        pane.select(nodeID: try pane.visibleNode(kind: .home).id)
        #expect(outline.validRequestor(forSendType: .fileURL, returnType: nil) as AnyObject? !== outline)
        // The Mac additions switch also governs the services AppKit appends to context menus.
        pane.showContextMenu(for: downloads, invocation: nil)
        let menu = try #require(pane.lastContextMenu)
        let hasOwnServices = menu.items.contains { $0.hasSubmenu && $0.title == CommandCatalog.title(of: .appServices) }
        #expect(menu.allowsContextMenuPlugIns == !hasOwnServices, "never both the layout's Services ▸ and AppKit's")
        try await fixture.set(false, for: AppSettings.Keys.filesContextMenuMacAdditions)
        pane.showContextMenu(for: downloads, invocation: nil)
        let plain = try #require(pane.lastContextMenu)
        #expect(!plain.allowsContextMenuPlugIns, "without the Mac additions no services")
        #expect(!plain.items.contains { $0.title == CommandCatalog.title(of: .appServices) })
        let probe = NSMenu()
        ChromeContextMenus.applyServicesPolicy(to: probe, macAdditions: true)
        #expect(probe.allowsContextMenuPlugIns)
    }

    // MARK: A11Y-G045 · Keyboard menus on nodes

    @Test func theKeyboardOpensANodesMenuAtItsRow() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane()
        let host = try #require(pane.view.window)
        host.makeFirstResponder(pane.outlineView)
        let downloads = try pane.visibleNode(kind: .pin, title: "Downloads")
        pane.select(nodeID: downloads.id)
        let row = pane.outlineView.rect(ofRow: try pane.visibleRow(of: downloads))
        let anchor = ContextMenuPresenter.keyboardAnchor(for: row, in: pane.outlineView)
        let chords: [(String, () -> Void)] = [
            ("⇧⌘M", { _ = pane.handleKeyEquivalent(Events.key(0x2E, characters: "m", modifiers: [.shift, .command], window: host)) }),
            ("⇧F10", { _ = pane.press(ChromeKeyCode.f10, characters: "\u{F70D}", modifiers: [.shift]) }),
            ("Menu key", { _ = pane.press(ChromeKeyCode.menu) }),
            ("⌃↩", { _ = pane.press(ChromeKeyCode.returnKey, characters: "\r", modifiers: [.control]) }),
            ("VoiceOver", { _ = pane.outlineView.accessibilityPerformShowMenu() }),
        ]
        for (name, send) in chords {
            let before = fixture.popper.menus.count
            send()
            try await eventuallyOnMain("\(name) opens the menu") { fixture.popper.menus.count > before }
            #expect(pane.lastContextMenuSource?.context.clickedLocation == downloads.location, "\(name): the focused node's menu")
            #expect(fixture.popper.highlightedFirstItem.last == true, "\(name): the first item is highlighted")
            let placement = try #require(fixture.popper.placements.last ?? nil, "\(name): at the row")
            #expect(placement.view === pane.outlineView)
            #expect(placement.location == anchor)
        }
        let opened = try #require(downloads.location)
        #expect(window(of: pane)?.activeTab?.location.isSameLocation(as: opened) != true, "⌃↩ opened the menu, it did not open the node")
        #expect(fixture.log.last(.fileOpen) == nil)
    }

    private func window(of pane: NavigationPaneViewController) -> WindowModel? { pane.windowModel }
}
