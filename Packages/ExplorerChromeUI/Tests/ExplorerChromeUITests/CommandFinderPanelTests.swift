import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The panel of Find Command or Folder… (PAL-001, PAL-004, PAL-007): keys, rows, footer, focus
/// and what VoiceOver reads.
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(3))) final class CommandFinderPanelTests {
    /// Kept until the test ends: the windows close with their fixture, and the panel with its window.
    private var fixtures: [ChromeFixture] = []

    private func setup(_ text: String = "") async throws -> (fixture: ChromeFixture, controller: ExplorerWindowController, finder: CommandFinderPanelController) {
        let fixture = try await ChromeFixture.make()
        fixtures.append(fixture)
        let log = fixture.log
        fixture.app.commands.register(BlockCommandHandler([.goFindCommandOrFolder, .goGoToFolder, .searchRecentSearches, .fileNewFolder, .editPaste, .viewHiddenItems],
                                                          state: { command, _ in
            switch command {
            case .editPaste: CommandState(isEnabled: false, unavailableMessage: "The clipboard is empty.")
            case .viewHiddenItems: .toggle(true)
            default: .enabled
            }
        }, perform: { command, context in
            log.record(command, context: context)
            return .performed
        }))
        let window = try await fixture.openWindow(at: "Documents")
        let controller = fixture.makeController(window)
        controller.toggleCommandFinder(text: text)
        let finder = try #require(controller.commandFinder)
        // Suites run side by side in one process: a window of another test that becomes key must not
        // close this panel. The tests that need it call `windowDidResignKey(_:)` themselves.
        finder.panel?.delegate = nil
        return (fixture, controller, finder)
    }

    private func type(_ text: String, in finder: CommandFinderPanelController) {
        finder.field.stringValue = text
        finder.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: finder.field))
    }

    /// Sends a key binding of the field editor, as the text system does.
    @discardableResult
    private func send(_ selector: Selector, to finder: CommandFinderPanelController) -> Bool {
        let editor = (finder.field.currentEditor() as? NSTextView) ?? NSTextView()
        return finder.control(finder.field, textView: editor, doCommandBy: selector)
    }

    private func key(_ characters: String, code: UInt16, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: characters,
                                      charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    @Test func itOpensOverTheWindowAndTheSameCommandClosesIt() async throws {
        let (_, controller, finder) = try await setup()
        let window = try #require(controller.window)
        let panel = try #require(finder.panel)
        #expect(finder.isShown)
        #expect(window.childWindows?.contains(panel) == true)
        #expect(abs(panel.frame.midX - window.frame.midX) <= 1, "centered")
        #expect(panel.frame.maxY < window.frame.maxY && panel.frame.maxY > window.frame.midY, "in the upper part")
        #expect(panel.canBecomeKey && !panel.canBecomeMain)
        #expect(!finder.rows.isEmpty, "suggestions in the empty field")
        controller.toggleCommandFinder(text: "")
        #expect(!finder.isShown)
        #expect(window.childWindows?.contains(panel) != true)
    }

    @Test func escapeAndAnotherWindowCloseIt() async throws {
        let (_, controller, finder) = try await setup("folder")
        #expect(send(#selector(NSResponder.cancelOperation(_:)), to: finder))
        #expect(!finder.isShown)
        controller.toggleCommandFinder(text: "")
        #expect(finder.isShown)
        #expect(finder.field.stringValue.isEmpty, "it opens empty again")
        finder.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        #expect(!finder.isShown)
    }

    @Test func arrowsAndPageKeysMoveTheMarkAndReturnRuns() async throws {
        let (fixture, _, finder) = try await setup()
        type("folder", in: finder)
        let model = try #require(finder.model)
        #expect(model.selectedIndex == 0)
        send(#selector(NSResponder.moveDown(_:)), to: finder)
        #expect(model.selectedIndex == 1)
        send(#selector(NSResponder.moveUp(_:)), to: finder)
        send(#selector(NSResponder.scrollPageDown(_:)), to: finder)
        #expect(model.selectedIndex == min(CommandFinderModel.pageSize, model.results.count - 1))
        send(#selector(NSResponder.scrollPageUp(_:)), to: finder)
        #expect(model.selectedIndex == 0)
        type("new folder", in: finder)
        #expect(model.selectedResult?.entry.command == .fileNewFolder)
        send(#selector(NSResponder.insertNewline(_:)), to: finder)
        #expect(!finder.isShown, "it closes before the command runs")
        try await eventuallyOnMain("the command runs") { fixture.log.last(.fileNewFolder) != nil }
        #expect(fixture.log.last(.fileNewFolder)?.surface == .menuBar)
    }

    @Test func returnOnAnUnavailableCommandKeepsThePanelAndTheFooterSaysWhy() async throws {
        let (fixture, _, finder) = try await setup("paste")
        let model = try #require(finder.model)
        let index = try #require(model.results.firstIndex { $0.entry.command == .editPaste })
        model.select(index)
        try await eventuallyOnMain("the footer names the reason") { finder.footer.stringValue == "The clipboard is empty." }
        send(#selector(NSResponder.insertNewline(_:)), to: finder)
        #expect(finder.isShown)
        #expect(fixture.log.last(.editPaste) == nil)
        #expect(finder.spokenText(for: model.results[index]).contains("The clipboard is empty."))
    }

    @Test func commandReturnOpensAFolderInANewTab() async throws {
        let (fixture, _, finder) = try await setup("downloads")
        #expect(finder.model?.selectedResult?.id.kind == .folder)
        #expect(finder.handleKeyEquivalent(try key("\r", code: 36, .command)))
        #expect(!finder.isShown)
        try await eventuallyOnMain("the folder opens") { fixture.log.last(.goFindCommandOrFolder) != nil }
        #expect(fixture.log.last(.goFindCommandOrFolder)?.modifiers == .command)
    }

    @Test func tabAndTheRightArrowCompleteAFolderPath() async throws {
        let (_, _, finder) = try await setup("downloads")
        #expect(send(#selector(NSResponder.insertTab(_:)), to: finder))
        #expect(finder.field.stringValue.hasSuffix("Downloads/"))
        #expect(finder.model?.text == finder.field.stringValue)
        #expect(finder.isShown)
        type("new folder", in: finder)
        #expect(!send(#selector(NSResponder.moveRight(_:)), to: finder), "nothing to complete: the insertion point moves")
    }

    /// The keys of the browser window never reach it: ⌘⌫ must not delete files behind the panel.
    @Test func shortcutsOfTheWindowDoNotPassThrough() async throws {
        let (_, _, finder) = try await setup("folder")
        #expect(finder.handleKeyEquivalent(try key("\u{7f}", code: 51, .command)), "⌘⌫ edits the text")
        #expect(finder.handleKeyEquivalent(try key("t", code: 17, .command)), "⌘T is kept")
        #expect(finder.isShown)
        #expect(!finder.handleKeyEquivalent(try key("p", code: 35, [.command, .option])), "the shortcut that closes it")
        #expect(!finder.handleKeyEquivalent(try key("a", code: 0, [])), "typing is not touched")
        #expect(finder.handleKeyEquivalent(try key("w", code: 13, .command)))
        #expect(!finder.isShown, "⌘W closes the panel, not the tab")
    }

    @Test func aRowIsOneSentenceForVoiceOver() async throws {
        let (fixture, _, finder) = try await setup("hidden items")
        let model = try #require(finder.model)
        let result = try #require(model.results.first { $0.entry.command == .viewHiddenItems })
        let text = finder.spokenText(for: result)
        #expect(text.hasPrefix(result.title + ", " + loc("commandFinder.kind.command")))
        #expect(text.contains(loc("commandFinder.accessibility.on")))
        let shortcut = try #require(fixture.app.keyBindings.displayString(for: .viewHiddenItems, inTrash: false))
        #expect(text.hasSuffix(loc("commandFinder.accessibility.shortcut \(shortcut)")))
        #expect(!text.contains("▸"))
        let row = try #require(finder.rows.firstIndex { $0 != finder.rows.first })
        let cell = try #require(finder.tableView(finder.tableView, viewFor: nil, row: row) as? CommandFinderCellView)
        #expect(cell.accessibilityLabel()?.isEmpty == false)
        #expect(cell.accessibilityRole() == .row)
    }

    @Test(arguments: ["en", "de"])
    func theTextsFitANarrowWindow(language: String) async throws {
        let (_, controller, finder) = try await setup("folder")
        let window = try #require(controller.window)
        window.setFrame(NSRect(x: 100, y: 100, width: 480, height: 420), display: false)
        controller.windowDidResize(Notification(name: NSWindow.didResizeNotification))
        let panel = try #require(finder.panel)
        #expect(panel.frame.width <= window.frame.width, "\(panel.frame) in \(window.frame)")
        panel.contentView?.layoutSubtreeIfNeeded()
        let footer = finder.footer
        #expect(footer.intrinsicContentSize.width <= footer.frame.width + 1, "the line of keys is not cut off")
        LocalizationOverride.withLanguage(language) {
            for key in ["commandFinder.placeholder", "commandFinder.unavailable", "commandFinder.key.run"] {
                #expect(locDynamic(key) != key, "\(key) in \(language)")
            }
        }
    }
}
