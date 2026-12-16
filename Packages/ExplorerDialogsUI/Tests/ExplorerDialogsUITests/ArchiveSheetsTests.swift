import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// A tool locator for a Mac with or without `zstd`.
nonisolated func tools(zstd: Bool) -> ArchiveToolLocator {
    ArchiveToolLocator(zstandardCandidates: ["/opt/fake/zstd"], isExecutable: { _ in zstd })
}

/// Create Archive (DEV-088).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct CreateArchiveSheetTests {
    private func request(options: AppSettings.CreateArchiveOptions = .default) -> CreateArchiveRequest {
        CreateArchiveRequest(items: [URL(filePath: "/Users/alex/Documents/Budget.xlsx")], destinationFolder: URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory),
                             suggestedBaseName: "Budget", lastOptions: options)
    }

    @Test func theFormatsAndMethodsAreInWindowsOrder() {
        let formats = inLanguageSync("en") { CreateArchiveModel.formats.map(\.localizedTitle) }
        #expect(formats == ["7zip", "tar (GNU)", "tar (POSIX pax interchange)", "tar (Restricted POSIX pax interchange)", "tar (POSIX ustar)", "ZIP"])
        let model = CreateArchiveModel(request: request(), includesMacMetadata: false, tools: tools(zstd: true))
        #expect(model.options.format == .zip && model.options.method == .deflate && model.options.level == 6)
        #expect(model.methodChoices.filter(model.isEnabled) == [.store, .deflate])
        #expect(model.methodChoices.count == AppSettings.CreateArchiveOptions.Method.allCases.count)
        model.select(format: .sevenZip)
        #expect(model.options.method == .lzma2)
        #expect(model.methodChoices.filter(model.isEnabled) == [.store, .deflate, .bzip2, .lzma1, .lzma2, .ppmd])
        model.select(format: .tarGNU)
        #expect(model.methodChoices.filter(model.isEnabled) == [.none, .bzip2, .gzip, .xz, .zstandard])
        #expect(model.options.method == .none)
        #expect(!model.hasLevel)
    }

    @Test func zstandardNeedsTheTool() {
        let model = CreateArchiveModel(request: request(), includesMacMetadata: false, tools: tools(zstd: false))
        model.select(format: .tarPax)
        #expect(!model.isEnabled(.zstandard))
        #expect(inLanguageSync("en") { model.toolTip(for: .zstandard) } == "Zstandard needs the “zstd” tool.")
        model.select(method: .zstandard)
        #expect(model.options.method == .none)
        let remembered = CreateArchiveModel(request: request(options: AppSettings.CreateArchiveOptions(format: .tarPax, method: .zstandard)),
                                            includesMacMetadata: false, tools: tools(zstd: false))
        #expect(remembered.options.method == .none)
    }

    @Test func theLastOptionsComeBackWithoutThePassword() {
        let last = AppSettings.CreateArchiveOptions(format: .sevenZip, method: .bzip2, level: 3)
        let model = CreateArchiveModel(request: request(options: last), includesMacMetadata: false, tools: tools(zstd: true))
        #expect(model.options.format == .sevenZip && model.options.method == .bzip2 && model.options.level == 3)
        #expect(model.result.password == nil)
        #expect(model.fileName == "Budget.7z")
    }

    @Test func thePasswordIsOfferedOnlyForZIPAndMustMatch() {
        let model = CreateArchiveModel(request: request(), includesMacMetadata: false, tools: tools(zstd: true))
        #expect(model.supportsPassword)
        model.password = "secret"
        model.passwordConfirmation = "secrit"
        #expect(inLanguageSync("en") { model.problem } == "The passwords don’t match.")
        model.passwordConfirmation = "secret"
        #expect(model.canCreate)
        #expect(model.result.password == ArchivePassword("secret"))
        model.select(format: .sevenZip)
        #expect(!model.supportsPassword)
        #expect(model.result.password == nil)
    }

    @Test func theNameIsValidated() {
        let model = CreateArchiveModel(request: request(), includesMacMetadata: false, tools: tools(zstd: true))
        model.baseName = "  "
        #expect(!model.canCreate)
        model.baseName = "Report: 2026"
        #expect(!model.canCreate)
        model.baseName = " Report 2026 "
        #expect(model.canCreate)
        #expect(model.result.baseName == "Report 2026")
        model.select(format: .tarUstar)
        model.select(method: .gzip)
        #expect(model.fileName == "Report 2026.tar.gz")
    }

    @Test func theSheetDisablesInvalidMethodsAndHidesThePasswordForTar() async throws {
        let fixture = try await DialogFixture.make()
        let dialogs = ArchiveDialogs(app: fixture.app, environment: fixture.environment, host: fixture.host, chooser: RecordingFolderChooser())
        dialogs.tools = tools(zstd: false)
        let task = Task { await dialogs.createArchive(request(), placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialogs.currentCreateSheet)
        #expect(sheet.methodPopUp.itemArray.filter(\.isEnabled).compactMap { $0.representedObject as? String } == ["store", "deflate"])
        SheetBuilder.select("tarGNU", in: sheet.formatPopUp)
        sheet.formatPopUp.sendAction(sheet.formatPopUp.action, to: sheet.formatPopUp.target)
        let zstd = try #require(sheet.methodPopUp.itemArray.first { ($0.representedObject as? String) == "zstandard" })
        #expect(!zstd.isEnabled)
        #expect(zstd.toolTip != nil)
        sheet.moreOptions.isExpanded = true
        #expect(!sheet.form.isShown("password"))
        #expect(sheet.form.isShown("metadata"))
        #expect(sheet.hardLinksBox.isEnabled)
        sheet.createButton.performClick(nil)
        let result = await task.value
        #expect(result?.options.format == .tarGNU)
        #expect(result?.password == nil)
    }

    @Test func chooseChangesTheDestinationAndCancelReturnsNil() async throws {
        let fixture = try await DialogFixture.make()
        let chooser = RecordingFolderChooser()
        let folder = try fixture.temp.createFolder("Users/alex/Archives")
        chooser.answers = [folder]
        let dialogs = ArchiveDialogs(app: fixture.app, environment: fixture.environment, host: fixture.host, chooser: chooser)
        let task = Task { await dialogs.createArchive(request(), placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialogs.currentCreateSheet)
        sheet.chooseButton.performClick(nil)
        try await eventuallyOnMain { sheet.model.destinationFolder.dialogPath == folder.dialogPath }
        #expect(!(sheet.nameField.accessibilityLabel() ?? "").isEmpty)
        #expect(!(sheet.formatPopUp.accessibilityLabel() ?? "").isEmpty)
        sheet.cancelButton.performClick(nil)
        #expect(await task.value == nil)
    }
}

/// Extract All (DEV-083).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ExtractSheetTests {
    private let archive = URL(filePath: "/Users/alex/Downloads/Budget.tar.gz")

    @Test func theSheetProposesTheFolderAndRemembersTheCheckBox() async throws {
        let fixture = try await DialogFixture.make()
        let request = ExtractArchiveRequest(archive: archive, suggestedDestination: URL(filePath: "/Users/alex/Downloads/Budget", directoryHint: .isDirectory),
                                            showsFilesWhenComplete: true)
        let dialogs = ArchiveDialogs(app: fixture.app, environment: fixture.environment, host: fixture.host, chooser: RecordingFolderChooser())
        let task = Task { await dialogs.extractArchive(request, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialogs.currentExtractSheet)
        #expect(sheet.destinationField.stringValue == "/Users/alex/Downloads/Budget")
        #expect(sheet.showFilesBox.state == .on)
        sheet.showFilesBox.performClick(nil)
        sheet.extractButton.performClick(nil)
        let result = try #require(await task.value)
        #expect(result.destination.dialogPath == "/Users/alex/Downloads/Budget")
        #expect(!result.showsFilesWhenComplete)
    }

    @Test func typedDestinationsResolveTildeAndRelativePaths() {
        let request = ExtractArchiveRequest(archive: archive, suggestedDestination: archive.deletingPathExtension(), showsFilesWhenComplete: false)
        let model = ExtractArchiveModel(request: request, homeDirectory: URL(filePath: "/Users/alex", directoryHint: .isDirectory))
        model.destinationText = "~/Desktop/Out"
        #expect(model.destination?.dialogPath == "/Users/alex/Desktop/Out")
        model.destinationText = "Unpacked"
        #expect(model.destination?.dialogPath == "/Users/alex/Downloads/Unpacked")
        model.destinationText = "  "
        #expect(model.result == nil)
        #expect(inLanguageSync("de") { model.problem } == "Gib den Ordner an, in den extrahiert werden soll.")
        #expect(inLanguageSync("de") { loc("extract.title") } == "Komprimierte Dateien extrahieren")
        #expect(inLanguageSync("en") { loc("extract.destinationLabel") } == "Files will be extracted to this folder:")
    }

    @Test func chooseReplacesTheDestination() async throws {
        let fixture = try await DialogFixture.make()
        let chooser = RecordingFolderChooser()
        chooser.answers = [URL(filePath: "/Volumes/Data/Out", directoryHint: .isDirectory)]
        let dialogs = ArchiveDialogs(app: fixture.app, environment: fixture.environment, host: fixture.host, chooser: chooser)
        let request = ExtractArchiveRequest(archive: archive, suggestedDestination: archive.deletingPathExtension(), showsFilesWhenComplete: false)
        let task = Task { await dialogs.extractArchive(request, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialogs.currentExtractSheet)
        sheet.chooseButton.performClick(nil)
        try await eventuallyOnMain { sheet.destinationField.stringValue == "/Volumes/Data/Out" }
        sheet.extractButton.performClick(nil)
        #expect(await task.value?.destination.dialogPath == "/Volumes/Data/Out")
    }
}

/// Connect to Server / Map Network Drive (DEV-044, DEV-047, DEV-050).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ConnectToServerSheetTests {
    @Test func addressesAreNormalized() {
        #expect(ServerAddress.url(from: "\\\\server\\share\\sub")?.absoluteString == "smb://server/share/sub")
        #expect(ServerAddress.url(from: "smb://nas.local/Projects")?.absoluteString == "smb://nas.local/Projects")
        #expect(ServerAddress.url(from: "nas/Projects")?.absoluteString == "smb://nas/Projects")
        #expect(ServerAddress.url(from: "vnc://mac.local")?.scheme == "vnc")
        #expect(ServerAddress.read("\\\\?\\C:\\x") == .devicePath)
        #expect(ServerAddress.read("") == .invalid)
        #expect(ServerAddress.read("/Users/alex") == .invalid)
    }

    @Test func theSheetHasTheFieldsInOrderWithReconnectChecked() async throws {
        let fixture = try await DialogFixture.make()
        let dialogs = NetworkDialogs(app: fixture.app, environment: fixture.environment, host: fixture.host)
        let request = ConnectToServerRequest(recentServers: [URL(string: "smb://old/share")!], favoriteServers: [URL(string: "smb://fav/share")!])
        let task = Task { await inLanguage("en") { await dialogs.connectToServerOutcome(request, placement: .applicationModal) } }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialogs.currentConnectSheet)
        #expect(sheet.reconnectBox.state == .on)
        #expect(sheet.credentialsBox.state == .off)
        #expect(sheet.addressBox.objectValues.compactMap { $0 as? String } == ["smb://fav/share", "smb://old/share"])
        #expect(sheet.addressBox.stringValue == "smb://old/share")
        #expect(sheet.addressBox.accessibilityLabel() == "Folder")
        sheet.setAddress("\\\\server\\share\\sub")
        sheet.labelField.stringValue = "Z:"
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.labelField))
        sheet.connectButton.performClick(nil)
        guard case .connect(let result) = await task.value else {
            Issue.record("expected a connection")
            return
        }
        #expect(result.url.absoluteString == "smb://server/share/sub")
        #expect(result.reconnectsAtLogin)
        #expect(!result.usesOtherCredentials)
        #expect(result.driveLetter == "Z:")
    }

    @Test func anInvalidAddressDisablesConnect() async throws {
        let fixture = try await DialogFixture.make()
        let dialogs = NetworkDialogs(app: fixture.app, environment: fixture.environment, host: fixture.host)
        let task = Task { await dialogs.connectToServerOutcome(ConnectToServerRequest(), placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialogs.currentConnectSheet)
        #expect(!sheet.connectButton.isEnabled)
        sheet.setAddress("\\\\.\\PhysicalDrive0")
        #expect(!sheet.connectButton.isEnabled)
        #expect(!sheet.problemLabel.isHidden)
        sheet.cancelButton.performClick(nil)
        #expect(await task.value == .cancel)
    }

    @Test func theWebSiteLinkOpensAddANetworkLocation() async throws {
        let fixture = try await DialogFixture.make()
        let dialogs = NetworkDialogs(app: fixture.app, environment: fixture.environment, host: fixture.host)
        let task = Task { await dialogs.connectToServerOutcome(ConnectToServerRequest(), placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialogs.currentConnectSheet)
        #expect(sheet.webSiteLink.accessibilityRole() == .link)
        #expect(!sheet.webSiteLink.refusesFirstResponder)
        sheet.webSiteLink.performClick(nil)
        #expect(await task.value == .addNetworkLocation)
    }

    @Test func plusAddsTheServerToTheFavorites() async throws {
        let fixture = try await DialogFixture.make()
        let dialogs = NetworkDialogs(app: fixture.app, environment: fixture.environment, host: fixture.host)
        let task = Task { await dialogs.connectToServerOutcome(ConnectToServerRequest(), placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialogs.currentConnectSheet)
        sheet.setAddress("smb://nas/Media")
        sheet.favoriteButton.performClick(nil)
        #expect(fixture.app.stores.networkLocations.favoriteServers.map(\.absoluteString) == ["smb://nas/Media"])
        sheet.cancelButton.performClick(nil)
        _ = await task.value
    }
}

/// Add a Network Location (DEV-049).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct AddNetworkLocationSheetTests {
    @Test func aWebDAVLocationTakesTwoSteps() {
        let model = AddNetworkLocationModel()
        #expect(model.step == .address)
        model.address = "https://dav.example.com/files"
        model.next()
        #expect(model.step == .name)
        #expect(model.name == ServerAddress.suggestedName(for: URL(filePath: "/")) || !model.name.isEmpty)
        let result = model.result
        #expect(result?.url.absoluteString == "https://dav.example.com/files")
    }

    @Test func theFTPStepAppearsOnlyForFTPAndAnonymousIsTheDefault() {
        let model = AddNetworkLocationModel()
        model.address = "ftp://ftp.example.com"
        model.next()
        #expect(model.step == .ftpLogOn)
        #expect(model.logsOnAnonymously)
        model.logsOnAnonymously = false
        #expect(model.problem != nil)
        model.userName = "alex"
        model.next()
        #expect(model.step == .name)
        model.setName("Downloads")
        #expect(model.result?.url.absoluteString == "ftp://alex@ftp.example.com/")
        #expect(model.result?.name == "Downloads")
        model.back()
        #expect(model.step == .ftpLogOn)
    }

    @Test func theSheetWalksThroughTheSteps() async throws {
        let fixture = try await DialogFixture.make()
        let dialogs = NetworkDialogs(app: fixture.app, environment: fixture.environment, host: fixture.host)
        let task = Task { await dialogs.addNetworkLocation(placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialogs.currentLocationSheet)
        #expect(!sheet.nextButton.isEnabled)
        #expect(sheet.backButton.isHidden)
        sheet.addressField.stringValue = "\\\\server\\share"
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.addressField))
        sheet.nextButton.performClick(nil)
        #expect(sheet.model.step == .name)
        #expect(!sheet.backButton.isHidden)
        #expect(sheet.nameField.stringValue == ServerAddress.suggestedName(for: try #require(URL(string: "smb://server/share"))))
        sheet.nextButton.performClick(nil)
        let result = try #require(await task.value)
        #expect(result.url.absoluteString == "smb://server/share")
    }
}
