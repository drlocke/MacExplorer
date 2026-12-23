import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerDesignTestSupport
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerStores
import ExplorerSystem
import Foundation
import ExplorerTestSupport
import SwiftUI
import Testing
@testable import ExplorerDialogsUI

/// Renders the round-3 windows and sheets into PNG files for visual review. Runs only when
/// `MX_RENDER_DIR` is set (`TEST_RUNNER_MX_RENDER_DIR=… xcodebuild test`), never in normal runs.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MX_RENDER_DIR"] != nil), .serialized, .timeLimit(.minutes(2)))
struct ReviewRendering {
    static var directory: URL { URL(filePath: ProcessInfo.processInfo.environment["MX_RENDER_DIR"] ?? NSTemporaryDirectory()) }

    /// Writes `view` in both appearances (through its layer tree, so tables, scroll views and
    /// SwiftUI hosts are included, ``ViewSnapshot``).
    /// SwiftUI forms (the Settings tabs) come out blank through the layer tree of a window that
    /// was never on screen; they draw through `cacheDisplay` (`drawsThroughAppKit`).
    static func write(_ view: NSView, name: String, drawsThroughAppKit: Bool = false) throws {
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            view.appearance = NSAppearance(named: appearance)
            view.window?.appearance = NSAppearance(named: appearance)
            let data: Data?
            if drawsThroughAppKit {
                view.wantsLayer = true
                view.effectiveAppearance.performAsCurrentDrawingAppearance { view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
                view.layoutSubtreeIfNeeded()
                view.display()
                let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                if let rep { view.cacheDisplay(in: view.bounds, to: rep) }
                data = rep?.representation(using: .png, properties: [:])
            } else {
                markForDisplay(view)
                view.layoutSubtreeIfNeeded()
                view.displayIfNeeded()
                data = ViewSnapshot.pngData(of: view)
            }
            guard let data else { continue }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appending(component: "\(name)-\(suffix).png"))
        }
    }

    /// Gives every view its own layer (a window that was never on screen draws layer-less
    /// subviews nowhere) and marks it for display.
    static func markForDisplay(_ view: NSView) {
        view.wantsLayer = true
        view.needsDisplay = true
        for subview in view.subviews { markForDisplay(subview) }
    }

    /// Runs `body` with the process-wide language (SwiftUI evaluates bodies outside task-locals).
    static func inLanguage(_ language: String, _ body: () throws -> Void) rethrows {
        let previous = LocalizationOverride.globalLanguage
        LocalizationOverride.globalLanguage = language
        defer { LocalizationOverride.globalLanguage = previous }
        try LocalizationOverride.$language.withValue(language) { try body() }
    }

    @Test(arguments: ["en", "de"]) func settingsTabs(language: String) async throws {
        let fixture = try await SettingsFixture.make()
        try Self.inLanguage(language) {
            let (controller, _) = fixture.makeWindow()
            for item in controller.tabController.tabViewItems {
                guard let view = item.viewController?.view else { continue }
                view.frame = NSRect(origin: .zero, size: item.viewController?.preferredContentSize ?? .zero)
                try Self.write(view, name: "settings-\(item.identifier ?? "")-\(language)", drawsThroughAppKit: true)
            }
        }
    }

    @Test(arguments: ["en", "de"]) func sheets(language: String) async throws {
        let fixture = try await DialogFixture.make()
        try Self.inLanguage(language) {
            let create = CreateArchiveSheet(model: CreateArchiveModel(request: CreateArchiveRequest(
                items: [URL(filePath: "/Users/alex/Documents/Budget.xlsx")], destinationFolder: URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory),
                suggestedBaseName: "Budget", lastOptions: .default), includesMacMetadata: false, tools: tools(zstd: false)),
                chooser: RecordingFolderChooser(), homeDirectory: URL(filePath: "/Users/alex"))
            create.moreOptions.isExpanded = true
            try Self.write(try #require(create.window.contentView), name: "createArchive-\(language)")
            let extract = ExtractArchiveSheet(model: ExtractArchiveModel(request: ExtractArchiveRequest(
                archive: URL(filePath: "/Users/alex/Downloads/Budget.zip"), suggestedDestination: URL(filePath: "/Users/alex/Downloads/Budget"),
                showsFilesWhenComplete: true), homeDirectory: URL(filePath: "/Users/alex")), chooser: RecordingFolderChooser())
            try Self.write(try #require(extract.window.contentView), name: "extract-\(language)")
            let connect = ConnectToServerSheet(model: ConnectToServerModel(request: ConnectToServerRequest(recentServers: [URL(string: "smb://nas/Projects")!])))
            connect.addFavorite = { _ in }
            try Self.write(try #require(connect.window.contentView), name: "connect-\(language)")
            let location = AddNetworkLocationSheet(model: AddNetworkLocationModel())
            try Self.write(try #require(location.window.contentView), name: "networkLocation-\(language)")
            let template = NewFromTemplateSheet(model: NewFromTemplateModel(request: NewFromTemplateRequest(
                destination: URL(filePath: "/Users/alex/Documents"), templates: [.builtIn(.textDocument), .builtIn(.richTextDocument), .builtIn(.markdownDocument),
                                                                                  .builtIn(.bitmapImage), .builtIn(.compressedFolder)])))
            try Self.write(try #require(template.window.contentView), name: "newFromTemplate-\(language)")
            let bar = CustomizeCommandBarSheet(model: CustomizeCommandBarModel(store: fixture.app.stores.commandBar))
            try Self.write(try #require(bar.window.contentView), name: "commandBar-\(language)")
            let diagnostics = ShortcutDiagnosticsWindowController(model: ShortcutDiagnosticsModel(registry: fixture.app.keyBindings),
                                                                  pasteboard: fixture.testPasteboard.pasteboard, presenter: RecordingWindowPresenter())
            let view = try #require(diagnostics.window.contentView)
            view.frame = NSRect(x: 0, y: 0, width: 760, height: 620)
            try Self.write(view, name: "diagnostics-\(language)")
            let actions = RecordingOnboardingActions()
            for step in [OnboardingStep.welcome, .fullDiskAccess, .defaultFileViewer] {
                let onboarding = OnboardingWindowController(model: OnboardingModel(request: OnboardingRequest(steps: [step], fullDiskAccess: .denied), actions: actions),
                                                            presenter: RecordingWindowPresenter())
                try Self.write(try #require(onboarding.window.contentView), name: "onboarding-\(step.rawValue)-\(language)")
            }
        }
    }
    /// Clean Up… with every category computed (DEV-021, PANE-145).
    @Test(arguments: ["en", "de"]) func cleanUp(language: String) async throws {
        let fixture = try await DialogFixture.make()
        try Self.inLanguage(language) {
            let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
            let scope = CleanUpScope(volumeRoot: URL(filePath: "/"), volumeName: "Macintosh HD", homeDirectory: home, holdsHome: true,
                                     trashFolders: [home.appending(path: ".Trash")], appCacheFolders: [], now: Date())
            let sheet = CleanUpSheet(model: CleanUpModel(scope: scope, purgeableBytes: 12_400_000_000), settings: fixture.app.settings)
            let old = Date().addingTimeInterval(-120 * 24 * 60 * 60)
            sheet.receive(CleanUpCategory(id: .volumeTrash, extraBytes: 1_250_000_000, itemCount: 124))
            sheet.receive(CleanUpCategory(id: .appCaches, items: [CleanUpItem(url: home.appending(path: "x"), size: 23_000_000)], extraBytes: 85_000_000))
            sheet.receive(CleanUpCategory(id: .userCaches, items: [CleanUpItem(url: home.appending(path: "Library/Caches/com.example"), size: 2_100_000_000)]))
            sheet.receive(CleanUpCategory(id: .largeFiles, items: [CleanUpItem(url: home.appending(path: "Movies/Holiday 2025.mov"), size: 4_300_000_000),
                                                                   CleanUpItem(url: home.appending(path: "Documents/VM/Windows 11.vhdx"), size: 64_000_000_000)]))
            sheet.receive(CleanUpCategory(id: .oldDownloads, items: [CleanUpItem(url: home.appending(path: "Downloads/Xcode_26.xip"), size: 9_800_000_000, date: old),
                                                                     CleanUpItem(url: home.appending(path: "Downloads/report.pdf"), size: 2_400_000, date: old)]))
            sheet.setChecked(.oldDownloads, true)
            try Self.write(try #require(sheet.window.contentView), name: "cleanUp-\(language)")
        }
    }

    @Test(arguments: ["en", "de"]) func propertiesTabs(language: String) async throws {
        let fixture = try await PropertiesFixture.make()
        let file = fixture.file("Documents/Quarterly report for the management board.pdf", size: 4_800_000, typeDescription: "PDF document",
                                tags: [FinderTag(name: "Red", color: .red)])
        let folder = fixture.folder("Documents/Projects")
        for (name, url) in [("file", file), ("folder", folder)] {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = language
            defer { LocalizationOverride.globalLanguage = previous }
            let controller = try await LocalizationOverride.$language.withValue(language) { try await fixture.open([url]) }
            for id in controller.tabIDs {
                _ = controller.select(id)
                try? await Task.sleep(for: .milliseconds(150))
                controller.window?.contentView?.layoutSubtreeIfNeeded()
                guard let view = controller.window?.contentView else { continue }
                try Self.write(view, name: "properties-\(name)-\(id.rawValue)-\(language)")
            }
            controller.close()
        }
    }

    @Test(arguments: ["en", "de"]) func conflictsAndOperations(language: String) async throws {
        let fixture = try await DialogFixture.make()
        let job = progress(.copy, source: "Documents", destination: "Downloads", items: 12)
        try Self.inLanguage(language) {
            let single = ReplaceOrSkipDialog(conflicts: [conflict("Quarterly report.docx", sourceSize: 14_336)], job: job, environment: fixture.environment)
            try Self.write(try #require(single.window.contentView), name: "replaceOrSkip-\(language)")
            let several = ReplaceOrSkipDialog(conflicts: [conflict("a.txt", remaining: 4), conflict("b.txt", remaining: 4)], job: job, environment: fixture.environment)
            try Self.write(try #require(several.window.contentView), name: "replaceOrSkip-several-\(language)")
            let conflicts = FileConflictsDialog(conflicts: [conflict("Budget 2026.xlsx", sourceSize: 5_000, destinationSize: 1_000),
                                                            conflict("Meeting notes with a long file name that truncates.md"), conflict("Readme.rtf")],
                                                job: job, environment: fixture.environment)
            let view = try #require(conflicts.window.contentView)
            try Self.write(view, name: "fileConflicts-\(language)")
        }
        let previous = LocalizationOverride.globalLanguage
        LocalizationOverride.globalLanguage = language
        defer { LocalizationOverride.globalLanguage = previous }
        try await LocalizationOverride.$language.withValue(language) {
            let controller = FileOperationsWindowController(center: fixture.center, environment: fixture.environment, host: fixture.host,
                                                            windowPresenter: RecordingWindowPresenter())
            let copy = try await fixture.submit(progress(items: 1_204, bytes: 8_000_000_000, done: 512, doneBytes: 3_600_000_000, phase: .running,
                                                         current: "IMG_4711.jpg", speed: 42_000_000))
            _ = try await fixture.submit(progress(.move, source: "Downloads", destination: "Archive", items: 3, bytes: 100, doneBytes: 45, phase: .paused))
            controller.update()
            try await eventuallyOnMain { controller.rowViews[copy] != nil }
            controller.update()
            try Self.write(try #require(controller.panel.contentView), name: "fileOperations-\(language)")
            controller.model.showsMoreDetails = true
            controller.update()
            try Self.write(try #require(controller.panel.contentView), name: "fileOperations-details-\(language)")
        }
    }

    /// The error sheet and the delete confirmation (OPS-052), with and without Increase Contrast.
    @Test(arguments: ["en", "de"]) func errorAndDeleteSheets(language: String) async throws {
        for (suffix, snapshot) in [("", AccessibilityEnvironment.Snapshot.standard),
                                   ("-highContrast", AccessibilityEnvironment.Snapshot(reduceTransparency: true, increaseContrast: true))] {
            let fixture = try await DialogFixture.make(accessibility: snapshot)
            try Self.inLanguage(language) {
                let item = URL(filePath: "/Users/alex/Documents/report.docx")
                let failure = OperationFailure(error: ExplorerError(.accessDenied, url: item, domain: NSPOSIXErrorDomain, code: 13, posixCode: 13),
                                               item: item, canRetryAsAdministrator: true,
                                               context: FailureContext(phase: .destinationWrite, role: .destination))
                let error = OperationErrorDialog(failure: failure, job: progress(items: 5, done: 1), environment: fixture.environment)
                fixture.environment.textScaling.register(error.sheet.window, sizing: .fit)
                try Self.write(try #require(error.sheet.window.contentView), name: "errorSheet\(suffix)-\(language)")
                let content = ConfirmationContent.delete(DeleteConfirmation(kind: .deletePermanently, names: ["report.docx"]))
                let accessory = ItemSummaryView(summary: ItemSummary(url: item), environment: fixture.environment, width: 300)
                fixture.environment.textScaling.register(accessory)
                let alert = AlertDialog(content: content, accessoryView: accessory)
                alert.alert.layout()
                try Self.write(try #require(alert.alert.window.contentView), name: "deleteConfirmation\(suffix)-\(language)")
            }
        }
    }

    @Test(arguments: ["en", "de"]) func chooseDetailsAndBulkRename(language: String) async throws {
        try Self.inLanguage(language) {
            let columns = [ColumnSetting(.name, width: 250), ColumnSetting(.dateModified, width: 130), ColumnSetting(.type, width: 140),
                           ColumnSetting(.size, width: 90)]
            let choose = ChooseDetailsSheet(request: ChooseDetailsRequest(location: .folder(URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory)),
                                                                          columns: columns))
            try Self.write(try #require(choose.window.contentView), name: "chooseDetails-\(language)")
            let items = ["IMG_0001.jpg", "IMG_0002.jpg", "Holiday photo with a long name.jpg", "IMG_0004.jpg"].map {
                FileItem(url: URL(filePath: "/Users/alex/Pictures/\($0)"), kind: .file, typeDescription: "JPEG image")
            }
            let rename = BulkRenameSheet(request: BulkRenameRequest(items: items, lastRules: []), nameRules: .apfs)
            try Self.write(try #require(rename.window.contentView), name: "bulkRename-\(language)")
        }
    }

    /// Free Up Space in a cloud in its four states, and the row of Settings ▸ Files (DEV-210, DEV-212).
    @Test(arguments: ["en", "de"]) func cloudSpace(language: String) async throws {
        let fixture = try await SettingsFixture.make { temp, fakes in
            let home = temp.url("Users/alex").path
            fakes.cloudRoots.set(roots: [.init(path: home + "/Library/CloudStorage/OneDrive-Personal", name: "OneDrive – Personal"),
                                         .init(path: home + "/Library/CloudStorage/GoogleDrive-a", name: "Google Drive")], iCloudDrive: nil)
        }
        try await eventuallyOnMain("cloud roots load") { fixture.model.cloudSpaceClouds.count == 2 }
        fixture.model.setCloudFreePolicy(.afterSevenDays, cloudID: "OneDrive-Personal")
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let files = (0..<120).map { CloudSpaceSurvey.File(path: "/f/\($0).mov", bytes: 104_857_600, lastUsed: now.addingTimeInterval(-Double($0) * 86_400), dateAdded: nil) }
        let survey = CloudSpaceSurvey(freeable: files, kept: [.keptOnDevice: .init(count: 12, bytes: 3_400_000_000), .notUploaded: .init(count: 1, bytes: 52_000_000)])
        var freeing = CloudSpaceSummary(), freed = CloudSpaceSummary(), refused = CloudSpaceSummary()
        (freeing.freed, freeing.checkedCount) = (.init(count: 50, bytes: 5_242_880_000), 50)
        (freed.freed, freed.stayed, freed.checkedCount) = (.init(count: 117, bytes: 12_268_339_200), [.open: 1, .justChanged: 2], 120)
        (refused.refusedCount, refused.checkedCount, refused.isStoppedByCloud) = (3, 3, true)
        let phases: [(String, FreeUpCloudModel.Phase)] = [("counting", .counting(.init(count: 48, bytes: 5_033_164_800))), ("ready", .ready),
                                                          ("freeing", .freeing(freeing)),
                                                          ("finished", .finished(freed)), ("refused", .finished(refused))]
        try Self.inLanguage(language) {
            let cloud = FakeCloudSpace.oneDrive(home: fixture.app.homeDirectory)
            for (name, phase) in phases {
                let model = FreeUpCloudModel(cloud: cloud, service: fixture.base.fakes.cloudSpace, center: fixture.app.cloudSpace, now: now, survey: survey, phase: phase)
                let sheet = FreeUpCloudSheet(model: model, formatter: fixture.base.environment.formatter)
                try Self.write(try #require(sheet.window.contentView), name: "cloudSpace-\(name)-\(language)")
            }
            let row = SettingsRow("files.cloud.freeAfterUpload", .custom(.cloudSpace))
            let view = NSHostingView(rootView: Form { Section(SettingsStrings.sections["files.cloud"].map(locDynamic) ?? "") { CloudSpaceRow(model: fixture.model, row: row) } }.formStyle(.grouped))
            view.frame = NSRect(x: 0, y: 0, width: 640, height: 260)
            try Self.write(view, name: "cloudSpace-settings-\(language)", drawsThroughAppKit: true)
        }
    }
}
