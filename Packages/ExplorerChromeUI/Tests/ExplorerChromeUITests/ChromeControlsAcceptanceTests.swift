import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Acceptance criteria of the chrome's controls: Delete in the Trash (CMD-001), keyboard menus
/// of breadcrumb segments and command-bar buttons (CMD-336, A11Y-G045), target sizes and borders
/// of the breadcrumb chevrons (A11Y-G066, A11Y-G091), Up into a traverse-only folder (NAV-G024)
/// and operations that outlive their window (TAB-045).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct ChromeControlsAcceptanceTests {
    private func addressBar(_ fixture: ChromeFixture, at path: String) async throws -> (WindowModel, AddressBarView, NSWindow) {
        fixture.fileSystem.addFolder(fixture.home + "/" + path)
        let window = try await fixture.openWindow(at: path)
        let bar = AddressBarView(windowModel: window, dependencies: fixture.dependencies)
        let host = fixture.host(bar, size: NSSize(width: 900, height: 28))
        bar.update()
        bar.layoutSubtreeIfNeeded()
        bar.breadcrumb.layoutSubtreeIfNeeded()
        return (window, bar, host)
    }

    // MARK: CMD-001 · Delete in the Trash

    @Test func inTheTrashTheDeleteButtonDeletesPermanently() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let trashed = FileItem(url: URL(filePath: fixture.root + "/.Trash/old.txt"), kind: .file, typeDescription: "Text", size: 10)
        fixture.serve(.trash, items: [trashed])
        // FileCommands: Move to Trash is unavailable in the Trash, Delete Permanently is not.
        fixture.log.states[.fileMoveToTrash] = .disabled
        fixture.log.states[.fileDeletePermanently] = .enabled
        let window = try await fixture.openWindow(at: .trash)
        try await eventuallyOnMain("listed") { window.activeTab?.contents.counts.visible == 1 }
        try fixture.select(["old.txt"], in: window.activeTab)
        let bar = CommandBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 1_400, height: CommandBarView.height))
        LocalizationOverride.withLanguage("en") { bar.update() }
        bar.layoutSubtreeIfNeeded()
        let delete = try #require(bar.buttons[.fileMoveToTrash])
        #expect(delete.isEnabled, "Delete stays available in the Trash")
        #expect(delete.labelText == LocalizationOverride.withLanguage("en") { CommandBarLayout.label(for: .fileMoveToTrash, title: nil) })
        #expect(delete.toolTip?.hasPrefix(LocalizationOverride.withLanguage("en") {
            AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .fileDeletePermanently))
        }) == true)
        delete.primaryAction?([])
        try await eventuallyOnMain("Delete deletes permanently") { fixture.log.last(.fileDeletePermanently) != nil }
        #expect(fixture.log.last(.fileMoveToTrash) == nil)
        #expect(fixture.log.last(.fileDeletePermanently)?.surface == .commandBar)
        #expect(CommandBarView.effectiveCommand(of: .fileMoveToTrash, in: fixture.app.dispatcher.context(for: window, surface: .commandBar)) == .fileDeletePermanently)
    }

    // MARK: CMD-336, A11Y-G045 · Keyboard menus of breadcrumb segments

    @Test func theKeyboardOpensTheFocusedSegmentsMenuAtTheSegment() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.accessibility.change { $0.fullKeyboardAccessEnabled = true }
        let (_, bar, host) = try await addressBar(fixture, at: "Documents/Inner")
        let documents = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "Documents" })
        #expect(host.makeFirstResponder(documents))
        let anchor = ContextMenuPresenter.keyboardAnchor(for: documents.bounds, in: documents)
        let chords: [(String, () -> Void)] = [
            ("⇧⌘M", { _ = documents.performKeyEquivalent(with: Events.key(0x2E, characters: "m", modifiers: [.shift, .command], window: host)) }),
            ("⇧F10", { documents.keyDown(with: Events.key(ChromeKeyCode.f10, characters: "\u{F70D}", modifiers: [.shift], window: host)) }),
            ("Menu key", { documents.keyDown(with: Events.key(ChromeKeyCode.menu, window: host)) }),
            ("⌃↩", { documents.keyDown(with: Events.key(ChromeKeyCode.returnKey, characters: "\r", modifiers: [.control], window: host)) }),
            ("VoiceOver", { _ = documents.accessibilityPerformShowMenu() }),
        ]
        for (name, send) in chords {
            let before = fixture.popper.menus.count
            send()
            #expect(fixture.popper.menus.count == before + 1, "\(name) opens the segment menu")
            #expect(bar.menus.lastSource?.context.clickedLocation == documents.segment.location, "\(name): the focused segment's menu")
            #expect(fixture.popper.highlightedFirstItem.last == true)
            let placement = try #require(fixture.popper.placements.last ?? nil, "\(name): at the segment")
            #expect(placement.view === documents)
            #expect(placement.location == anchor)
        }
        #expect(window(of: bar)?.activeTab?.location.folderURL?.lastPathComponent == "Inner", "⌃↩ opened the menu, it did not navigate")
    }

    private func window(of bar: AddressBarView) -> WindowModel? { bar.windowModel }

    // MARK: A11Y-G045 · Keyboard menus of command-bar buttons

    @Test func theKeyboardOpensTheCommandBarMenuAtTheFocusedButton() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let (_, controller) = try await fixture.paneWindow()
        let bar = controller.panes.commandBar
        bar.layoutSubtreeIfNeeded()
        let copy = try #require(bar.buttons[.editCopy])
        let host = try #require(controller.window)
        #expect(host.makeFirstResponder(copy))
        let anchor = ContextMenuPresenter.keyboardAnchor(for: bar.convert(copy.bounds, from: copy), in: bar)
        let chords: [(String, () -> Void)] = [
            ("⇧⌘M", { _ = controller.showContextMenuForFocusedElement() }),
            ("⇧F10", { copy.keyDown(with: Events.key(ChromeKeyCode.f10, characters: "\u{F70D}", modifiers: [.shift], window: host)) }),
            ("Menu key", { copy.keyDown(with: Events.key(ChromeKeyCode.menu, window: host)) }),
            ("⌃↩", { copy.keyDown(with: Events.key(ChromeKeyCode.returnKey, characters: "\r", modifiers: [.control], window: host)) }),
            ("VoiceOver", { _ = copy.accessibilityPerformShowMenu() }),
        ]
        for (name, send) in chords {
            let before = fixture.popper.menus.count
            send()
            #expect(fixture.popper.menus.count == before + 1, "\(name) opens the command bar's menu")
            #expect(fixture.popper.lastMenu?.item(forCommand: .viewCustomizeCommandBar) != nil, "\(name): the command bar's menu")
            #expect(fixture.popper.highlightedFirstItem.last == true)
            let placement = try #require(fixture.popper.placements.last ?? nil, "\(name): at the button")
            #expect(placement.view === bar)
            #expect(placement.location == anchor)
        }
        #expect(fixture.log.last(.editCopy) == nil, "⌃↩ did not run Copy")
        // A ▾ button's Show Menu opens its own menu.
        let sort = try #require(bar.buttons[.sortMenu])
        let before = fixture.popper.menus.count
        #expect(sort.accessibilityPerformShowMenu())
        try await eventuallyOnMain("the Sort ▾ menu") { fixture.popper.menus.count > before }
    }

    // MARK: A11Y-G066, A11Y-G091 · Breadcrumb chevrons

    @Test func chevronsHaveTwentyPointTargetsAndBordersWithShowBorders() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar, _) = try await addressBar(fixture, at: "Documents/Inner/Deep")
        let breadcrumb = bar.breadcrumb
        let chevrons = breadcrumb.chevronViews.filter { !$0.isHidden && $0.isInteractive } + [breadcrumb.rootChevron].filter { !$0.isHidden }
        #expect(!chevrons.isEmpty)
        for chevron in chevrons {
            #expect(chevron.frame.width >= Metrics.minimumHitTarget && chevron.frame.height >= Metrics.minimumHitTarget, "hit area \(chevron.frame)")
            let frame = chevron.accessibilityFrame()
            #expect(frame.width >= Metrics.minimumHitTarget && frame.height >= Metrics.minimumHitTarget, "accessibility frame \(frame)")
            #expect(breadcrumb.hitTest(breadcrumb.convert(NSPoint(x: chevron.frame.midX, y: chevron.frame.midY), to: breadcrumb.superview)) === chevron)
        }
        // Show Borders draws a 1-pt border around the icon-only chevrons, live.
        let chevron = try #require(chevrons.first)
        func pixels() throws -> Data {
            let rep = try #require(chevron.bitmapImageRepForCachingDisplay(in: chevron.bounds))
            chevron.cacheDisplay(in: chevron.bounds, to: rep)
            return Data(bytes: try #require(rep.bitmapData), count: rep.bytesPerRow * rep.pixelsHigh)
        }
        #expect(!chevron.showsBorder)
        let plain = try pixels()
        fixture.accessibility.change { $0.showBorders = true }
        try await eventuallyOnMain("Show Borders reaches the chevrons") { chevrons.allSatisfy(\.showsBorder) }
        #expect(try pixels() != plain, "a border is drawn")
        fixture.accessibility.change { $0.showBorders = false }
        try await eventuallyOnMain("and goes again") { chevrons.allSatisfy { !$0.showsBorder } }
        #expect(try pixels() == plain)
    }

    // MARK: NAV-G024 · Up into a traverse-only folder

    @Test func upFromAChildShowsTheTraverseOnlyFolderItself() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        fixture.fileSystem.addFile(fixture.home + "/t/known/file.txt")
        fixture.fileSystem.setAccessClass(.traverseOnly, for: fixture.home + "/t")
        let window = try await fixture.openWindow(at: "t/known")
        let tab = try #require(window.activeTab)
        let (_, bar, _) = try await addressBar(fixture, at: "Documents")
        _ = bar
        _ = await tab.goUp()
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.location.folderURL?.chromePath == fixture.home + "/t", "Up never skips the folder")
        try await eventuallyOnMain("the traverse-only state") { tab.directory?.accessClass == .traverseOnly }
        #expect(!fixture.dialogs.callNames.contains("showAlert"))
        let status = StatusBarView(windowModel: window, dependencies: fixture.dependencies)
        #expect(LocalizationOverride.withLanguage("en") { status.update(); return status.itemCountLabel.stringValue } == "No access")
        let loader = SubfolderMenuLoader(app: fixture.app)
        #expect(await loader.load(URL(filePath: fixture.home + "/t"), showsHidden: false) == .contentsNotVisible, "its chevron reads Contents not visible")
    }

    // MARK: TAB-045 · Operations outlive their window

    @Test func aCopyStartedFromAWindowContinuesAfterTheWindowCloses() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["big.iso"])
        fixture.folders(["Backup"])
        let window = try await fixture.openWindow(at: "Documents")
        let controller = fixture.makeController(window)
        let origin = OperationOrigin(windowID: window.id, tabID: window.activeTab?.id, selectsResults: true, renamesResult: false)
        let job = await fixture.app.operations.submit(.copy(sources: [fixture.url("Documents/big.iso")], destination: fixture.url("Backup")), origin: origin)
        let id = try #require(job)
        try await eventuallyOnMain("the copy runs") { fixture.app.operations.activeJobs.contains { $0.id == id } }
        #expect(controller.windowShouldClose(try #require(controller.window)))
        #expect(!fixture.app.windows.contains { $0 === window })
        await fixture.settle()
        #expect(fixture.app.operations.activeJobs.contains { $0.id == id }, "the copy goes on in File Operations")
        #expect(!fixture.fakes.runner.controlCalls.contains { $0.0 == "cancel" && $0.1 == id })
    }
}
