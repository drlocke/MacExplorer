import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The preview pane and the Quick Look items of a real window for images, PDF, text,
    /// Markdown, source code, archives and folders (PANE-081 … PANE-099, MAC-G001, MAC-G008).
    /// Quick Look is checked through the items the panel would show; the system panel itself is
    /// never put on screen.
    @Suite(.timeLimit(.minutes(2))) struct PreviewE2ETests {
        /// A folder with one file of every previewed kind.
        static func makeSamples(_ fixture: AppTestFixture) throws -> URL {
            let folder = try fixture.folder("Documents/Samples")
            try fixture.picture("Documents/Samples/photo.png")
            try fixture.pdf("Documents/Samples/paper.pdf")
            try fixture.file("Documents/Samples/notes.txt", contents: "Plain notes\nsecond line\n")
            try fixture.file("Documents/Samples/readme.md", contents: "# Title\n\n- item\n")
            try fixture.file("Documents/Samples/main.swift", contents: "import Foundation\nprint(\"hello\")\n")
            let inner = try fixture.folder("Documents/Samples/Bundle")
            try fixture.file("Documents/Samples/Bundle/inside.txt", contents: "inside the archive")
            try fixture.zip(inner, to: folder.appending(component: "bundle.zip"))
            return folder
        }

        /// The preview pane of a window (after ⇧⌘P).
        static func previewPane(of window: WindowModel, fixture: AppTestFixture) throws -> PreviewPaneViewController? {
            try fixture.assembly(of: window).controller.panes.rightPane.preview
        }

        /// The provider of the pane's content, `folder` for the folder summary.
        static func shownProvider(_ pane: PreviewPaneViewController) -> PreviewProviderID? {
            switch pane.state {
            case .content(let content): content.providerID
            case .folder: .folder
            default: nil
            }
        }

        @Test func thePreviewPaneShowsEveryKindWithItsRenderer() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try Self.makeSamples(fixture)
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            let rightPane = try fixture.assembly(of: window).controller.panes.rightPane
            if !rightPane.mode.showsPreview {
                try await fixture.press("p", keyCode: KeyCode.p, modifiers: [.command, .shift], in: window)
            }
            try await eventuallyOnMain(timeout: .seconds(5), "the preview pane is shown") { rightPane.mode.showsPreview && rightPane.preview != nil }
            let pane = try #require(try Self.previewPane(of: window, fixture: fixture))
            let expected: [(String, PreviewProviderID)] = [
                ("photo.png", .image), ("paper.pdf", .pdf), ("notes.txt", .text), ("readme.md", .markdown), ("main.swift", .text),
                ("bundle.zip", .archive), ("Bundle", .folder),
            ]
            for (name, provider) in expected {
                try await fixture.select([folder.appending(component: name)], in: tab)
                try await eventuallyOnMain(timeout: .seconds(10), "\(name) is previewed by \(provider.rawValue)") {
                    pane.currentItem?.url.lastPathComponent == name && Self.shownProvider(pane) == provider
                }
            }
            // Several items: the pane says how many are selected.
            try await fixture.select([folder.appending(component: "notes.txt"), folder.appending(component: "readme.md")], in: tab)
            try await eventuallyOnMain(timeout: .seconds(5), "a multiple selection") {
                if case .multiple(let count) = pane.state { return count == 2 }
                return false
            }
            // ⇧⌘P hides the pane again.
            try await fixture.press("p", keyCode: KeyCode.p, modifiers: [.command, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "hidden") { !rightPane.mode.showsPreview }
        }

        @Test func quickLookItemsFollowTheSelectionInViewOrder() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try Self.makeSamples(fixture)
            let (_, tab) = try await fixture.openKeyWindow(at: folder)
            let names = ["notes.txt", "paper.pdf", "photo.png", "readme.md"]
            try await fixture.select(names.map { folder.appending(component: $0) }, in: tab)
            let snapshot = try #require(await fixture.app.quickLook.snapshot(for: tab))
            #expect(snapshot.items.compactMap { $0.url?.lastPathComponent } == tab.selection.selectedItems.map(\.name))
            #expect(snapshot.items.allSatisfy { $0.isPreviewable })
            // One item: by default Quick Look shows it alone; with the folder scope (MAC-G002) the
            // arrows walk through every item of the folder, starting at the selected one.
            try await fixture.select([folder.appending(component: "photo.png")], in: tab)
            let single = try #require(await fixture.app.quickLook.snapshot(for: tab))
            #expect(single.items[single.startIndex].url?.lastPathComponent == "photo.png")
            try await fixture.set(AppSettings.Keys.viewQuickLookScope, .folder)
            let folderScope = try #require(await fixture.app.quickLook.snapshot(for: tab))
            #expect(folderScope.items.count == tab.listedNames.count)
            #expect(folderScope.items[folderScope.startIndex].url?.lastPathComponent == "photo.png")
        }

        /// MAC-G008: Quick Look of an entry inside a ZIP extracts it on demand (read-only).
        @Test func quickLookOfAnArchiveEntryExtractsIt() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try Self.makeSamples(fixture)
            let (_, tab) = try await fixture.openKeyWindow(at: folder)
            _ = await tab.navigate(to: .archive(archiveURL: folder.appending(component: "bundle.zip"), innerPath: "Bundle"))
            try await fixture.waitUntilLoaded(tab)
            try await eventuallyOnMain(timeout: .seconds(10), "the archive lists its entry") { tab.listedNames.contains("inside.txt") }
            let entry = try #require(tab.contents.snapshot.items.first { $0.name == "inside.txt" })
            tab.selection.setSelection([entry.id])
            let snapshot = try #require(await fixture.app.quickLook.snapshot(for: tab))
            let url = try #require(snapshot.items.first { $0.itemID == entry.id }?.url)
            #expect(url.isFileURL && url.path != folder.path)
            #expect(try String(contentsOf: url, encoding: .utf8) == "inside the archive")
        }

        /// MAC-G001: a folder has no Quick Look of its own contents; Space on a virtual item
        /// has nothing to preview.
        @Test func foldersAndVirtualItemsInQuickLook() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try Self.makeSamples(fixture)
            let (_, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select([folder.appending(component: "Bundle")], in: tab)
            let snapshot = try #require(await fixture.app.quickLook.snapshot(for: tab))
            #expect(snapshot.items.first?.url?.lastPathComponent == "Bundle", "a folder previews as itself (icon and summary)")
            _ = await tab.navigate(to: .network)
            try await fixture.waitUntilLoaded(tab)
            tab.selection.setSelection([])
            let empty = await fixture.app.quickLook.snapshot(for: tab)
            #expect(empty == nil || empty?.items.allSatisfy { !$0.isPreviewable } == true)
        }
    }
}
