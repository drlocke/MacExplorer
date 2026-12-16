import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The compress and extract entry points (DEV-083 … DEV-088, D-57).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ArchiveCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt", "Photos.zip", "Backup.tar.gz"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    @Test func compressToZipSevenZipAndTarCreateTheArchiveNextToTheItems() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.archiveCompressToZip).isEnabled)
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.archiveCompressToMenu, in: fixture.context()) == "Compress 2 Items To")
        }
        let formats: [(CommandID, ArchiveCreationFormat)] = [(.archiveCompressToZip, .zip), (.archiveCompressTo7z, .sevenZip),
                                                             (.archiveCompressToTar, .tarPaxRestricted)]
        for (command, format) in formats {
            #expect(await fixture.perform(command) == .performed)
            guard case .compress(let items, _, let destination, let baseName, let options)? = fixture.lastIntent else {
                Issue.record("expected a compress job for \(command)")
                continue
            }
            #expect(items.count == 2)
            #expect(destination == nil)
            #expect(baseName == nil)
            #expect(options.format == format)
        }
        #expect(fixture.app.operations.jobs.last?.origin.renamesResult == true, "the archive enters rename mode")
    }

    @Test func additionalOptionsUseTheCreateArchiveSheetAndRememberTheOptions() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        let options = AppSettings.CreateArchiveOptions(format: .sevenZip)
        fixture.dialogs.createArchiveResult = CreateArchiveResult(baseName: "Bundle", options: options, password: nil, includesMacMetadata: false)
        #expect(await fixture.perform(.archiveCompressWithOptions) == .performed)
        guard case .createArchive(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the sheet")
            return
        }
        #expect(request.suggestedBaseName == "a")
        #expect(request.destinationFolder.commandPath == fixture.folderURL("Documents").commandPath)
        guard case .compress(_, _, let destination, let baseName, let chosen)? = fixture.lastIntent else {
            Issue.record("expected a compress job")
            return
        }
        #expect(baseName == "Bundle")
        #expect(chosen.format == .sevenZip)
        #expect(destination?.commandPath == fixture.folderURL("Documents").commandPath)
        try await fixture.waitForSetting(AppSettings.Keys.uiCreateArchiveLastOptions, options)
        fixture.dialogs.createArchiveResult = nil
        #expect(await fixture.perform(.archiveCompressWithOptions) == .cancelled)
    }

    @Test func extractCommandsNeedOneArchive() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(!fixture.state(.archiveExtractAll).isEnabled)
        try await fixture.select(["Documents/Photos.zip", "Documents/Backup.tar.gz"], in: tab)
        #expect(!fixture.state(.archiveExtractHere).isEnabled)
        try await fixture.select(["Documents/Backup.tar.gz"], in: tab)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.archiveExtractToFolderNamed, in: fixture.context()) == "Extract to “Backup”")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(fixture.title(.archiveExtractToFolderNamed, in: fixture.context()) == "Nach „Backup“ extrahieren")
        }
    }

    @Test func extractHereAndToFolderNamed() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Photos.zip"], in: tab)
        await fixture.perform(.archiveExtractHere)
        guard case .extract(let archive, .here(let folder), nil, "", false)? = fixture.lastIntent else {
            Issue.record("expected Extract Here, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(archive == fixture.url("Documents/Photos.zip"))
        #expect(folder.commandPath == fixture.folderURL("Documents").commandPath)
        await fixture.perform(.archiveExtractToFolderNamed)
        guard case .extract(_, .newFolderNamedAfterArchive(let parent), _, _, _)? = fixture.lastIntent else {
            Issue.record("expected Extract to “Photos”")
            return
        }
        #expect(parent.commandPath == fixture.folderURL("Documents").commandPath)
    }

    @Test func extractAllProposesAFolderNamedAfterTheArchive() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Photos.zip"], in: tab)
        let destination = fixture.folderURL("Desktop/Photos")
        fixture.dialogs.extractArchiveResult = ExtractArchiveResult(destination: destination, showsFilesWhenComplete: true)
        #expect(await fixture.perform(.archiveExtractAll) == .performed)
        guard case .extractArchive(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the sheet")
            return
        }
        #expect(request.suggestedDestination.lastPathComponent == "Photos")
        guard case .extract(_, .folder(let folder), _, _, true)? = fixture.lastIntent else {
            Issue.record("expected Extract All")
            return
        }
        #expect(folder == destination)
        try await fixture.waitForSetting(AppSettings.Keys.uiExtractArchiveShowWhenComplete, true)
    }

    @Test func extractToListsDestinationsAndChooseFolder() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Photos.zip"], in: tab)
        let entries = await fixture.handlers.menus.entries(for: .extractDestinations, parent: .archiveExtractToMenu, in: fixture.context())
        #expect(entries.prefix(3).compactMap(\.iconURL).map(\.lastPathComponent) == ["Desktop", "Documents", "Downloads"])
        #expect(entries.last?.payload == .string(ArchiveCommands.chooseFolderPayload))
        await fixture.perform(.archiveExtractToMenu, payload: .url(fixture.folderURL("Desktop")))
        guard case .extract(_, .newFolderNamedAfterArchive(let parent), _, _, _)? = fixture.lastIntent else {
            Issue.record("expected an extraction to the Desktop")
            return
        }
        #expect(parent.lastPathComponent == "Desktop")
        #expect(fixture.app.stores.recentDestinations.storedDestinations.first?.operation == .extractTo)
        fixture.dialogs.chosenFolder = fixture.folderURL("Music")
        await fixture.perform(.archiveExtractToMenu, payload: .string(ArchiveCommands.chooseFolderPayload))
        guard case .chooseFolder(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the picker")
            return
        }
        #expect(request.purpose == .extractTo)
    }
}

/// Editing inside ZIP archives and their name encoding (DEV-082, DEV-089, D-56).
extension ArchiveCommandsTests {
    /// Entries of `Documents/Photos.zip` as a browsed archive lists them.
    private func entries(_ fixture: CommandFixture, _ paths: [String], archive: String = "Documents/Photos.zip") -> [FileItem] {
        let zip = fixture.url(archive)
        return paths.map { path in
            FileItem(id: ItemID(rawValue: zip.path + "#" + path), url: zip, name: (path as NSString).lastPathComponent, kind: .file, archivePath: path)
        }
    }

    private func archiveContext(_ fixture: CommandFixture, _ window: WindowModel, _ items: [FileItem], surface: CommandSurface = .contextMenu,
                                payload: CommandPayload? = nil) -> CommandContext {
        CommandContext(app: fixture.app, window: window, surface: surface, targetKind: surface == .contextMenu ? .file : nil,
                       clickedItem: items.first, items: items, payload: payload)
    }

    @Test func deleteFromArchiveConfirmsAndRewritesTheZip() async throws {
        let (fixture, window, _) = try await setup()
        let items = entries(fixture, ["2025/beach.jpg", "2025/dunes.jpg"])
        let context = archiveContext(fixture, window, items)
        #expect(fixture.app.dispatcher.state(of: .archiveDeleteFromArchive, in: context).isEnabled)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.app.dispatcher.perform(.archiveDeleteFromArchive, in: context) == .cancelled)
        #expect(fixture.submittedJobs.isEmpty)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "delete") }
        #expect(await fixture.app.dispatcher.perform(.archiveDeleteFromArchive, in: context) == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        #expect(request.message == ZipUpdateJob.deleteConfirmation(count: 2))
        #expect(request.buttons.first?.role == .destructive)
        let job = try #require(fixture.submittedJobs.last as? ZipUpdateJob)
        #expect(job.archive.commandPath == fixture.url("Documents/Photos.zip").commandPath)
        #expect(job.change == .delete(entries: ["2025/beach.jpg", "2025/dunes.jpg"]))
    }

    @Test func deleteFromArchiveNamesASingleEntry() async throws {
        let (fixture, window, _) = try await setup()
        let context = archiveContext(fixture, window, entries(fixture, ["notes.txt"]))
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        await fixture.app.dispatcher.perform(.archiveDeleteFromArchive, in: context)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        #expect(request.message == ZipUpdateJob.deleteConfirmation(entryName: "notes.txt"))
    }

    @Test func deleteFromArchiveIsHiddenOutsideZipArchives() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        let clicked = try #require(tab.contents.item(withID: fixture.id("Documents/a.txt")))
        let plain = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .file, clickedItem: clicked)
        #expect(fixture.app.dispatcher.state(of: .archiveDeleteFromArchive, in: plain).isHidden)
        let tarEntries = entries(fixture, ["x.txt"], archive: "Documents/Backup.tar.gz")
        #expect(fixture.app.dispatcher.state(of: .archiveDeleteFromArchive, in: archiveContext(fixture, window, tarEntries)).isHidden,
                "only ZIP archives are editable")
    }

    @Test func filenameEncodingListsTheCodePagesAndChangesTheArchive() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/Photos.zip"], in: tab)
        let zip = fixture.url("Documents/Photos.zip")
        #expect(fixture.state(.archiveFilenameEncoding).isEnabled)
        let list = await fixture.handlers.menus.entries(for: .filenameEncodings, parent: .archiveFilenameEncoding, in: fixture.context(window))
        #expect(list.map(\.payload) == ZipFormat.NameEncoding.allCases.map { .string($0.rawValue) })
        #expect(list.filter { $0.check == .on }.map(\.payload) == [.string(ZipFormat.NameEncoding.cp437.rawValue)], "the current encoding is checked")
        let other = try #require(ZipFormat.NameEncoding.allCases.first { $0 != .cp437 })
        await fixture.perform(.archiveFilenameEncoding, payload: .string(other.rawValue))
        #expect(fixture.archiveEncodings.nameEncoding(for: zip) == other)
        #expect(fixture.state(.archiveFilenameEncoding, payload: .string(other.rawValue)).isChecked)
        #expect(!fixture.state(.archiveFilenameEncoding, payload: .string("no-such-encoding")).isEnabled)
        try await fixture.select(["Documents/Backup.tar.gz"], in: tab)
        #expect(!fixture.state(.archiveFilenameEncoding).isEnabled, "only ZIP names carry a code page")
    }
}
