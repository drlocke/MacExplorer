import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerSystem

/// Fixed `isUbiquitousItem` answers for `~/Desktop` and `~/Documents` (the fake home folder
/// "reports isUbiquitousItem"), switchable while a test runs.
final class UbiquityAnswers: Sendable {
    private let synced: Mutex<Set<String>>
    private let checked = Mutex<[String]>([])

    init(_ paths: Set<String> = []) {
        synced = Mutex(paths)
    }

    func set(_ paths: Set<String>) { synced.withLock { $0 = paths } }
    var checkedPaths: [String] { checked.withLock { $0 } }

    func reportsUbiquitousItem(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        checked.withLock { $0.append(path) }
        return synced.withLock { $0.contains(path) }
    }
}

/// DEV-075: iCloud Desktop & Documents. While `~/Desktop` and `~/Documents` report
/// `isUbiquitousItem`, they and their contents are iCloud Drive items (provider, root, status
/// reads); otherwise they are ordinary folders. The Properties link text and its System
/// Settings target come from here.
@Suite(.timeLimit(.minutes(2)))
struct ICloudDesktopAndDocumentsTests {
    static let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
    static let desktop = home.appendingPathComponent("Desktop", isDirectory: true)
    static let documents = home.appendingPathComponent("Documents", isDirectory: true)
    static let report = desktop.appendingPathComponent("Report.pages")
    static let letter = documents.appendingPathComponent("Letters/Letter.txt")

    struct Harness {
        let access = DeviceFakeCloudAccess()
        let answers: UbiquityAnswers
        let service: CloudStatusService

        init(synced: Set<String>) {
            let answers = UbiquityAnswers(synced)
            self.answers = answers
            service = CloudStatusService(detector: CloudProviderDetector(homeDirectory: ICloudDesktopAndDocumentsTests.home), access: access,
                                         reportsUbiquitousItem: { answers.reportsUbiquitousItem($0) })
            access.set(CloudResourceSnapshot(name: "Report.pages", isUbiquitous: true, downloadingStatus: .notDownloaded),
                       at: ICloudDesktopAndDocumentsTests.report)
            access.set(CloudResourceSnapshot(name: "Desktop", isUbiquitous: true, downloadingStatus: .current), at: ICloudDesktopAndDocumentsTests.desktop)
            access.set(CloudResourceSnapshot(name: "Letter.txt", isUbiquitous: true, downloadingStatus: .current), at: ICloudDesktopAndDocumentsTests.letter)
        }
    }

    // MARK: Detector (pure)

    @Test func syncedHomeFoldersAreICloudDrive() throws {
        let detector = CloudProviderDetector(homeDirectory: Self.home, syncedHomeFolders: [.desktop, .documents])
        let provider = try #require(detector.provider(for: Self.report))
        #expect(provider.kind == .iCloudDrive)
        #expect(detector.provider(for: Self.desktop)?.kind == .iCloudDrive, "the folder itself")
        #expect(detector.root(for: Self.report) == Self.desktop, "pins and the domain stop at the synced folder")
        #expect(detector.root(for: Self.letter) == Self.documents)
        #expect(detector.isCloudItem(Self.letter))
        #expect(!detector.isCloudItem(Self.home.appendingPathComponent("DesktopArchive/a.txt")), "a component-wise comparison")
        #expect(!detector.isCloudItem(Self.home.appendingPathComponent("Downloads/a.txt")))
        #expect(detector.providers().isEmpty, "Desktop and Documents are not navigation-pane cloud roots")
    }

    @Test func unsyncedHomeFoldersAreOrdinaryFolders() {
        let detector = CloudProviderDetector(homeDirectory: Self.home)
        #expect(detector.provider(for: Self.report) == nil)
        #expect(detector.root(for: Self.report) == nil)
        #expect(!detector.isCloudItem(Self.desktop))
        let desktopOnly = detector.with(syncedHomeFolders: [.desktop])
        #expect(desktopOnly.isCloudItem(Self.report))
        #expect(!desktopOnly.isCloudItem(Self.letter))
        #expect(detector.homeFolder(containing: Self.letter) == .documents)
        #expect(detector.homeFolder(containing: Self.home) == nil)
        #expect(detector.url(of: .desktop) == Self.desktop)
    }

    @Test func theProbeAsksEachHomeFolder() {
        let answers = UbiquityAnswers([Self.documents.path])
        let detector = CloudProviderDetector(homeDirectory: Self.home)
        #expect(detector.probeSyncedHomeFolders(reportsUbiquitousItem: answers.reportsUbiquitousItem) == [.documents])
        #expect(Set(answers.checkedPaths) == [Self.desktop.path, Self.documents.path])
    }

    /// The real resource-value check on a fixture home: ordinary folders are not ubiquitous
    /// (no real home folder is read).
    @Test func folderOutsideICloudIsNotUbiquitous() throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("Desktop")
        try directory.createFolder("Documents")
        let detector = CloudProviderDetector(homeDirectory: directory.url)
        #expect(detector.probeSyncedHomeFolders().isEmpty)
        #expect(!CloudProviderDetector.reportsUbiquitousItem(directory.url("Desktop")))
        #expect(!CloudProviderDetector.reportsUbiquitousItem(directory.url("Missing")))
    }

    // MARK: Service

    @Test func statusReadsOfSyncedDesktopItems() async throws {
        let harness = Harness(synced: [Self.desktop.path, Self.documents.path])
        #expect(await harness.service.state(of: Self.report)?.availability == .cloudOnly, "the Status column gets a state")
        let states = await harness.service.states(of: [Self.report, Self.letter, Self.desktop])
        #expect(states.count == 3)
        #expect(states[Self.letter]?.availability == .available)
        #expect(harness.service.knownSyncedHomeFolders == [.desktop, .documents])
        let provider = LocalizationOverride.withLanguage("en") { harness.service.provider(for: Self.report) }
        #expect(provider?.kind == .iCloudDrive)
        #expect(provider?.providerName == "iCloud Drive")
        #expect(harness.service.isCloudItem(Self.letter))
    }

    @Test func unsyncedDesktopItemsHaveNoCloudState() async throws {
        let harness = Harness(synced: [])
        #expect(await harness.service.state(of: Self.report) == nil)
        #expect(await harness.service.states(of: [Self.report, Self.letter]).isEmpty)
        #expect(harness.access.reads.isEmpty, "no cloud resource values are read for ordinary folders")
        #expect(harness.service.provider(for: Self.report) == nil)
        #expect(!harness.service.isCloudItem(Self.desktop))
    }

    @Test func turningTheOptionOnOrOffIsNoticedOnTheNextRead() async throws {
        let harness = Harness(synced: [])
        #expect(await harness.service.state(of: Self.report) == nil)
        harness.answers.set([Self.desktop.path, Self.documents.path])
        #expect(await harness.service.state(of: Self.report)?.availability == .cloudOnly)
        #expect(harness.service.isCloudItem(Self.report))
        harness.answers.set([])
        #expect(await harness.service.refreshSyncedHomeFolders().isEmpty)
        #expect(!harness.service.isCloudItem(Self.report))
        harness.answers.set([Self.documents.path])
        #expect(await harness.service.syncedHomeFolderURLs() == [Self.documents])
    }

    @Test func itemsOutsideTheHomeFoldersDoNotProbe() async {
        let harness = Harness(synced: [Self.desktop.path])
        let oneDrive = Self.home.appendingPathComponent("Library/CloudStorage/OneDrive-Personal/a.txt")
        harness.access.set(CloudResourceSnapshot(name: "a.txt", isUbiquitous: true), at: oneDrive)
        #expect(await harness.service.state(of: oneDrive)?.availability == .available)
        #expect(harness.answers.checkedPaths.isEmpty)
    }

    // MARK: Properties link (DEV-075)

    @Test func theSettingsLinkInEnglishAndGerman() {
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.desktopAndDocumentsSettingsTitle } == "Sync Desktop and Documents with iCloud…")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.desktopAndDocumentsSettingsTitle }
            == "Schreibtisch und Dokumente mit iCloud synchronisieren\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.desktopAndDocumentsSettingsHelp }.contains("iCloud Drive"))
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.desktopAndDocumentsSettingsHelp }.contains("Systemeinstellungen"))
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.desktopAndDocumentsStatusText(synced: true) } == "Stored in iCloud Drive")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.desktopAndDocumentsStatusText(synced: false) } == "Auf diesem Mac gespeichert")
        #expect(CloudStatusService.desktopAndDocumentsSettingsURL.absoluteString
            == "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings")
        #expect(CloudStatusService.iCloudSettingsURL == SystemSettingsPane.iCloud.url)
        #expect(SystemSettingsPane.iCloud.usesSettingsExtension)
    }
}
