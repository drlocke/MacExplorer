import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// CMD-278, MAC-G092, CMD-273: item facts that need lookups are known when the menu opens, the
/// system Services follow the Mac additions, and Import from iPhone or iPad is in the
/// background menu.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ContextMenuFactsTests {
    private func menuItem(_ menu: NSMenu?, _ command: CommandID) -> NSMenuItem? {
        guard let menu else { return nil }
        for item in menu.items {
            if item.identifier?.rawValue == command.rawValue { return item }
            if let found = menuItem(item.submenu, command) { return found }
        }
        return nil
    }

    @Test func theFirstRightClickOnAUniversalAppOffersRosetta() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/Tool.app", kind: .package)
        fixture.files(["notes.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        let facts = fixture.app.itemFacts
        facts.isAppleSilicon = true
        // The bundle check takes a while (it reads the app's executable off the main actor).
        facts.isUniversalApplication = { _ in
            try? await Task.sleep(for: .milliseconds(80))
            return true
        }
        try fixture.rightClick(onNameOf: "Tool.app")
        #expect(fixture.selectedNames == ["Tool.app"])
        let menus = fixture.context.menus
        try await eventuallyOnMain("the menu opens once the facts are known") { fixture.popper.menus.count == 1 }
        #expect(menus.lastTarget?.facts.contains(.universalAppOnAppleSilicon) == true)
        #expect(menuItem(fixture.popper.lastMenu, .toolsOpenUsingRosetta) != nil, "Open Using Rosetta is on the first menu")

        // A plain file's menu opens at once.
        try fixture.rightClick(onNameOf: "notes.txt")
        #expect(fixture.popper.menus.count == 2)
        #expect(menuItem(fixture.popper.lastMenu, .toolsOpenUsingRosetta) == nil)
    }

    @Test func aHangingLookupNeverKeepsTheMenuClosed() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/Slow.app", kind: .package)
        try await fixture.open("Documents")
        let facts = fixture.app.itemFacts
        facts.isAppleSilicon = true
        facts.isUniversalApplication = { _ in
            try? await Task.sleep(for: .seconds(30))
            return true
        }
        let clock = ContinuousClock()
        let start = clock.now
        try fixture.rightClick(onNameOf: "Slow.app")
        try await eventuallyOnMain("the menu opens after the bound") { fixture.popper.menus.count == 1 }
        #expect(clock.now - start < .seconds(5))
        #expect(menuItem(fixture.popper.lastMenu, .toolsOpenUsingRosetta) == nil)
    }

    @Test func aNewerRightClickSupersedesAWaitingMenu() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/Tool.app", kind: .package)
        fixture.files(["notes.txt"], in: "Documents")
        try await fixture.open("Documents")
        let facts = fixture.app.itemFacts
        facts.isAppleSilicon = true
        facts.isUniversalApplication = { _ in
            try? await Task.sleep(for: .milliseconds(200))
            return true
        }
        try fixture.rightClick(onNameOf: "Tool.app")
        try fixture.rightClick(onNameOf: "notes.txt")
        #expect(fixture.popper.menus.count == 1)
        try await Task.sleep(for: .milliseconds(400))
        #expect(fixture.popper.menus.count == 1, "the app's menu was dropped")
        #expect(fixture.context.menus.lastTarget?.kind == .file)
    }

    // MARK: MAC-G092

    @Test func itemAndBackgroundMenusGetTheSystemServicesOnlyWithTheMacAdditions() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["notes.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        let background = NSPoint(x: 30, y: fixture.outline.rect(ofRow: fixture.outline.numberOfRows - 1).maxY + 60)

        try fixture.rightClick(onNameOf: "notes.txt")
        #expect(fixture.context.menus.lastTarget?.kind == .file)
        #expect(fixture.popper.lastMenu?.allowsContextMenuPlugIns == true)
        fixture.outline.rightMouseDown(with: fixture.mouse(.rightMouseDown, at: background))
        #expect(fixture.context.menus.lastTarget?.kind == .folderBackground)
        #expect(fixture.popper.lastMenu?.allowsContextMenuPlugIns == true)
        // The empty part of a row is empty space too (CMD-273): the background menu.
        fixture.outline.rightMouseDown(with: fixture.mouse(.rightMouseDown, at: try #require(fixture.emptyRowPoint(of: "notes.txt"))))
        #expect(fixture.context.menus.lastTarget?.kind == .folderBackground)

        try await fixture.set(false, for: AppSettings.Keys.filesContextMenuMacAdditions)
        try fixture.rightClick(onNameOf: "notes.txt")
        #expect(fixture.context.menus.lastTarget?.kind == .file)
        #expect(fixture.popper.lastMenu?.allowsContextMenuPlugIns == false)
        fixture.outline.rightMouseDown(with: fixture.mouse(.rightMouseDown, at: background))
        #expect(fixture.context.menus.lastTarget?.kind == .folderBackground)
        #expect(fixture.popper.lastMenu?.allowsContextMenuPlugIns == false)
    }

    // MARK: CMD-273

    @Test func theBackgroundMenuOffersImportFromIPhoneOrIPad() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["notes.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.app.dispatcher.environmentFacts = { [.continuityCameraAvailable] }
        let menus = fixture.context.menus
        let view = try #require(fixture.context.surface?.itemView)
        menus.presentKind(.folderBackground, invocation: .keyboard(anchorRect: NSRect(x: 10, y: 10, width: 1, height: 1), modifierFlags: []), in: view)
        let menu = try #require(fixture.popper.lastMenu)
        let item = try #require(menu.items.first { $0.identifier == NSMenuItem.importFromDeviceIdentifier })
        #expect(item.title == CommandCatalog.title(of: .imageImportFromDevice))
        #expect(item.submenu != nil)
        LocalizationOverride.$language.withValue("en") { #expect(CommandCatalog.title(of: .imageImportFromDevice) == "Import from iPhone or iPad") }
        LocalizationOverride.$language.withValue("de") { #expect(CommandCatalog.title(of: .imageImportFromDevice) == "Von iPhone oder iPad importieren") }
    }
}

/// CMD-282: the handler's tooltip (why Mount is unavailable for a .vhd) reaches the menu item.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct MenuToolTipTests {
    @Test func theHandlersToolTipReachesTheMenuState() {
        let state = DispatcherCommandSource.menuState(CommandState(isEnabled: false, toolTip: "Windows virtual hard disks can’t be mounted on a Mac."))
        #expect(!state.isEnabled)
        #expect(state.toolTip == "Windows virtual hard disks can’t be mounted on a Mac.")
        #expect(DispatcherCommandSource.menuState(.enabled).toolTip == nil)
    }

    /// MAC-G024: the colour of a favourite tag reaches the circle of the Tags row.
    @Test func theTagColourReachesTheMenuState() {
        #expect(DispatcherCommandSource.menuState(CommandState(title: .text("Red"), tagColor: .red)).tagColor == .red)
        #expect(DispatcherCommandSource.menuState(.enabled).tagColor == nil)
    }
}
