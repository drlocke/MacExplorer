import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

/// CMD-190, CMD-191, CMD-192, CMD-193, CMD-246, CMD-257, D-68: context menu construction.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ContextMenuBuilderTests {
    static let resolver = EffectiveShortcutResolver(preset: .windows)

    func builder(_ options: ContextMenuLayout.Options = .init(), flags: NSEvent.ModifierFlags = []) -> ContextMenuBuilder {
        ContextMenuBuilder(configuration: .init(options: options, shortcut: { Self.resolver.displayedShortcut(for: $0) },
                                                modifierFlags: { flags }))
    }

    /// Checks the separator invariants of a menu and its submenus.
    func expectCollapsedSeparators(_ menu: NSMenu, _ context: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let items = menu.items.filter { !$0.isHidden }
        #expect(items.first?.isSeparatorItem != true, "leading separator in \(context)", sourceLocation: sourceLocation)
        #expect(items.last?.isSeparatorItem != true, "trailing separator in \(context)", sourceLocation: sourceLocation)
        for (first, second) in zip(items, items.dropFirst()) where first.isSeparatorItem && second.isSeparatorItem {
            Issue.record("double separator in \(context)", sourceLocation: sourceLocation)
        }
        for item in menu.items { if let submenu = item.submenu, submenu.presentationStyle != .palette { expectCollapsedSeparators(submenu, "\(context) ▸ \(item.title)") } }
    }

    // MARK: CMD-190

    @Test(arguments: ContextMenuLayout.TargetKind.allCases)
    func noMenuStartsOrEndsWithASeparatorOrDoublesOne(kind: ContextMenuLayout.TargetKind) {
        let source = FakeCommandSource()
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: kind), commands: source)
        expectCollapsedSeparators(menu, kind.rawValue)
    }

    @Test func separatorsCollapseAfterHandlerStatesHideItems() {
        let source = FakeCommandSource()
        // Hide the whole clipboard group of the file menu.
        for id in [CommandID.editCut, .editCopy, .fileRename, .fileDuplicate] { source.states[id] = .hidden }
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: source)
        expectCollapsedSeparators(menu, "file with hidden clipboard group")
        #expect(menu.item(withTitle: CommandCatalog.title(of: .editCut)) == nil)
    }

    @Test func hiddenItemsAreDroppedAndUnavailableOnesDisabled() throws {
        let source = FakeCommandSource()
        source.states[.fileRename] = .disabled
        source.states[.fileDuplicate] = .hidden
        let content = builder().content(for: ContextMenuTarget(kind: .file), commands: source)
        #expect(content.entry(for: .fileDuplicate) == nil)
        let rename = try #require(content.entry(for: .fileRename))
        #expect(!rename.isEnabled)
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: source)
        let renameItem = try #require(menu.items.first { $0.identifier?.rawValue == "file.rename" })
        #expect(!renameItem.isEnabled)
        #expect(!menu.autoenablesItems)
    }

    @Test func theFirstItemOfTheOpenGroupIsBold() throws {
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        let open = try #require(menu.items.first)
        #expect(open.identifier?.rawValue == "file.open")
        let font = try #require(open.attributedTitle?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        #expect(font.fontDescriptor.symbolicTraits.contains(.bold))
        let cut = try #require(menu.items.first { $0.identifier?.rawValue == "edit.cut" })
        #expect(cut.attributedTitle == nil)
    }

    @Test func itemsShowSymbolsAndKeyEquivalents() throws {
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        let copy = try #require(menu.items.first { $0.identifier?.rawValue == "edit.copy" })
        #expect(copy.image != nil)
        #expect(copy.keyEquivalent == "c")
        #expect(copy.keyEquivalentModifierMask == .command)
    }

    /// macOS 27 hides menu item images unless the item asks for them; every item of a context
    /// menu that has a symbol keeps it visible (also in submenus).
    @Test func symbolsStayVisibleOnMacOS27() {
        for kind: ContextMenuLayout.TargetKind in [.file, .folder, .folderBackground, .multipleItems] {
            let menu = builder().makeMenu(for: ContextMenuTarget(kind: kind), commands: FakeCommandSource())
            var items: [NSMenuItem] = []
            func collect(_ menu: NSMenu) { for item in menu.items { items.append(item); item.submenu.map(collect) } }
            collect(menu)
            let withImages = items.filter { $0.image != nil }
            #expect(!withImages.isEmpty)
            for item in withImages { #expect(item.showsImage, "\(kind) \(item.title)") }
        }
    }

    @Test func fiveTargetsUseCountAwareTitlesInBothLanguages() throws {
        let target = ContextMenuTarget(kind: .multipleItems, itemCount: 5)
        let english = LocalizationOverride.withLanguage("en") { builder().content(for: target, commands: FakeCommandSource()) }
        #expect(english.entry(for: .fileOpen)?.title == "Open 5 Items")
        #expect(english.entry(for: .fileMoveToTrash)?.title == "Move 5 Items to Trash")
        let german = LocalizationOverride.withLanguage("de") { builder().content(for: target, commands: FakeCommandSource()) }
        #expect(german.entry(for: .fileOpen)?.title == "5 Objekte öffnen")
        #expect(german.entry(for: .fileMoveToTrash)?.title == "5 Objekte in den Papierkorb legen")
    }

    @Test func handlerTitleOverridesWin() {
        let source = FakeCommandSource()
        source.states[.filePinToQuickAccess] = MenuItemState(titleOverride: .variant(.alternate))
        let content = LocalizationOverride.withLanguage("en") { builder().content(for: ContextMenuTarget(kind: .folder), commands: source) }
        #expect(content.entry(for: .filePinToQuickAccess)?.title == "Unpin from Quick Access")
        source.states[.fileQuickLook] = MenuItemState(titleOverride: .name("Report.pdf"))
        let named = LocalizationOverride.withLanguage("en") { builder().content(for: ContextMenuTarget(kind: .file), commands: source) }
        #expect(named.entry(for: .fileQuickLook)?.title == "Quick Look “Report.pdf”")
    }

    @Test func dynamicSectionsAreFilledOnlyWhenTheirMenuOpens() throws {
        var calls: [MenuLayout.DynamicSource] = []
        var sections = ContextMenuDynamicSections()
        sections.openWith = { request in
            calls.append(request.source)
            return [.item(DynamicMenuItem(title: "Preview", payload: MenuPayload(identifier: "com.apple.Preview"), isDefault: true))]
        }
        sections.share = { request in
            calls.append(request.source)
            return [.item(DynamicMenuItem(title: "AirDrop", payload: MenuPayload(identifier: "airdrop")))]
        }
        let source = FakeCommandSource()
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: source, sections: sections)
        #expect(calls.isEmpty)
        let openWith = try #require(menu.items.first { $0.identifier?.rawValue == "file.openWith" }?.submenu)
        (menu as? ContextMenu)?.controller?.menuNeedsUpdate(openWith)
        #expect(calls == [.openWithApps])
        let preview = try #require(openWith.items.first)
        #expect(preview.title == "Preview")
        #expect(preview.attributedTitle != nil)
        _ = preview.target?.perform(preview.action, with: preview)
        #expect(source.performed.last?.0 == .fileOpenWith)
        #expect(source.performed.last?.1?.identifier == "com.apple.Preview")
        // Static trailing items stay after the dynamic apps.
        #expect(openWith.items.contains { $0.identifier?.rawValue == "file.chooseAnotherApp" })
    }

    @Test func sectionsWithoutAProviderAreLeftOut() {
        let content = builder().content(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        #expect(content.entry(for: .shareShareMenu) == nil)
        #expect(content.entry(for: .appServices) == nil)
        #expect(content.entry(for: .fileOpenWith) != nil)
    }

    @Test func anEmptyDynamicSubmenuShowsADisabledNone() throws {
        var sections = ContextMenuDynamicSections()
        sections.share = { _ in [] }
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource(), sections: sections)
        let share = try #require(menu.items.first { $0.identifier?.rawValue == "share.shareMenu" }?.submenu)
        (menu as? ContextMenu)?.controller?.menuNeedsUpdate(share)
        #expect(share.items.count == 1)
        #expect(share.items.first?.isEnabled == false)
    }

    @Test func servicesAreTheLastGroupOfItemMenus() throws {
        var sections = ContextMenuDynamicSections()
        sections.services = { _ in [.item(DynamicMenuItem(title: "New Terminal at Folder", payload: MenuPayload(identifier: "terminal")))] }
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .folder), commands: FakeCommandSource(), sections: sections)
        let last = try #require(menu.items.last)
        #expect(last.identifier?.rawValue == "app.services")
        #expect(menu.items[menu.items.count - 2].isSeparatorItem)
        let properties = try #require(menu.items.firstIndex { $0.identifier?.rawValue == "file.properties" })
        #expect(properties < menu.items.count - 1)
    }

    // MARK: CMD-191

    @Test func fullStyleInlinesMoreOptionsBetweenSeparators() throws {
        let compact = builder().content(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        let moreOptions = try #require(compact.entry(for: .fileMoreOptionsMenu))
        #expect(moreOptions.presentation == .submenu)
        let full = builder(.init(style: .full)).content(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        #expect(full.entry(for: .fileMoreOptionsMenu) == nil)
        let print = try #require(full.entries.firstIndex { if case .command(let entry) = $0 { entry.command == .filePrint } else { false } })
        #expect(full.entries[print - 1] == .separator)
        // The style override of ⌥/⇧ secondary clicks opens the full style once.
        let once = builder().content(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource(), style: .full)
        #expect(once.entry(for: .fileMoreOptionsMenu) == nil)
    }

    @Test func noMenuReplacesItself() {
        for kind in ContextMenuLayout.TargetKind.allCases {
            let ids = builder().content(for: ContextMenuTarget(kind: kind), commands: FakeCommandSource()).commandIDs
            #expect(!ids.contains(CommandID("file.showMoreOptions")), "\(kind)")
        }
    }

    // MARK: CMD-192

    @Test func optionAlternatesArePairedWithTheirBase() throws {
        let menu = LocalizationOverride.withLanguage("en") {
            builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        }
        func pair(_ base: String, _ alternate: String) throws {
            let index = try #require(menu.items.firstIndex { $0.identifier?.rawValue == base }, "\(base)")
            let next = menu.items[index + 1]
            #expect(next.identifier?.rawValue == alternate)
            #expect(next.isAlternate)
            #expect(next.keyEquivalent == menu.items[index].keyEquivalent)
            #expect(next.keyEquivalentModifierMask == menu.items[index].keyEquivalentModifierMask.union(.option))
        }
        try pair("file.open", "file.openAndCloseWindow")
        try pair("file.moveToTrash", "file.deletePermanently")
        try pair("edit.copyAsPath", "edit.copyAsPathUnquoted")
        let openWith = try #require(menu.items.firstIndex { $0.identifier?.rawValue == "file.openWith" })
        let alwaysOpenWith = menu.items[openWith + 1]
        #expect(alwaysOpenWith.identifier?.rawValue == "file.alwaysOpenWith")
        #expect(alwaysOpenWith.isAlternate)
        #expect(alwaysOpenWith.submenu != nil)
        let delete = try #require(menu.items.first { $0.identifier?.rawValue == "file.deletePermanently" })
        #expect(delete.title == "Delete Permanently…")
    }

    @Test func germanAlternateTitlesComeFromTheCatalog() throws {
        let menu = LocalizationOverride.withLanguage("de") {
            builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        }
        #expect(menu.items.first { $0.identifier?.rawValue == "file.openAndCloseWindow" }?.title == "Öffnen und Fenster schließen")
        let expected = LocalizationOverride.withLanguage("de") { CommandCatalog.title(of: .fileDeletePermanently) }
        // NSMenuItem stores the German no-break space before "…" as a plain space.
        let shown = menu.items.first { $0.identifier?.rawValue == "file.deletePermanently" }?.title
        #expect(shown == expected.replacingOccurrences(of: "\u{00A0}", with: " "))
        #expect(expected.hasPrefix("Endgültig löschen"))
    }

    @Test func ejectForWindowsIsAnAlternateWithoutKeyEquivalents() throws {
        let target = ContextMenuTarget(kind: .removableVolume, facts: [.fatOrExFAT])
        let menu = builder().makeMenu(for: target, commands: FakeCommandSource())
        let index = try #require(menu.items.firstIndex { $0.identifier?.rawValue == "drive.eject" })
        let alternate = menu.items[index + 1]
        #expect(alternate.identifier?.rawValue == "drive.ejectForWindows")
        #expect(alternate.isAlternate)
        #expect(menu.items[index].keyEquivalent.isEmpty && alternate.keyEquivalent.isEmpty)
        #expect(alternate.keyEquivalentModifierMask == .option)
    }

    @Test func sendToAsksWithTheOptionKeyState() throws {
        var optionHeld: [Bool] = []
        var sections = ContextMenuDynamicSections()
        sections.sendToEntries = { request in
            optionHeld.append(request.isOptionHeld)
            return request.isOptionHeld ? [.item(DynamicMenuItem(title: "Desktop", payload: MenuPayload(identifier: "desktop")))] : []
        }
        let menu = builder(flags: .option).makeMenu(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource(), sections: sections)
        let more = try #require(menu.items.first { $0.identifier?.rawValue == "file.moreOptionsMenu" }?.submenu)
        let sendTo = try #require(more.items.first { $0.identifier?.rawValue == "share.sendToMenu" }?.submenu)
        (menu as? ContextMenu)?.controller?.menuNeedsUpdate(sendTo)
        #expect(optionHeld == [true])
        #expect(sendTo.items.contains { $0.title == "Desktop" })
    }

    @Test func windowsOnlyExtendedVerbsAreNeverOffered() {
        let forbidden = ["powershell", "commandWindow", "linuxShell", "runAsDifferentUser", "newProcess", "portableDevice", "pinToStart"]
        for kind in ContextMenuLayout.TargetKind.allCases {
            let ids = builder().content(for: ContextMenuTarget(kind: kind), commands: FakeCommandSource()).commandIDs.map(\.rawValue)
            for id in ids { #expect(!forbidden.contains { id.localizedCaseInsensitiveContains($0) }, "\(id)") }
        }
    }

    // MARK: CMD-246

    @Test func theDefaultHasNoIconRow() {
        let content = builder().content(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        #expect(content.iconRow.isEmpty)
        #expect(content.entry(for: .editCut) != nil)
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        #expect(ContextMenuBuilder.iconRowItem(in: menu) == nil)
    }

    @Test func theIconRowReplacesTheTextItemsAndSitsOnTop() throws {
        var sections = ContextMenuDynamicSections()
        sections.share = { _ in [] }
        let options = ContextMenuLayout.Options(clipboardCommands: .iconRow)
        let content = LocalizationOverride.withLanguage("en") {
            builder(options).content(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource(), sections: sections)
        }
        #expect(content.iconRow.map(\.command) == [.editCut, .editCopy, .fileRename, .shareShare, .fileMoveToTrash])
        #expect(content.entry(for: .editCut) == nil)
        #expect(content.entry(for: .fileMoveToTrash) == nil)
        #expect(content.iconRow.first?.toolTip == "Cut (⌘X)")
        let menu = builder(options).makeMenu(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource(), sections: sections)
        let row = try #require(ContextMenuBuilder.iconRowItem(in: menu))
        #expect(menu.items.first === row)
        #expect(menu.items[1].isSeparatorItem)
        let palette = try #require(row.submenu)
        #expect(palette.presentationStyle == .palette)
        #expect(palette.items.allSatisfy { $0.image != nil && $0.toolTip != nil && !$0.title.isEmpty })
    }

    @Test func theRowButtonsAreLabelledInEnglishAndGerman() throws {
        var sections = ContextMenuDynamicSections()
        sections.share = { _ in [] }
        let options = ContextMenuLayout.Options(clipboardCommands: .iconRow)
        for (language, titles, labels) in [
            ("en", ["Cut", "Copy", "Rename", "Share…", "Move to Trash"], ["Cut", "Copy", "Rename", "Share", "Move to Trash"]),
            ("de", ["Ausschneiden", "Kopieren", "Umbenennen", "Teilen\u{00A0}…", "In den Papierkorb legen"],
             ["Ausschneiden", "Kopieren", "Umbenennen", "Teilen", "In den Papierkorb legen"]),
        ] {
            let menu = LocalizationOverride.withLanguage(language) {
                builder(options).makeMenu(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource(), sections: sections)
            }
            let palette = try #require(ContextMenuBuilder.iconRowItem(in: menu)?.submenu)
            let normalize = { (text: String) in text.replacingOccurrences(of: "\u{00A0}", with: " ") }
            #expect(palette.items.map { normalize($0.title) } == titles.map(normalize), "\(language)")
            #expect(palette.items.map { $0.image?.accessibilityDescription ?? "" } == labels, "\(language)")
            #expect(palette.items.allSatisfy { $0.toolTip?.hasPrefix(AccessibleControlLabel.removingEllipsis($0.title)) == true }, "\(language)")
        }
    }

    @Test func pasteIsInTheRowOnlyForFoldersAndBackgrounds() {
        let options = ContextMenuLayout.Options(clipboardCommands: .iconRow)
        let folder = builder(options).content(for: ContextMenuTarget(kind: .folder, facts: [.pasteboardHasFiles]), commands: FakeCommandSource())
        #expect(folder.iconRow.map(\.command).contains(.editPaste))
        let background = builder(options).content(for: ContextMenuTarget(kind: .folderBackground), commands: FakeCommandSource())
        #expect(background.iconRow.map(\.command) == [.editPaste])
        let file = builder(options).content(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        #expect(!file.iconRow.map(\.command).contains(.editPaste))
    }

    @Test func insideTheTrashTheRowDeletesPermanently() {
        let options = ContextMenuLayout.Options(clipboardCommands: .iconRow)
        let content = builder(options).content(for: ContextMenuTarget(kind: .trashItem), commands: FakeCommandSource())
        #expect(content.iconRow.map(\.command).contains(.fileDeletePermanently))
        #expect(!content.iconRow.map(\.command).contains(.fileMoveToTrash))
    }

    @Test func theIconRowMovesToTheBottomWhenTheMenuOpensUpwards() throws {
        let options = ContextMenuLayout.Options(clipboardCommands: .iconRow)
        let menu = builder(options).makeMenu(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource(), iconRowAtBottom: true)
        let row = try #require(ContextMenuBuilder.iconRowItem(in: menu))
        #expect(menu.items.last === row)
        #expect(menu.items[menu.items.count - 2].isSeparatorItem)
        ContextMenuBuilder.moveIconRow(in: menu, toBottom: false)
        #expect(menu.items.first === row)
        #expect(menu.items[1].isSeparatorItem)
        #expect(menu.items.last?.isSeparatorItem == false)
        // Opening the menu (dynamic sections filled) keeps the moved row where it is.
        ContextMenuBuilder.moveIconRow(in: menu, toBottom: true)
        (menu as? ContextMenu)?.fillDynamicSections()
        #expect(menu.items.last === row)
        #expect(menu.items.first?.isSeparatorItem == false)
    }

    // MARK: CMD-257

    @Test func macAdditionsAreInTheFileMenu() {
        var sections = ContextMenuDynamicSections()
        sections.services = { _ in [.item(DynamicMenuItem(title: "Service", payload: MenuPayload(identifier: "s")))] }
        let source = FakeCommandSource()
        source.states[.fileToggleFavoriteTag1] = MenuItemState(titleText: "Red", tagColor: .red)
        let content = builder().content(for: ContextMenuTarget(kind: .file), commands: source, sections: sections)
        let ids = content.commandIDs
        #expect(ids.contains(.fileQuickLook))
        #expect(ids.contains(.fileDuplicate))
        #expect(ids.contains(.fileTags))
        #expect(ids.contains(.fileEditTags))
        #expect(ids.contains(.appServices))
        #expect(content.entry(for: .fileMoreOptionsMenu)?.children.contains { if case .command(let entry) = $0 { entry.command == .fileShowInFinder } else { false } } == true)
        let background = builder().content(for: ContextMenuTarget(kind: .folderBackground, facts: [.continuityCameraAvailable]), commands: source,
                                           sections: ContextMenuDynamicSections(providers: [.continuityCamera: { _ in [] }]))
        #expect(background.commandIDs.contains(.imageImportFromDevice))
    }

    @Test func turningMacAdditionsOffRemovesThemFromEveryMenu() {
        var sections = ContextMenuDynamicSections()
        sections.services = { _ in [.item(DynamicMenuItem(title: "Service", payload: MenuPayload(identifier: "s")))] }
        let options = ContextMenuLayout.Options(macAdditions: false)
        for kind in ContextMenuLayout.TargetKind.allCases {
            let ids = builder(options).content(for: ContextMenuTarget(kind: kind), commands: FakeCommandSource(), sections: sections).commandIDs
            for removed in ContextMenuLayout.macAdditionCommands { #expect(!ids.contains(removed), "\(removed) in \(kind)") }
        }
        // The menu bar is unaffected.
        #expect(MenuLayout.menuBarContains(.fileQuickLook))
    }

    @Test func theTagsRowIsAPaletteOfSwatchesThatToggle() throws {
        let source = FakeCommandSource()
        source.defaultState = .enabled
        source.states[.fileToggleFavoriteTag1] = MenuItemState(check: .on, titleText: "Red", tagColor: .red)
        source.states[.fileToggleFavoriteTag2] = MenuItemState(check: .mixed, titleText: "Work", tagColor: .blue)
        for index in 3...7 { source.states[CommandID("file.toggleFavoriteTag\(index)")] = .hidden }
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: source)
        let row = try #require(menu.items.first { $0.identifier?.rawValue == "file.tags" })
        let palette = try #require(row.submenu)
        #expect(palette.presentationStyle == .palette)
        #expect(palette.items.map(\.title) == ["Red", "Work"])
        #expect(palette.items.map(\.state) == [.on, .mixed])
        #expect(palette.items.allSatisfy { $0.image != nil })
        _ = palette.items[1].target?.perform(palette.items[1].action, with: palette.items[1])
        #expect(source.performedCommands.last == .fileToggleFavoriteTag2)
    }

    @Test func theTagsRowDisappearsWithoutFavouriteTags() {
        let source = FakeCommandSource()
        for index in 1...7 { source.states[CommandID("file.toggleFavoriteTag\(index)")] = .hidden }
        let content = builder().content(for: ContextMenuTarget(kind: .file), commands: source)
        #expect(content.entry(for: .fileTags) == nil)
        #expect(content.entry(for: .fileEditTags) != nil)
    }

    // MARK: Actions, system items, preview

    @Test func choosingAnItemPerformsItsCommand() throws {
        let source = FakeCommandSource()
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .file), commands: source)
        let properties = try #require(menu.items.first { $0.identifier?.rawValue == "file.properties" })
        _ = properties.target?.perform(properties.action, with: properties)
        #expect(source.performedCommands == [.fileProperties])
        #expect((menu as? ContextMenu)?.target?.kind == .file)
    }

    @Test func theAddressFieldMenuHasTheTextEditingItems() {
        let menu = builder().makeMenu(for: ContextMenuTarget(kind: .addressField), commands: FakeCommandSource())
        let actions = menu.items.compactMap(\.action)
        #expect(actions.contains(#selector(NSText.cut(_:))))
        #expect(actions.contains(#selector(NSText.paste(_:))))
        #expect(menu.items.contains { $0.identifier?.rawValue == "address.pasteAndGo" })
    }

    @Test func titlesCarryNoMnemonics() {
        for kind in ContextMenuLayout.TargetKind.allCases {
            let menu = builder().makeMenu(for: ContextMenuTarget(kind: kind), commands: FakeCommandSource())
            for item in menu.items where !item.isSeparatorItem { #expect(!item.title.contains("&"), "\(item.title)") }
        }
    }

    @Test func thePreviewRendersTheMenuAsLines() {
        let options = ContextMenuLayout.Options(clipboardCommands: .iconRow)
        let lines = builder(options).previewLines(for: ContextMenuTarget(kind: .file), commands: FakeCommandSource())
        guard case .iconRow(let symbols) = lines.first?.kind else {
            Issue.record("the preview starts with the icon row")
            return
        }
        #expect(!symbols.isEmpty)
        #expect(lines.contains { if case .item(_, _, _, true, _, _) = $0.kind { true } else { false } })
        #expect(lines.contains { $0.depth == 1 })
    }

    @Test func settingsBecomeOptions() {
        var settings = AppSettings()
        settings.files.contextMenuStyle = .full
        settings.files.contextMenuClipboardCommands = .iconRow
        settings.files.contextMenuMacAdditions = false
        settings.files.contextMenuHiddenCommands = [.filePrint]
        let options = ContextMenuLayout.Options(settings: settings)
        #expect(options.style == .full)
        #expect(options.clipboardCommands == .iconRow)
        #expect(!options.macAdditions)
        #expect(options.hiddenCommands == [.filePrint])
        let configuration = ContextMenuBuilder.Configuration(settings: settings, resolver: Self.resolver, inTrash: false,
                                                             formatter: KeyEquivalentFormatter(usesStandardFunctionKeys: true))
        #expect(configuration.options == options)
        #expect(configuration.shortcut(.editCopy)?.chord == KeyChord("c", [.command]))
    }
}
