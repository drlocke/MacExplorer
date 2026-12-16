import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Navigation-pane criteria of the second acceptance round: renaming a volume in its row
/// (PANE-031, DEV-016), the Quick Look panel following the tree (MAC-G001) and ⌃-click menus on
/// rows (A11Y-G113).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneRoundTwoTests {
    /// A pane with a renamable USB drive and a drive whose label cannot change.
    private func volumePane(_ fixture: ChromeFixture) async throws -> (WindowModel, ExplorerWindowController, NavigationPaneViewController, VolumeRenameRecorder) {
        try await fixture.mountVolume(name: "USB", mountPoint: "/Volumes/USB", uuid: "USB")
        fixture.installPaneHandlers()
        let recorder = VolumeRenameRecorder(app: fixture.app)
        let (window, controller) = try await fixture.paneWindow(at: "Documents")
        let pane = controller.panes.navigationPane
        pane.setActive(true)
        await pane.tree.waitUntilReady()
        try await fixture.advance(until: "the drive root") { pane.tree.rootNodes.contains { $0.kind == .volume } }
        _ = try await pane.waitForVisibleNode(kind: .volume, title: "USB")
        return (window, controller, pane, recorder)
    }

    // MARK: PANE-031, DEV-016 · Rename Volume…

    @Test func f2OnAVolumeRowEditsItsLabelAndTheCommitRenamesTheVolume() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, pane, recorder) = try await volumePane(fixture)
        let drive = try pane.visibleNode(kind: .volume, title: "USB")
        pane.select(nodeID: drive.id)
        #expect(pane.volumeRenameState(drive).isEnabled)
        #expect(controller.renameSelectedNavigationNode(), "the row's editor opens for the volume")
        #expect(pane.renamingNodeID == drive.id)
        let field = try #require(pane.activeRenameField)
        #expect(field.stringValue == "USB", "the editor shows the volume's label")
        pane.fileNameTextField(field, didEndEditing: "BACKUP", with: .commit)
        try await eventuallyOnMain("the commit performs Rename with the typed name") { !recorder.calls.isEmpty }
        let call = try #require(recorder.calls.last)
        #expect(call.payload == .string("BACKUP"))
        #expect(call.surface == .contextMenu)
        #expect(call.targetKind == .navigationRemovableVolume || call.targetKind == .navigationInternalVolume)
        #expect(call.clickedItem?.url.chromePath == "/Volumes/USB")
        #expect(pane.renamingNodeID == nil)
        // ⎋ renames nothing.
        #expect(controller.renameSelectedNavigationNode())
        let again = try #require(pane.activeRenameField)
        pane.fileNameTextField(again, didEndEditing: "OTHER", with: .cancel)
        await fixture.settle()
        #expect(recorder.calls.count == 1)
        // The unchanged label renames nothing either.
        #expect(controller.renameSelectedNavigationNode())
        pane.fileNameTextField(try #require(pane.activeRenameField), didEndEditing: "USB", with: .commit)
        await fixture.settle()
        #expect(recorder.calls.count == 1)
    }

    @Test func renameVolumeFromTheRowMenuAndF2EditTheClickedRow() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, _, pane, recorder) = try await volumePane(fixture)
        let drive = try pane.visibleNode(kind: .volume, title: "USB")
        // The row's menu item reads Rename Volume… and opens the row's editor.
        pane.showContextMenu(for: drive, invocation: nil)
        let source = try #require(pane.lastContextMenuSource)
        let state = source.state(for: .fileRename)
        #expect(state.isEnabled)
        #expect(source.perform(.fileRename, commandPayload: nil))
        #expect(pane.renamingNodeID == drive.id)
        pane.fileNameTextField(try #require(pane.activeRenameField), didEndEditing: "", with: .cancel)
        // F2 with the tree focused.
        pane.select(nodeID: drive.id)
        #expect(pane.press(0x78))
        #expect(pane.renamingNodeID == drive.id)
        pane.fileNameTextField(try #require(pane.activeRenameField), didEndEditing: "Archive", with: .commit)
        try await eventuallyOnMain { recorder.calls.last?.payload == .string("Archive") }
    }

    @Test func aVolumeWhoseLabelCannotChangeOpensNoEditor() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, pane, recorder) = try await volumePane(fixture)
        let drive = try pane.visibleNode(kind: .volume, title: "USB")
        // The drive commands refuse the volume (network or read-only).
        fixture.app.commands.register(BlockCommandHandler([.fileRename], state: { _, context in
            context.targetKind == .navigationRemovableVolume || context.targetKind == .navigationInternalVolume ? .disabled : .enabled
        }, perform: { _, _ in .performed }))
        pane.select(nodeID: drive.id)
        #expect(!pane.volumeRenameState(drive).isEnabled)
        #expect(!controller.renameSelectedNavigationNode())
        #expect(pane.renamingNodeID == nil)
        #expect(!pane.press(0x78) || pane.renamingNodeID == nil)
        #expect(pane.renamingNodeID == nil)
        #expect(recorder.calls.isEmpty)
    }

    // MARK: MAC-G001 · Quick Look follows the tree

    @Test func spaceOnARowPreviewsTheRowsFolderAndThePanelFollowsTheSelection() async throws {
        let fixture = try await ChromeFixture.make()
        let panel = FakeQuickLookPanel()
        fixture.dependencies.quickLookPanelProvider = { panel }
        fixture.dependencies.visibleQuickLookPanel = { panel.isVisible ? panel : nil }
        fixture.folders(["Documents/Reports"])
        let (_, pane) = try await fixture.navigationPane(at: "Documents")
        let pin = try await pane.waitForVisibleNode(kind: .pin, title: "Downloads")
        pane.select(nodeID: pin.id)
        // Space in the tree previews the row's folder, never the item list's selection.
        #expect(pane.press(ChromeKeyCode.space, characters: " "))
        #expect(panel.isVisible)
        #expect(pane.quickLook.dataSource.snapshot?.items.compactMap(\.url).map(\.chromePath) == [fixture.home + "/Downloads"])
        // The panel asks the responder chain for its controller: the tree takes it over.
        pane.takeQuickLookControl(of: panel)
        #expect(panel.shownURLs.map(\.chromePath) == [fixture.home + "/Downloads"])
        // Another row: the panel shows that row's folder.
        let music = try await pane.waitForVisibleNode(kind: .pin, title: "Music")
        pane.select(nodeID: music.id)
        try await eventuallyOnMain("the panel follows the row") { panel.shownURLs.map(\.chromePath) == [fixture.home + "/Music"] }
        // Space again closes the panel.
        #expect(pane.press(ChromeKeyCode.space, characters: " "))
        #expect(!panel.isVisible)
        // Rows without a folder cannot be previewed.
        let thisMac = try pane.visibleNode(kind: .thisMac)
        #expect(pane.quickLookItem(for: thisMac) == nil)
    }

    @Test func focusMovingIntoTheTreeHandsAnOpenPanelToIt() async throws {
        let fixture = try await ChromeFixture.make()
        let panel = FakeQuickLookPanel()
        fixture.dependencies.quickLookPanelProvider = { panel }
        fixture.dependencies.visibleQuickLookPanel = { panel.isVisible ? panel : nil }
        let (_, pane) = try await fixture.navigationPane(at: "Documents")
        let pin = try await pane.waitForVisibleNode(kind: .pin, title: "Pictures")
        pane.select(nodeID: pin.id)
        // The item list opened the panel; then F6 moves the focus into the tree.
        panel.isVisible = true
        #expect(pane.focusTree())
        try await eventuallyOnMain("the open panel looks for its controller again") { panel.updateControllerCount >= 1 }
        // The panel makes the tree its controller (beginPreviewPanelControl): the row's folder shows.
        pane.takeQuickLookControl(of: panel)
        #expect(panel.shownURLs.map(\.chromePath) == [fixture.home + "/Pictures"])
        #expect(pane.quickLook.hasControl)
    }

    // MARK: A11Y-G019 · Localized names speak in the UI language

    @Test func aLocalizedSystemNameCarriesTheUILanguageAndFileNamesNone() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane(at: "Documents")
        var desktop = try await pane.waitForVisibleNode(kind: .pin, title: "Desktop")
        let cell = try pane.cell(of: desktop)
        let index = try pane.visibleRow(of: desktop)
        // A file name ("Desktop" shown as "Desktop") keeps the voice's own language.
        cell.configure(desktop, context: pane.cellContext(for: desktop, row: index), icons: fixture.icons)
        #expect(cell.titleLanguage == nil)
        // The localized system name "Schreibtisch" for Desktop is spoken in the UI language.
        desktop.item = FileItem(url: desktop.item.url, name: "Desktop", displayName: "Schreibtisch", kind: .folder)
        desktop.title = "Schreibtisch"
        LocalizationOverride.withLanguage("de") {
            cell.configure(desktop, context: pane.cellContext(for: desktop, row: index), icons: fixture.icons)
        }
        #expect(cell.titleLanguage == "de")
        #expect(cell.titleField.stringValue == "Schreibtisch")
    }

    // MARK: A11Y-G113 · ⌃-click on a row

    @Test func controlClickOnARowOpensItsMenuWithoutNavigating() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, pane) = try await fixture.navigationPane(at: "Documents")
        let tab = try #require(window.activeTab)
        let pin = try await pane.waitForVisibleNode(kind: .pin, title: "Music")
        let index = try pane.visibleRow(of: pin)
        let rect = pane.outlineView.rect(ofRow: index)
        let point = pane.outlineView.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        let event = Events.mouse(.leftMouseDown, at: point, in: pane.view.window, modifiers: .control)
        let menus = fixture.popper.menus.count
        // AppKit asks for the menu first (the pane shows the row's menu) and then delivers the
        // ⌃-mouse-down, which neither selects nor opens the row.
        _ = pane.outlineView.menu(for: event)
        pane.outlineView.mouseDown(with: event)
        #expect(fixture.popper.menus.count == menus + 1, "one menu")
        // A ⌃-mouse-down alone (no menu asked first) shows the menu too.
        pane.outlineView.mouseDown(with: Events.mouse(.leftMouseDown, at: point, in: pane.view.window, modifiers: .control))
        #expect(fixture.popper.menus.count == menus + 2)
        await fixture.settle()
        #expect(tab.location.folderURL?.chromePath == fixture.home + "/Documents", "the tab did not navigate")
    }
}
