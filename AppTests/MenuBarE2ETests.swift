import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The window items of the File menu, the Find submenu, the Go lists and the Edit menu's
    /// system items (TAB-058, CMD-503, CMD-436).
    @Suite(.timeLimit(.minutes(2))) struct MenuBarE2ETests {
        static func build(_ fixture: AppTestFixture) -> MainMenuBuilder {
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            return builder
        }

        static func command(of item: NSMenuItem) -> CommandID? {
            (item.representedObject as? MenuItemCommand)?.command
        }

        @Test func theFileMenuHasTheWindowItemsInOrder() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = Self.build(fixture)
            let file = try #require(builder.menus[.file])
            let commands = file.items.compactMap(Self.command(of:))
            let expected: [CommandID] = [.fileNewWindow, .tabNew, .fileOpenInNewTab, .fileOpenInNewWindow, .tabClose, .windowCloseAll, .windowCloseWindow]
            let positions = try expected.map { command in try #require(commands.firstIndex(of: command), "\(command.rawValue) is in the File menu") }
            #expect(positions == positions.sorted(), "the window items keep the order of appendix A §4")
            func chord(_ command: CommandID) throws -> (String, NSEvent.ModifierFlags) {
                let item = try #require(builder.items(for: command).first { !$0.isHidden })
                return (item.keyEquivalent, item.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask))
            }
            #expect(try chord(.fileNewWindow) == ("n", .command))
            #expect(try chord(.tabNew) == ("t", .command))
            #expect(try chord(.fileOpenInNewTab) == ("\r", .command))
            #expect(try chord(.fileOpenInNewWindow) == ("\r", [.command, .option]))
            #expect(try chord(.tabClose) == ("w", .command))
            #expect(try chord(.windowCloseAll) == ("w", [.command, .option]))
            #expect(try chord(.windowCloseWindow).1 == [.command, .shift])
            #expect(try chord(.windowCloseWindow).0.lowercased() == "w")
        }

        @Test func theGoMenuListsFrequentAndRecentFolders() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = Self.build(fixture)
            for command in [CommandID.goFrequentFolders, .goRecentFolders] {
                let item = try #require(builder.items(for: command).first)
                #expect(item.submenu != nil, "\(command.rawValue) is a submenu")
                #expect(item.menu === builder.menus[.go])
            }
        }

        @Test func theFindSubmenuHoldsTheSearchTools() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = Self.build(fixture)
            let find = try #require(builder.items(for: .searchMenu).first)
            #expect(find.menu === builder.menus[.edit])
            let submenu = try #require(find.submenu)
            let commands = submenu.items.compactMap(Self.command(of:))
            for command in [CommandID.searchFind, .searchFindInThisMac, .searchFindInCurrentFolder, .searchSave, .searchInNewTab, .searchClose] {
                #expect(commands.contains(command), "\(command.rawValue) is in Edit ▸ Find")
            }
            let findItem = try #require(builder.items(for: .searchFind).first)
            #expect(findItem.keyEquivalent == "f")
            #expect(findItem.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == .command)
        }

        @Test func noCommandTakesTheCharacterViewerChord() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = Self.build(fixture)
            for item in builder.allItems where item.keyEquivalent == " " && !item.isHidden {
                #expect(item.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) != [.control, .command],
                        "⌃⌘Space stays with the Character Viewer (Edit ▸ Emoji & Symbols)")
            }
            // AppKit adds Emoji & Symbols to the menu with the standard edit actions; ours are nil-targeted.
            let edit = try #require(builder.menus[.edit])
            #expect(edit.items.contains { $0.action == #selector(NSText.copy(_:)) && $0.target == nil })
            #expect(edit.items.contains { $0.action == #selector(NSText.paste(_:)) && $0.target == nil })
        }

        @Test func theEditMenuGetsTheSystemItemsOnce() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = fixture.installMainMenu()
            for _ in 0..<3 {
                let edit = try #require(builder.menus[.edit])
                NSApp.mainMenu?.update()
                builder.menuNeedsUpdate(edit)
                builder.menuWillOpen(edit)
                await settle(200)
                builder.menuDidClose(edit)
                builder.scheduleRebuild()
                await settle(50)
            }
            let edit = try #require(builder.menus[.edit])
            NSApp.mainMenu?.update()
            builder.menuWillOpen(edit)
            await settle(200)
            builder.menuDidClose(edit)
            // AppKit adds Start Dictation and Emoji & Symbols once per menu bar (plus hidden
            // alternates carrying their fn/globe chords); rebuilding and reopening never add more.
            let visible = edit.items.filter { !$0.isHidden }.compactMap { $0.action.map(NSStringFromSelector) }
            for selector in ["orderFrontCharacterPalette:", "startDictation:"] {
                #expect(visible.filter { $0 == selector }.count <= 1, "\(selector) is shown once: \(visible)")
            }
        }

        /// OPS-096: File ▸ New ▸ lists Folder, Alias…, Symbolic Link… and Hard Link…, then one
        /// alphabetical list of the fixed new items and the templates — Core's merged order
        /// (`MenuLayout.merged`, the order of the context menu and the command bar too): case- and
        /// diacritic-insensitive, numbers by value, in the language MacExplorer runs in.
        @Test(arguments: ["en", "de"])
        func fileNewMergesTheTemplatesInTheUILanguagesOrder(language: String) async throws {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = language
            defer { LocalizationOverride.globalLanguage = previous }
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let templatesFolder = try fixture.folder("Templates")
            func user(_ name: String) -> NewItemTemplate {
                NewItemTemplate(id: "user.\(name)", source: .user(templatesFolder.appending(component: name)), menuTitle: name, defaultName: name, isFolder: false)
            }
            let userTitles = ["Zebra notes", "Änderungen", "report 10", "report 9", "invoice"]
            fixture.environment.commandEnvironment.templates = ScriptedTemplates(
                [.builtIn(.textDocument), .builtIn(.richTextDocument), .builtIn(.bitmapImage), .builtIn(.compressedFolder), .builtIn(.wordDocument)] + userTitles.map(user))
            try fixture.prepareKeyboard()
            let builder = try #require(fixture.menuBuilder)
            _ = try await fixture.openKeyWindow(at: fixture.home)
            let newMenu = try #require(builder.items(for: .fileNewTextDocument).first?.menu, "File ▸ New ▸")
            builder.simulateOpening(newMenu)
            try await eventuallyOnMain(timeout: .seconds(10), "the templates are merged into File ▸ New ▸") {
                Set(newMenu.items.map(\.title)).isSuperset(of: userTitles)
            }
            // The visible groups between separators.
            var groups: [[NSMenuItem]] = [[]]
            for item in newMenu.items where !item.isHidden {
                if item.isSeparatorItem { groups.append([]) } else { groups[groups.count - 1].append(item) }
            }
            groups.removeAll(where: \.isEmpty)
            let leading = try #require(groups.first).map(Self.command(of:))
            #expect(Array(leading.prefix(3)) == [.fileNewFolder, .fileNewAlias, .fileNewSymbolicLink], "Folder and the links come first: \(leading)")
            #expect(!leading.contains(.fileNewTextDocument), "the new items are not mixed into the first group")
            let merged = try #require(groups.first { group in group.contains { $0.title == "invoice" } }).map(\.title)
            let wordTitle = NewItemTemplate.BuiltIn.wordDocument.menuTitle
            let fixedTitles = [CommandID.fileNewBitmapImage, .fileNewCompressedFolder, .fileNewRichTextDocument, .fileNewTextDocument].map { CommandCatalog.title(of: $0) }
            #expect(Set(merged) == Set(fixedTitles + userTitles + [wordTitle]), "the fixed items and every template share one group: \(merged)")
            let locale = Locale(identifier: language)
            func ordered(_ lhs: String, _ rhs: String) -> Bool {
                lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive, .numeric], range: nil, locale: locale) != .orderedDescending
            }
            #expect(zip(merged, merged.dropFirst()).allSatisfy { ordered($0, $1) }, "one alphabetical list in \(language): \(merged)")
            #expect(merged.first == "Änderungen", "Ä sorts with A")
            #expect(try #require(merged.firstIndex(of: "report 9")) < (try #require(merged.firstIndex(of: "report 10"))), "numbers by value")
        }
    }
}

/// The New ▸ templates of a test (no Templates folder and no installed-app lookup).
final class ScriptedTemplates: TemplateProviding {
    private let entries: [NewItemTemplate]

    /// Templates in menu order.
    init(_ entries: [NewItemTemplate]) {
        self.entries = entries
    }

    func templates() async throws -> [NewItemTemplate] { entries }

    func ensureTemplatesFolder() async throws -> URL { throw ExplorerError(.unsupported) }
}
