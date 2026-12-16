import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerOperations
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// R7, failures are perceivable (GATE-R7, plan §6.10.12; A11Y-G020, A11Y-G021, A11Y-G092,
    /// A11Y-G121): each injected failure of R6 — a copy, a move, a rename, a listing and a search
    /// that the file system refuses — is announced at high priority and shown with a glyph next to
    /// its text, never by colour or sound alone.
    ///
    /// The real dialogs of ExplorerDialogsUI are built over a recording host (no window appears
    /// and no modal session runs); the test reads and answers them like a user. The failures are
    /// real: folders without write or read permission and a locked file in the fixture.
    @Suite(.timeLimit(.minutes(3))) struct ErrorRobustnessE2ETests {
        /// The fixture with the real dialog coordinator over a recording host, announcements on and
        /// the app's strings in English.
        @MainActor final class Harness {
            let fixture: AppTestFixture
            let host: RecordingDialogHost
            private let previousLanguage: String?
            private var restore: [() -> Void] = []

            init() async throws {
                previousLanguage = LocalizationOverride.globalLanguage
                LocalizationOverride.globalLanguage = "en"
                let host = RecordingDialogHost()
                let presenter = RecordingWindowPresenter()
                self.host = host
                fixture = try await AppTestFixture.make { configuration in
                    configuration.makeDialogs = { environment in DialogPresenterFactory.make(for: environment, host: host, windowPresenter: presenter) }
                }
                try fixture.prepareKeyboard()
                try await fixture.set(AppSettings.Keys.accessibilityAnnounceForOtherScreenReaders, true)
            }

            /// Undoes the permission changes, tears the fixture down and restores the language.
            func tearDown() {
                for undo in restore.reversed() { undo() }
                fixture.tearDown()
                LocalizationOverride.globalLanguage = previousLanguage
            }

            /// Sets POSIX permissions (restored by ``tearDown()``).
            func chmod(_ url: URL, _ mode: Int) throws {
                let previous = (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? 0o755
                try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
                restore.append { try? FileManager.default.setAttributes([.posixPermissions: previous], ofItemAtPath: url.path) }
            }

            /// The number of announcements so far.
            var announcementCount: Int { fixture.app.announcements.log.count }

            /// The high-priority announcements after `start`.
            func highAnnouncements(since start: Int) -> [String] {
                fixture.app.announcements.log.dropFirst(start).filter { $0.priority == .high }.map(\.text)
            }

            /// Waits for the next dialog after `count` presentations, checks that it shows a glyph
            /// and a text, and presses the first of `buttons` it has.
            func answerDialog(after count: Int, pressing buttons: [String], _ what: String) async throws -> (glyphs: Int, texts: [String]) {
                try await eventuallyOnMain(timeout: .seconds(15), "\(what): a dialog appears") { self.host.presentations.count > count }
                let window = host.presentations[count].window
                window.contentView?.layoutSubtreeIfNeeded()
                let content = ErrorRobustnessE2ETests.glyphsAndTexts(in: try #require(window.contentView))
                let offered = ErrorRobustnessE2ETests.buttons(in: try #require(window.contentView))
                let button = offered.first { buttons.contains($0.title) }
                try #require(button, "\(what): the dialog offers one of \(buttons); it has \(offered.map(\.title)) and says \(content.texts)").performClick(nil)
                return content
            }
        }

        /// The glyphs (image views showing an image) and the texts below a view.
        static func glyphsAndTexts(in view: NSView) -> (glyphs: Int, texts: [String]) {
            var glyphs = 0
            var texts: [String] = []
            func visit(_ view: NSView) {
                guard !view.isHidden else { return }
                if let image = view as? NSImageView, image.image != nil { glyphs += 1 }
                if let field = view as? NSTextField, !field.stringValue.isEmpty { texts.append(field.stringValue) }
                if let text = view as? NSTextView, !text.string.isEmpty { texts.append(text.string) }
                view.subviews.forEach(visit)
            }
            visit(view)
            return (glyphs, texts)
        }

        /// The buttons below a view.
        static func buttons(in view: NSView) -> [NSButton] {
            descendants(of: view, ofType: NSButton.self).filter { !$0.isHiddenOrHasHiddenAncestor && $0.isEnabled }
        }

        /// The browser view's empty-state glyph and texts (listing and search failures).
        static func stateContent(of tab: TabModel) throws -> (glyphs: Int, texts: [String]) {
            let browser = try #require(tab.browserView as? BrowserViewController)
            return glyphsAndTexts(in: browser.view)
        }

        // The permissions change after the command was enabled (as when another user or app
        // changes them meanwhile): a folder the user cannot write disables Paste, Cut and Rename
        // up front (NAV-G020), so only a failure inside the operation reaches the dialogs.

        @Test func aRefusedCopyIsAnnouncedAndShownWithAGlyph() async throws {
            let harness = try await Harness()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let source = try fixture.folder("Documents/Source")
            let report = try fixture.file("Documents/Source/Report.txt")
            let destination = try fixture.folder("Documents/Copies")
            let (window, tab) = try await fixture.openKeyWindow(at: source)
            try await fixture.select([report], in: tab)
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: .command, in: window)
            // The copied file cannot be read any more.
            try harness.chmod(report, 0)
            _ = await tab.navigate(to: .appFolder(destination))
            try await fixture.waitUntilLoaded(tab)
            let announcements = harness.announcementCount
            let presented = harness.host.presentations.count
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            let dialog = try await harness.answerDialog(after: presented, pressing: ["Skip", "Cancel", "OK"], "copy")
            #expect(dialog.glyphs > 0, "the copy failure shows a glyph: \(dialog.texts)")
            #expect(!dialog.texts.isEmpty, "and a text")
            try await eventuallyOnMain(timeout: .seconds(10), "the copy failure is announced at high priority") {
                !harness.highAnnouncements(since: announcements).isEmpty
            }
            try await fixture.waitForOperations()
            #expect(fixture.namesOnDisk(in: destination).isEmpty, "nothing was copied")
        }

        @Test func aRefusedMoveIsAnnouncedAndShownWithAGlyph() async throws {
            let harness = try await Harness()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let source = try fixture.folder("Documents/Fixed")
            let plan = try fixture.file("Documents/Fixed/Plan.txt")
            let destination = try fixture.folder("Documents/Destination")
            let (window, tab) = try await fixture.openKeyWindow(at: source)
            try await fixture.select([plan], in: tab)
            try await fixture.press("x", keyCode: KeyCode.x, modifiers: .command, in: window)
            // The cut item's folder becomes read-only: the item cannot be moved out of it.
            try harness.chmod(source, 0o555)
            _ = await tab.navigate(to: .appFolder(destination))
            try await fixture.waitUntilLoaded(tab)
            let announcements = harness.announcementCount
            let presented = harness.host.presentations.count
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            let dialog = try await harness.answerDialog(after: presented, pressing: ["Skip", "Cancel", "OK"], "move")
            #expect(dialog.glyphs > 0, "the move failure shows a glyph: \(dialog.texts)")
            #expect(!dialog.texts.isEmpty)
            try await eventuallyOnMain(timeout: .seconds(10), "the move failure is announced at high priority") {
                !harness.highAnnouncements(since: announcements).isEmpty
            }
            try await fixture.waitForOperations()
            #expect(FileManager.default.fileExists(atPath: plan.path), "the source item stays where it was")
        }

        @Test func aRefusedRenameIsAnnouncedAndShownWithAGlyph() async throws {
            let harness = try await Harness()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            // A folder without write permission: the rename itself fails (a locked file would
            // first ask whether to rename it anyway, which is a question, not a failure).
            let folder = try fixture.folder("Documents/Fixed Names")
            let file = try fixture.file("Documents/Fixed Names/contract.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select([file], in: tab)
            try await fixture.focusItemList(of: tab)
            _ = await fixture.environment.menuTarget.perform(.fileRename)?.value
            try await fixture.waitForInlineEditor(in: window)
            // The folder becomes read-only while the name is edited.
            try harness.chmod(folder, 0o555)
            let announcements = harness.announcementCount
            let presented = harness.host.presentations.count
            try fixture.typeAndCommit("signed.txt", in: window)
            let dialog = try await harness.answerDialog(after: presented, pressing: ["Skip", "Cancel", "OK"], "rename")
            #expect(dialog.glyphs > 0, "the rename failure shows a glyph: \(dialog.texts)")
            #expect(!dialog.texts.isEmpty)
            try await eventuallyOnMain(timeout: .seconds(10), "the rename failure is announced at high priority") {
                !harness.highAnnouncements(since: announcements).isEmpty
            }
            try await fixture.waitForOperations()
            #expect(fixture.namesOnDisk(in: folder) == ["contract.txt"], "the name stays")
        }

        @Test func aRefusedListingIsAnnouncedAndShownWithAGlyph() async throws {
            let harness = try await Harness()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let denied = try fixture.folder("Documents/Private")
            try fixture.file("Documents/Private/secret.txt")
            try harness.chmod(denied, 0)
            let (_, tab) = try await fixture.openKeyWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            let announcements = harness.announcementCount
            _ = await tab.navigate(to: .appFolder(denied))
            try await eventuallyOnMain(timeout: .seconds(10), "the folder shows its problem state") {
                ((tab.browserView as? BrowserViewController)?.contentState.title ?? "").contains("permission")
            }
            let content = try Self.stateContent(of: tab)
            #expect(content.glyphs > 0, "the listing failure shows a glyph: \(content.texts)")
            #expect(content.texts.contains { $0.contains("permission") }, "and says why: \(content.texts)")
            try await eventuallyOnMain(timeout: .seconds(5), "the listing failure is announced at high priority") {
                !harness.highAnnouncements(since: announcements).isEmpty
            }
            #expect(harness.host.presentations.isEmpty, "no alert interrupts (an empty state instead of an error loop)")
        }

        @Test func aRefusedSearchIsAnnouncedAndShownWithAGlyph() async throws {
            let harness = try await Harness()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let denied = try fixture.folder("Documents/Sealed")
            try fixture.file("Documents/Sealed/invoice.txt")
            try harness.chmod(denied, 0)
            let (window, _) = try await fixture.openKeyWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            let announcements = harness.announcementCount
            let scope = SearchScope(location: .appFolder(denied), includesSubfolders: true)
            window.openTab(at: SearchURLCodec.Decoded(query: "invoice").location(defaultScope: scope, options: SearchOptions(snapshotOf: fixture.app.settings)), activate: true)
            let tab = try #require(window.activeTab)
            try await eventuallyOnMain(timeout: .seconds(10), "the search tab has its view") { tab.browserView is BrowserViewController }
            let browser = try #require(tab.browserView as? BrowserViewController)
            try await eventuallyOnMain(timeout: .seconds(20), "the search settles") { tab.search.run?.isSettled == true }
            let summary = try #require(tab.search.run?.summary)
            #expect(summary.skippedFolders.contains { $0.reason == .permissionDenied }, "the search knows its scope was refused: \(summary)")
            // GATE-R7: the settled search leaves "Searching…", shows its failure with a glyph and
            // announces it at high priority.
            try await eventuallyOnMain(timeout: .seconds(10), "the settled search leaves “Searching…”") {
                browser.contentState.title?.hasPrefix("Searching") == false
            }
            await MemoryBudgetE2ETests.poll(seconds: 5) { !harness.highAnnouncements(since: announcements).isEmpty }
            let content = try Self.stateContent(of: tab)
            #expect(content.glyphs > 0, "the search failure shows a glyph: \(content.texts)")
            #expect(!content.texts.isEmpty, "and says what happened: \(content.texts)")
            #expect(!harness.highAnnouncements(since: announcements).isEmpty, "the search failure is announced at high priority")
        }
    }
}
