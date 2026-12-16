import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Select All, Select None, Invert Selection, Toggle Selection of Focused Item (OPS-112 … OPS-116).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct SelectionCommandsTests {
    @Test func selectionCommandsActOnTheTabsSelection() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        #expect(fixture.state(.selectAll).isEnabled)
        #expect(!fixture.state(.selectNone).isEnabled)
        #expect(!fixture.state(.selectToggleFocused).isEnabled)
        await fixture.perform(.selectAll)
        #expect(tab.selection.count == 3)
        #expect(!fixture.state(.selectAll).isEnabled, "everything is selected")
        await fixture.perform(.selectNone)
        #expect(tab.selection.isEmpty)
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.selectInvert)
        #expect(tab.selection.selectedIDs == [fixture.id("Documents/b.txt"), fixture.id("Documents/c.txt")])
        #expect(fixture.state(.selectToggleFocused).isEnabled)
        let focused = try #require(tab.selection.focusedID)
        let wasSelected = tab.selection.isSelected(focused)
        await fixture.perform(.selectToggleFocused, surface: .keyboard)
        #expect(tab.selection.isSelected(focused) != wasSelected)
    }

    @Test func selectionCommandsNeedATab() async throws {
        let fixture = try await CommandFixture.make()
        #expect(!fixture.state(.selectAll).isEnabled)
        #expect(await fixture.perform(.selectAll) == .unavailable)
    }
}

/// The dynamic lists (Appendix A §4 ⟨dynamic⟩).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct DynamicCommandMenusTests {
    @Test func openWithListsTheAppsThenAppStoreAndChooseAnotherApp() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/a.txt"], in: window.activeTab)
        let entries = await fixture.handlers.menus.entries(for: .openWithApps, parent: .fileOpenWith, in: fixture.context())
        #expect(entries.first?.isDefault == true)
        #expect(entries.first?.command == .fileOpenWith)
        #expect(entries.first?.payload == .url(URL(filePath: "/Applications/TextEdit.app", directoryHint: .isDirectory)))
        #expect(entries.suffix(2).map(\.command) == [.fileFindAppInAppStore, .fileChooseAnotherApp])
        let always = await fixture.handlers.menus.entries(for: .openWithApps, parent: .fileAlwaysOpenWith, in: fixture.context())
        #expect(always.first?.command == .fileAlwaysOpenWith)
    }

    @Test func openWithIsEmptyForFolders() async throws {
        let fixture = try await CommandFixture.make()
        fixture.folder("Documents/Folder")
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/Folder"], in: window.activeTab)
        #expect(await fixture.handlers.menus.entries(for: .openWithApps, parent: .fileOpenWith, in: fixture.context()).isEmpty)
    }

    @Test func templatesListTheTemplatesWithoutAFixedItem() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        let entries = await fixture.handlers.menus.entries(for: .templates, parent: .fileNewMenu, in: fixture.context())
        #expect(entries.map(\.payload) == [.string("builtIn.markdownDocument"), .string("user.Invoice.docx")])
        #expect(entries.allSatisfy { $0.command == .fileNewFromTemplate })
        #expect(entries.allSatisfy { $0.isEnabled })
    }

    /// OPS-096: File ▸ New ▸ sorts the template entries (Markdown, Office, user templates) into one
    /// alphabetical list with the fixed items of their group (Bitmap Image, Compressed (zipped)
    /// Folder, Rich Text Document, Text Document), the Windows ShellNew order, in the UI language;
    /// Folder, Alias…, Symbolic Link… and Hard Link… stay above the separator.
    @Test(arguments: ["en", "de"])
    func newMenuMergesTheTemplatesAlphabeticallyWithTheFixedItems(_ language: String) async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        var children: [MenuLayout.Element] = []
        for case .item(let item) in MenuLayout.menu(.file).elements where item.command == .fileNewMenu { children = item.children }
        let siblings = try #require(MenuLayout.mergedSiblings(of: .templates, in: children))
        #expect(siblings.map(\.command) == [.fileNewBitmapImage, .fileNewCompressedFolder, .fileNewRichTextDocument, .fileNewTextDocument])
        let head = Array(MenuLayout.commandIDs(in: children).prefix(4))
        #expect(head == [.fileNewFolder, .fileNewAlias, .fileNewSymbolicLink, .fileNewHardLink])
        let folder = fixture.templates.folder
        let titles = await LocalizationOverride.$language.withValue(language) { () async -> [String] in
            // Template titles are resolved when the list is read, in the UI language.
            fixture.environment.templates = FakeTemplates(list: [NewItemTemplate.BuiltIn.bitmapImage, .compressedFolder, .richTextDocument, .textDocument, .markdownDocument, .wordDocument]
                .map(NewItemTemplate.builtIn) + [.user(folder.appending(component: "Invoice.docx"), isFolder: false),
                                                 .user(folder.appending(component: "Agenda.txt"), isFolder: false)], folder: folder)
            let entries = await fixture.handlers.menus.entries(for: .templates, parent: .fileNewMenu, in: fixture.context(window))
            return MenuLayout.merged(fixed: siblings, dynamic: entries.filter { $0.kind == .item }, title: \.title).map { entry in
                switch entry {
                case .fixed(let item): CommandCatalog.title(of: item.command)
                case .dynamic(let entry): entry.title
                }
            }
        }
        let expected = language == "en"
            ? ["Agenda", "Bitmap Image", "Compressed (zipped) Folder", "Invoice", "Markdown Document", "Microsoft Word Document", "Rich Text Document",
               "Text Document"]
            : ["Agenda", "Bitmapbild", "Invoice", "Markdown-Dokument", "Microsoft Word-Dokument", "RTF-Dokument", "Textdokument", "ZIP-komprimierter Ordner"]
        #expect(titles == expected)
    }

    @Test func cloudTagsAndUnknownSources() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        #expect(await fixture.handlers.menus.entries(for: .cloudProviders, parent: .goCloudStorage, in: fixture.context()).isEmpty)
        #expect(await fixture.handlers.menus.entries(for: .shareServices, parent: .shareShareMenu, in: fixture.context()).isEmpty)
        #expect(!DynamicCommandMenus.supportedSources.contains(.shareServices))
        let tags = await fixture.handlers.menus.entries(for: .tags, parent: .goTags, in: fixture.context())
        #expect(tags.allSatisfy { $0.command == .goTags })
    }

    @Test func separatorsAndHeaders() {
        #expect(CommandMenuEntry.separator.kind == .separator)
        #expect(CommandMenuEntry.separator.command == nil)
        let header = CommandMenuEntry.header("Recent")
        #expect(header.kind == .header)
        #expect(header.title == "Recent")
        #expect(!header.isEnabled)
    }
}
