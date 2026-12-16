import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The address bar of a real window: its breadcrumb for folders and virtual locations, ⌘L
    /// editing, typed paths, environment variables, `shell:` names, the can't-find error, the
    /// typed-path history and the inline completion (NAV-010, NAV-030 … NAV-032, NAV-043, NAV-051,
    /// NAV-052, NAV-060, NAV-062).
    @Suite(.timeLimit(.minutes(2))) struct AddressBarE2ETests {
        /// The address bar of a window.
        static func addressBar(of window: WindowModel, in fixture: AppTestFixture) throws -> AddressBarView {
            try fixture.assembly(of: window).controller.navigationBar.addressBar
        }

        /// The breadcrumb titles the model gives a location.
        static func segmentTitles(of location: Location, in fixture: AppTestFixture) -> [String] {
            BreadcrumbModel(location: location, context: fixture.app.breadcrumbContext).segments.map(\.title)
        }

        /// Enters edit mode through the window controller (as ⌘L does) once the window's
        /// content has taken its initial focus; returns the field editor.
        static func beginEditing(in window: WindowModel, fixture: AppTestFixture) async throws -> NSTextView {
            let chrome = try fixture.assembly(of: window).controller
            await settle(300)
            for _ in 0..<5 {
                chrome.focusAddressBar(editing: true, text: nil)
                await settle(100)
                if chrome.navigationBar.addressBar.isEditing, let editor = chrome.window?.firstResponder as? NSTextView, editor.isFieldEditor { return editor }
            }
            Issue.record("the address bar did not start editing")
            return try fixture.fieldEditor(of: window)
        }

        /// Types a text into the address bar and commits it with ↩.
        static func type(_ text: String, in window: WindowModel, fixture: AppTestFixture) async throws {
            _ = try await beginEditing(in: window, fixture: fixture)
            try fixture.typeAndCommit(text, in: window)
        }

        @Test func theBreadcrumbShowsTheFolderChainAndVirtualLocations() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let invoices = try fixture.folder("Documents/Invoices")
            let (window, tab) = try await fixture.openKeyWindow(at: invoices)
            await settle(100)
            let bar = try Self.addressBar(of: window, in: fixture)
            let titles = Self.segmentTitles(of: tab.location, in: fixture)
            #expect(Array(titles.suffix(3)) == ["alex", "Documents", "Invoices"])
            try await eventuallyOnMain(timeout: .seconds(5), "the breadcrumb shows the last segments") {
                let labels = accessibilityLabels(in: bar)
                return labels.contains { $0.contains("Invoices") } && labels.contains { $0.contains("Documents") }
            }
            for location in [Location.thisMac, .trash, .home] {
                _ = await tab.navigate(to: location)
                try await fixture.waitUntilLoaded(tab)
                let title = try #require(Self.segmentTitles(of: location, in: fixture).last)
                try await eventuallyOnMain(timeout: .seconds(5), "\(title) in the breadcrumb") {
                    accessibilityLabels(in: bar).contains { $0.contains(title) }
                }
            }
        }

        /// NAV-030: ⌘L enters edit mode with the whole path selected; ⎋ restores the breadcrumb.
        @Test func commandLEntersEditModeWithTheWholeTextSelected() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let documents = try fixture.folder("Documents")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            let bar = try Self.addressBar(of: window, in: fixture)
            await settle(300)
            try await fixture.press("l", keyCode: KeyCode.l, modifiers: .command, in: window)
            #expect(fixture.app.dispatcher.recentCommands.last == .addressEdit, "⌘L performs Edit Address: \(fixture.app.dispatcher.recentCommands.suffix(3))")
            try await eventuallyOnMain(timeout: .seconds(5), "edit mode") { bar.isEditing }
            let editor = try fixture.fieldEditor(of: window)
            #expect(editor.string == fixture.app.editText(for: tab.location))
            #expect(editor.selectedRange() == NSRange(location: 0, length: (editor.string as NSString).length), "the whole text is selected")
            editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            try await eventuallyOnMain(timeout: .seconds(5), "⎋ leaves edit mode") { !bar.isEditing }
            #expect(tab.location.folderURL?.lastPathComponent == "Documents")
        }

        /// NAV-051, NAV-062: a typed absolute path and a `~` path navigate, and the typed text is
        /// remembered in the typed-path history.
        @Test func typedPathsNavigateAndAreRemembered() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let target = try fixture.folder("Music/Albums")
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home)
            try await Self.type(target.path, in: window, fixture: fixture)
            try await eventuallyOnMain(timeout: .seconds(5), "the absolute path opens") { tab.location.folderURL?.lastPathComponent == "Albums" }
            try await Self.type("~/Documents", in: window, fixture: fixture)
            try await eventuallyOnMain(timeout: .seconds(5), "the ~ path opens the fixture's Documents") {
                tab.location.folderURL?.standardizedFileURL.path == fixture.home.appending(component: "Documents").standardizedFileURL.path
            }
            try await eventuallyOnMain(timeout: .seconds(5), "both typed paths are remembered") {
                let history = fixture.app.stores.addressHistory.entries
                return history.contains { $0.text == "~/Documents" } && history.contains { $0.text == target.path }
            }
        }

        /// NAV-043: `%VARIABLE%` expands from the login-shell environment and `shell:` names open
        /// the known folders of the fixture home.
        @Test func environmentVariablesAndShellNamesResolve() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let projects = try fixture.folder("Documents/Projects")
            fixture.app.loginShellEnvironment = ["MXTEST_PROJECTS": projects.path]
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home)
            try await Self.type("%MXTEST_PROJECTS%", in: window, fixture: fixture)
            try await eventuallyOnMain(timeout: .seconds(5), "%VARIABLE% expands") { tab.location.folderURL?.lastPathComponent == "Projects" }
            try await Self.type("shell:Downloads", in: window, fixture: fixture)
            try await eventuallyOnMain(timeout: .seconds(5), "shell:Downloads opens Downloads") {
                tab.location.folderURL?.standardizedFileURL.path == fixture.home.appending(component: "Downloads").standardizedFileURL.path
            }
        }

        /// NAV-052, NAV-032: a path that does not exist shows the can't-find alert through the
        /// presenter; the tab stays and the field keeps editing.
        @Test func aMissingPathShowsCantFind() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, tab) = try await fixture.openKeyWindow(at: try fixture.folder("Documents"))
            let bar = try Self.addressBar(of: window, in: fixture)
            let missing = fixture.home.appending(path: "Documents/Nowhere/Else").path
            try await Self.type(missing, in: window, fixture: fixture)
            try await eventuallyOnMain(timeout: .seconds(5), "can't find is shown") { fixture.dialogs.callNames.contains("showCantFind") }
            #expect(tab.location.folderURL?.lastPathComponent == "Documents")
            try await eventuallyOnMain(timeout: .seconds(5), "still editing") { bar.isEditing }
        }

        /// NAV-060: typing a prefix of a subfolder completes it inline (the completed part stays
        /// selected), and ↩ opens the completed folder.
        @Test func typingCompletesTheSubfolderInline() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.navigationAddressBarInlineCompletion, true)
            let documents = try fixture.folder("Documents")
            _ = try fixture.folder("Documents/Projects")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            let editor = try await Self.beginEditing(in: window, fixture: fixture)
            editor.selectAll(nil)
            // Typed one character at a time, like the keyboard (the completion follows typing).
            editor.insertText(documents.path + "/Pr", replacementRange: editor.selectedRange())
            editor.insertText("o", replacementRange: editor.selectedRange())
            try await eventuallyOnMain(timeout: .seconds(5), "the name is completed inline") { editor.string.contains("/Projects") }
            let typedLength = (documents.path + "/Pro" as NSString).length
            #expect(editor.selectedRange().location == typedLength, "the completed part is selected")
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            try await eventuallyOnMain(timeout: .seconds(5), "↩ opens the completion") { tab.location.folderURL?.lastPathComponent == "Projects" }
        }
    }
}
