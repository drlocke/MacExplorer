import ExplorerCore
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerModel

/// The item facts behind context-menu entries that depend on settings and Launch Services
/// (CMD-270, CMD-271, CMD-278, CMD-279, DEV-130): the real ``CommandContext`` facts drive Core's
/// context-menu construction.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct ItemFactsTests {
    /// The command IDs of the context menu a target kind gets for `items`.
    private func menu(_ fixture: ModelFixture, _ kind: ContextMenuLayout.TargetKind, _ items: [FileItem]) async -> [CommandID] {
        await fixture.app.itemFacts.prepare(items)
        let context = CommandContext(app: fixture.app, surface: .contextMenu, targetKind: kind, clickedItem: items.first, items: items)
        guard let target = context.contextMenuTarget else { return [] }
        return MenuLayout.commandIDs(in: ContextMenuLayout.resolve(target).elements)
    }

    private func facts(_ fixture: ModelFixture, _ items: [FileItem]) async -> Set<MenuLayout.Fact> {
        await fixture.app.itemFacts.prepare(items)
        return CommandContext(app: fixture.app, surface: .contextMenu, targetKind: .file, items: items).facts
    }

    // MARK: OPS-G012

    /// The top-level folder of an interrupted copy offers Resume Copy and shows the "Partial
    /// copy" badge; a folder Finder marks as busy offers Resume in Finder.
    @Test func partialCopiesOfferResumeAndShowTheirBadge() async throws {
        let fixture = try await ModelFixture.make()
        let directory = try TemporaryDirectory()
        let partial = try directory.createFolder("Partial")
        let operationID = UUID()
        let written = setxattr(partial.path, "de.macexplorer.MacExplorer.partial-copy", operationID.uuidString, 36, 0, XATTR_NOFOLLOW)
        try #require(written == 0)
        let partialItem = FileItem(url: partial, kind: .folder)
        let completeItem = FileItem(url: try directory.createFolder("Complete"), kind: .folder)

        let partialMenu = await menu(fixture, .folder, [partialItem])
        #expect(partialMenu.contains(.fileResumeCopy) && !partialMenu.contains(.fileResumeInFinder))
        #expect(!(await menu(fixture, .folder, [completeItem])).contains(.fileResumeCopy))
        #expect(fixture.app.itemFacts.partialCopyState(of: partialItem) == .macExplorer(operationID))
        #expect(fixture.app.itemFacts.partialCopyState(of: completeItem) == .complete)
        #expect(LocalizationOverride.withLanguage("en") { fixture.app.itemFacts.partialCopyBadge(of: partialItem) } == "Partial copy")
        #expect(LocalizationOverride.withLanguage("de") { fixture.app.itemFacts.partialCopyBadge(of: partialItem) } == "Unvollständige Kopie")
        #expect(fixture.app.itemFacts.partialCopyBadge(of: completeItem) == nil)
        let menuBar = CommandContext(app: fixture.app, surface: .menuBar, items: [partialItem]).facts
        #expect(menuBar.contains(.partialCopy), "File ▸ Resume Copy appears in the menu bar too")

        let finderCopy = try directory.createFolder("Finder copy")
        var info = [UInt8](repeating: 0, count: 32)
        info.replaceSubrange(0..<4, with: Array("bzy ".utf8))
        try #require(setxattr(finderCopy.path, "com.apple.FinderInfo", info, 32, 0, XATTR_NOFOLLOW) == 0)
        let finderItem = FileItem(url: finderCopy, kind: .folder)
        let finderMenu = await menu(fixture, .folder, [finderItem])
        #expect(finderMenu.contains(.fileResumeInFinder) && !finderMenu.contains(.fileResumeCopy))
        #expect(LocalizationOverride.withLanguage("en") { fixture.app.itemFacts.partialCopyBadge(of: finderItem) } == "Partial copy (Finder)")

        // A resumed copy clears the marker; the answer is read again.
        removexattr(partial.path, "de.macexplorer.MacExplorer.partial-copy", XATTR_NOFOLLOW)
        fixture.app.itemFacts.invalidatePartialCopies()
        #expect(!(await menu(fixture, .folder, [partialItem])).contains(.fileResumeCopy))
        let virtual = FileItem(url: URL(filePath: "/net/host"), kind: .virtual)
        #expect(fixture.app.itemFacts.partialCopyState(of: virtual) == .complete, "virtual items are never read")
    }

    // MARK: CMD-270

    @Test func aTextFileOffersEditWithItsConfiguredEditor() async throws {
        let fixture = try await ModelFixture.make()
        let text = fixture.fileSystem.addFile(fixture.home + "/Documents/notes.txt")
        let items = await menu(fixture, .file, [text])
        #expect(items.contains(.fileEdit), "integrations.editors maps public.plain-text to TextEdit by default")
        let order = items.filter { [.fileOpen, .fileOpenWith, .fileEdit, .fileQuickLook].contains($0) }
        #expect(order == [.fileOpen, .fileOpenWith, .fileEdit, .fileQuickLook])

        // A type without a configured editor, folders and an empty editor table offer no Edit.
        let archive = fixture.fileSystem.addFile(fixture.home + "/Documents/data.bin")
        #expect(!(await facts(fixture, [archive])).contains(.editorConfigured))
        let folder = fixture.fileSystem.addFolder(fixture.home + "/Documents/Folder")
        #expect(!(await facts(fixture, [folder])).contains(.editorConfigured))
        try await fixture.set([:], for: AppSettings.Keys.integrationsEditors)
        #expect(!(await menu(fixture, .file, [text])).contains(.fileEdit))
    }

    // MARK: CMD-271

    @Test func severalFilesOfferOpenWithOnlyWhenTheyShareAnApp() async throws {
        let fixture = try await ModelFixture.make()
        let text = fixture.fileSystem.addFile(fixture.home + "/Documents/a.txt")
        let other = fixture.fileSystem.addFile(fixture.home + "/Documents/b.txt")
        let image = fixture.fileSystem.addFile(fixture.home + "/Documents/c.png")
        let preview = ApplicationInfo(url: URL(filePath: "/System/Applications/Preview.app", directoryHint: .isDirectory),
                                      bundleIdentifier: "com.apple.Preview", name: "Preview")
        fixture.fakes.applications.sharedApplications = { urls in
            // Preview opens both text and images; nothing opens a text file and a .bin file.
            urls.contains { $0.pathExtension == "bin" } ? [] : [preview]
        }
        #expect(await menu(fixture, .multipleItems, [text, other]).contains(.fileOpenWith), "one type always shares its default app")
        #expect(await menu(fixture, .multipleItems, [text, image]).contains(.fileOpenWith))
        let data = fixture.fileSystem.addFile(fixture.home + "/Documents/d.bin")
        let mixed = await menu(fixture, .multipleItems, [text, data])
        #expect(!mixed.contains(.fileOpenWith), "no app opens both")
        #expect(!mixed.contains(.fileOpenInNewTab))
    }

    // MARK: CMD-278

    @Test func appsInApplicationsOfferUninstallAndUniversalAppsRosetta() async throws {
        let fixture = try await ModelFixture.make()
        func app(_ path: String) -> FileItem {
            FileItem(url: URL(filePath: path, directoryHint: .isDirectory), kind: .package, contentType: .applicationBundle)
        }
        let installed = app("/Applications/Pages.app")
        let onDesktop = app(fixture.home + "/Desktop/Pages.app")
        fixture.app.itemFacts.isAppleSilicon = true
        fixture.app.itemFacts.isUniversalApplication = { url in url.lastPathComponent == "Pages.app" && url.path().hasPrefix("/Applications") }

        let applications = await menu(fixture, .application, [installed])
        #expect(applications.contains(.toolsUninstallApp))
        #expect(!applications.contains(.fileMoveToTrash))
        #expect(applications.contains(.toolsOpenUsingRosetta))
        let desktop = await menu(fixture, .application, [onDesktop])
        #expect(desktop.contains(.fileMoveToTrash))
        #expect(!desktop.contains(.toolsUninstallApp))
        #expect(!desktop.contains(.toolsOpenUsingRosetta), "not universal")
        let userApps = app(fixture.home + "/Applications/Tool.app")
        #expect(await facts(fixture, [userApps]).contains(.inApplicationsFolder), "~/Applications counts too")

        // An app that is only in the cloud is not downloaded to look at its executable (DEV-067).
        var cloudOnly = app("/Applications/Cloud/Pages.app")
        cloudOnly.flags.insert(.dataless)
        #expect(!(await menu(fixture, .application, [cloudOnly])).contains(.toolsOpenUsingRosetta))

        // Intel Macs never offer Rosetta.
        fixture.app.itemFacts.isAppleSilicon = false
        #expect(!(await menu(fixture, .application, [installed])).contains(.toolsOpenUsingRosetta))
    }

    // MARK: CMD-279, DEV-130

    @Test func imagesAndDocumentsOfferAIActionsWhileTheSettingIsOn() async throws {
        let fixture = try await ModelFixture.make()
        fixture.app.dispatcher.environmentFacts = { [.appleIntelligenceAvailable] }
        let photo = FileItem(url: URL(filePath: fixture.home + "/Pictures/beach.jpg"), kind: .file, contentType: .jpeg)
        let pdf = FileItem(url: URL(filePath: fixture.home + "/Documents/report.pdf"), kind: .file, contentType: .pdf)
        let image = await menu(fixture, .image, [photo])
        #expect(image.contains(.toolsIntelligenceMenu))
        #expect(image.contains(.imageRemoveBackground) && image.contains(.imageBlurBackground) && image.contains(.imageVisualLookUp))
        #expect(image.contains(.fileEdit), "Edit with Preview")
        let document = await menu(fixture, .file, [pdf])
        #expect(document.contains(.toolsSummarize) && document.contains(.toolsAskAboutFile))

        let folder = fixture.fileSystem.addFolder(fixture.home + "/Pictures/Trip")
        #expect(!(await facts(fixture, [folder])).contains(.aiEligibleType))
        let archive = fixture.fileSystem.addFile(fixture.home + "/Pictures/photos.zip")
        #expect(!(await facts(fixture, [archive])).contains(.aiEligibleType))

        // DEV-130: the Vision actions need no Apple Intelligence; images stay eligible without it.
        fixture.app.dispatcher.environmentFacts = { [] }
        #expect(await facts(fixture, [photo]).contains(.aiEligibleType))
        fixture.app.dispatcher.environmentFacts = { [.appleIntelligenceAvailable] }

        // Every image action turned off: nothing applies to the photo.
        try await fixture.set([.removeBackground, .blurBackground, .visualLookUp], for: AppSettings.Keys.integrationsAiDisabledActions)
        #expect(!(await facts(fixture, [photo])).contains(.aiEligibleType))
        #expect(await facts(fixture, [pdf]).contains(.aiEligibleType))
        try await fixture.set([], for: AppSettings.Keys.integrationsAiDisabledActions)
        try await fixture.set(false, for: AppSettings.Keys.integrationsAiEnabled)
        #expect(!(await menu(fixture, .image, [photo])).contains(.toolsIntelligenceMenu), "the master toggle removes the submenu")
        #expect(!(await facts(fixture, [pdf])).contains(.aiEligibleType))
    }
}
