import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// NAV-093, VIEW-187, A11Y-G025, A11Y-G112, MENUS-G11: type-ahead.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct TypeSelectControllerTests {
    private func fixture(_ names: [String], settings: [String: SettingValue] = [:]) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make(settings: settings)
        fixture.files(names, in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        return fixture
    }

    @Test func aNewPrefixStartsAtTheFirstItemInDisplayOrder() async throws {
        let fixture = try await fixture(["Recipe.txt", "Record.txt", "Report.txt", "Alpha.txt"])
        fixture.tab.selection.select(fixture.rowID("Record.txt"))
        fixture.context.typeSelect.handle(text: "r")
        fixture.context.typeSelect.handle(text: "e")
        #expect(fixture.selectedNames == ["Recipe.txt"])
        fixture.fakes.scheduler.advance(by: 5)
        fixture.tab.updateView { $0.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: false)] }
        await fixture.settle()
        fixture.tab.selection.select(fixture.rowID("Record.txt"))
        fixture.context.typeSelect.handle(text: "r")
        fixture.context.typeSelect.handle(text: "e")
        #expect(fixture.selectedNames == ["Report.txt"])
    }

    @Test func repeatingOneLetterCyclesAndAPauseStartsANewPrefix() async throws {
        let fixture = try await fixture(["Recipe.txt", "Record.txt", "Report.txt", "Alpha.txt"])
        fixture.context.typeSelect.handle(text: "r")
        #expect(fixture.selectedNames == ["Recipe.txt"])
        fixture.context.typeSelect.handle(text: "r")
        #expect(fixture.selectedNames == ["Record.txt"])
        fixture.context.typeSelect.handle(text: "r")
        #expect(fixture.selectedNames == ["Report.txt"])
        fixture.fakes.scheduler.advance(by: 2)
        fixture.context.typeSelect.handle(text: "a")
        #expect(fixture.selectedNames == ["Alpha.txt"])
    }

    @Test func matchingIgnoresCaseAndDiacriticsAndTreatsAColonAsASlash() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.add(FileItem(url: URL(filePath: fixture.home + "/Documents/AC:DC.txt"), displayName: "AC/DC.txt", kind: .file))
        fixture.files(["Résumé.txt", "zeta.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.context.typeSelect.handle(text: "RE")
        #expect(fixture.selectedNames == ["Résumé.txt"])
        fixture.fakes.scheduler.advance(by: 2)
        fixture.context.typeSelect.handle(text: "ac:")
        #expect(fixture.selectedNames == ["AC:DC.txt"])
    }

    @Test func autoRepeatedKeysDoNotAdvance() async throws {
        let fixture = try await fixture(["Recipe.txt", "Record.txt", "Report.txt"])
        fixture.context.typeSelect.handle(text: "r")
        fixture.context.typeSelect.handle(text: "r", isRepeat: true)
        fixture.context.typeSelect.handle(text: "r", isRepeat: true)
        #expect(fixture.selectedNames == ["Recipe.txt"])
    }

    @Test func theTimeoutFollowsTheSettingTheKeyRepeatDelayAndSlowKeys() async throws {
        let fixture = try await fixture(["a.txt"], settings: [AppSettings.Keys.accessibilityTypeAheadDelay.name: .double(0.5)])
        // 3 × the injected key-repeat delay (0.25 s) exceeds the 0.5-s setting.
        #expect(fixture.context.typeSelect.timeout == 0.75)
        fixture.accessibility.update(slowKeysEnabled: true)
        #expect(fixture.context.typeSelect.timeout == 3)
        #expect(fixture.tab.selection.typeAheadDelay >= 0.75)
    }

    @Test func noMatchReportsTheTypedPrefixWithoutABeep() async throws {
        let fixture = try await fixture(["Alpha.txt"])
        fixture.tab.selection.select(fixture.rowID("Alpha.txt"))
        try LocalizationOverride.$language.withValue("en") {
            fixture.context.typeSelect.handle(text: "x")
            fixture.context.typeSelect.handle(text: "y")
            #expect(fixture.selectedNames == ["Alpha.txt"])
            let message = try #require(fixture.app.feedback.message(for: fixture.window?.id))
            #expect(message.text == "No item starts with “xy”")
            #expect(!fixture.fakes.sounds.sounds.contains("beep"))
        }
        #expect(LocalizationOverride.$language.withValue("de") { TypeSelectController.noMatchText("xyz") } == "Kein Objekt beginnt mit „xyz“")
    }

    @Test func typingIntoTheSearchBoxModeHandsTheTextToTheSearchField() async throws {
        let fixture = try await fixture(["Alpha.txt"], settings: [AppSettings.Keys.viewTypingInList.name: .string("typeIntoSearchBox")])
        let chrome = RecordingChromeController()
        fixture.window?.chrome = chrome
        fixture.context.typeSelect.handle(text: "r")
        #expect(chrome.searchQueries == ["r"])
        #expect(fixture.selectedNames.isEmpty)
    }

    @Test func printableKeysAreTypingAndSpaceExtendsOnlyAnOpenPrefix() async throws {
        let fixture = try await fixture(["New Folder.txt", "New.txt", "Other.txt"])
        let keys = fixture.context.keys
        #expect(keys.handleKeyDown(fixture.key(0x2D, "n")) == .typing)
        #expect(keys.handleKeyDown(fixture.key(0x25, "@", modifiers: .option)) == .typing)
        #expect(keys.handleKeyDown(fixture.key(0x2D, "n", modifiers: .command)) != .typing)
        _ = fixture.record([.fileQuickLook])
        #expect(keys.handleKeyDown(fixture.key(0x31, " ")) == .handled)
        fixture.context.typeSelect.handle(text: "new")
        #expect(keys.handleKeyDown(fixture.key(0x31, " ")) == .typing)
        fixture.context.typeSelect.handle(text: " ")
        #expect(fixture.selectedNames == ["New Folder.txt"])
    }

    @Test func markedTextBlocksListKeysUntilTheCompositionEnds() async throws {
        let fixture = try await fixture(["Alpha.txt", "Beta.txt"])
        let recorder = fixture.record([.fileMoveToTrash])
        fixture.tab.selection.select(fixture.rowID("Alpha.txt"))
        fixture.outline.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(fixture.outline.hasMarkedText())
        fixture.press(0x75, "\u{F728}", modifiers: .function)
        await fixture.settle()
        #expect(recorder.commands.isEmpty)
        fixture.outline.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(!fixture.outline.hasMarkedText())
        #expect(fixture.selectedNames == ["Beta.txt"])
    }
}
