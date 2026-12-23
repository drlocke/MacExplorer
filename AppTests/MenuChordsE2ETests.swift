import AppKit
import ExplorerCommands
import ExplorerCore
@testable import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// CMD-520: with the default settings on a U.S. key mapping, a menu chord of the Windows preset
    /// sent through `NSApp.sendEvent` performs its catalogued command — at least one command of
    /// every category that has a default menu chord. Drive and media commands run against
    /// recording services: nothing is ejected and no slide show appears.
    @Suite(.timeLimit(.minutes(2))) struct MenuChordsE2ETests {
        /// The U.S. virtual key codes of the characters the spot list uses.
        static let usKeyCodes: [Character: UInt16] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
            "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29,
            "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, ";": 41, ",": 43, "/": 44, "n": 45, "m": 46,
            ".": 47, "?": 44, "+": 24,
        ]

        /// One command per category, in the order the folder window can perform them.
        static let spotList: [CommandID] = [
            .windowShowContextMenu,               // window (first: the tab still shows Documents/Inner)
            .fileNewWindow, .fileNewFolder,       // file
            .editCopyAsPath,                      // edit
            .selectNone,                          // select
            .viewLayoutDetails, .viewHiddenItems, .viewRefresh, .viewStatusBar, // view
            .columnSizeAllToFit,                  // column (Details is shown)
            .sortByName,                          // sort
            .groupByName, .groupNone,             // group
            .mediaSlideShow,                      // media (recorded, no slide show)
            .networkConnectToServer,              // network (the recording presenter answers)
            .goDownloads, .goBack,                // go (Downloads first: Back needs a history)
            .tabNew,                              // tab
            .addressEdit,                         // address
            .searchFind,                          // search
            .navExpandToCurrentFolder,            // navigation pane
            .appSettings,                         // app
            .helpMacExplorerHelp,                 // help
        ]

        /// The categories that have a default menu chord in the Windows preset.
        static func categoriesWithMenuChords(_ app: AppModel) -> Set<String> {
            Set(CommandCatalog.descriptors.map(\.id).filter { command in
                app.keyBindings.shortcuts(for: command).contains { $0.isMenuKeyEquivalent && $0.scope == .window }
            }.map(\.category))
        }

        /// Presses the menu chord of `command` and returns the command the menu target dispatched.
        func pressChord(of command: CommandID, fixture: AppTestFixture, window: WindowModel) async throws -> CommandID? {
            let shortcut = try #require(fixture.app.keyBindings.shortcuts(for: command).first { $0.isMenuKeyEquivalent && $0.scope == .window },
                                        "\(command.rawValue) has a menu chord")
            guard case .character(let character) = shortcut.chord.key else {
                Issue.record("\(command.rawValue) has no character chord")
                return nil
            }
            let builder = try #require(fixture.menuBuilder)
            // The key the menu item answers to on this machine's layout (AppKit localizes key
            // equivalents: ⌘[ is ⌘Ö on German), pressed on its physical key.
            let item = try #require(builder.items(for: command).first { !$0.keyEquivalent.isEmpty }, "\(command.rawValue) has a menu item")
            // The event carries the menu item's characters with their U.S. key code (as the other
            // hosted key tests do); AppKit's key-equivalent localization maps them on this
            // machine's layout. Characters without a U.S. key use the probe's key.
            let physical = fixture.app.keyBindings.effective(shortcut, for: command).physicalChords.first
            let keyCode = try #require(Self.usKeyCodes[Character(item.keyEquivalent.lowercased())] ?? physical?.keyCode, "a key for \(character)")
            let flags = KeymapLayoutE2ETests.flags(shortcut.chord.modifiers)
            var dispatched: [CommandID] = []
            fixture.environment.menuTarget.onDispatch = { command, _ in dispatched.append(command) }
            defer { fixture.environment.menuTarget.onDispatch = nil }
            try await fixture.press(item.keyEquivalent, keyCode: keyCode, modifiers: flags, in: window)
            return dispatched.last
        }

        @Test func oneChordPerCategoryPerformsItsCommand() async throws {
            // The volumes come from the test alone: the live volume monitor would replace the
            // recorded stick with the machine's own volumes.
            let fixture = try await AppTestFixture.make { configuration in
                let base = configuration.customizeServices
                configuration.customizeServices = { services in
                    base(&services)
                    services.volumeMonitor = nil
                }
            }
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            #expect(fixture.app.settings[AppSettings.Keys.keyboardPreset] == .windows)
            let slideShow = RecordingSlideShow()
            let drives = RecordingDriveServices()
            fixture.environment.commandEnvironment.slideShow = slideShow
            fixture.environment.commandEnvironment.drives = drives
            let inner = try fixture.folder("Documents/Inner")
            try fixture.picture("Documents/Holiday.png")
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            var categories: Set<String> = []
            for command in Self.spotList {
                if command == .windowShowContextMenu {
                    // ⇧⌘M opens the context menu of the focused item (D-20): an item has the focus.
                    try await fixture.select([inner], in: tab)
                    try await fixture.focusItemList(of: tab)
                }
                let state = fixture.environment.menuTarget.context().map { fixture.app.dispatcher.state(of: command, in: $0) }
                let item = fixture.menuBuilder?.items(for: command).first { !$0.keyEquivalent.isEmpty }
                let dispatched = try await pressChord(of: command, fixture: fixture, window: window)
                #expect(dispatched.map(CommandCatalog.canonicalID(for:)) == CommandCatalog.canonicalID(for: command),
                        "the chord of \(command.rawValue) performs it (dispatched \(dispatched?.rawValue ?? "nothing"); state \(String(describing: state)); item \(item?.keyEquivalent.debugDescription ?? "-") \(item?.keyEquivalentModifierMask.rawValue ?? 0) hidden \(item?.isHidden ?? false) in \(item?.menu?.title ?? "-"))")
                if dispatched.map(CommandCatalog.canonicalID(for:)) == CommandCatalog.canonicalID(for: command) { categories.insert(command.category) }
            }
            #expect(slideShow.started.count == 1, "⌥⌘Y started the (recorded) slide show")

            // drive: Eject All (⌥⇧⌘E, D-05) ejects every top-level volume: here only a recorded
            // USB stick (the live volume monitor is off; nothing is ejected).
            let stick = VolumeRecord(id: VolumeID(rawValue: "TEST-CHORD-STICK"), mountPoint: try fixture.folder("Volumes/Stick"), name: "Stick",
                                     fileSystemType: "msdos", kind: .usbDrive, isRemovable: true, isEjectable: true)
            fixture.app.handle(.volumesChanged(VolumeList(volumes: [stick], unmountedDisks: [])))
            try await eventuallyOnMain(timeout: .seconds(5), "the model knows the stick") { fixture.app.volumes.topLevelVolumes.map(\.id) == [stick.id] }
            let ejected = try await pressChord(of: .driveEjectAll, fixture: fixture, window: window)
            #expect(ejected.map(CommandCatalog.canonicalID(for:)) == .driveEjectAll, "Eject All's chord performs it (dispatched \(ejected?.rawValue ?? "nothing"))")
            if ejected.map(CommandCatalog.canonicalID(for:)) == .driveEjectAll { categories.insert(CommandID.driveEjectAll.category) }
            try await eventuallyOnMain(timeout: .seconds(5), "the recorded drive services were asked to eject the stick") { drives.ejectedVolumes == [stick.id] }

            // trash: ⇧⌘⌫ empties the Trash (the fixture's Trash folder) after a file was moved there.
            let trash = try #require(fixture.environment.configuration.trashFolder)
            let junk = try fixture.file("Documents/Junk.txt")
            // ⌘T of the spot list opened a second tab; the Documents tab comes back to the front.
            window.select(tab)
            try fixture.makeKey(window)
            try await fixture.waitUntilLoaded(tab)
            try await fixture.focusItemList(of: tab)
            try await fixture.select([junk], in: tab)
            _ = await fixture.environment.menuTarget.perform(.fileMoveToTrash)?.value
            try await fixture.waitForNames(["Junk.txt"], in: trash)
            try await fixture.waitForOperations()
            try await eventuallyOnMain(timeout: .seconds(10), "the model sees the Trash's item") { !fixture.app.trash.isEmpty }
            var dispatched: [CommandID] = []
            fixture.environment.menuTarget.onDispatch = { command, _ in dispatched.append(command) }
            try fixture.makeKey(window)
            try fixture.sendPhysicalKey(KeyCode.delete, modifiers: [.shift, .command], to: window)
            await fixture.waitForDispatch()
            fixture.environment.menuTarget.onDispatch = nil
            #expect(dispatched.map(CommandCatalog.canonicalID(for:)) == [.trashEmpty], "⇧⌘⌫ performs Empty Trash (dispatched \(dispatched))")
            if dispatched.map(CommandCatalog.canonicalID(for:)) == [.trashEmpty] { categories.insert(CommandID.trashEmpty.category) }
            try await fixture.waitForNames([], in: trash)

            // workspace: ⌥⇧⌘1 opens the first saved workspace (last: it replaces the window's tabs).
            let workspace = try #require(window.saveWorkspace())
            window.workspaceID = nil
            try fixture.makeKey(window)
            let opened = try await pressChord(of: .workspaceSelect1, fixture: fixture, window: window)
            #expect(opened == .workspaceSelect1, "⌥⇧⌘1 opens the first workspace (dispatched \(opened?.rawValue ?? "nothing"))")
            try await eventuallyOnMain(timeout: .seconds(5), "the window shows the workspace") { window.workspaceID == workspace.id }
            if opened == .workspaceSelect1 { categories.insert(CommandID.workspaceSelect1.category) }

            let expected = Self.categoriesWithMenuChords(fixture.app)
            #expect(expected.isSubset(of: categories), "every category with a default menu chord is covered; missing: \(expected.subtracting(categories).sorted())")
        }
    }
}
