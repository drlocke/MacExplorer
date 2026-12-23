import Foundation
import Testing
@testable import ExplorerCore

/// The menu bar and the Dock menu (Appendix A §4, CMD-500…CMD-509, VIEW-030, D-56).
struct MenuLayoutTests {
    @Test func menuOrderAndTitles() {
        #expect(MenuLayout.menuBar.map(\.id) == [.app, .file, .edit, .view, .go, .tools, .window, .help, .debug])
        LocalizationOverride.withLanguage("en") {
            #expect(MenuLayout.menuBar.map(\.title) == ["MacExplorer", "File", "Edit", "View", "Go", "Tools", "Window", "Help", "Debug"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(MenuLayout.menuBar.map(\.title) == ["MacExplorer", "Ablage", "Bearbeiten", "Darstellung", "Gehe zu", "Extras", "Fenster", "Hilfe", "Debug"])
        }
        #expect(MenuLayout.menu(.debug).isHiddenByDefault)
        #expect(MenuLayout.menuBar.filter(\.isHiddenByDefault).map(\.id) == [.debug])
    }

    @Test func everyReferencedCommandExists() {
        let all = MenuLayout.menuBar.flatMap { MenuLayout.commandIDs(in: $0.elements) } + MenuLayout.commandIDs(in: MenuLayout.dockMenu)
        for id in all {
            #expect(CommandCatalog.contains(id), "\(id)")
            #expect(CommandCatalog.descriptor(for: id)?.isProvided == true, "\(id) is not provided")
        }
    }

    /// Principle 2 (the Mac rule): every command appears in the menu bar, except the containers
    /// of the command bar and context menus, `share.share` and the global hotkeys.
    @Test func everyCommandIsInTheMenuBar() {
        for descriptor in CommandCatalog.descriptors where descriptor.isProvided {
            if MenuLayout.menuBarExclusions.contains(descriptor.id) {
                #expect(!MenuLayout.menuBarContains(descriptor.id), "\(descriptor.id) must not be in the menu bar")
            } else {
                #expect(MenuLayout.menuBarContains(descriptor.id), "\(descriptor.id) is missing from the menu bar")
            }
        }
        #expect(!MenuLayout.menuBarContains(.imageEraseObjects))
        #expect(MenuLayout.menuBarContains(.searchCopySearchLink), "the alias resolves to search.copyLink")
    }

    @Test func appMenu() {
        #expect(MenuText.render(MenuLayout.menu(.app).elements) == "app.about app.checkForUpdates | app.settings app.makeDefaultFileBrowser | trash.empty trash.emptyVolume trash.settings | app.services | app.hide app.hideOthers app.showAll | app.quit")
        #expect(MenuLayout.children(of: .appServices) == [.dynamic(.systemServices)])
    }

    @Test func fileMenuGroups() {
        let text = MenuText.render(MenuLayout.menu(.file).elements)
        let groups = text.components(separatedBy: " | ")
        #expect(groups.count == 8)
        #expect(groups[0] == "file.newWindow tab.new file.newFolder file.newFolderWithSelection file.newMenu image.importFromDevice")
        #expect(groups[1] == "file.open file.openInNewTab file.openInNewWindow file.openWith file.edit file.quickLook file.previewAnyway file.openFileLocation file.fixAlias file.showPackageContents file.showInFinder tools.openInTerminal tools.analyzeDiskSpace")
        #expect(groups[2] == "tab.close window.closeWindow")
        #expect(groups[3].hasPrefix("file.properties file.rename file.batchRename file.duplicate file.resumeCopy file.resumeInFinder file.createAlias"))
        #expect(groups[3].hasSuffix("file.includeInLibrary file.tags file.editTags file.removeAllTags"))
        #expect(groups[5] == "share.shareMenu share.sendToMenu share.giveAccessMenu file.print")
        #expect(groups[7] == "image.menu media.menu tools.intelligenceMenu tools.quickActions tools.installFont tools.installFontForAllUsers")
    }

    @Test func newSubmenu() {
        let children = MenuLayout.children(of: .fileNewMenu) ?? []
        #expect(MenuText.render(children) == "file.newFolder file.newAlias file.newSymbolicLink file.newHardLink | file.newBitmapImage file.newCompressedFolder file.newRichTextDocument file.newTextDocument file.newFromTemplate | tools.newLibrary file.openTemplatesFolder")
        let template = MenuText.item(.fileNewFromTemplate, in: children)
        #expect(template?.presentation == .inline)
        #expect(template?.dynamicSources == [.templates])
        #expect(MenuLayout.DynamicSource.templates.mergesWithSiblings)
        #expect(MenuText.item(.toolsNewLibrary, in: children)?.condition == .any([.location(.libraries), .location(.library)]))
    }

    /// OPS-096: Folder, Alias…, Symbolic Link… (and Hard Link…) stay on top; the four built-in
    /// templates are the fixed siblings that the template entries merge with.
    @Test func newSubmenuMergeGroup() throws {
        let children = try #require(MenuLayout.children(of: .fileNewMenu))
        let siblings = try #require(MenuLayout.mergedSiblings(of: .templates, in: children))
        #expect(siblings.map(\.command) == [.fileNewBitmapImage, .fileNewCompressedFolder, .fileNewRichTextDocument, .fileNewTextDocument])
        #expect(MenuLayout.mergedSiblings(of: .recentFolders, in: MenuLayout.menu(.go).elements) == nil, "only templates merge")
        #expect(MenuLayout.mergedSiblings(of: .templates, in: MenuLayout.menu(.go).elements) == nil)
        #expect(Array(MenuText.render(children).components(separatedBy: " | ")[0].split(separator: " ").prefix(3)) == ["file.newFolder", "file.newAlias", "file.newSymbolicLink"])
    }

    /// OPS-096: the templates are merged alphabetically with the built-ins (Windows ShellNew
    /// order) in English and German.
    @Test func newSubmenuTemplatesAreMergedAlphabetically() throws {
        let children = try #require(MenuLayout.children(of: .fileNewMenu))
        let siblings = try #require(MenuLayout.mergedSiblings(of: .templates, in: children))
        func titles(_ entries: [MenuLayout.MergedEntry<String>]) -> [String] {
            entries.map { entry in
                switch entry {
                case .fixed(let item): CommandCatalog.descriptor(for: item.command)?.title(for: .standard) ?? ""
                case .dynamic(let name): name
                }
            }
        }
        LocalizationOverride.withLanguage("en") {
            let dynamic = ["Pages Document", "Microsoft Word Document", "Markdown Document", "Keynote Presentation", "2 Report", "10 Report"]
            let merged = MenuLayout.merged(fixed: siblings, dynamic: dynamic, title: { $0 }, locale: Locale(identifier: "en_US"))
            #expect(titles(merged) == [
                "2 Report", "10 Report", "Bitmap Image", "Compressed (zipped) Folder", "Keynote Presentation", "Markdown Document",
                "Microsoft Word Document", "Pages Document", "Rich Text Document", "Text Document",
            ])
        }
        LocalizationOverride.withLanguage("de") {
            let dynamic = ["Pages-Dokument", "Microsoft Word-Dokument", "Markdown-Dokument", "äpfel"]
            let merged = MenuLayout.merged(fixed: siblings, dynamic: dynamic, title: { $0 }, locale: Locale(identifier: "de_DE"))
            #expect(titles(merged) == [
                "äpfel", "Bitmapbild", "Markdown-Dokument", "Microsoft Word-Dokument", "Pages-Dokument", "RTF-Dokument", "Textdokument",
                "ZIP-komprimierter Ordner",
            ])
        }
        // Without template entries the built-ins keep their (alphabetical) order.
        LocalizationOverride.withLanguage("en") {
            let merged = MenuLayout.merged(fixed: siblings, dynamic: [String](), title: { $0 }, locale: Locale(identifier: "en_US"))
            #expect(titles(merged) == ["Bitmap Image", "Compressed (zipped) Folder", "Rich Text Document", "Text Document"])
        }
        // A template titled like a built-in follows the built-in.
        LocalizationOverride.withLanguage("en") {
            let merged = MenuLayout.merged(fixed: siblings, dynamic: ["Text Document"], title: { $0 }, locale: Locale(identifier: "en_US"))
            guard case .fixed(let item) = merged[3], case .dynamic = merged[4] else {
                Issue.record("the built-in Text Document must come first")
                return
            }
            #expect(item.command == .fileNewTextDocument)
        }
    }

    @Test func tagRowHoldsTheFavouriteTagToggles() throws {
        let row = try #require(MenuText.item(.fileTags, in: MenuLayout.menu(.file).elements))
        #expect(row.presentation == .palette)
        #expect(MenuText.commands(row.children) == (1...7).map { CommandID("file.toggleFavoriteTag\($0)") })
    }

    @Test func editMenuAndFindSubmenu() throws {
        #expect(MenuText.render(MenuLayout.menu(.edit).elements) == "edit.undo edit.redo | edit.cut edit.copy edit.paste edit.pasteAlias edit.pasteAsNewFile edit.pasteAndMatchStyle | edit.copyAsPath edit.copyPathAsMenu edit.copyTo edit.moveTo edit.copyToOtherSide edit.moveToOtherSide | select.all select.none select.invert select.toggleFocused | search.menu | edit.showClipboard [editMenuAdditions]")
        let find = MenuLayout.children(of: .searchMenu) ?? []
        #expect(MenuText.render(find) == "search.find search.findInThisMac search.findInCurrentFolder | search.scopeMenu search.searchAgainIn search.optionsMenu search.advancedMenu search.recentSearches | search.save search.copyLink search.showAllWithColor search.inNewTab search.close")
        #expect(MenuText.render(MenuLayout.children(of: .searchScopeMenu) ?? []) == "search.scopeThisMac search.scopeCurrentFolder search.scopeAllSubfolders search.scopeShared | search.scopeCustom")
        #expect(MenuText.render(MenuLayout.children(of: .searchOptionsMenu) ?? []) == "search.dateModified search.kind search.size search.otherProperties | search.syntaxHelp")
        #expect(MenuText.item(.searchSize, in: find)?.dynamicSources == [.sizeBuckets])
        #expect(MenuText.render(MenuLayout.children(of: .editCopyTo) ?? []) == "<destinations> | edit.copyToFolder")
    }

    /// VIEW-030: Sort By, Group By, Columns (with Choose Details) and Size All Columns to Fit.
    @Test func viewMenuCurrentViewGroup() {
        let view = MenuLayout.menu(.view).elements
        for id: CommandID in [.sortMenu, .groupMenu, .columnMenu, .columnSizeAllToFit, .columnChooseDetails, .columnToggle] {
            #expect(MenuText.item(id, in: view) != nil, "\(id)")
        }
        #expect(MenuText.render(MenuLayout.children(of: .sortMenu) ?? []) == "sort.byName sort.byDateModified sort.byType sort.bySize sort.byDateCreated sort.byTags sort.byDateAdded sort.byDateAccessed sort.byDateLastOpened sort.byColumn | sort.ascending sort.descending | sort.more")
        #expect(MenuText.render(MenuLayout.children(of: .groupMenu) ?? []) == "group.none group.byName group.byDateModified group.byType group.bySize group.byDateCreated group.byTags group.byDateAdded group.byDateAccessed group.byDateLastOpened group.byColumn | group.ascending group.descending | group.more | group.collapse group.collapseAll group.expandAll group.selectAll")
        #expect(MenuText.render(MenuLayout.children(of: .columnMenu) ?? []) == "column.toggle | column.sizeToFit column.moveLeft column.moveRight column.filter | column.resetToDefault column.chooseDetails")
        let viewText = MenuText.render(view)
        #expect(viewText.hasPrefix("view.layoutExtraLargeIcons view.layoutLargeIcons view.layoutMediumIcons view.layoutSmallIcons view.layoutList view.layoutDetails view.layoutTiles view.layoutContent | view.compact view.zoomIn view.zoomOut view.zoomActualSize view.textSizeMenu | sort.menu group.menu view.filterMenu column.menu column.sizeAllToFit"))
        #expect(viewText.hasSuffix("| window.fullScreen"))
        #expect(MenuText.item(.windowFullScreen, in: view)?.isSystemProvided == true)
    }

    @Test func dateLastOpenedIsShownOnlyInTheFinderPreset() {
        let sort = MenuLayout.children(of: .sortMenu) ?? []
        let windows = MenuLayout.filtered(sort, in: MenuLayout.Context(preset: .windows))
        let finder = MenuLayout.filtered(sort, in: MenuLayout.Context(preset: .finder))
        #expect(!MenuText.commands(windows).contains(.sortByDateLastOpened))
        #expect(MenuText.commands(finder).contains(.sortByDateLastOpened))
    }

    @Test func goToolsWindowHelpMenus() {
        let go = MenuText.render(MenuLayout.menu(.go).elements)
        #expect(go.hasPrefix("go.back go.forward go.up go.enclosingInNewTab | go.home go.gallery go.thisMac go.network go.libraries go.tags go.trash |"))
        #expect(go.hasSuffix("| go.findCommandOrFolder go.goToFolder address.edit address.showHistory address.menu | network.connectToServer server.menu"))
        let tools = MenuText.render(MenuLayout.menu(.tools).elements)
        #expect(tools.hasPrefix("compare.menu | network.mapNetworkDrive network.disconnectNetworkDrive network.addNetworkLocation network.removeNetworkLocation network.menu | drive.menu drive.diskImageMenu cloud.menu tools.librariesMenu |"))
        #expect(tools.hasSuffix("| nav.importFinderFavorites tools.clearHistory app.settings"))
        let settings = MenuLayout.menu(.tools).elements.last
        if case .item(let item) = settings {
            #expect(item.title == .variant(.toolsMenu))
            LocalizationOverride.withLanguage("en") { #expect(CommandCatalog.descriptor(for: item.command)?.title(for: item.title ?? .standard) == "Folder Options…") }
        } else {
            Issue.record("Tools menu must end with Folder Options…")
        }
        #expect(MenuText.render(MenuLayout.menu(.window).elements) == "window.minimize window.zoom [windowTiling] window.moveToMainDisplay window.gatherWindows | tab.previous tab.next tab.selectMenu tab.moveLeft tab.moveRight | tab.duplicate tab.reopenClosed tab.closeOthers tab.closeToRight tab.moveToNewWindow tab.mergeAllWindows | workspace.menu | window.focusNextArea window.focusPreviousArea window.showContextMenu | window.fileOperations | window.bringAllToFront | window.windowList")
        #expect(MenuText.render(MenuLayout.menu(.help).elements) == "[helpSearchField] help.macExplorerHelp help.keyboardShortcuts help.shortcutDiagnostics help.comingFromWindows | help.whatsNew help.setUp help.collectDiagnostics help.uninstall")
        #expect(MenuText.render(MenuLayout.menu(.debug).elements) == "debug.renderSnapshot debug.dumpModelState debug.performanceHUD | debug.resetAllSettings")
        #expect(MenuText.commands(MenuLayout.children(of: .tabSelectMenu) ?? []) == (1...9).map { CommandID("tab.select\($0)") })
    }

    /// NAV-076: every Go menu item in Appendix A §4 order, with the dynamic submenus and the
    /// Address submenu.
    @Test func goMenuListsEveryItemInAppendixOrder() throws {
        let go = MenuLayout.menu(.go).elements
        #expect(MenuText.render(go) == [
            "go.back go.forward go.up go.enclosingInNewTab",
            "go.home go.gallery go.thisMac go.network go.libraries go.tags go.trash",
            "go.homeFolder go.desktop go.documents go.downloads go.pictures go.music go.movies go.applications go.utilities go.library go.iCloudDrive go.cloudStorage go.recents go.airDrop",
            "go.pinnedFolders go.frequentFolders go.recentFolders go.history",
            "go.findCommandOrFolder go.goToFolder address.edit address.showHistory address.menu",
            "network.connectToServer server.menu",
        ].joined(separator: " | "))
        let dynamic: [(CommandID, MenuLayout.DynamicSource)] = [
            (.goTags, .tags), (.goCloudStorage, .cloudProviders), (.goPinnedFolders, .pinnedFolders),
            (.goFrequentFolders, .frequentFolders), (.goRecentFolders, .recentFolders), (.goHistory, .history),
        ]
        for (command, source) in dynamic {
            #expect(MenuText.item(command, in: go)?.dynamicSources == [source], "\(command)")
        }
        let recent = try #require(MenuText.item(.goRecentFolders, in: go))
        #expect(MenuText.render(recent.children) == "<recentFolders> | go.clearRecentFolders")
        let address = try #require(MenuText.item(.addressMenu, in: go))
        #expect(MenuText.render(address.children) == "address.copyAddress address.copyAddressAsText | address.pasteAndGo | address.clearHistory")
    }

    /// NAV-076: the Go menu shows the Windows-preset keys of the destinations (menu key
    /// equivalents of the effective bindings).
    @Test(arguments: [
        ("go.home", "⌥⇧⌘H"), ("go.homeFolder", "⇧⌘H"), ("go.desktop", "⇧⌘D"), ("go.documents", "⇧⌘O"),
        ("go.downloads", "⌥⌘L"), ("go.applications", "⇧⌘A"), ("go.utilities", "⇧⌘U"), ("go.library", "⇧⌘L"),
        ("go.iCloudDrive", "⇧⌘I"), ("go.network", "⇧⌘K"), ("go.trash", "⇧⌘B"), ("go.recents", "⇧⌘F"),
        ("go.airDrop", "⇧⌘R"), ("go.goToFolder", "⇧⌘G"), ("go.findCommandOrFolder", "⌥⌘P"), ("address.edit", "⌘L"), ("network.connectToServer", "⌘K"),
    ])
    func goMenuShowsTheWindowsPresetKeys(id: String, chord: String) throws {
        let command = CommandID(id)
        #expect(MenuLayout.menuBarContains(command), "\(id) is not in the menu bar")
        #expect(MenuText.item(command, in: MenuLayout.menu(.go).elements) != nil, "\(id) is not in the Go menu")
        let resolver = EffectiveShortcutResolver(preset: .windows)
        let shown = try #require(resolver.menuKeyEquivalent(for: command), "\(id) shows no key")
        #expect(shown.chord == TestShortcut.chord(chord), "\(id)")
        #expect(KeyBindingPreset.windows.bindings(for: command).first?.chord == TestShortcut.chord(chord), "\(id)")
    }

    /// NAV-076: the destinations without a default key show none.
    @Test func goMenuDestinationsWithoutKeys() {
        let resolver = EffectiveShortcutResolver(preset: .windows)
        for command: CommandID in [.goGallery, .goThisMac, .goLibraries, .goPictures, .goMusic, .goMovies] {
            #expect(resolver.menuKeyEquivalent(for: command) == nil, "\(command)")
        }
    }

    /// CMD-209, DEV-142: Send To ▸ lists Compressed (zipped) Folder, Desktop (Create Alias),
    /// Documents, Mail Recipient, AirDrop, the volumes, the Send To folder entries, a separator
    /// and Customize Send To…, in this order, in File ▸ and in More Options ▸.
    @Test func sendToSubmenuOrder() throws {
        let children = try #require(MenuLayout.children(of: .shareSendToMenu))
        #expect(MenuText.render(children) == "share.sendToCompressedFolder share.sendToDesktop share.sendToDocuments share.email share.airDrop share.sendToVolume share.sendToCustom | share.customizeSendTo")
        #expect(MenuText.item(.shareSendToVolume, in: children)?.presentation == .inline)
        #expect(MenuText.item(.shareSendToVolume, in: children)?.dynamicSources == [.sendToVolumes])
        #expect(MenuText.item(.shareSendToCustom, in: children)?.presentation == .inline)
        #expect(MenuText.item(.shareSendToCustom, in: children)?.dynamicSources == [.sendToEntries])
        // The volumes come before the Send To folder entries, which come before the separator.
        let rendered = MenuText.render(children).components(separatedBy: " ")
        let volumes = try #require(rendered.firstIndex(of: "share.sendToVolume"))
        let entries = try #require(rendered.firstIndex(of: "share.sendToCustom"))
        let separator = try #require(rendered.firstIndex(of: "|"))
        #expect(volumes < entries && entries < separator)
        // No Fax entry; the Bluetooth alternate only with Bluetooth File Exchange.
        #expect(!MenuText.render(children).localizedCaseInsensitiveContains("fax"))
        #expect(MenuText.item(.shareAirDrop, in: children)?.alternate?.command == .shareSendToBluetooth)
        // The same submenu in File ▸.
        let file = MenuLayout.menu(.file).elements
        #expect(MenuText.item(.shareSendToMenu, in: file)?.children == children)
        LocalizationOverride.withLanguage("en") {
            #expect(CommandCatalog.descriptor(for: .shareSendToMenu)?.title(for: .standard) == "Send To")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandCatalog.descriptor(for: .shareSendToMenu)?.title(for: .standard) == "Senden an")
        }
    }

    @Test func navigationPaneSubmenuHoldsTheTagCommands() {
        let children = MenuLayout.children(of: .navMenu) ?? []
        let text = MenuText.render(children)
        #expect(text.contains("nav.renameTag nav.tagColor tag.addToFavorites tag.removeFromFavorites nav.deleteTag nav.removeFromNavigationPane"))
        #expect(text.hasPrefix("view.navigationPane view.navigationPaneWider view.navigationPaneNarrower |"))
    }

    @Test func dockMenu() {
        #expect(MenuText.render(MenuLayout.dockMenu) == "go.pinnedFolders go.frequentFolders | file.newWindow tab.new | window.gatherWindows window.closeAll [dockAdditions]")
    }

    // MARK: Alternates

    @Test(arguments: KeyBindingPreset.allCases)
    func alternatesShareTheKeyCharacterOfTheirBase(preset: KeyBindingPreset) {
        let resolver = EffectiveShortcutResolver(preset: preset)
        var pairs = 0
        func check(_ elements: [MenuLayout.Element]) {
            for element in elements {
                guard case .item(let item) = element else { continue }
                check(item.children)
                guard let alternate = item.alternate, alternate.presets.contains(preset), !alternate.suppressesKeyEquivalents else { continue }
                pairs += 1
                let base = resolver.displayedShortcut(for: item.command)
                let other = resolver.displayedShortcut(for: alternate.command)
                if let base, let other {
                    #expect(base.chord.key == other.chord.key, "\(preset) \(item.command) / \(alternate.command)")
                    #expect(other.chord.modifiers == base.chord.modifiers.union(.option), "\(preset) \(alternate.command) must add only ⌥")
                } else {
                    #expect(base == nil && other == nil, "\(preset) \(item.command) / \(alternate.command): only one of them has a key")
                }
            }
        }
        for menu in MenuLayout.menuBar { check(MenuLayout.resolved(menu.elements, for: preset)) }
        #expect(pairs >= 9)
    }

    @Test func presetSpecificAlternatesBecomeNormalItems() throws {
        let file = MenuLayout.menu(.file).elements
        let windows = MenuLayout.resolved(file, for: .windows)
        let finder = MenuLayout.resolved(file, for: .finder)
        #expect(MenuText.topLevelItem(.fileQuickLook, in: windows)?.alternate == nil)
        #expect(MenuText.render(windows).contains("file.quickLook file.quickLookFullScreen file.previewAnyway"))
        #expect(MenuText.topLevelItem(.fileQuickLook, in: finder)?.alternate?.command == .fileQuickLookFullScreen)
        let edit = MenuLayout.menu(.edit).elements
        #expect(MenuText.topLevelItem(.editCopyAsPath, in: MenuLayout.resolved(edit, for: .windows))?.alternate?.command == .editCopyAsPathUnquoted)
        let finderEdit = MenuLayout.resolved(edit, for: .finder)
        #expect(MenuText.topLevelItem(.editCopyAsPath, in: finderEdit)?.alternate == nil)
        #expect(MenuText.render(finderEdit).contains("edit.copyAsPath edit.copyAsPathUnquoted edit.copyPathAsMenu"))
    }

    /// D-05: Eject All (⌥⇧⌘E) is a normal File menu item below Eject (⌘E), no longer its [⌥]
    /// alternate, because ⌥⌘E is the global new-window shortcut that the system takes first.
    @Test(arguments: KeyBindingPreset.allCases)
    func ejectAllIsANormalFileMenuItemBelowEject(preset: KeyBindingPreset) throws {
        let file = MenuLayout.resolved(MenuLayout.menu(.file).elements, for: preset)
        #expect(MenuText.render(file).contains("drive.mount drive.eject drive.ejectAll |"))
        #expect(try #require(MenuText.topLevelItem(.driveEject, in: file)).alternate == nil)
        let resolver = EffectiveShortcutResolver(preset: preset)
        #expect(resolver.menuKeyEquivalent(for: .driveEject)?.displayString() == "⌘E")
        #expect(resolver.menuKeyEquivalent(for: .driveEjectAll)?.displayString() == "⌥⇧⌘E")
    }

    @Test func alternateRelationsOfTheMenuBar() {
        let expected: [CommandID: CommandID] = [
            .fileOpen: .fileOpenAndCloseWindow, .fileOpenWith: .fileAlwaysOpenWith, .fileQuickLook: .fileQuickLookFullScreen,
            .toolsOpenInTerminal: .toolsOpenInTerminalTab, .tabClose: .windowCloseAll,
            .shareAirDrop: .shareSendToBluetooth, .fileMoveToTrash: .fileDeletePermanently, .editPaste: .editMoveItemHere,
            .editCopyAsPath: .editCopyAsPathUnquoted, .windowMinimize: .windowMinimizeAll,
        ]
        var found: [CommandID: CommandID] = [:]
        func walk(_ elements: [MenuLayout.Element]) {
            for element in elements {
                guard case .item(let item) = element else { continue }
                if let alternate = item.alternate { found[item.command] = alternate.command }
                walk(item.children)
            }
        }
        for menu in MenuLayout.menuBar { walk(menu.elements) }
        #expect(found == expected)
    }

    // MARK: Conditions and filtering

    @Test func typeSpecificGroupsAreHiddenUntilTheyApply() {
        let file = MenuLayout.menu(.file).elements
        let plain = MenuText.commands(MenuLayout.filtered(file, in: MenuLayout.Context()))
        for id: CommandID in [.imageMenu, .mediaMenu, .toolsIntelligenceMenu, .toolsInstallFont, .fileResumeCopy, .archiveFilenameEncoding, .filePreviewAnyway] {
            #expect(!plain.contains(id), "\(id)")
        }
        let images = MenuText.commands(MenuLayout.filtered(file, in: MenuLayout.Context(facts: [.image, .appleIntelligenceAvailable, .aiEligibleType, .font])))
        #expect(images.contains(.imageMenu))
        #expect(images.contains(.toolsIntelligenceMenu))
        #expect(images.contains(.toolsInstallFontForAllUsers))
        let switchedOff = MenuText.commands(MenuLayout.filtered(file, in: MenuLayout.Context(facts: [.image, .appleIntelligenceAvailable])))
        #expect(!switchedOff.contains(.toolsIntelligenceMenu), "integrations.ai.enabled off or every action disabled")
        let sendTo = MenuLayout.children(of: .shareSendToMenu) ?? []
        let airDrop = MenuText.topLevelItem(.shareAirDrop, in: MenuLayout.filtered(sendTo, in: MenuLayout.Context()))
        #expect(airDrop?.alternate == nil, "Bluetooth Device only when Bluetooth File Exchange exists")
        let withBluetooth = MenuText.topLevelItem(.shareAirDrop, in: MenuLayout.filtered(sendTo, in: MenuLayout.Context(facts: [.bluetoothFileExchangeInstalled])))
        #expect(withBluetooth?.alternate?.command == .shareSendToBluetooth)
    }

    /// DEV-130: File ▸ AI Actions ▸ appears for images without Apple Intelligence (Vision
    /// actions only) and for documents only with it.
    @Test func fileMenuAIActionsFollowTheActionsThatNeedAppleIntelligence() throws {
        let file = MenuLayout.menu(.file).elements
        func aiChildren(_ facts: Set<MenuLayout.Fact>) -> String? {
            MenuText.item(.toolsIntelligenceMenu, in: MenuLayout.filtered(file, in: MenuLayout.Context(facts: facts))).map { MenuText.render($0.children) }
        }
        #expect(aiChildren([.image, .aiEligibleType]) == "image.removeBackground image.blurBackground image.visualLookUp")
        #expect(aiChildren([.aiEligibleType]) == nil, "a document without Apple Intelligence")
        #expect(aiChildren([.aiEligibleType, .appleIntelligenceAvailable]) == "tools.summarize tools.createFAQ tools.askAboutFile")
        #expect(aiChildren([.image, .aiEligibleType, .appleIntelligenceAvailable])
            == "tools.summarize tools.createFAQ tools.askAboutFile | image.removeBackground image.blurBackground image.visualLookUp")
        #expect(aiChildren([.image, .appleIntelligenceAvailable]) == nil)
    }

    @Test func conditionEvaluation() {
        let context = MenuLayout.Context(facts: [.image, .hasSelection], preset: .finder, location: .trash)
        #expect(context.evaluate(nil))
        #expect(context.evaluate(.has(.image)))
        #expect(!context.evaluate(.has(.font)))
        #expect(context.evaluate(.lacks(.font)))
        #expect(context.evaluate(.all([.has(.image), .has(.hasSelection)])))
        #expect(!context.evaluate(.all([.has(.image), .has(.font)])))
        #expect(context.evaluate(.any([.has(.font), .has(.image)])))
        #expect(!context.evaluate(.any([])))
        #expect(context.evaluate(.all([])))
        #expect(context.evaluate(.preset(.finder)))
        #expect(!context.evaluate(.preset(.windows)))
        #expect(context.evaluate(.location(.trash)))
        #expect(!context.evaluate(.location(.home)))
    }

    @Test(arguments: [
        (Location.home, MenuLayout.LocationKind.home), (.thisMac, .thisMac), (.network, .network), (.trash, .trash),
        (.libraries, .libraries), (.gallery, .gallery), (.allTags, .allTags),
        (.folder(URL(fileURLWithPath: "/tmp")), .folder), (.special(.applications), .folder),
        (.archive(archiveURL: URL(fileURLWithPath: "/tmp/a.zip"), innerPath: ""), .archive),
    ])
    func locationKinds(location: Location, kind: MenuLayout.LocationKind) {
        #expect(MenuLayout.LocationKind(location) == kind)
    }

    @Test func separatorsCollapse() {
        let elements: [MenuLayout.Element] = [.separator, .command(.fileOpen), .separator, .separator, .command(.editCut), .separator]
        #expect(MenuText.render(MenuLayout.collapsingSeparators(elements)) == "file.open | edit.cut")
        #expect(MenuLayout.collapsingSeparators([.separator, .separator]).isEmpty)
        let nested: [MenuLayout.Element] = [.submenu(.fileNewMenu, [.separator, .command(.fileNewFolder), .separator])]
        #expect(MenuText.item(.fileNewMenu, in: MenuLayout.collapsingSeparators(nested))?.children == [.command(.fileNewFolder)])
    }

    @Test func dynamicEntryTitles() {
        LocalizationOverride.withLanguage("en") {
            #expect(MenuLayout.defaultAppTitle("Preview") == "Preview (default)")
            #expect(MenuLayout.chooseFolderTitle == "Choose Folder…")
            #expect(MenuLayout.removeFromListTitle == "Remove from List")
            #expect(MenuLayout.allCollectionsTitle == "All Collections")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(MenuLayout.defaultAppTitle("Vorschau") == "Vorschau (Standard)")
            #expect(MenuLayout.chooseFolderTitle == "Ordner auswählen\u{00A0}…")
        }
    }

    @Test func noSeparatorsAtTheEdgesOfAnyMenu() {
        func check(_ elements: [MenuLayout.Element], _ name: String) {
            #expect(elements.first != .separator, "\(name) starts with a separator")
            #expect(elements.last != .separator, "\(name) ends with a separator")
            for (index, element) in elements.enumerated() where element == .separator && index > 0 {
                #expect(elements[index - 1] != .separator, "\(name) has a double separator")
            }
            for element in elements {
                if case .item(let item) = element, !item.children.isEmpty { check(item.children, item.command.rawValue) }
            }
        }
        for menu in MenuLayout.menuBar { check(menu.elements, menu.id.rawValue) }
        check(MenuLayout.dockMenu, "dock")
    }

    @Test func submenuCommandsHaveChildren() {
        func walk(_ elements: [MenuLayout.Element]) {
            for element in elements {
                guard case .item(let item) = element else { continue }
                let kind = CommandCatalog.descriptor(for: item.command)?.kind
                if item.presentation == .submenu {
                    #expect(kind == .submenu || kind == .dynamicList, "\(item.command) is presented as a submenu")
                    #expect(!item.children.isEmpty)
                }
                if kind == .dynamicList, item.presentation != .palette {
                    #expect(!item.dynamicSources.isEmpty, "\(item.command) has no dynamic source")
                }
                walk(item.children)
            }
        }
        for menu in MenuLayout.menuBar { walk(menu.elements) }
    }
}
