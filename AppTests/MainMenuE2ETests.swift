import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The menu bar (CMD-500 … CMD-508, CMD-377, MENUS-G1, MENUS-G4, MENUS-G10, D-21).
    @Suite(.timeLimit(.minutes(2))) struct MainMenuE2ETests {
        /// The commands of layout elements that become items (inline lists are expanded).
        static func itemCommands(_ elements: [MenuLayout.Element]) -> [CommandID] {
            var result: [CommandID] = []
            for element in elements {
                guard case .item(let item) = element else { continue }
                if item.presentation != .inline { result.append(item.command) }
                if let alternate = item.alternate { result.append(alternate.command) }
                result.append(contentsOf: itemCommands(item.children))
            }
            return result
        }

        @Test func theMenusFollowTheLayoutInEnglishAndGerman() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            for language in ["en", "de"] {
                let builder = LocalizationOverride.withLanguage(language) {
                    let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
                    builder.build()
                    return builder
                }
                let titles = builder.mainMenu.items.map(\.title)
                let expected = LocalizationOverride.withLanguage(language) { MenuLayout.menuBar.map(\.title) }
                #expect(titles == expected)
                #expect(builder.mainMenu.items.count == MenuLayout.MenuID.allCases.count)
                if language == "de" {
                    #expect(titles[1] == "Ablage")
                    #expect(titles[2] == "Bearbeiten")
                }
            }
        }

        @Test func everyCommandOfTheMenuBarHasAnItem() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let preset = fixture.app.settings[AppSettings.Keys.keyboardPreset]
            let expected = Set(MenuLayout.menuBar.flatMap { Self.itemCommands(MenuLayout.resolved($0.elements, for: preset)) }.map(CommandCatalog.canonicalID(for:)))
            #expect(expected.count > 300)
            for command in expected {
                #expect(!builder.items(for: command).isEmpty, "menu item for \(command.rawValue)")
            }
            for item in builder.allItems {
                guard let command = item.representedObject as? MenuItemCommand else { continue }
                #expect(CommandCatalog.contains(command.command), "\(command.command.rawValue) is a catalog command")
            }
        }

        /// AppKit matches key equivalents inside hidden submenus and stops at the first match, even
        /// a disabled one: a command that has an unconditional item carries its key equivalent
        /// only there, never in a contextual submenu (File ▸ Media ▸ Slide Show would swallow
        /// ⌥⌘Y of View ▸ Slide Show while no media is selected).
        @Test func aKeyEquivalentIsNeverRepeatedInAContextualSubmenu() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let slideShow = builder.items(for: .mediaSlideShow)
            #expect(slideShow.count >= 2, "Slide Show is in File ▸ Media and in View")
            let withChord = slideShow.filter { !$0.keyEquivalent.isEmpty }
            #expect(withChord.count == 1, "one Slide Show item carries ⌥⌘Y: \(withChord.map { $0.menu?.title ?? "-" })")
            #expect(withChord.first?.menu?.supermenu === builder.mainMenu, "the View menu's item, not the contextual Media submenu's")
            // Every plain item of a conditional submenu whose command also has an unconditional item
            // is without a key equivalent.
            let preset = fixture.app.settings[AppSettings.Keys.keyboardPreset]
            let unconditional = MainMenuBuilder.unconditionalCommands(in: MenuLayout.menuBar.flatMap { MenuLayout.resolved($0.elements, for: preset) })
            #expect(unconditional.contains(.mediaSlideShow) && unconditional.contains(.fileNewFolder))
        }

        @Test func theDebugMenuIsHiddenUntilRequested() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let debug = try #require(builder.debugMenuItem)
            #expect(debug.isHidden)
            builder.showsDebugMenu = true
            #expect(!debug.isHidden)
            let shown = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: true)
            shown.build()
            #expect(shown.debugMenuItem?.isHidden == false)
            #expect(shown.items(for: .debugRenderSnapshot).count == 1)
        }

        @Test func clipboardUndoAndSelectAllAreNilTargetedStandardActions() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let expected: [CommandID: String] = [
                .editCut: "cut:", .editCopy: "copy:", .editPaste: "paste:", .editMoveItemHere: "pasteAsMove:", .selectAll: "selectAll:",
                .editUndo: "undo:", .editRedo: "redo:",
            ]
            for (command, selector) in expected {
                let items = builder.items(for: command)
                #expect(!items.isEmpty)
                for item in items {
                    #expect(item.target == nil, "\(command.rawValue) is nil-targeted")
                    #expect(item.action.map(NSStringFromSelector) == selector)
                }
            }
        }

        @Test func theMacStandardItemsKeepTheirSelectorsAndTheSystemMenus() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = fixture.installMainMenu()
            let expected: [CommandID: String] = [
                .appHide: "hide:", .appHideOthers: "hideOtherApplications:", .appShowAll: "unhideAllApplications:", .appQuit: "terminate:",
                .windowMinimize: "performMiniaturize:", .windowZoom: "performZoom:", .windowFullScreen: "toggleFullScreen:",
                .windowBringAllToFront: "arrangeInFront:",
            ]
            for (command, selector) in expected {
                let item = try #require(builder.items(for: command).first)
                #expect(item.action.map(NSStringFromSelector) == selector)
                #expect(item.target === fixture.environment.menuTarget)
            }
            #expect(NSApp.mainMenu === builder.mainMenu)
            #expect(NSApp.windowsMenu === builder.menus[.window])
            #expect(NSApp.helpMenu === builder.menus[.help])
            let services = try #require(builder.items(for: .appServices).first?.submenu)
            #expect(NSApp.servicesMenu === services)
            #expect(builder.items(for: .windowFullScreen).filter { !$0.isHidden }.count == 1)
            #expect(builder.menus[.view]?.items.filter { $0.action == #selector(MenuCommandTarget.toggleFullScreen(_:)) && !$0.isHidden }.count == 1)
        }

        @Test func quitHideAndSettingsKeepTheirSystemChords() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            func chord(_ command: CommandID) -> (String, NSEvent.ModifierFlags)? {
                builder.items(for: command).first.map { ($0.keyEquivalent, $0.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask)) }
            }
            #expect(chord(.appQuit)?.0 == "q")
            #expect(chord(.appQuit)?.1 == .command)
            #expect(chord(.appHide)?.0 == "h")
            #expect(chord(.appHideOthers)?.1 == [.command, .option])
            #expect(chord(.appSettings)?.0 == ",")
            #expect(chord(.windowMinimize)?.0 == "m")
            #expect(chord(.windowFullScreen)?.1 == [.command, .control])
        }

        @Test func zoomInHasHiddenUnlocalizedEqualsAlternates() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            for command in [CommandID.viewZoomIn, .columnSizeAllToFit] {
                let items = builder.items(for: command)
                let primary = try #require(items.first { !$0.isHidden })
                #expect(primary.keyEquivalent == "+")
                #expect(primary.allowsAutomaticKeyEquivalentLocalization)
                // MENUS-G14: where the layout puts the "=" alternate on another command's chord
                // (German: ⇧ plus the 0 key) and "+" is a key of its own, there is no "=" item.
                // The registry derives the alternates from the input source: a layout that types
                // "=" only with ⇧ has none.
                let alternates = fixture.app.keyBindings.hiddenMenuAlternates(for: command)
                let redundant = fixture.app.keyBindings.layoutRedundantAlternates[CommandCatalog.canonicalID(for: command)] ?? []
                guard redundant.isEmpty, alternates.contains(where: { $0.chord.key == .character("=") }) else {
                    #expect(!items.contains { $0.keyEquivalent == "=" },
                            "the layout (\(fixture.app.keyBindings.layoutTraits)) has no = alternate or makes it redundant: no item for it")
                    continue
                }
                let equals = try #require(items.first { $0.keyEquivalent == "=" })
                #expect(equals.isHidden)
                #expect(equals.allowsKeyEquivalentWhenHidden)
                #expect(!equals.allowsAutomaticKeyEquivalentLocalization)
                #expect(equals.keyEquivalentModifierMask == primary.keyEquivalentModifierMask)
                #expect(items.contains { $0.isHidden && $0.keyEquivalentModifierMask.contains(.numericPad) })
            }
        }

        @Test func onlyTheEqualsAlternatesOptOutOfKeyEquivalentLocalization() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            for item in builder.allItems where !item.allowsAutomaticKeyEquivalentLocalization {
                #expect(item.keyEquivalent == "=", "\(item.identifier?.rawValue ?? item.title) opts out")
            }
            let trash = try #require(builder.items(for: .fileMoveToTrash).first)
            #expect(trash.keyEquivalent == "\u{8}")
            #expect(trash.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == .command)
            #expect(!builder.allItems.contains { ["'", "{", "}"].contains($0.keyEquivalent) })
        }

        @Test func optionAlternatesFollowTheirBase() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let pairs: [(CommandID, CommandID)] = [
                (.tabClose, .windowCloseAll), (.windowMinimize, .windowMinimizeAll), (.fileMoveToTrash, .fileDeletePermanently), (.fileOpen, .fileOpenAndCloseWindow),
                (.fileOpenWith, .fileAlwaysOpenWith),
            ]
            for (base, alternate) in pairs {
                let baseItem = try #require(builder.items(for: base).first)
                let menu = try #require(baseItem.menu)
                let index = menu.index(of: baseItem)
                let next = try #require(menu.items.indices.contains(index + 1) ? menu.items[index + 1] : nil)
                #expect((next.representedObject as? MenuItemCommand)?.command == alternate, "\(alternate.rawValue) follows \(base.rawValue)")
                #expect(next.isAlternate)
                #expect(next.keyEquivalent == baseItem.keyEquivalent)
                let expectedMask: NSEvent.ModifierFlags = baseItem.keyEquivalent.isEmpty ? .option : baseItem.keyEquivalentModifierMask.union(.option)
                #expect(next.keyEquivalentModifierMask == expectedMask)
            }
            #expect(builder.items(for: .windowCloseAll).first?.keyEquivalent == "w")
        }

        @Test func responderKeysAreShownOnlyWhileTheMenuIsOpen() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let quickLook = try #require(builder.items(for: .fileQuickLook).first)
            let up = try #require(builder.items(for: .goUp).first)
            #expect(quickLook.keyEquivalent.isEmpty)
            #expect(up.keyEquivalent.isEmpty)
            let file = try #require(quickLook.menu)
            builder.menuWillOpen(file)
            #expect(quickLook.keyEquivalent == " ")
            builder.menuDidClose(file)
            #expect(quickLook.keyEquivalent.isEmpty)
            let go = try #require(up.menu)
            builder.menuWillOpen(go)
            #expect(up.keyEquivalent == "\u{F700}")
            #expect(up.keyEquivalentModifierMask.contains(.command))
            builder.menuDidClose(go)
            #expect(up.keyEquivalent.isEmpty)
            #expect(fixture.environment.menuTarget.openMenuCount == 0)
        }

        @Test func validationFollowsTheSelection() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let report = try fixture.file("Documents/Report.txt")
            let window = try await fixture.openWindow(at: report.deletingLastPathComponent())
            try fixture.makeKey(window)
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let copy = try #require(builder.items(for: .editCopy).first)
            let actions = fixture.environment.editActions
            #expect(!actions.validate(copy))
            let tab = try #require(window.activeTab)
            tab.selection.setSelection([ItemID(url: report)])
            #expect(actions.validate(copy))
            let target = fixture.environment.menuTarget
            #expect(target.validateMenuItem(try #require(builder.items(for: .tabNew).first)))
            #expect(!target.validateMenuItem(try #require(builder.items(for: .goBack).first)))
            #expect(target.validateMenuItem(try #require(builder.items(for: .goUp).first)))
        }

        @Test func typeSpecificSubmenusAppearForMatchingSelections() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let text = try fixture.file("Pictures/notes.txt")
            let image = try Fixtures.writeImage(to: fixture.home.appending(path: "Pictures/photo.png"))
            let window = try await fixture.openWindow(at: text.deletingLastPathComponent())
            try fixture.makeKey(window)
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let fileMenu = try #require(builder.menus[.file])
            let imageItem = try #require(builder.items(for: .imageMenu).first)
            let tab = try #require(window.activeTab)
            tab.selection.setSelection([ItemID(url: text)])
            builder.menuNeedsUpdate(fileMenu)
            #expect(imageItem.isHidden)
            #expect(builder.items(for: .filePreviewAnyway).first?.isHidden == true)
            tab.selection.setSelection([ItemID(url: image)])
            builder.menuNeedsUpdate(fileMenu)
            #expect(!imageItem.isHidden)
        }

        @Test func thePresetSwitchRebuildsTheMenuBar() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = fixture.installMainMenu()
            #expect(builder.preset == .windows)
            let count = builder.buildCount
            try await fixture.set(AppSettings.Keys.keyboardPreset, .finder)
            try await eventuallyOnMain(timeout: .seconds(5), "the menu bar is rebuilt") { builder.buildCount > count }
            #expect(builder.preset == .finder)
            #expect(NSApp.mainMenu === builder.mainMenu)
            let sortMenu = try #require(builder.items(for: .sortByDateLastOpened).first?.menu)
            builder.menuNeedsUpdate(sortMenu)
            #expect(builder.items(for: .sortByDateLastOpened).first?.isHidden == false)
        }

        @Test func dynamicListsFillWhenTheirMenuOpens() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            try fixture.makeKey(window)
            let tab = try #require(window.activeTab)
            _ = await tab.navigate(to: .appFolder(fixture.home.appending(component: "Documents", directoryHint: .isDirectory)))
            _ = await tab.navigate(to: .appFolder(fixture.home.appending(component: "Music", directoryHint: .isDirectory)))
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let history = try #require(builder.items(for: .goHistory).first?.submenu)
            builder.menuWillOpen(history)
            try await eventuallyOnMain(timeout: .seconds(5), "history entries") { history.items.count >= 3 }
            #expect(history.items.contains { $0.state == .on })
            builder.menuDidClose(history)
            let recent = try #require(builder.items(for: .goRecentFolders).first?.submenu)
            builder.menuWillOpen(recent)
            try await eventuallyOnMain(timeout: .seconds(5), "recent folders list") {
                recent.items.contains { ($0.representedObject as? MenuItemCommand)?.command == .goClearRecentFolders }
            }
            builder.menuDidClose(recent)
        }

        @Test func keyEquivalentsDispatchThroughTheApplication() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            try fixture.makeKey(window)
            fixture.installMainMenu()
            try fixture.sendKey("t", keyCode: 17, modifiers: .command, to: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌘T opens a tab") { window.tabs.count == 2 }
            try fixture.sendKey("w", keyCode: 13, modifiers: .command, to: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌘W closes the tab") { window.tabs.count == 1 }
            try fixture.sendKey("T", keyCode: 17, modifiers: [.command, .shift], to: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⇧⌘T reopens it") { window.tabs.count == 2 }
            #expect(fixture.app.dispatcher.recentCommands.suffix(3) == [.tabNew, .tabClose, .tabReopenClosed])
        }

        @Test func functionKeysAreMenuKeyEquivalents() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            try fixture.makeKey(window)
            let builder = fixture.installMainMenu()
            func chord(_ command: CommandID) throws -> (String, NSEvent.ModifierFlags) {
                let item = try #require(builder.items(for: command).first { !$0.isHidden && !$0.keyEquivalent.isEmpty }, "\(command.rawValue) has a key equivalent")
                return (item.keyEquivalent, item.keyEquivalentModifierMask.intersection([.command, .option, .control, .shift]))
            }
            let f2 = String(UnicodeScalar(UInt32(NSF2FunctionKey))!)
            let f6 = String(UnicodeScalar(UInt32(NSF6FunctionKey))!)
            #expect(try chord(.fileRename) == (f2, []))
            #expect(try chord(.windowFocusNextArea) == (f6, []), "F6 is a menu key equivalent, so embedded views never trap it (A11Y-G049)")
            #expect(try chord(.windowFocusPreviousArea) == (f6, [.shift]))
            try fixture.sendKey(f6, keyCode: 97, modifiers: [.function], to: window)
            try await eventuallyOnMain(timeout: .seconds(5), "F6 reaches the dispatcher") {
                fixture.app.dispatcher.recentCommands.last == .windowFocusNextArea
            }
        }

        @Test func disabledCommandsPressedByKeyReachTheDispatcher() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            try fixture.makeKey(window)
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let target = fixture.environment.menuTarget
            let paste = try #require(builder.items(for: .editPaste).first)
            let keyDown = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                                           characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)
            target.currentEvent = { keyDown }
            defer { target.currentEvent = { NSApp.currentEvent } }
            #expect(fixture.environment.editActions.validate(paste), "a key press reaches the dispatcher, which reports why")
            target.menuDidBeginTracking()
            #expect(!fixture.environment.editActions.validate(paste), "an open menu shows the item disabled")
            target.menuDidEndTracking()
        }
    }
}
