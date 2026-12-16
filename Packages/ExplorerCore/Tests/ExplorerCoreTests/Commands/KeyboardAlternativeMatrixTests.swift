import Foundation
import Testing
@testable import ExplorerCore

/// A11Y-G040: the keyboard alternative matrix for mouse-only interactions.
struct KeyboardAlternativeMatrixTests {
    @Test func matrixHasRowsK1ToK34() {
        #expect(CommandCatalog.keyboardAlternatives.map(\.id) == (1...34).map { "K\($0)" })
    }

    @Test(arguments: CommandCatalog.keyboardAlternatives)
    func everyRowCommandExistsAndIsInTheMenuBar(row: CommandCatalog.KeyboardAlternative) {
        for id in row.commands {
            #expect(CommandCatalog.contains(id), "\(row.id): \(id)")
            #expect(MenuLayout.menuBarContains(id), "\(row.id): \(id) is not reachable from the menu bar")
        }
        for key in row.keys {
            #expect(row.commands.contains(key.command), "\(row.id): \(key.command) is keyed but not listed")
        }
    }

    @Test(arguments: CommandCatalog.keyboardAlternatives)
    func namedKeysAreTheEffectiveWindowsBindings(row: CommandCatalog.KeyboardAlternative) {
        let resolver = EffectiveShortcutResolver(preset: .windows)
        for key in row.keys {
            #expect(resolver.shortcuts(for: key.command).contains(key.shortcut), "\(row.id): \(key.command) lacks \(key.shortcut)")
        }
    }

    @Test func rowsWithoutCommands() {
        let empty = CommandCatalog.keyboardAlternatives.filter(\.commands.isEmpty).map(\.id)
        #expect(empty == ["K24", "K27", "K30", "K32"])
    }

    @Test func paneWidthCommandsCloseTheK20Gap() throws {
        // K20 (drag a pane splitter): D-56 added the pane-width commands without default keys; the
        // row names them and records the VoiceOver/Switch Control path (adjustable splitters).
        let k20 = try #require(CommandCatalog.keyboardAlternatives.first { $0.id == "K20" })
        let commands: [CommandID] = [.viewNavigationPaneWider, .viewNavigationPaneNarrower, .viewSidePaneWider, .viewSidePaneNarrower]
        #expect(k20.commands == commands)
        #expect(k20.keys.isEmpty, "the pane-width commands have no default keys")
        #expect(k20.featureIDs.contains("PANE-069") && k20.featureIDs.contains("PANE-081"))
        #expect(k20.assistivePath == .adjustableSplitter(step: 10))
        let resolver = EffectiveShortcutResolver(preset: .windows)
        for id in commands {
            #expect(MenuLayout.menuBarContains(id))
            #expect(CommandCatalog.descriptor(for: id)?.featureIDs.contains("A11Y-G040") == true)
            #expect(resolver.shortcuts(for: id).isEmpty, "\(id) has no default key (D-56)")
        }
        #expect(CommandCatalog.keyboardAlternatives.filter { $0.assistivePath != nil }.map(\.id) == ["K20"])
    }
}

/// Appendix A §3.1–§3.3 as data.
struct OutsideMenuKeysTests {
    @Test func rowsAreUniqueAndReferToCatalogCommands() {
        let rows = CommandCatalog.outsideMenuKeys
        #expect(Set(rows.map(\.id)).count == rows.count)
        #expect(rows.count == 62)
        for row in rows {
            #expect(!row.scopes.isEmpty, "\(row.id)")
            #expect(!row.featureIDs.isEmpty, "\(row.id)")
            for id in row.commands { #expect(CommandCatalog.contains(id), "\(row.id): \(id)") }
            for chord in row.chords { #expect(chord.encodingIssue == nil, "\(row.id): \(chord)") }
            LocalizationOverride.withLanguage("en") { #expect(row.description != row.descriptionKey, "\(row.id)") }
            LocalizationOverride.withLanguage("de") { #expect(row.description != row.descriptionKey, "\(row.id)") }
        }
        #expect(rows.first { $0.id == "typeAhead" }?.chords.isEmpty == true)
    }

    /// Keys with a command are bindings of one of the row's commands in one of the presets.
    @Test(arguments: ["openSelection", "openWithCommandDown", "up", "backForward", "deleteGoesBack", "forwardDelete",
                      "shiftForwardDelete", "space", "optionSpace", "shiftSpace", "optionReturn", "treeExpandCollapse",
                      "treeRecursive", "treeKeypad", "groupHeader", "contextMenu", "focusCycle", "escape", "moveTab",
                      "addressNewTabOrWindow", "addressHistory", "searchEscape", "searchInNewTab"])
    func commandKeysAreBindings(rowID: String) throws {
        let row = try #require(CommandCatalog.outsideMenuKeys.first { $0.id == rowID })
        for chord in row.chords {
            let bound = KeyBindingPreset.allCases.contains { preset in
                row.commands.contains { preset.bindings(for: $0).contains { $0.chord == chord } }
            }
            #expect(bound, "\(rowID): \(chord.displayString()) is not a binding of \(row.commands)")
        }
    }

    @Test func reusedChordsAcrossScopes() {
        // §3.4: ⎋ has a meaning in the list, the rename, address and search fields, dialogs, Quick Look, slide show and drags.
        let escape = CommandCatalog.outsideMenuKeys(using: KeyChord(.escape))
        let scopes = Set(escape.flatMap(\.scopes))
        #expect(scopes.isSuperset(of: [.itemList, .renameField, .addressField, .searchField, .dialog, .quickLook, .slideShow, .drag]))
        let space = Set(CommandCatalog.outsideMenuKeys(using: KeyChord(.space)).flatMap(\.scopes))
        #expect(space.isSuperset(of: [.itemList, .drag, .slideShow, .mediaPreview, .dialog, .quickLook]))
    }

    @Test func descriptionsInBothLanguages() {
        let row = CommandCatalog.outsideMenuKeys.first { $0.id == "deleteGoesBack" }
        LocalizationOverride.withLanguage("en") { #expect(row?.description == "Go back (Windows Backspace; never deletes)") }
        LocalizationOverride.withLanguage("de") { #expect(row?.description == "Zurück (Windows-Rücktaste; löscht nie)") }
    }
}
