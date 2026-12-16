import ExplorerCore
import ExplorerFileSystem
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Opening programs and cloud-only files: Windows programs (DEV-190), apps inside archives
/// (DEV-080) and legacy `.icloud` stubs (DEV-074).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct ProgramOpeningTests {
    private func alerts(_ fixture: ModelFixture) -> [AlertRequest] {
        fixture.dialogs.calls.compactMap { call in
            if case .showAlert(let request) = call { return request }
            return nil
        }
    }

    // MARK: DEV-190

    @Test func windowsProgramsExplainThatTheyCannotRunAndOfferOpenWith() async throws {
        let fixture = try await ModelFixture.make()
        let tab = try #require(try await fixture.openWindow(at: "Downloads").activeTab)
        for name in ["Setup.exe", "Installer.msi", "run.bat"] {
            let program = fixture.fileSystem.addFile(fixture.home + "/Downloads/" + name)
            #expect(fixture.app.openIntents.intent(for: program, gesture: .primary) == .windowsProgram(program.url))
        }
        let setup = FileItem.file(fixture.home + "/Downloads/Setup.exe")
        // OK: nothing opens.
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "ok") }
        await fixture.app.openIntents.open([setup], in: tab)
        let alert = try #require(alerts(fixture).last)
        #expect(alert.message == OpenIntentResolver.windowsProgramMessage)
        #expect(alert.buttons.map(\.id) == ["ok", "openWith"], "[Open With…] [OK] with OK as the default")
        #expect(fixture.fakes.applications.opened.isEmpty)
        #expect(fixture.fakes.applications.openedWithApplication.isEmpty)
        LocalizationOverride.withLanguage("en") {
            #expect(OpenIntentResolver.windowsProgramMessage == "Windows apps can’t run on macOS.")
            #expect(OpenIntentResolver.windowsProgramAlert.buttons.last?.title == "Open With…")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(OpenIntentResolver.windowsProgramMessage == "Windows-Apps können unter macOS nicht ausgeführt werden.")
            #expect(OpenIntentResolver.windowsProgramAlert.buttons.last?.title == "Öffnen mit\u{00A0}…")
        }

        // Open With… lets the user pick an app.
        let wine = URL(filePath: "/Applications/Wine.app", directoryHint: .isDirectory)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "openWith") }
        fixture.dialogs.chooseApplicationResult = ChooseApplicationResult(applicationURL: wine, always: false)
        await fixture.app.openIntents.open([setup], in: tab)
        #expect(fixture.fakes.applications.openedWithApplication.last?.urls == [setup.url])
        #expect(fixture.fakes.applications.openedWithApplication.last?.application == wine)
        // Middle-clicking a file does nothing.
        #expect(fixture.app.openIntents.intent(for: setup, gesture: .middleClick) == .ignore)
    }

    // MARK: DEV-080

    @Test func appsInsideArchivesAskToExtractAllFirst() async throws {
        let fixture = try await ModelFixture.make()
        let tab = try #require(try await fixture.openWindow(at: "Downloads").activeTab)
        let archive = URL(filePath: fixture.home + "/Downloads/Tools.zip")
        var app = FileItem(url: archive, name: "Tool.app", kind: .archiveFolder)
        app.archivePath = "Tools/Tool.app"
        var readme = FileItem(url: archive, name: "Readme.txt", kind: .archiveEntry)
        readme.archivePath = "Tools/Readme.txt"
        var script = FileItem(url: archive, name: "install.command", kind: .archiveEntry)
        script.archivePath = "Tools/install.command"
        #expect(fixture.app.openIntents.intent(for: app, gesture: .primary) == .openArchiveEntry(archive: archive, entry: "Tools/Tool.app"),
                "an app bundle is opened, not browsed")

        // A plain document opens without asking.
        await fixture.app.openIntents.open([readme], in: tab)
        #expect(alerts(fixture).isEmpty)
        #expect(fixture.fakes.quickLook.recordedCalls.last == "extract:Tools/Readme.txt")

        // Cancel: nothing is extracted.
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        await fixture.app.openIntents.open([app], in: tab)
        let prompt = try #require(alerts(fixture).last)
        #expect(prompt.message == ArchiveMessages.extractAllPrompt)
        #expect(prompt.buttons.map(\.id) == ["extractAll", "runAnyway", "cancel"])
        #expect(prompt.buttons.map(\.title) == [ArchiveMessages.extractAllButton, ArchiveMessages.runAnywayButton, ArchiveMessages.cancelButton])
        #expect(fixture.fakes.quickLook.recordedCalls.last == "extract:Tools/Readme.txt")

        // Run Anyway extracts the app alone and launches it.
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "runAnyway") }
        await fixture.app.openIntents.open([script], in: tab)
        #expect(fixture.fakes.quickLook.recordedCalls.last == "extract:Tools/install.command")
        #expect(fixture.fakes.applications.opened.last?.lastPathComponent == "install.command")

        // Extract All runs Extract All… for the archive.
        var extracted: [URL] = []
        fixture.app.commands.register(BlockCommandHandler([.archiveExtractAll]) { _, context in
            extracted += context.items.map(\.url)
            return .performed
        })
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "extractAll") }
        let before = fixture.fakes.quickLook.recordedCalls.count
        await fixture.app.openIntents.open([app], in: tab)
        #expect(extracted == [archive])
        #expect(fixture.fakes.quickLook.recordedCalls.count == before, "nothing is opened from the archive")
        LocalizationOverride.withLanguage("de") {
            #expect(ArchiveMessages.extractAllPrompt == "Diese App benötigt eventuell weitere Dateien aus dem Archiv. Zuerst alle Dateien extrahieren?")
        }
    }

    // MARK: DEV-074

    @Test func openingALegacyCloudStubDownloadsItsFileAndOpensIt() async throws {
        let fixture = try await ModelFixture.make()
        let tab = try #require(try await fixture.openWindow(at: "Documents").activeTab)
        let path = fixture.home + "/Documents/Report.pdf"
        // The listing presents the stub `.Report.pdf.icloud` as the cloud-only "Report.pdf"; the
        // file itself does not exist until it is downloaded.
        let stub = FileItem(url: URL(filePath: path), name: "Report.pdf", kind: .file, contentType: .pdf, size: 52_000, flags: [.dataless],
                            cloudStatus: .cloudOnly)
        let fileSystem = fixture.fileSystem
        fixture.fakes.cloud.onDownloadRequest = { url in fileSystem.addFile(url.path(percentEncoded: false)) }
        let local = fixture.fileSystem.addFile(fixture.home + "/Documents/notes.txt")
        await fixture.app.openIntents.open([stub, local], in: tab)
        #expect(fixture.fakes.cloud.requestedDownloads == [stub.url], "only the cloud-only file downloads")
        #expect(Set(fixture.fakes.applications.opened.map(\.lastPathComponent)) == ["Report.pdf", "notes.txt"])
    }
}
