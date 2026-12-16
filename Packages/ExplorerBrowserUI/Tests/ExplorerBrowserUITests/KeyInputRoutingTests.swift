import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// MENUS-G9, MENUS-G11, CMD-349, CMD-366, NAV-091: the keys of the item list.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct KeyInputRoutingTests {
    private func fixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        fixture.tab.selection.select(fixture.rowID("a.txt"))
        return fixture
    }

    @Test func namedKeysBecomeCanonicalChords() {
        #expect(KeyChordTranslation.chord(keyCode: 0x33, charactersIgnoringModifiers: "\u{7F}", flags: []) == KeyChord(.delete))
        #expect(KeyChordTranslation.chord(keyCode: 0x7D, charactersIgnoringModifiers: "\u{F701}", flags: [.function, .numericPad]) == KeyChord(.downArrow))
        #expect(KeyChordTranslation.chord(keyCode: 0x7E, charactersIgnoringModifiers: "\u{F700}", flags: [.command]) == KeyChord(.upArrow, [.command]))
        #expect(KeyChordTranslation.chord(keyCode: 0x2E, charactersIgnoringModifiers: "M", flags: [.shift, .command]) == KeyChord(.character("m"), [.shift, .command]))
        #expect(KeyChordTranslation.chord(keyCode: 0x6E, charactersIgnoringModifiers: nil, flags: []) == KeyChord(.menu))
        #expect(KeyChordTranslation.chord(keyCode: 0x6D, charactersIgnoringModifiers: nil, flags: [.shift]) == KeyChord(.function(10), [.shift]))
        #expect(KeyChordTranslation.chord(keyCode: 0x45, charactersIgnoringModifiers: "+", flags: [.numericPad]) == KeyChord(.keypad(.plus)))
        #expect(KeyChordTranslation.chord(keyCode: 0x21, charactersIgnoringModifiers: "", flags: []) == nil)
    }

    @Test func onlyResponderBindingsArePerformedByTheList() async throws {
        let fixture = try await fixture()
        let keys = fixture.context.keys
        #expect(keys.responderCommand(for: KeyChord(.forwardDelete)) == .fileMoveToTrash)
        #expect(keys.responderCommand(for: KeyChord(.downArrow, [.command])) == .fileOpen)
        #expect(keys.responderCommand(for: KeyChord(.upArrow, [.command])) == .goUp)
        #expect(keys.responderCommand(for: KeyChord(.space)) == .fileQuickLook)
        #expect(keys.responderCommand(for: KeyChord(.return, [.option])) == .fileProperties)
        // ⌘C is a menu key equivalent: the menu handles it, never the list.
        #expect(keys.responderCommand(for: KeyChord(.character("c"), [.command])) == nil)
        // ⌃Space and ⌃⌥Space are never bound (input sources, MENUS-G11).
        #expect(keys.responderCommand(for: KeyChord(.space, [.control])) == nil)
        #expect(keys.responderCommand(for: KeyChord(.space, [.control, .option])) == nil)
    }

    @Test func returnAndCommandDownOpenAndCommandUpGoesUp() async throws {
        let fixture = try await fixture()
        let recorder = fixture.record([.fileOpen, .goUp, .fileProperties, .fileDeletePermanently])
        fixture.press(0x7D, "\u{F701}", modifiers: [.command, .function])
        fixture.press(0x7E, "\u{F700}", modifiers: [.command, .function])
        fixture.press(0x24, "\r", modifiers: .option)
        fixture.press(0x75, "\u{F728}", modifiers: [.shift, .function])
        try await eventuallyOnMain { recorder.commands.count == 4 }
        #expect(recorder.commands == [.fileOpen, .goUp, .fileProperties, .fileDeletePermanently])
        #expect(recorder.performed.allSatisfy { $0.1.surface == .keyboard })
    }

    @Test func escapeCancelsAPendingCutFirstThenStopsLoading() async throws {
        let fixture = try await fixture()
        let item = try #require(fixture.tab.contents.item(withID: fixture.rowID("a.txt")))
        #expect(fixture.app.clipboard.cut([item], windowID: fixture.window?.id))
        #expect(fixture.app.clipboard.hasPendingCut)
        fixture.press(0x35, "\u{1B}")
        #expect(!fixture.app.clipboard.hasPendingCut)
        // Nothing left to cancel: ⎋ changes nothing.
        fixture.press(0x35, "\u{1B}")
        #expect(fixture.selectedNames == ["a.txt"])
    }

    /// Navigates the fixture's tab into a folder whose listing is held, so it keeps loading.
    private func startSlowLoad(_ fixture: BrowserFixture) async throws -> ListingGate {
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Slow")
        fixture.fileSystem.addFile(fixture.home + "/Documents/Slow/late.txt")
        let gate = fixture.fileSystem.holdListing(of: fixture.home + "/Documents/Slow")
        let tab = fixture.tab
        Task { await tab.navigate(to: fixture.location("Documents/Slow")) }
        try await eventuallyOnMain { tab.isNavigating }
        await fixture.settle()
        fixture.focusList()
        return gate
    }

    @Test func escapeWhileAFolderLoadsStopsLoading() async throws {
        let fixture = try await fixture()
        let gate = try await startSlowLoad(fixture)
        defer { gate.open() }
        fixture.controller?.activeSurface?.itemView.keyDown(with: fixture.key(0x35, "\u{1B}"))
        try await eventuallyOnMain { !fixture.tab.isNavigating }
        if case .loading? = fixture.tab.directory?.loadState { Issue.record("still loading") }
    }

    @Test func commandPeriodStopsLoadingInTheItemList() async throws {
        let fixture = try await fixture()
        let gate = try await startSlowLoad(fixture)
        defer { gate.open() }
        let view = try #require(fixture.controller?.activeSurface?.itemView)
        view.keyDown(with: fixture.key(0x2F, ".", modifiers: .command))
        try await eventuallyOnMain { !fixture.tab.isNavigating }
        if case .loading? = fixture.tab.directory?.loadState { Issue.record("still loading") }
    }

    @Test func commandPeriodAsCancelOperationStopsLoadingToo() async throws {
        let fixture = try await fixture()
        let gate = try await startSlowLoad(fixture)
        defer { gate.open() }
        // AppKit turns an unhandled ⌘. into cancelOperation(_:) of the first responder.
        fixture.controller?.activeSurface?.itemView.cancelOperation(nil)
        try await eventuallyOnMain { !fixture.tab.isNavigating }
    }

    @Test func escapeDismissesAnOpenInfoTipBeforeStopping() async throws {
        let fixture = try await fixture()
        let frame = NSRect(x: 100, y: 100, width: 200, height: 20)
        fixture.context.infoTips.show(for: fixture.rowID("a.txt"), anchor: frame, nameIsTruncated: false)
        #expect(fixture.context.infoTips.isShown)
        fixture.press(0x35, "\u{1B}")
        #expect(!fixture.context.infoTips.isShown)
    }

    @Test func theMenuKeyAndShiftF10OpenTheContextMenuAndDoNothingElse() async throws {
        let fixture = try await fixture()
        let recorder = fixture.record([.fileOpen, .fileMoveToTrash])
        fixture.press(0x6E, "\u{F735}")
        fixture.press(0x6D, "\u{F70D}", modifiers: [.shift, .function])
        #expect(fixture.popper.menus.count == 2)
        await fixture.settle()
        #expect(recorder.commands.isEmpty)
    }

    @Test func keysGoToAnEditingRenameFieldAndNeverToTheList() async throws {
        let fixture = try await fixture()
        let recorder = fixture.record([.fileMoveToTrash, .goBack, .fileRename])
        fixture.tab.rename.begin(item: fixture.rowID("a.txt"))
        let field = try #require(fixture.context.rename.field)
        let editor = try #require(field.currentEditor())
        #expect(fixture.hostWindow?.firstResponder === editor)
        // The first responder is the field editor: list bindings cannot fire.
        editor.keyDown(with: fixture.key(0x75, "\u{F728}", modifiers: .function))
        editor.keyDown(with: fixture.key(0x33, "\u{7F}"))
        await fixture.settle()
        #expect(recorder.commands.isEmpty)
        #expect(fixture.tab.rename.isEditing)
    }
}
