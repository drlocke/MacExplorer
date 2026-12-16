import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// MENUS-G9: while the rename field, the address field or the search field edits, the
    /// deleting, navigating and function keys sent through `NSApp.sendEvent` change only the
    /// text: no item goes to the Trash or is deleted, nothing navigates or opens, no other rename
    /// starts. ⌘⌫ deletes to the start of the line (the production forwarder of Move to Trash),
    /// F4 toggles the address history while the address field edits, and the rename field takes
    /// no tab or newline.
    @Suite(.timeLimit(.minutes(2))) struct TextFieldKeyRoutingE2ETests {
        /// A key press as a keyboard sends it: the physical key and the modifiers; the
        /// characters come from this Mac's layout (``AppTestFixture/sendPhysicalKey(_:modifiers:to:)``).
        struct Key: CustomStringConvertible {
            let name: String
            let keyCode: UInt16
            let modifiers: NSEvent.ModifierFlags

            var description: String { name }

            static let forwardDelete = Key(name: "⌦", keyCode: 117, modifiers: .function)
            static let shiftForwardDelete = Key(name: "⇧⌦", keyCode: 117, modifiers: [.function, .shift])
            static let commandDelete = Key(name: "⌘⌫", keyCode: 51, modifiers: .command)
            static let f2 = Key(name: "F2", keyCode: 120, modifiers: .function)
            static let f4 = Key(name: "F4", keyCode: 118, modifiers: .function)
            static let commandLeft = Key(name: "⌘←", keyCode: 123, modifiers: [.command, .numericPad, .function])
            static let commandRight = Key(name: "⌘→", keyCode: 124, modifiers: [.command, .numericPad, .function])
            static let commandUp = Key(name: "⌘↑", keyCode: 126, modifiers: [.command, .numericPad, .function])
            static let commandDown = Key(name: "⌘↓", keyCode: 125, modifiers: [.command, .numericPad, .function])
            static let home = Key(name: "Home", keyCode: 115, modifiers: .function)
            static let end = Key(name: "End", keyCode: 119, modifiers: .function)
            static let optionTab = Key(name: "⌥⇥", keyCode: 48, modifiers: .option)
            static let controlTab = Key(name: "⌃⇥", keyCode: 48, modifiers: .control)
            static let optionReturn = Key(name: "⌥↩", keyCode: 36, modifiers: .option)
            static let controlReturn = Key(name: "⌃↩", keyCode: 36, modifiers: .control)

            /// The keys that must neither navigate nor open anything.
            static let navigation: [Key] = [.commandLeft, .commandRight, .commandUp, .commandDown, .home, .end]
        }

        /// A window on a folder with two files and a subfolder, ready for key presses.
        @MainActor final class Scene {
            let fixture: AppTestFixture
            let folder: URL
            let alpha: URL
            let beta: URL
            let window: WindowModel
            let tab: TabModel

            init() async throws {
                fixture = try await AppTestFixture.make()
                try fixture.prepareKeyboard()
                folder = try fixture.folder("Documents/Keys")
                _ = try fixture.folder("Documents/Keys/Sub")
                alpha = try fixture.file("Documents/Keys/alpha.txt")
                beta = try fixture.file("Documents/Keys/beta.txt")
                (window, tab) = try await fixture.openKeyWindow(at: folder)
                try await fixture.waitUntilLoaded(tab)
                try await fixture.select([alpha], in: tab)
                // The folder's late row updates come first: one that re-inserts the renamed row
                // with an animation ends the inline editor and commits the name typed so far
                // (reported to ExplorerBrowserUI), which is not what these keys are about.
                await settle(1_000)
            }

            var nsWindow: NSWindow {
                get throws { try #require(try fixture.assembly(of: window).window) }
            }

            /// Presses a key through `NSApp.sendEvent` in the key window and lets the dispatched
            /// command (if any) finish.
            func press(_ key: Key) async throws {
                try fixture.makeKey(window)
                try fixture.sendPhysicalKey(key.keyCode, modifiers: key.modifiers, to: window)
                await fixture.waitForDispatch()
                await settle(60)
            }

            /// The checks after every key: both files are still there, nothing went to the
            /// fixture's Trash, the tab is still in the folder (or, while the search field edits,
            /// searches it for the typed text).
            func expectNothingHappened(after key: Key, searching: Bool = false, sourceLocation: SourceLocation = #_sourceLocation) throws {
                #expect(fixture.namesOnDisk(in: folder) == ["Sub", "alpha.txt", "beta.txt"], "\(key) deleted, trashed or renamed nothing",
                        sourceLocation: sourceLocation)
                let trash = try #require(fixture.environment.configuration.trashFolder)
                #expect(fixture.namesOnDisk(in: trash).isEmpty, "\(key) moved nothing to the Trash", sourceLocation: sourceLocation)
                if searching, case .search(let request) = tab.location {
                    #expect(request.scope == .appFolder(folder), "\(key) keeps searching the folder", sourceLocation: sourceLocation)
                } else {
                    #expect(tab.location == .appFolder(folder), "\(key) did not navigate", sourceLocation: sourceLocation)
                }
                #expect(window.tabs.count == 1 && fixture.app.windows.count == 1, "\(key) opened nothing", sourceLocation: sourceLocation)
            }

            func tearDown() { fixture.tearDown() }
        }

        /// Puts `text` into the field editor with the caret at `caret`.
        static func reset(_ editor: NSTextView, to text: String, caret: Int) {
            editor.string = text
            editor.setSelectedRange(NSRange(location: caret, length: 0))
        }

        @Test func theRenameFieldKeepsEditingKeysToItself() async throws {
            let scene = try await Scene()
            defer { scene.tearDown() }
            try await scene.fixture.focusItemList(of: scene.tab)
            _ = await scene.fixture.environment.menuTarget.perform(.fileRename)?.value
            try await eventuallyOnMain(timeout: .seconds(10), "the inline editor edits alpha.txt") {
                scene.tab.rename.isEditing && (try? scene.nsWindow.firstResponder as? NSTextView)?.isFieldEditor == true
            }
            let editor = try scene.fixture.fieldEditor(of: scene.window)
            let renamed = try #require(scene.tab.rename.session?.itemID)

            Self.reset(editor, to: "alpha", caret: 2)
            try await scene.press(.forwardDelete)
            #expect(editor.string == "alha", "⌦ deletes forward in the field")
            try scene.expectNothingHappened(after: .forwardDelete)

            Self.reset(editor, to: "alpha", caret: 2)
            try await scene.press(.shiftForwardDelete)
            #expect(["alpha", "alha"].contains(editor.string), "⇧⌦ only edits the text (\(editor.string))")
            try scene.expectNothingHappened(after: .shiftForwardDelete)

            Self.reset(editor, to: "alpha", caret: 2)
            try await scene.press(.commandDelete)
            #expect(editor.string == "pha", "⌘⌫ deletes to the start of the line")
            try scene.expectNothingHappened(after: .commandDelete)

            Self.reset(editor, to: "alpha", caret: 2)
            try await scene.press(.f2)
            #expect(editor.string == "alpha" && scene.tab.rename.session?.itemID == renamed, "F2 starts no other rename")
            try scene.expectNothingHappened(after: .f2)

            for key in Key.navigation {
                Self.reset(editor, to: "alpha", caret: 2)
                try await scene.press(key)
                #expect(editor.string == "alpha", "\(key) changes no text")
                #expect(scene.tab.rename.isEditing && scene.tab.rename.session?.itemID == renamed, "\(key) keeps the rename going")
                try scene.expectNothingHappened(after: key)
            }

            for key in [Key.optionTab, .controlTab, .optionReturn] {
                Self.reset(editor, to: "alpha", caret: 5)
                try await scene.press(key)
                #expect(!editor.string.contains("\t") && !editor.string.contains("\n") && !editor.string.contains("\r"),
                        "\(key) inserts nothing into the rename field (\(editor.string.debugDescription))")
                try scene.expectNothingHappened(after: key)
                guard scene.tab.rename.isEditing else { break }
            }
            if scene.tab.rename.isEditing {
                Self.reset(editor, to: "alpha final.txt", caret: 11)
                editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
                try await scene.fixture.waitForNames(["Sub", "alpha final.txt", "beta.txt"], in: scene.folder)
            }
            #expect(scene.fixture.namesOnDisk(in: scene.folder).allSatisfy { !$0.contains("\t") && !$0.contains("\n") }, "no name holds a tab or newline")
        }

        @Test func theAddressFieldKeepsEditingKeysToItselfAndF4ShowsItsHistory() async throws {
            let scene = try await Scene()
            defer { scene.tearDown() }
            let editor = try await AddressBarE2ETests.beginEditing(in: scene.window, fixture: scene.fixture)
            let bar = try AddressBarE2ETests.addressBar(of: scene.window, in: scene.fixture)

            Self.reset(editor, to: "~/Documents", caret: 2)
            try await scene.press(.commandDelete)
            #expect(editor.string == "Documents", "⌘⌫ deletes to the start of the line")
            try scene.expectNothingHappened(after: .commandDelete)

            Self.reset(editor, to: "~/Documents", caret: 0)
            try await scene.press(.forwardDelete)
            #expect(editor.string == "/Documents", "⌦ deletes forward")
            try scene.expectNothingHappened(after: .forwardDelete)

            Self.reset(editor, to: "~/Documents", caret: 0)
            try await scene.press(.shiftForwardDelete)
            try scene.expectNothingHappened(after: .shiftForwardDelete)

            Self.reset(editor, to: "~/Documents", caret: 2)
            try await scene.press(.f2)
            #expect(!scene.tab.rename.isEditing, "F2 starts no rename while the address field edits")
            #expect(bar.isEditing && editor.string == "~/Documents")
            try scene.expectNothingHappened(after: .f2)

            for key in Key.navigation {
                Self.reset(editor, to: "~/Documents", caret: 2)
                try await scene.press(key)
                #expect(editor.string == "~/Documents", "\(key) changes no text")
                #expect(bar.isEditing, "\(key) keeps the address field editing")
                try scene.expectNothingHappened(after: key)
            }

            let nsWindow = try scene.nsWindow
            let shownBefore = nsWindow.childWindows?.filter(\.isVisible).count ?? 0
            Self.reset(editor, to: "~/Documents", caret: 11)
            try await scene.press(.f4)
            #expect(bar.isEditing && editor.string == "~/Documents", "F4 keeps the typed text")
            try await eventuallyOnMain(timeout: .seconds(5), "the history drop-down opens") { (nsWindow.childWindows?.filter(\.isVisible).count ?? 0) > shownBefore }
            try scene.expectNothingHappened(after: .f4)
        }

        @Test func theSearchFieldKeepsEditingKeysToItself() async throws {
            let scene = try await Scene()
            defer { scene.tearDown() }
            try await scene.fixture.press("f", keyCode: KeyCode.f, modifiers: .command, in: scene.window)
            let editor = try await SearchE2ETests.searchFieldEditor(of: scene.window, fixture: scene.fixture)

            Self.reset(editor, to: "alpha", caret: 2)
            try await scene.press(.commandDelete)
            #expect(editor.string == "pha", "⌘⌫ deletes to the start of the line")
            try scene.expectNothingHappened(after: .commandDelete, searching: true)

            Self.reset(editor, to: "alpha", caret: 2)
            try await scene.press(.forwardDelete)
            #expect(editor.string == "alha", "⌦ deletes forward")
            try scene.expectNothingHappened(after: .forwardDelete, searching: true)

            Self.reset(editor, to: "alpha", caret: 2)
            try await scene.press(.shiftForwardDelete)
            try scene.expectNothingHappened(after: .shiftForwardDelete, searching: true)

            Self.reset(editor, to: "alpha", caret: 2)
            try await scene.press(.f2)
            #expect(!scene.tab.rename.isEditing, "F2 starts no rename while the search field edits")
            try scene.expectNothingHappened(after: .f2, searching: true)

            for key in Key.navigation {
                Self.reset(editor, to: "alpha", caret: 2)
                try await scene.press(key)
                #expect(editor.string == "alpha", "\(key) changes no text")
                try scene.expectNothingHappened(after: key, searching: true)
            }
        }
    }
}
