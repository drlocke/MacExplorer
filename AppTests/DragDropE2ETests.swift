import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Drags onto the content area of a real window (OPS-024, OPS-001): a drag of a file from
    /// another folder, handed to the Details view the way AppKit hands it a drag session (a
    /// private pasteboard; nothing reaches the real drag pasteboard). While it hovers a folder
    /// row, the window's status bar shows the same text as the drop-description label next to
    /// the pointer; leaving the view clears it, and the drop moves the file.
    @Suite(.timeLimit(.minutes(2))) struct DragDropE2ETests {
        /// A window on Documents in Details with the status bar shown, a folder "Invoices" and a
        /// file to drag from Downloads.
        static func prepare(_ fixture: AppTestFixture) async throws -> (window: WindowModel, tab: TabModel, nsWindow: NSWindow, invoices: URL, dragged: URL) {
            let invoices = try fixture.folder("Documents/Invoices")
            try fixture.file("Documents/notes.txt")
            let dragged = try fixture.file("Downloads/dragged.txt", contents: "dragged")
            try fixture.prepareKeyboard()
            try await fixture.set(AppSettings.Keys.viewShowStatusBar, true)
            let (window, tab) = try await fixture.openKeyWindow(at: invoices.deletingLastPathComponent())
            try await eventuallyOnMain(timeout: .seconds(5), "the view resolved") { tab.resolvedView.resolution != nil }
            if tab.viewSettings.layout != .details {
                _ = await fixture.environment.menuTarget.perform(.viewLayoutDetails)?.value
                try await eventuallyOnMain(timeout: .seconds(5), "Details is shown") { tab.viewSettings.layout == .details }
            }
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            nsWindow.contentView?.layoutSubtreeIfNeeded()
            try await eventuallyOnMain(timeout: .seconds(5), "the folder row is shown") {
                (try? fixture.windowPoint(of: invoices, in: tab, window: nsWindow)) != nil
            }
            return (window, tab, nsWindow, invoices, dragged)
        }

        /// OPS-024: over the folder row the status bar reads "Move to “Invoices”" (the HUD's
        /// text, „Nach „Invoices“ verschieben“ in German); leaving the view clears it.
        @Test func aDragOverAFolderRowShowsItsDropDescriptionInTheStatusBar() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, tab, nsWindow, invoices, dragged) = try await Self.prepare(fixture)
            let outline = try fixture.detailsOutline(of: tab)
            let info = TestDraggingInfo(urls: [dragged], location: try fixture.windowPoint(of: invoices, in: tab, window: nsWindow), window: nsWindow)
            defer { info.release() }
            let idle = try fixture.statusBarSelectionText(of: window)
            _ = outline.draggingEntered(info)
            let operation = outline.dataSource?.outlineView?(outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1) ?? []
            #expect(operation == .move, "a file from the same volume is moved")
            let expected = DropDescription(operation: .move, destinationName: "Invoices").text
            try await eventuallyOnMain(timeout: .seconds(5), "the status bar shows the drop description") {
                (try? fixture.statusBarSelectionText(of: window)) == expected
            }
            LocalizationOverride.withLanguage("en") { #expect(DropDescription(operation: .move, destinationName: "Invoices").text == "Move to “Invoices”") }
            LocalizationOverride.withLanguage("de") { #expect(DropDescription(operation: .move, destinationName: "Invoices").text == "Nach „Invoices“ verschieben") }
            outline.draggingExited(info)
            try await eventuallyOnMain(timeout: .seconds(5), "leaving the view clears it") {
                (try? fixture.statusBarSelectionText(of: window)) == idle
            }
        }

        /// OPS-024: with "Show what a drop will do" off neither the label nor the status bar shows
        /// a text.
        @Test func withoutDropDescriptionsTheStatusBarStaysQuiet() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, tab, nsWindow, invoices, dragged) = try await Self.prepare(fixture)
            try await fixture.set(AppSettings.Keys.filesDragShowDropDescription, false)
            let outline = try fixture.detailsOutline(of: tab)
            let info = TestDraggingInfo(urls: [dragged], location: try fixture.windowPoint(of: invoices, in: tab, window: nsWindow), window: nsWindow)
            defer { info.release() }
            let idle = try fixture.statusBarSelectionText(of: window)
            _ = outline.draggingEntered(info)
            _ = outline.dataSource?.outlineView?(outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
            await settle(300)
            #expect(try fixture.statusBarSelectionText(of: window) == idle, "no drop description is shown")
            #expect(fixture.environment.chromeDependencies.dropStatus.text(forWindow: window.id) == nil)
            outline.draggingExited(info)
        }

        /// The drop onto the folder row moves the file into the folder and clears the status bar.
        @Test func droppingOntoTheFolderRowMovesTheFile() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, tab, nsWindow, invoices, dragged) = try await Self.prepare(fixture)
            let outline = try fixture.detailsOutline(of: tab)
            let info = TestDraggingInfo(urls: [dragged], location: try fixture.windowPoint(of: invoices, in: tab, window: nsWindow), window: nsWindow)
            defer { info.release() }
            _ = outline.draggingEntered(info)
            _ = outline.dataSource?.outlineView?(outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
            let accepted = outline.dataSource?.outlineView?(outline, acceptDrop: info, item: nil, childIndex: -1) ?? false
            #expect(accepted, "the folder row accepts the drop")
            try await fixture.waitForNames(["dragged.txt"], in: invoices)
            try await fixture.waitForOperations()
            #expect(fixture.namesOnDisk(in: dragged.deletingLastPathComponent()).isEmpty, "the file was moved, not copied")
            #expect(fixture.environment.chromeDependencies.dropStatus.text(forWindow: window.id) == nil, "the drop clears the status bar text")
        }
    }
}
