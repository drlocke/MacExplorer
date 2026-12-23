import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Find Command or Folder… (PAL-001, PAL-004, PAL-005, PAL-006) in the real app: ⌥⌘P opens the
    /// panel, Return opens a folder or runs a command on the selection, ⎋ gives the focus back.
    @Suite(.timeLimit(.minutes(2))) struct CommandFinderE2ETests {
        private func panel(of window: WindowModel, in fixture: AppTestFixture) throws -> NSPanel? {
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            return nsWindow.childWindows?.compactMap { $0 as? NSPanel }.first { $0.canBecomeKey && $0.isVisible }
        }

        /// Presses ⌥⌘P and returns the panel with its text field in editing.
        private func open(in window: WindowModel, of fixture: AppTestFixture) async throws -> (panel: NSPanel, editor: NSTextView) {
            try await fixture.press("p", keyCode: KeyCode.p, modifiers: [.command, .option], in: window)
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(5)), "the panel opens") { (try? self.panel(of: window, in: fixture)) != nil }
            let panel = try #require(try panel(of: window, in: fixture))
            return (panel, try #require(panel.firstResponder as? NSTextView, "the text field has the keyboard"))
        }

        private func type(_ text: String, in editor: NSTextView) {
            editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }

        @Test func returnOpensTheFolderAndEscapeOnlyCloses() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let documents = try fixture.folder("Documents")
            _ = try fixture.folder("Downloads")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            try await fixture.waitUntilLoaded(tab)
            try await fixture.focusItemList(of: tab)
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            let focused = nsWindow.firstResponder

            let first = try await open(in: window, of: fixture)
            type("downl", in: first.editor)
            first.editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            #expect(try panel(of: window, in: fixture) == nil, "⎋ closes the panel")
            #expect(nsWindow.firstResponder === focused, "the file list keeps the focus")
            #expect(tab.location == .appFolder(documents), "nothing was opened")

            let second = try await open(in: window, of: fixture)
            #expect(second.editor.string.isEmpty, "it opens empty again")
            type("downl", in: second.editor)
            second.editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            #expect(try panel(of: window, in: fixture) == nil, "running closes the panel")
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(5)), "the tab shows Downloads") {
                tab.location.folderURL?.lastPathComponent == "Downloads"
            }
            #expect(window.tabs.count == 1)
        }

        @Test func aCommandActsOnTheSelectionBehindThePanel() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let file = try fixture.file("Documents/Report.txt")
            let folder = file.deletingLastPathComponent()
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.waitUntilLoaded(tab)
            try await fixture.select([file], in: tab)
            try await fixture.focusItemList(of: tab)

            let opened = try await open(in: window, of: fixture)
            // The German name works in every language of the app.
            type("duplizieren", in: opened.editor)
            opened.editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(10)), "the copy appears") {
                fixture.namesOnDisk(in: folder).count == 2
            }
            #expect(fixture.namesOnDisk(in: folder).contains("Report.txt"))
        }
    }
}
