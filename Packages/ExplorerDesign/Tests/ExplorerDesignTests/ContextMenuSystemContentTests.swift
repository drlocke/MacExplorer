import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

/// CMD-273, MAC-G092, OPS-096: what AppKit adds to the context menus (Import from iPhone or
/// iPad ▸, the system Services) and the one order of New ▸ with templates.
@Suite(.limitedConcurrency, .timeLimit(.minutes(1)))
@MainActor
struct ContextMenuSystemContentTests {
    func builder(_ options: ContextMenuLayout.Options = .init()) -> ContextMenuBuilder {
        ContextMenuBuilder(configuration: .init(options: options, modifierFlags: { [] }))
    }

    // MARK: CMD-273

    @Test func importFromIPhoneOrIPadNeedsNoAppProvider() throws {
        let target = ContextMenuTarget(kind: .folderBackground, facts: [.continuityCameraAvailable])
        let content = builder().content(for: target, commands: FakeCommandSource())
        #expect(content.commandIDs.contains(.imageImportFromDevice))
        let menu = builder().makeMenu(for: target, commands: FakeCommandSource())
        let item = try #require(menu.items.first { $0.identifier == NSMenuItem.importFromDeviceIdentifier })
        #expect(item.title == CommandCatalog.title(of: .imageImportFromDevice))
        // AppKit fills the submenu with the devices' Continuity Camera items: the menu keeps it
        // empty and never puts its own placeholder there.
        let submenu = try #require(item.submenu)
        #expect(submenu.delegate == nil)
        #expect(submenu.items.isEmpty)
        (menu as? ContextMenu)?.fillDynamicSections()
        #expect(menu.items.contains { $0.identifier == NSMenuItem.importFromDeviceIdentifier })
        #expect(submenu.items.isEmpty)
        LocalizationOverride.$language.withValue("en") { #expect(CommandCatalog.title(of: .imageImportFromDevice) == "Import from iPhone or iPad") }
        LocalizationOverride.$language.withValue("de") { #expect(CommandCatalog.title(of: .imageImportFromDevice) == "Von iPhone oder iPad importieren") }

        // Without Continuity Camera there is no such item.
        let without = builder().makeMenu(for: ContextMenuTarget(kind: .folderBackground), commands: FakeCommandSource())
        #expect(!without.items.contains { $0.identifier == NSMenuItem.importFromDeviceIdentifier })
    }

    // MARK: MAC-G092

    @Test(arguments: [ContextMenuLayout.TargetKind.file, .multipleItems, .folder, .folderBackground])
    func theSystemServicesFollowTheMacAdditions(kind: ContextMenuLayout.TargetKind) {
        let target = ContextMenuTarget(kind: kind, itemCount: kind == .multipleItems ? 2 : (kind == .folderBackground ? 0 : 1))
        #expect(builder().makeMenu(for: target, commands: FakeCommandSource()).allowsContextMenuPlugIns)
        #expect(!builder(.init(macAdditions: false)).makeMenu(for: target, commands: FakeCommandSource()).allowsContextMenuPlugIns)
        // A menu with its own Services ▸ does not get AppKit's a second time.
        var sections = ContextMenuDynamicSections()
        sections.services = { _ in [.item(DynamicMenuItem(title: "Service", payload: MenuPayload(identifier: "s")))] }
        let own = builder().makeMenu(for: target, commands: FakeCommandSource(), sections: sections)
        if builder().content(for: target, commands: FakeCommandSource(), sections: sections).commandIDs.contains(.appServices) {
            #expect(!own.allowsContextMenuPlugIns)
        }
    }

    // MARK: CMD-282

    @Test func aDisabledItemExplainsItselfInItsToolTip() throws {
        let source = FakeCommandSource()
        let reason = "Windows virtual hard disks can’t be mounted on a Mac."
        source.states[.fileOpen] = MenuItemState(isEnabled: false, toolTip: reason)
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .file, itemCount: 1), commands: source)
        let item = try #require(menu.items.first { $0.identifier?.rawValue == CommandID.fileOpen.rawValue })
        #expect(!item.isEnabled)
        #expect(item.toolTip == reason)
        // Items without a reason have no tooltip.
        let copy = try #require(menu.items.first { $0.identifier?.rawValue == CommandID.editCopy.rawValue })
        #expect(copy.toolTip == nil)
    }

    // MARK: OPS-096

    private func newMenuTitles(language: String) throws -> [String] {
        try LocalizationOverride.$language.withValue(language) {
            let source = FakeCommandSource()
            source.states[.fileNewHardLink] = .hidden
            var sections = ContextMenuDynamicSections()
            let word = language == "de" ? "Microsoft Word-Dokument" : "Microsoft Word Document"
            let pages = language == "de" ? "Pages-Dokument" : "Pages Document"
            sections.providers[.templates] = { _ in
                [.item(DynamicMenuItem(title: pages, payload: MenuPayload(identifier: "pages"))),
                 .item(DynamicMenuItem(title: word, payload: MenuPayload(identifier: "word")))]
            }
            let menu = builder().makeMenu(for: ContextMenuTarget(kind: .folderBackground), commands: source, sections: sections)
            let new = try #require(menu.items.first { $0.identifier?.rawValue == CommandID.fileNewMenu.rawValue })
            let submenu = try #require(new.submenu)
            submenu.delegate?.menuNeedsUpdate?(submenu)
            return submenu.items.map { $0.isSeparatorItem ? "—" : $0.title.replacingOccurrences(of: "\u{00A0}", with: " ") }
        }
    }

    @Test func newListsTheTemplatesInOneOrderWithTheFixedDocuments() throws {
        let english = try newMenuTitles(language: "en")
        let englishGroups = english.split(separator: "—").map(Array.init)
        #expect(englishGroups.count >= 2)
        #expect(englishGroups.first?.contains("Alias…") == true)
        #expect(englishGroups.first?.contains("Symbolic Link…") == true)
        #expect(englishGroups[1] == ["Bitmap Image", "Compressed (zipped) Folder", "Microsoft Word Document", "Pages Document",
                                     "Rich Text Document", "Text Document"])
        let german = try newMenuTitles(language: "de")
        let germanGroups = german.split(separator: "—").map(Array.init)
        #expect(germanGroups[1] == ["Bitmapbild", "Microsoft Word-Dokument", "Pages-Dokument", "RTF-Dokument", "Textdokument", "ZIP-komprimierter Ordner"])
    }

    @Test func equalTitlesKeepTheFixedItemFirst() {
        let fixed = NSMenuItem(title: "Text Document", action: nil, keyEquivalent: "")
        let template = NSMenuItem(title: "Text Document", action: nil, keyEquivalent: "")
        let earlier = NSMenuItem(title: "Bitmap Image", action: nil, keyEquivalent: "")
        let accented = NSMenuItem(title: "Éditeur", action: nil, keyEquivalent: "")
        let order = ContextMenuController.mergedOrder([fixed, earlier, template, accented])
        #expect(order.map(\.title) == ["Bitmap Image", "Éditeur", "Text Document", "Text Document"])
        #expect(order[2] === fixed)
        #expect(order[3] === template)
    }
}

/// NAV-019, OPS-024 (D-74): the drop captions in both languages.
@Suite(.limitedConcurrency, .timeLimit(.minutes(1)))
struct DropCaptionWordingTests {
    @Test func theCaptionsUseTheGermanWindowsWordOrder() {
        LocalizationOverride.$language.withValue("en") {
            #expect(DropDescription(operation: .move, destinationName: "Users").text == "Move to “Users”")
            #expect(DropDescription(operation: .copy, destinationName: "Users").text == "Copy to “Users”")
            #expect(DropDescription(operation: .createAlias, destinationName: "Users").text == "Create Alias in “Users”")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(DropDescription(operation: .move, destinationName: "Users").text == "Nach „Users“ verschieben")
            #expect(DropDescription(operation: .copy, destinationName: "Users").text == "Nach „Users“ kopieren")
            #expect(DropDescription(operation: .createAlias, destinationName: "Users").text == "Alias in „Users“ erstellen")
        }
    }
}
