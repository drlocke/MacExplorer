import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// NAV-G026: items of a list-only folder (readable, not searchable) get no content preview;
/// nothing is read and the pane says why.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct LimitedAccessPreviewTests {
    @Test func itemsOfAListOnlyFolderAreNeverRendered() async throws {
        let folder = try TemporaryDirectory()
        let provider = FakeProvider()
        let registry = PreviewProviderRegistry(providers: [provider])
        var file = try await PreviewPaneViewControllerTests.file(folder)
        file.isLimitedAccess = true
        #expect(await registry.render(file, context: PreviewContext()).name == "limitedAccess")
        var subfolder = PreviewItem(url: folder.url, kind: .folder)
        subfolder.isLimitedAccess = true
        #expect(await registry.render(subfolder, context: PreviewContext(settings: PreviewSettings(folderContents: true))).name == "limitedAccess")
        var link = PreviewItem(url: folder.url("link"), kind: .symlink)
        link.isLimitedAccess = true
        #expect(await registry.render(link, context: PreviewContext()).name == "limitedAccess")
        // The focused item of a multiple selection too.
        #expect(await registry.render(.multiple(count: 2, focused: file), context: PreviewContext(settings: PreviewSettings(multipleSelection: .focusedItem))).name
            == "limitedAccess")
        #expect(provider.calls.count == 0)
        // The same file outside such a folder is rendered.
        file.isLimitedAccess = false
        #expect(await registry.render(file, context: PreviewContext()).content != nil)
    }

    @Test func thePaneSaysWhyInBothLanguages() async throws {
        let folder = try TemporaryDirectory()
        let (pane, _, _) = PreviewPaneViewControllerTests.pane([FakeProvider()])
        var item = try await PreviewPaneViewControllerTests.file(folder)
        item.isLimitedAccess = true
        await LocalizationOverride.$language.withValue("en") {
            pane.show(.single(item))
            await pane.waitForRender()
        }
        #expect(pane.contentController == nil)
        let state = pane.stateViewForTesting
        #expect(state.messageField.stringValue == "No preview available.")
        #expect(state.detailField.stringValue == "This item is in a folder with limited access: MacExplorer can show its name but can’t read it.")
        #expect(state.accessibilityLabel()?.hasPrefix("No preview available.") == true)
        #expect(state.buttons.isEmpty)
        let german = PreviewState.limitedAccess
        let presentation = try #require(LocalizationOverride.withLanguage("de") { german.presentation() })
        #expect(presentation.message == "Keine Vorschau verfügbar.")
        #expect(presentation.detail == "Dieses Objekt liegt in einem Ordner mit eingeschränktem Zugriff: MacExplorer kann seinen Namen anzeigen, aber es nicht lesen.")
    }

    @Test func theModelsItemCarriesTheFlag() {
        let fileItem = FileItem(url: URL(fileURLWithPath: "/tmp/listonly/secret.txt"), kind: .file)
        #expect(!PreviewItem(item: fileItem).isLimitedAccess)
        #expect(PreviewItem(item: fileItem, isLimitedAccess: true).isLimitedAccess)
    }
}
