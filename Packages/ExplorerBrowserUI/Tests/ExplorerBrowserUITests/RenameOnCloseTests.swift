import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// TAB-004: closing a tab during an inline rename commits the typed name, like any focus loss.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct RenameOnCloseTests {
    @Test func closingTheTabCommitsTheTypedName() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        let window = try #require(fixture.window)
        let other = window.openTab(at: fixture.location("Downloads"), policy: .end, activate: false)
        try await fixture.waitUntilLoaded(other)
        #expect(controller.pendingRenameText == nil, "no editor is open")

        let id = fixture.rowID("b.txt")
        fixture.tab.selection.select(id)
        #expect(fixture.tab.rename.begin(item: id))
        let field = try #require(fixture.context.rename.field)
        let editor = try #require(field.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        editor.insertText("typed.txt", replacementRange: editor.selectedRange())
        #expect(controller.pendingRenameText == "typed.txt")
        #expect(fixture.fakes.runner.submittedJobs.isEmpty)

        window.closeTab(fixture.tab)
        try await eventuallyOnMain("the rename is submitted") { !fixture.fakes.runner.submittedJobs.isEmpty }
        #expect(window.tabs.count == 1)
    }
}
