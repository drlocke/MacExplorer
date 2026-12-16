import Foundation
import Testing
@testable import ExplorerCore

/// The Windows and Finder-compatible presets (CMD-000, CMD-520, VIEW-010, MENUS-G17, MENUS-G19,
/// MENUS-G21, MENUS-G23, A11Y-G050).
struct KeyBindingPresetTests {
    @Test(arguments: KeyBindingPreset.allCases)
    func presetsAreComplete(preset: KeyBindingPreset) {
        for id in CommandCatalog.ids {
            #expect(preset.hasEntry(for: id), "\(preset) has no entry for \(id)")
        }
        #expect(preset.table.count == CommandCatalog.ids.count)
        #expect(Set(preset.table.keys) == Set(CommandCatalog.ids))
    }

    @Test func presetTitles() {
        LocalizationOverride.withLanguage("en") {
            #expect(KeyBindingPreset.windows.title == "Windows")
            #expect(KeyBindingPreset.finder.title == "Finder-compatible")
        }
        LocalizationOverride.withLanguage("de") { #expect(KeyBindingPreset.finder.title == "Finder-kompatibel") }
    }

    /// The differences between the presets are exactly the rows of Appendix A §1.2 plus D-50.
    @Test func presetDifferencesEqualTheAppendixTable() {
        let expected: Set<CommandID> = [
            // ↩ in the item list
            .fileOpen, .fileRename,
            // ⌫ in the item list and tree
            .goBack,
            // view layouts on ⌘1–⌘4
            .viewLayoutLargeIcons, .viewLayoutDetails, .viewLayoutList, .viewLayoutExtraLargeIcons,
            // Go to tab n unbound
            .tabSelect1, .tabSelect2, .tabSelect3, .tabSelect4, .tabSelect5, .tabSelect6, .tabSelect7, .tabSelect8, .tabSelect9,
            // ⌘R
            .viewRefresh, .fileOpenFileLocation,
            // ⌘Y
            .editRedo, .fileQuickLook,
            // ⇧⌘C
            .editCopyAsPath, .goThisMac,
            // ⇧⌘T
            .tabReopenClosed, .viewAlwaysShowTabBar,
            // ⌥Space / ⇧Space
            .selectToggleFocused, .fileQuickLookFullScreen,
            // ⌘⌫ in the Trash
            .fileMoveToTrash, .fileDeletePermanently, .trashRestore,
            // Sort By and Group By digit order
            .sortByDateModified, .sortByType, .sortBySize, .sortByDateCreated, .sortByTags, .sortByDateAdded, .sortByDateLastOpened,
            .groupByDateModified, .groupByType, .groupBySize, .groupByDateCreated, .groupByTags, .groupByDateAdded, .groupByDateLastOpened,
            // D-50: ⌃⌘I (Show Summary Info) is an alternate of file.properties
            .fileProperties,
        ]
        #expect(Set(KeyBindingPreset.finder.differences(from: .windows)) == expected)
        #expect(Set(KeyBindingPreset.finderDifferences.keys) == expected)
    }

    @Test func finderPresetSpecifics() {
        let finder = KeyBindingPreset.finder
        #expect(finder.bindings(for: .fileOpen) == ["⌘O", "⌘↓@L"].map(TestShortcut.parse))
        #expect(finder.bindings(for: .fileRename) == ["F2", "↩@L"].map(TestShortcut.parse))
        #expect(finder.bindings(for: .fileProperties) == ["⌘I", "⌥↩@L", "⌃⌘I"].map(TestShortcut.parse))
        #expect(finder.bindings(for: .tabReopenClosed).isEmpty)
        #expect(finder.bindings(for: .viewAlwaysShowTabBar) == ["⇧⌘T"].map(TestShortcut.parse))
        #expect(finder.bindings(for: .trashRestore) == ["⌘⌫@Tr"].map(TestShortcut.parse))
        #expect(finder.bindings(for: .fileMoveToTrash) == ["⌘⌫@!Tr", "⌦@L@!Tr"].map(TestShortcut.parse))
        #expect(finder.bindings(for: .fileDeletePermanently) == ["⌥⌘⌫", "⇧⌦@L@!Tr"].map(TestShortcut.parse))
        #expect(finder.bindings(for: .sortByDateCreated).isEmpty)
        #expect(finder.bindings(for: .groupByDateCreated).isEmpty)
        for n in 1...9 {
            #expect(finder.bindings(for: CommandID("tab.select\(n)")).isEmpty)
        }
    }

    /// VIEW-010: ⌃⇧1…⌃⇧8 select the eight layouts in both presets; ⌘1…⌘9 are tabs (Windows) and
    /// ⌘1–⌘4 layouts (Finder).
    @Test func layoutShortcuts() {
        let layouts = CommandCatalog.members(of: .layout)
        for (index, id) in layouts.enumerated() {
            let control = KeyShortcut(KeyChord(Character(String(index + 1)), [.control, .shift]))
            #expect(KeyBindingPreset.windows.bindings(for: id) == [control])
            #expect(KeyBindingPreset.finder.bindings(for: id).first == control)
            for preset in KeyBindingPreset.allCases {
                for shortcut in preset.bindings(for: id) {
                    #expect(shortcut.chord.modifiers != [.shift, .command] && shortcut.chord.modifiers != [.control, .command])
                }
            }
        }
        #expect(KeyBindingPreset.finder.bindings(for: .viewLayoutLargeIcons).last == TestShortcut.parse("⌘1"))
        #expect(KeyBindingPreset.finder.bindings(for: .viewLayoutDetails).last == TestShortcut.parse("⌘2"))
        #expect(KeyBindingPreset.finder.bindings(for: .viewLayoutList).last == TestShortcut.parse("⌘3"))
        #expect(KeyBindingPreset.finder.bindings(for: .viewLayoutExtraLargeIcons).last == TestShortcut.parse("⌘4"))
        for n in 1...9 {
            #expect(KeyBindingPreset.windows.bindings(for: CommandID("tab.select\(n)")) == [TestShortcut.parse("⌘\(n)")])
        }
    }

    /// MENUS-G23 and CMD-520: the corrected default bindings.
    @Test func correctedDefaultBindings() {
        let windows = KeyBindingPreset.windows
        #expect(windows.bindings(for: .columnSizeAllToFit) == ["⌃+", "⌃=", "⌃Num+"].map(TestShortcut.parse))
        #expect(windows.bindings(for: .viewZoomIn) == ["⌘+", "⌘=", "⌘Num+"].map(TestShortcut.parse))
        #expect(windows.bindings(for: .viewZoomOut) == ["⌘−", "⌘Num−"].map(TestShortcut.parse))
        #expect(windows.bindings(for: .viewZoomActualSize) == ["⌘0"].map(TestShortcut.parse))
        #expect(windows.bindings(for: .appGlobalNewWindow) == ["⌥⌘E@G"].map(TestShortcut.parse))
        #expect(windows.bindings(for: .windowShowContextMenu).first == TestShortcut.parse("⇧⌘M"))
        #expect(windows.bindings(for: .helpMacExplorerHelp) == ["⌘?", "F1"].map(TestShortcut.parse))
        #expect(windows.bindings(for: .viewDetailsPane) == ["⌥⌘I", "⌥⇧⌘P"].map(TestShortcut.parse))
        for id: CommandID in [.appGlobalSearch, .toolsOpenInTerminal, .editMoveTo, .editCopyTo, .fileNewTextDocument, .tabDuplicate, .trashEmptyVolume] {
            #expect(windows.bindings(for: id).isEmpty, "\(id)")
        }
        let sort: [CommandID] = [.sortByName, .sortByDateModified, .sortByType, .sortBySize, .sortByDateCreated, .sortByTags, .sortByDateAdded]
        for (index, id) in sort.enumerated() {
            #expect(windows.bindings(for: id) == [KeyShortcut(KeyChord(Character(String(index + 1)), [.control, .option, .command]))])
        }
        let group: [CommandID] = [.groupNone, .groupByName, .groupByDateModified, .groupByType, .groupBySize, .groupByDateCreated, .groupByTags, .groupByDateAdded]
        for (index, id) in group.enumerated() {
            #expect(windows.bindings(for: id) == [KeyShortcut(KeyChord(Character(String(index)), [.control, .command]))])
        }
        // Trash: ⌘⌫ and ⌦ are Delete Permanently… (Windows preset).
        #expect(windows.bindings(for: .fileDeletePermanently) == ["⌥⌘⌫", "⇧⌦@L", "⌘⌫@Tr", "⌦@L@Tr"].map(TestShortcut.parse))
    }

    /// D-05: the global new-window shortcut is ⌥⌘E in both presets, and Eject All moved from ⌥⌘E
    /// to ⌥⇧⌘E, because the system-wide hot key takes ⌥⌘E before MacExplorer sees it.
    @Test(arguments: KeyBindingPreset.allCases)
    func globalNewWindowIsOptionCommandEAndEjectAllMoved(preset: KeyBindingPreset) {
        #expect(preset.bindings(for: .appGlobalNewWindow) == ["⌥⌘E@G"].map(TestShortcut.parse))
        #expect(preset.bindings(for: .driveEjectAll) == ["⌥⇧⌘E"].map(TestShortcut.parse))
        #expect(preset.bindings(for: .driveEject) == ["⌘E"].map(TestShortcut.parse), "⌘E stays Eject")
        #expect(preset.bindings(for: .navExpandToCurrentFolder) == ["⇧⌘E"].map(TestShortcut.parse))
        let resolver = EffectiveShortcutResolver(preset: preset)
        #expect(resolver.displayedShortcut(for: .driveEjectAll)?.displayString() == "⌥⇧⌘E")
        #expect(resolver.command(for: KeyChord("e", [.shift, .option, .command]), focus: .itemList) == .driveEjectAll)
    }

    /// Rule 13: no in-app binding of either preset uses the chord of a global hotkey, above all
    /// not the default ⌥⌘E of `general.globalShortcut.openWindow`.
    @Test(arguments: KeyBindingPreset.allCases)
    func noInAppBindingUsesAGlobalChord(preset: KeyBindingPreset) throws {
        let globalChords = Set(preset.table.values.flatMap { $0 }.filter(\.isGlobal).map(\.chord))
        let setting = try #require(AppSettings.GlobalShortcut.defaultOpenWindow.keyChord)
        #expect(globalChords == [setting])
        for avoidVoiceOverKeys in [false, true] {
            let resolver = EffectiveShortcutResolver(preset: preset, avoidVoiceOverKeys: avoidVoiceOverKeys)
            for (id, shortcuts) in resolver.table {
                for shortcut in shortcuts where !shortcut.isGlobal {
                    #expect(!globalChords.contains(shortcut.chord), "\(preset) \(id): \(shortcut.displayString()) is a global hotkey")
                    #expect(shortcut.chord != KeyChord("e", [.option, .command]), "\(preset) \(id): ⌥⌘E")
                }
            }
        }
    }

    @Test func noPresetUsesSupersededChords() {
        for preset in KeyBindingPreset.allCases {
            for (id, shortcuts) in preset.table {
                for shortcut in shortcuts {
                    let chord = shortcut.chord
                    #expect(chord != KeyChord(.delete, [.option, .shift, .command]), "\(id): ⌥⇧⌘⌫ (D-10)")
                    #expect(chord != KeyChord("9", [.control, .shift]), "\(id): ⌃⇧9 (D-15)")
                    #expect(chord != KeyChord("e", [.control, .option, .command]), "\(id): ⌃⌥⌘E (D-05)")
                    #expect(chord != KeyChord(.tab, [.option, .command]) && chord != KeyChord(.tab, [.option, .shift, .command]), "\(id): D-20")
                    if id == .columnSizeAllToFit { #expect(chord != KeyChord("=", [.control]) || shortcuts.first?.chord == KeyChord("+", [.control])) }
                }
            }
        }
    }

    /// MENUS-G23: these keys are responder-level bindings, never menu key equivalents.
    @Test func textEditingKeysAreResponderLevel() {
        let keys: [KeyChord] = [
            KeyChord(.forwardDelete), KeyChord(.forwardDelete, [.shift]), KeyChord(.leftArrow, [.command]),
            KeyChord(.rightArrow, [.command]), KeyChord(.delete), KeyChord(.return), KeyChord(.home), KeyChord(.end),
            KeyChord(.space), KeyChord(.space, [.option]), KeyChord(.return, [.option]),
        ]
        for preset in KeyBindingPreset.allCases {
            for (id, shortcuts) in preset.table {
                for shortcut in shortcuts where keys.contains(shortcut.chord) {
                    #expect(shortcut.kind == .responder, "\(preset) \(id): \(shortcut)")
                }
            }
        }
    }

    /// MENUS-G17 / A11Y-G050: no ⌃⌥ default except Sort By; the VoiceOver-safe remap.
    @Test(arguments: KeyBindingPreset.allCases)
    func voiceOverNamespaceIsAvoided(preset: KeyBindingPreset) {
        for (id, shortcuts) in preset.table {
            for shortcut in shortcuts where shortcut.chord.modifiers.isSuperset(of: [.control, .option]) {
                #expect(CommandCatalog.descriptor(for: id)?.radioGroup == .sortKey, "\(id) uses ⌃⌥")
                #expect(shortcut.chord.modifiers == [.control, .option, .command])
                #expect(shortcut.chord.key.isDigitRowKey)
                if case .character(let digit) = shortcut.chord.key { #expect(("1"..."7").contains(String(digit)), "Sort By is capped at 7") }
            }
        }
        let remapped = EffectiveShortcutResolver(preset: preset, avoidVoiceOverKeys: true)
        for id in CommandCatalog.ids {
            for shortcut in remapped.shortcuts(for: id) {
                #expect(!shortcut.chord.modifiers.isSuperset(of: [.control, .option]), "\(id) keeps ⌃⌥ with Avoid VoiceOver keys")
                #expect(shortcut.chord != KeyChord("8", [.option, .command]))
            }
        }
        #expect(remapped.shortcuts(for: .sortByName) == [TestShortcut.parse("⌥⌘1")])
    }

    /// MENUS-G19 and MENUS-G21: no ⌃+arrow, ⌃⇧+arrow, fn tiling, ⌃+digit, ⌃⌥+digit, ⇧⌘+digit or ⌃⇧⌘+digit.
    @Test(arguments: KeyBindingPreset.allCases)
    func missionControlScreenshotAndDesktopChordsAreFree(preset: KeyBindingPreset) {
        for (id, shortcuts) in preset.table {
            for shortcut in shortcuts {
                let chord = shortcut.chord
                let modifiers = chord.modifiers
                if chord.key.isArrow {
                    #expect(modifiers != [.control] && modifiers != [.control, .shift], "\(id): ⌃ arrows")
                }
                #expect(!modifiers.contains(.function), "\(id): fn chord")
                if chord.key.isDigitRowKey {
                    #expect(modifiers != [.control] && modifiers != [.control, .option], "\(id): ⌃ digit")
                    #expect(modifiers != [.shift, .command] && modifiers != [.control, .shift, .command], "\(id): screenshot digit")
                }
                if case .keypad(.digit) = chord.key { #expect(modifiers != [.control]) }
            }
        }
    }

    // MARK: Linked settings

    @Test func linkedSettingDefaults() {
        #expect(KeyBindingPreset.windows.linkedSettingDefaults == .init(returnKeyRenames: false, deleteKeyAction: .goBack, commandYAction: .redo, optionDoubleClick: .properties))
        #expect(KeyBindingPreset.finder.linkedSettingDefaults == .init(returnKeyRenames: true, deleteKeyAction: .nothing, commandYAction: .quickLook, optionDoubleClick: .openAndCloseWindow))
        for preset in KeyBindingPreset.allCases {
            let read = KeyBindingPreset.linkedSettings(effectiveBindings: preset.bindings(for:), optionDoubleClick: preset.linkedSettingDefaults.optionDoubleClick)
            #expect(read == preset.linkedSettingDefaults, "\(preset)")
        }
    }

    @Test func applyingTheOtherPresetsLinkedSettingsProducesItsBindings() {
        let windows = KeyBindingPreset.windows
        let overrides = windows.applying(KeyBindingPreset.finder.linkedSettingDefaults, to: [:])
        let resolver = EffectiveShortcutResolver(preset: .windows, overrides: overrides)
        #expect(resolver.shortcuts(for: .fileRename) == ["F2", "↩@L"].map(TestShortcut.parse))
        #expect(resolver.shortcuts(for: .fileOpen) == ["⌘O", "⌘↓@L"].map(TestShortcut.parse))
        #expect(resolver.shortcuts(for: .goBack) == ["⌘[", "⌘←@L"].map(TestShortcut.parse))
        #expect(resolver.shortcuts(for: .editRedo) == ["⇧⌘Z"].map(TestShortcut.parse))
        #expect(resolver.shortcuts(for: .fileQuickLook) == ["Space@L", "⌘Y"].map(TestShortcut.parse))
        #expect(Set(overrides.keys) == [.fileOpen, .fileRename, .goBack, .editRedo, .fileQuickLook])
        let read = KeyBindingPreset.linkedSettings(effectiveBindings: resolver.shortcuts(for:), optionDoubleClick: .openAndCloseWindow)
        #expect(read == KeyBindingPreset.finder.linkedSettingDefaults)
        // Switching back to the preset's own values leaves no override.
        #expect(windows.applying(windows.linkedSettingDefaults, to: overrides).isEmpty)
    }

    @Test func applyingLinkedSettingsInTheFinderPreset() {
        let finder = KeyBindingPreset.finder
        var settings = finder.linkedSettingDefaults
        settings.deleteKeyAction = .goBack
        settings.commandYAction = .redo
        let overrides = finder.applying(settings, to: [:])
        #expect(overrides[.goBack] == ["⌘[", "⌘←@L", "⌫@L"].map(TestShortcut.parse))
        #expect(overrides[.editRedo] == ["⇧⌘Z", "⌘Y"].map(TestShortcut.parse))
        #expect(overrides[.fileQuickLook] == ["Space@L"].map(TestShortcut.parse))
        #expect(overrides[.fileRename] == nil)
        settings.returnKeyRenames = false
        let open = finder.applying(settings, to: overrides)
        #expect(open[.fileOpen] == ["⌘O", "⌘↓@L", "↩@L", "⌅@L"].map(TestShortcut.parse))
        #expect(open[.fileRename] == ["F2"].map(TestShortcut.parse))
    }

    @Test func applyingKeepsUnrelatedOverrides() {
        let custom: [CommandID: [KeyShortcut]] = [.toolsOpenInTerminal: [TestShortcut.parse("⌃⇧⌘T")]]
        let result = KeyBindingPreset.windows.applying(KeyBindingPreset.windows.linkedSettingDefaults, to: custom)
        #expect(result == custom)
    }

    // MARK: Gestures

    @Test func optionDoubleClickFollowsThePreset() {
        #expect(KeyBindingPreset.windows.commands(for: .optionDoubleClick) == [.fileProperties])
        #expect(KeyBindingPreset.finder.commands(for: .optionDoubleClick) == [.fileOpenAndCloseWindow])
        #expect(KeyBindingPreset.windows.commands(for: .optionDoubleClick, optionDoubleClick: .openAndCloseWindow) == [.fileOpenAndCloseWindow])
        #expect(KeyBindingPreset.windows.gestures(for: .fileProperties) == [.optionDoubleClick])
        #expect(KeyBindingPreset.finder.gestures(for: .fileProperties).isEmpty)
    }

    @Test func gesturesReferToCatalogCommandsAndHaveTitles() {
        for gesture in KeyBindingPreset.Gesture.allCases {
            let commands = KeyBindingPreset.windows.commands(for: gesture)
            #expect(!commands.isEmpty)
            for id in commands { #expect(CommandCatalog.contains(id), "\(gesture): \(id)") }
            LocalizationOverride.withLanguage("en") { #expect(gesture.title != gesture.titleKey) }
            LocalizationOverride.withLanguage("de") { #expect(gesture.title != gesture.titleKey) }
        }
        #expect(KeyBindingPreset.windows.commands(for: .middleClick) == [.fileOpenInNewTab])
        #expect(KeyBindingPreset.windows.commands(for: .doubleClickTabStrip) == [.windowZoom], "D-18: never New Tab")
        #expect(KeyBindingPreset.windows.gestures(for: .goBack) == [.mouseButton4, .swipeBack])
    }
}
