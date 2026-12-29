import AppKit
import Foundation
import Testing
@testable import ExplorerCore

/// Catalog integrity (Appendix A §1.8, CMD-520, CMD-175, NAV-090, MAC-G005, D-56).
struct CommandCatalogTests {
    // MARK: Identity

    @Test func commandIDsAreUniqueAndWellFormed() {
        let ids = CommandCatalog.ids
        #expect(Set(ids).count == ids.count)
        for id in ids {
            #expect(CommandCatalog.isWellFormed(id), "\(id) does not match the category pattern")
        }
        #expect(ids.count == 546)
    }

    @Test func everyGeneratedConstantHasADescriptorOrIsAnAlias() throws {
        // The CommandID constants of CommandID+Catalog.swift: 470 from Appendix A + 6 from D-56.
        let constants: [CommandID] = [
            .appAbout, .fileNewWindow, .editCut, .selectAll, .viewLayoutDetails, .sortByName, .groupNone,
            .columnMenu, .goBack, .tabNew, .windowMinimize, .addressEdit, .searchFind, .navMenu, .shareShare,
            .archiveExtractAll, .imageMenu, .mediaPlay, .driveEject, .networkMenu, .trashEmpty, .cloudMenu,
            .toolsOpenInTerminal, .helpMacExplorerHelp, .debugRenderSnapshot, .tagAddToFavorites,
            .tagRemoveFromFavorites, .filePreviewAnyway, .helpUninstall, .searchShowAllWithColor, .searchCopySearchLink,
        ]
        for id in constants {
            #expect(CommandCatalog.contains(id), "\(id)")
        }
    }

    @Test func categoriesFollowTheFixedOrder() {
        var lastIndex = -1
        for descriptor in CommandCatalog.descriptors {
            #expect(descriptor.category != nil, "\(descriptor.id)")
            guard let category = descriptor.category, let index = CommandCatalog.Category.allCases.firstIndex(of: category) else { continue }
            #expect(index >= lastIndex, "\(descriptor.id) is out of category order")
            lastIndex = index
        }
    }

    @Test(arguments: CommandCatalog.Category.allCases)
    func everyCategoryHasCommandsAndTitles(category: CommandCatalog.Category) {
        #expect(!CommandCatalog.descriptors(in: category).isEmpty)
        LocalizationOverride.withLanguage("en") { #expect(category.title != category.titleKey) }
        LocalizationOverride.withLanguage("de") { #expect(category.title != category.titleKey) }
    }

    @Test func categoryTitlesInEnglishAndGerman() {
        LocalizationOverride.withLanguage("en") {
            #expect(CommandCatalog.Category.nav.title == "Navigation Pane")
            #expect(CommandCatalog.Category.tools.title == "Tools")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandCatalog.Category.nav.title == "Navigationsbereich")
            #expect(CommandCatalog.Category.tools.title == "Extras")
            #expect(CommandCatalog.Category.share.title == "Teilen")
            #expect(CommandCatalog.Category.app.title == "MacExplorer")
        }
    }

    // MARK: Titles, symbols, kinds, feature IDs

    @Test func everyCommandHasEnglishAndGermanTitles() {
        for descriptor in CommandCatalog.descriptors {
            for variant in descriptor.titleVariants {
                let key = descriptor.titleKeys[variant] ?? ""
                let english = LocalizationOverride.withLanguage("en") { descriptor.title(variant) }
                let german = LocalizationOverride.withLanguage("de") { descriptor.title(variant) }
                #expect(english != key && !english.isEmpty, "\(descriptor.id) \(variant) has no English title")
                #expect(german != key && !german.isEmpty, "\(descriptor.id) \(variant) has no German title")
                #expect(!english.contains(" …"), "\(descriptor.id): English ellipsis without space")
                #expect(!german.contains(" …"), "\(descriptor.id): German ellipsis must use a no-break space")
                #expect(!english.contains("..."), "\(descriptor.id): three dots instead of an ellipsis")
            }
            if descriptor.parameterizedTitles.contains(.count) {
                let english = LocalizationOverride.withLanguage("en") { descriptor.title(count: 5) }
                let german = LocalizationOverride.withLanguage("de") { descriptor.title(count: 5) }
                #expect(english.contains("5") && german.contains("5"), "\(descriptor.id) count title")
                #expect(!english.contains("command."), "\(descriptor.id) count key unresolved")
            }
            if descriptor.parameterizedTitles.contains(.name) {
                let english = LocalizationOverride.withLanguage("en") { descriptor.title(name: "Report") }
                let german = LocalizationOverride.withLanguage("de") { descriptor.title(name: "Report") }
                #expect(english.contains("Report") && german.contains("Report"), "\(descriptor.id) named title")
                #expect(!english.contains("command.") && !german.contains("command."))
            }
        }
    }

    @Test @MainActor func everySymbolResolvesOnThisSystem() {
        for descriptor in CommandCatalog.descriptors {
            #expect(!descriptor.symbolName.isEmpty)
            #expect(NSImage(systemSymbolName: descriptor.symbolName, accessibilityDescription: nil) != nil, "\(descriptor.id): \(descriptor.symbolName)")
        }
    }

    @Test func everyCommandHasFeatureIDsOrAPlanReference() {
        let pattern = "^([A-Z0-9]+-(G)?[0-9]+|plan §[0-9.]+)$"
        for descriptor in CommandCatalog.descriptors {
            #expect(!descriptor.featureIDs.isEmpty, "\(descriptor.id)")
            for feature in descriptor.featureIDs {
                #expect(feature.range(of: pattern, options: .regularExpression) != nil, "\(descriptor.id): \(feature)")
            }
        }
    }

    @Test func kindsMatchTheAppendixCounts() {
        let kinds = Dictionary(grouping: CommandCatalog.descriptors, by: \.kind).mapValues(\.count)
        // Appendix A: 312 actions, 85 toggles, 42 dynamic lists, 31 submenus; D-56 adds 5 actions,
        // DEV-162 the two buttons of the access-denied page, MAC-G070 Check for Updates…, TAB-083 and
        // TAB-084 four actions and a toggle, TAB-085 and TAB-086 seventeen actions, a toggle, a
        // dynamic list and a submenu, DEV-206 Analyze Disk Space, CMP-001 to CMP-012 eight actions,
        // four toggles, a dynamic list and two submenus, PAL-001 Find Command or
        // Folder…, RULE-001 and RULE-003 two actions, SRV-001 to SRV-009 seventeen actions, a toggle
        // and two submenus, DEV-212 Free Up Space in a whole cloud, PANE-169 three actions.
        #expect(kinds[.action] == 374)
        #expect(kinds[.toggle] == 92)
        #expect(kinds[.dynamicList] == 44)
        #expect(kinds[.submenu] == 36)
    }

    @Test func radioGroupsMatchTheAppendix() {
        #expect(CommandCatalog.members(of: .layout) == [
            .viewLayoutExtraLargeIcons, .viewLayoutLargeIcons, .viewLayoutMediumIcons, .viewLayoutSmallIcons,
            .viewLayoutList, .viewLayoutDetails, .viewLayoutTiles, .viewLayoutContent,
        ])
        #expect(CommandCatalog.members(of: .sortDirection) == [.sortAscending, .sortDescending])
        #expect(CommandCatalog.members(of: .groupDirection) == [.groupAscending, .groupDescending])
        #expect(CommandCatalog.members(of: .groupKey).first == .groupNone)
        #expect(CommandCatalog.members(of: .sortKey).count == 10)
        #expect(CommandCatalog.members(of: .searchScope).count == 5)
        for id in CommandCatalog.members(of: .layout) + CommandCatalog.members(of: .searchScope) {
            #expect(CommandCatalog.descriptor(for: id)?.kind == .toggle)
        }
    }

    // MARK: Appendix A transcription samples (English and German)

    @Test(arguments: [
        ("app.settings", "Settings…", "Einstellungen\u{00A0}…"),
        ("file.newFolder", "New Folder", "Neuer Ordner"),
        ("file.properties", "Properties…", "Eigenschaften\u{00A0}…"),
        ("edit.paste", "Paste", "Einsetzen"),
        ("edit.pasteAlias", "Paste Alias", "Alias einsetzen"),
        ("edit.pasteAsNewFile", "Paste as New File", "Als neue Datei einsetzen"),
        ("address.pasteAndGo", "Paste and Go", "Einsetzen und öffnen"),
        ("share.share", "Share…", "Teilen\u{00A0}…"),
        ("share.shareMenu", "Share", "Teilen"),
        ("drive.mount", "Mount", "Aktivieren"),
        ("drive.eject", "Eject", "Auswerfen"),
        ("view.previewPane", "Preview Pane", "Vorschaubereich"),
        ("view.detailsPane", "Details Pane", "Detailbereich"),
        ("view.navigationPane", "Navigation Pane", "Navigationsbereich"),
        ("view.commandBar", "Command Bar", "Befehlsleiste"),
        ("file.quickLook", "Quick Look", "Übersicht"),
        ("file.duplicate", "Duplicate", "Duplizieren"),
        ("file.openWith", "Open With", "Öffnen mit"),
        ("edit.copyAsPath", "Copy as Path", "Als Pfad kopieren"),
        ("archive.extractAll", "Extract All…", "Alle extrahieren\u{00A0}…"),
        ("archive.extractHere", "Extract Here", "Hier extrahieren"),
        ("tools.intelligenceMenu", "AI Actions", "KI-Aktionen"),
        ("file.moreOptionsMenu", "More Options", "Weitere Optionen"),
        ("file.manageFileMenu", "Manage File", "Datei verwalten"),
        ("cloud.keepOnDevice", "Always Keep on This Device", "Immer auf diesem Gerät beibehalten"),
        ("cloud.freeUpSpace", "Free Up Space", "Speicherplatz freigeben"),
        ("cloud.downloadNow", "Download Now", "Jetzt laden"),
        ("trash.restore", "Restore", "Wiederherstellen"),
        ("nav.expandToOpenFolder", "Expand to Open Folder", "Zum geöffneten Ordner erweitern"),
        ("window.minimize", "Minimize", "Im Dock ablegen"),
        ("go.applications", "Applications", "Programme"),
        ("go.desktop", "Desktop", "Schreibtisch"),
        ("sort.byDateAccessed", "Date Accessed", "Letzter Zugriff"),
        ("sort.byDateLastOpened", "Date Last Opened", "Zuletzt geöffnet"),
        ("network.forgetPassword", "Forget Password…", "Gespeichertes Passwort entfernen\u{00A0}…"),
        ("tag.addToFavorites", "Add to Favorite Tags", "Zu Favoritentags hinzufügen"),
        ("file.previewAnyway", "Preview Anyway", "Trotzdem anzeigen"),
        ("help.uninstall", "Uninstall MacExplorer…", "MacExplorer deinstallieren\u{00A0}…"),
        ("network.shareScreen", "Share Screen…", "Bildschirm freigeben\u{00A0}…"),
        ("tools.sharingSettings", "Sharing Settings…", "Einstellungen für „Teilen“\u{00A0}…"),
        ("share.advancedSharing", "Advanced Sharing…", "Erweiterte Freigabe\u{00A0}…"),
        ("address.menu", "Address Bar", "Adressleiste"),
        ("view.statusBar", "Status Bar", "Statusleiste"),
    ])
    func standardTitles(id: String, english: String, german: String) throws {
        let descriptor = try #require(CommandCatalog.descriptor(for: CommandID(id)))
        LocalizationOverride.withLanguage("en") { #expect(descriptor.title == english) }
        LocalizationOverride.withLanguage("de") { #expect(descriptor.title == german) }
    }

    @Test(arguments: [
        ("file.pinToQuickAccess", CommandDescriptor.TitleVariant.alternate, "Unpin from Quick Access", "Von Schnellzugriff lösen"),
        ("file.addToFavorites", .alternate, "Remove from Favorites", "Aus Favoriten entfernen"),
        ("app.settings", .toolsMenu, "Folder Options…", "Ordneroptionen\u{00A0}…"),
        ("app.settings", .seeMore, "Options", "Optionen"),
        ("app.makeDefaultFileBrowser", .alternate, "Restore Finder as Default…", "Finder als Standard wiederherstellen\u{00A0}…"),
        ("view.detailsPane", .commandBar, "Details", "Details"),
        ("sort.menu", .commandBar, "Sort", "Sortieren"),
        ("view.statusBar", .alternate, "Hide Status Bar", "Statusleiste ausblenden"),
        ("view.commandBar", .alternate, "Hide Command Bar", "Befehlsleiste ausblenden"),
        ("edit.paste", .pasteIntoFolder, "Paste Into Folder", "In Ordner einsetzen"),
        ("file.rename", .renameVolume, "Rename Volume…", "Volume umbenennen\u{00A0}…"),
        ("file.openFileLocation", .folderLocation, "Open Folder Location", "Ordnerpfad öffnen"),
        ("file.openFileLocation", .showOriginal, "Show Original", "Original zeigen"),
        ("file.openFileLocation", .showDiskImage, "Show Disk Image", "Image zeigen"),
        ("column.chooseDetails", .headerMenu, "More…", "Weitere\u{00A0}…"),
        ("tab.reopenClosed", .alternate, "Reopen Closed Window", "Geschlossenes Fenster wieder öffnen"),
        ("tab.select9", .alternate, "Last Tab", "Letzter Tab"),
        ("window.fullScreen", .alternate, "Exit Full Screen", "Vollbildmodus beenden"),
        ("trash.restore", .restoreSelected, "Restore Selected Items", "Ausgewählte Objekte wiederherstellen"),
        ("share.sendToDesktop", .createAliasOnDesktop, "Create Alias on Desktop", "Alias auf dem Schreibtisch erstellen"),
        ("archive.compressToZip", .compressToZipFile, "Compress to ZIP File", "In ZIP-Datei komprimieren"),
        ("view.sidePaneWider", .previewPane, "Make Preview Pane Wider", "Vorschaubereich verbreitern"),
        ("group.collapse", .alternate, "Expand Group", "Gruppe erweitern"),
        ("cloud.pauseSync", .alternate, "Resume Syncing", "Synchronisierung fortsetzen"),
        ("view.hideSelected", .alternate, "Unhide Selected Items", "Ausgewählte Objekte einblenden"),
    ])
    func titleVariants(id: String, variant: CommandDescriptor.TitleVariant, english: String, german: String) throws {
        let descriptor = try #require(CommandCatalog.descriptor(for: CommandID(id)))
        #expect(descriptor.supports(.variant(variant)))
        LocalizationOverride.withLanguage("en") { #expect(descriptor.title(variant) == english) }
        LocalizationOverride.withLanguage("de") { #expect(descriptor.title(variant) == german) }
    }

    @Test func missingVariantFallsBackToTheStandardTitle() throws {
        let descriptor = try #require(CommandCatalog.descriptor(for: .editCut))
        #expect(!descriptor.supports(.variant(.alternate)))
        LocalizationOverride.withLanguage("en") {
            #expect(descriptor.title(.alternate) == "Cut")
            #expect(descriptor.title(count: 1) == "Cut")
            #expect(descriptor.title(count: 0) == "Cut")
        }
    }

    @Test(arguments: [
        ("file.open", 5, "Open 5 Items", "5 Objekte öffnen"),
        ("file.moveToTrash", 5, "Move 5 Items to Trash", "5 Objekte in den Papierkorb legen"),
        ("file.openInNewTab", 3, "Open 3 Folders in New Tabs", "3 Ordner in neuen Tabs öffnen"),
        ("archive.compressToMenu", 5, "Compress 5 Items To", "5 Objekte komprimieren in"),
        ("file.newFolderWithSelection", 4, "New Folder with Selection (4 Items)", "Neuer Ordner mit Auswahl (4 Objekte)"),
        ("file.createAlias", 2, "Create 2 Aliases", "2 Aliasse erstellen"),
        ("trash.restore", 12, "Restore 12 Items", "12 Objekte wiederherstellen"),
        ("edit.paste", 2, "Paste 2 Items", "2 Objekte einsetzen"),
        ("file.quickLook", 3, "Quick Look 3 Items", "Übersicht von 3 Objekten"),
    ])
    func countTitles(id: String, count: Int, english: String, german: String) throws {
        let descriptor = try #require(CommandCatalog.descriptor(for: CommandID(id)))
        LocalizationOverride.withLanguage("en") { #expect(descriptor.title(count: count) == english) }
        LocalizationOverride.withLanguage("de") { #expect(descriptor.title(count: count) == german) }
    }

    @Test(arguments: [
        ("file.quickLook", "Report.pdf", "Quick Look “Report.pdf”", "Übersicht von „Report.pdf“"),
        ("file.edit", "Preview", "Edit with Preview", "Mit Preview bearbeiten"),
        ("edit.undo", "Rename", "Undo Rename", "„Rename“ widerrufen"),
        ("edit.cut", "Notes", "Cut “Notes”", "„Notes“ ausschneiden"),
        ("drive.eject", "USB", "Eject “USB”", "„USB“ auswerfen"),
        ("archive.extractToFolderNamed", "Photos", "Extract to “Photos”", "Nach „Photos“ extrahieren"),
        ("search.findInCurrentFolder", "Downloads", "Find in “Downloads”", "In „Downloads“ suchen"),
        ("column.filter", "Size", "Filter “Size”", "„Size“ filtern"),
        ("trash.emptyVolume", "Backup", "Empty Trash on “Backup”…", "Papierkorb auf „Backup“ entleeren\u{00A0}…"),
        ("cloud.freeUpSpaceInCloud", "OneDrive", "Free Up Space in OneDrive…", "Speicherplatz in OneDrive freigeben\u{00A0}…"),
        ("cloud.openProviderApp", "OneDrive", "Open OneDrive", "OneDrive öffnen"),
        ("tools.uninstallApp", "Pages", "Uninstall “Pages”…", "„Pages“ deinstallieren\u{00A0}…"),
        ("sort.byColumn", "Album", "Album", "Album"),
        ("file.toggleFavoriteTag1", "Red", "Red", "Red"),
    ])
    func namedTitles(id: String, name: String, english: String, german: String) throws {
        let descriptor = try #require(CommandCatalog.descriptor(for: CommandID(id)))
        LocalizationOverride.withLanguage("en") { #expect(descriptor.title(name: name) == english) }
        LocalizationOverride.withLanguage("de") { #expect(descriptor.title(name: name) == german) }
    }

    @Test func titleSelectionDispatchesToTheRightForm() throws {
        let descriptor = try #require(CommandCatalog.descriptor(for: .fileRename))
        LocalizationOverride.withLanguage("en") {
            #expect(descriptor.title(for: .standard) == "Rename")
            #expect(descriptor.title(for: .variant(.renameVolume)) == "Rename Volume…")
            #expect(descriptor.title(for: .count(3)) == "Rename 3 Items")
            #expect(descriptor.title(for: .name("x")) == "Rename")
        }
        #expect(descriptor.supports(.count(2)))
        #expect(!descriptor.supports(.name("x")))
    }

    // MARK: Windows shortcuts (documentation)

    @Test func windowsShortcutsUseTheKeyNamesOfTheLanguage() throws {
        let newFolder = try #require(CommandCatalog.descriptor(for: .fileNewFolder))
        let properties = try #require(CommandCatalog.descriptor(for: .fileProperties))
        let back = try #require(CommandCatalog.descriptor(for: .goBack))
        LocalizationOverride.withLanguage("en") {
            #expect(newFolder.windowsShortcuts.map(\.displayString) == ["Ctrl+Shift+N"])
            #expect(properties.windowsShortcuts.map(\.displayString) == ["Alt+Enter", "Alt+Double-click"])
            #expect(back.windowsShortcuts.map(\.displayString) == ["Alt+←", "Backspace", "Mouse button 4"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(newFolder.windowsShortcuts.map(\.displayString) == ["Strg+Umschalt+N"])
            #expect(properties.windowsShortcuts.map(\.displayString) == ["Alt+Eingabe", "Alt+Doppelklick"])
            #expect(back.windowsShortcuts.map(\.displayString) == ["Alt+←", "Rücktaste", "Maustaste 4"])
        }
    }

    @Test(arguments: [
        ("file.moveToTrash", ["Delete", "Ctrl+D"]),
        ("view.detailsPane", ["Alt+Shift+P"]),
        ("column.sizeAllToFit", ["Ctrl+Plus"]),
        ("group.collapseAll", ["Ctrl+Num −"]),
        ("window.moveToMainDisplay", ["Win+Shift+←", "Win+Shift+→"]),
        ("app.globalNewWindow", ["Win+E"]),
        ("window.showContextMenu", ["Shift+F10", "Menu key"]),
        ("search.find", ["Ctrl+F", "Ctrl+E", "F3"]),
        ("tab.close", ["Ctrl+W", "Ctrl+F4", "Middle-click"]),
        ("app.settings", []),
    ])
    func windowsShortcutTranscription(id: String, expected: [String]) throws {
        let descriptor = try #require(CommandCatalog.descriptor(for: CommandID(id)))
        LocalizationOverride.withLanguage("en") { #expect(descriptor.windowsShortcuts.map(\.displayString) == expected) }
    }

    // MARK: Decision log

    @Test func decision56AdditionsExist() throws {
        for id: CommandID in [.fileResumeCopy, .fileNewHardLink, .windowGatherWindows, .windowCloseAll, .driveUnlock,
                              .networkForgetPassword, .trashEmptyVolume, .archiveFilenameEncoding, .toolsDefaultApps,
                              .viewNavigationPaneWider, .viewNavigationPaneNarrower, .viewSidePaneWider, .viewSidePaneNarrower,
                              .tagAddToFavorites, .tagRemoveFromFavorites, .filePreviewAnyway, .helpUninstall,
                              .searchCopySearchLink, .searchShowAllWithColor] {
            #expect(CommandCatalog.contains(id), "\(id)")
        }
        #expect(CommandCatalog.descriptor(for: .imageEraseObjects)?.isProvided == false)
        for id: CommandID in [.viewNavigationPaneWider, .viewNavigationPaneNarrower, .viewSidePaneWider, .viewSidePaneNarrower] {
            #expect(KeyBindingPreset.windows.bindings(for: id).isEmpty)
            #expect(KeyBindingPreset.finder.bindings(for: id).isEmpty)
        }
    }

    /// DEV-162: the buttons of the "You don't currently have permission to access this folder"
    /// page are commands (unbound, page-only, titled in English and German).
    @Test func accessDeniedPageCommands() throws {
        for id: CommandID in [.fileOpenAsAdministrator, .fileGetAccessPermanently] {
            let descriptor = try #require(CommandCatalog.descriptor(for: id))
            #expect(descriptor.kind == .action)
            #expect(descriptor.featureIDs == ["DEV-162"])
            #expect(KeyBindingPreset.windows.hasEntry(for: id) && KeyBindingPreset.windows.bindings(for: id).isEmpty)
            #expect(KeyBindingPreset.finder.bindings(for: id).isEmpty)
            #expect(MenuLayout.menuBarExclusions.contains(id) && !MenuLayout.menuBarContains(id))
        }
        #expect(CommandID.fileOpenAsAdministrator.rawValue == "file.openAsAdministrator")
        #expect(CommandID.fileGetAccessPermanently.rawValue == "file.getAccessPermanently")
        LocalizationOverride.withLanguage("en") {
            #expect(CommandCatalog.title(of: .fileOpenAsAdministrator) == "Open as Administrator (Read-Only)")
            #expect(CommandCatalog.title(of: .fileGetAccessPermanently) == "Get Access Permanently…")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandCatalog.title(of: .fileOpenAsAdministrator) == "Als Administrator öffnen (schreibgeschützt)")
            #expect(CommandCatalog.title(of: .fileGetAccessPermanently) == "Dauerhaft Zugriff erhalten\u{00A0}…")
        }
    }

    @Test func copySearchLinkIsAnAliasOfCopyLink() throws {
        #expect(CommandCatalog.canonicalID(for: .searchCopySearchLink) == .searchCopyLink)
        #expect(CommandCatalog.descriptor(for: .searchCopySearchLink)?.id == .searchCopyLink)
        #expect(!CommandCatalog.ids.contains(.searchCopySearchLink))
        LocalizationOverride.withLanguage("en") { #expect(CommandCatalog.title(of: .searchCopySearchLink) == "Copy Search Link") }
    }

    @Test func unknownIDsResolveToNothing() {
        #expect(CommandCatalog.descriptor(for: "file.doesNotExist") == nil)
        #expect(!CommandCatalog.contains("nope"))
        #expect(CommandCatalog.title(of: "file.doesNotExist") == "file.doesNotExist")
        #expect(!CommandCatalog.isWellFormed("File.open"))
        #expect(!CommandCatalog.isWellFormed("file.Open"))
        #expect(!CommandCatalog.isWellFormed("ribbon.show"))
        #expect(CommandCatalog.isWellFormed("tag.addToFavorites"))
    }

    @Test func noRibbonOrColumnsLayoutCommandExists() {
        // CMD-175, D-15: no ribbon panel, no Miller columns layout (D-16 now allows the updater).
        for descriptor in CommandCatalog.descriptors {
            let raw = descriptor.id.rawValue.lowercased()
            #expect(!raw.contains("ribbon"))
            #expect(!raw.contains("layoutcolumns"))
        }
    }

    /// CMD-175: every ribbon research ID CMD-040…CMD-174 is in the feature IDs of a menu-bar command
    /// or in the documented not-applicable list.
    @Test func ribbonCommandsAreMappedToTheMenuBar() {
        let researchIDs = [40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77,
                           100, 101, 102, 103, 104, 105, 106, 107, 120, 121, 122, 123, 124, 125, 126, 127, 128, 129, 130, 131, 132, 133,
                           140, 141, 142, 143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160,
                           161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174].map { String(format: "CMD-%03d", $0) }
        #expect(researchIDs.count == 85)
        var mapped: Set<String> = []
        for descriptor in CommandCatalog.descriptors where MenuLayout.menuBarContains(descriptor.id) {
            mapped.formUnion(descriptor.featureIDs)
        }
        for id in researchIDs {
            let covered = mapped.contains(id) || CommandCatalog.notApplicableFeatureIDs.contains(id)
            #expect(covered, "\(id) is neither mapped nor documented as not applicable")
        }
    }

    /// NAV-090: the navigation bindings of the Windows preset.
    @Test(arguments: [
        ("address.edit", ["⌘L"]),
        ("go.goToFolder", ["⇧⌘G"]),
        ("go.findCommandOrFolder", ["⌥⌘P"]),
        ("address.showHistory", ["F4", "⌥↓@A"]),
        ("go.back", ["⌘[", "⌘←@L", "⌫@L"]),
        ("go.forward", ["⌘]", "⌘→@L"]),
        ("go.up", ["⌘↑@L"]),
        ("go.enclosingInNewTab", ["⌃⌘↑"]),
        ("view.refresh", ["⌘R", "F5"]),
        ("view.stop", ["⌘.@L", "⎋@L"]),
        ("window.focusNextArea", ["F6", "⇥@L"]),
        ("window.focusPreviousArea", ["⇧F6", "⇧⇥@L"]),
        ("file.newWindow", ["⌘N"]),
        ("tab.new", ["⌘T"]),
        ("tab.close", ["⌘W"]),
        ("tab.next", ["⌃⇥", "⇧⌘]"]),
        ("tab.previous", ["⌃⇧⇥", "⇧⌘["]),
        ("nav.expandToCurrentFolder", ["⇧⌘E"]),
        ("edit.copyAsPath", ["⇧⌘C", "⌥⌘C"]),
        ("file.openFileLocation", ["⌥⌘R"]),
        ("search.find", ["⌘F", "F3"]),
        ("window.showContextMenu", ["⇧⌘M", "⇧F10", "⌃↩@L", "Menu@L"]),
        ("window.fullScreen", ["⌃⌘F"]),
        ("app.globalNewWindow", ["⌥⌘E@G"]),
    ] as [(String, [String])])
    func navigationShortcutMap(id: String, expected: [String]) {
        #expect(KeyBindingPreset.windows.bindings(for: CommandID(id)) == expected.map(TestShortcut.parse))
    }

    /// CMD-350: menu bar focus stays with the system (⌃F2): no command is bound to plain F10 or
    /// to ⌃F2 in either preset, in any scope (only ⇧F10 opens the context menu).
    @Test(arguments: KeyBindingPreset.allCases)
    func noCommandIsBoundToF10OrControlF2(preset: KeyBindingPreset) {
        let f10 = KeyChord(.function(10))
        let controlF2 = KeyChord(.function(2), [.control])
        for (id, shortcuts) in preset.table {
            for shortcut in shortcuts {
                var chord = shortcut.chord
                chord.modifiers.remove(.function)
                #expect(chord != f10, "\(preset) \(id) is bound to F10")
                #expect(chord != controlF2, "\(preset) \(id) is bound to ⌃F2")
            }
        }
        let resolver = EffectiveShortcutResolver(preset: preset)
        for scope in KeyShortcut.Scope.allCases {
            #expect(resolver.command(for: f10, focus: scope) == nil, "\(preset) \(scope): F10")
            #expect(resolver.command(for: controlF2, focus: scope) == nil, "\(preset) \(scope): ⌃F2")
        }
        #expect(resolver.command(for: KeyChord(.function(10), [.shift]), focus: .itemList) == .windowShowContextMenu)
    }

    @Test func navigationFinderPresetDifferences() {
        #expect(KeyBindingPreset.finder.bindings(for: .goBack) == ["⌘[", "⌘←@L"].map(TestShortcut.parse))
        #expect(KeyBindingPreset.finder.bindings(for: .fileOpenFileLocation) == ["⌘R"].map(TestShortcut.parse))
        #expect(KeyBindingPreset.finder.bindings(for: .viewRefresh) == ["⌥⌘R", "F5"].map(TestShortcut.parse))
        #expect(KeyBindingPreset.finder.bindings(for: .goThisMac) == ["⇧⌘C"].map(TestShortcut.parse))
        #expect(KeyBindingPreset.finder.bindings(for: .editCopyAsPath) == ["⌥⌘C"].map(TestShortcut.parse))
        // No navigation binding uses ⌥ + an arrow or ⌥ + a letter as a menu key equivalent.
        for preset in KeyBindingPreset.allCases {
            for id in [CommandID.goBack, .goForward, .goUp, .goEnclosingInNewTab, .addressEdit, .goGoToFolder] {
                for shortcut in preset.bindings(for: id) {
                    #expect(!(shortcut.chord.modifiers == [.option] && (shortcut.chord.key.isArrow || shortcut.chord.key.isPrintable)))
                }
            }
        }
    }

    /// MAC-G005: opening, closing and toggling keys.
    @Test func quickLookKeysPerPreset() {
        let windows = KeyBindingPreset.windows
        let finder = KeyBindingPreset.finder
        #expect(windows.bindings(for: .fileQuickLook) == ["Space@L"].map(TestShortcut.parse))
        #expect(windows.bindings(for: .editRedo).contains(TestShortcut.parse("⌘Y")))
        #expect(windows.bindings(for: .selectToggleFocused) == ["⌥Space@I"].map(TestShortcut.parse))
        #expect(windows.bindings(for: .mediaSlideShow) == ["⌥⌘Y"].map(TestShortcut.parse))
        #expect(windows.bindings(for: .fileQuickLookFullScreen).isEmpty)
        #expect(finder.bindings(for: .fileQuickLook) == ["Space@L", "⌘Y"].map(TestShortcut.parse))
        #expect(finder.bindings(for: .fileQuickLookFullScreen) == ["⌥Space@L"].map(TestShortcut.parse))
        #expect(finder.bindings(for: .selectToggleFocused) == ["⇧Space@I"].map(TestShortcut.parse))
        #expect(!finder.bindings(for: .editRedo).contains(TestShortcut.parse("⌘Y")))
        #expect(finder.bindings(for: .mediaSlideShow) == ["⌥⌘Y"].map(TestShortcut.parse))
    }

    @Test func suggestedShortcutsAreNeverDefaults() {
        let expected: [CommandID: String] = [
            .appGlobalSearch: "⌃⇧⌘F@G", .editCopyTo: "⌃⇧⌘C", .editMoveTo: "⌃⇧⌘M",
            .toolsOpenInTerminal: "⌃⇧⌘T", .fileNewTextDocument: "⌃⇧⌘N",
        ]
        for (id, text) in expected {
            #expect(CommandCatalog.descriptor(for: id)?.suggestedShortcut == TestShortcut.parse(text), "\(id)")
            for preset in KeyBindingPreset.allCases {
                #expect(preset.bindings(for: id).isEmpty, "\(id) must be unassigned by default")
            }
        }
        let withSuggestion = CommandCatalog.descriptors.filter { $0.suggestedShortcut != nil }.map(\.id)
        #expect(Set(withSuggestion) == Set(expected.keys))
    }

    @Test func notApplicableFeaturesHaveNoCommand() {
        for id in ["CMD-047", "CMD-105", "CMD-153", "CMD-158", "CMD-174"] {
            #expect(CommandCatalog.descriptors.allSatisfy { !$0.featureIDs.contains(id) }, "\(id)")
            #expect(CommandCatalog.notApplicableFeatureIDs.contains(id))
        }
    }

    // MARK: Layout direction

    @Test func closeTabsToTheRightFollowsTheLayoutDirection() throws {
        let descriptor = try #require(CommandCatalog.descriptor(for: .tabCloseToRight))
        #expect(descriptor.supports(.variant(.rightToLeft)))
        LocalizationOverride.withLanguage("en") {
            #expect(descriptor.title(isRightToLeft: false) == "Close Tabs to the Right")
            #expect(descriptor.title(isRightToLeft: true) == "Close Tabs to the Left")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(descriptor.title(isRightToLeft: true) == "Tabs links schließen")
        }
        // Commands without a right-to-left variant keep their title.
        let closeOthers = try #require(CommandCatalog.descriptor(for: .tabCloseOthers))
        #expect(closeOthers.title(isRightToLeft: true) == closeOthers.title)
    }
}
