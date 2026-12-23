import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-062 … DEV-073: status reads and cloud actions with fake resource values.
@Suite(.timeLimit(.minutes(3)))
struct CloudStatusServiceTests {
    static let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
    static let root = home.appendingPathComponent("Library/CloudStorage/OneDrive-Personal", isDirectory: true)
    static let folder = root.appendingPathComponent("Projects", isDirectory: true)
    static let file = folder.appendingPathComponent("Plan.docx")
    static let other = root.appendingPathComponent("Other.xlsx")

    struct Harness {
        let access = DeviceFakeCloudAccess()
        let service: CloudStatusService

        init() {
            service = CloudStatusService(detector: CloudProviderDetector(homeDirectory: CloudStatusServiceTests.home), access: access)
            access.set(CloudResourceSnapshot(name: "Plan.docx", downloadingStatus: .notDownloaded), at: CloudStatusServiceTests.file)
            access.set(CloudResourceSnapshot(name: "Projects"), at: CloudStatusServiceTests.folder)
            access.set(CloudResourceSnapshot(name: "Other.xlsx", supportsPauseSync: true, supportsFailUploadOnConflict: true),
                       at: CloudStatusServiceTests.other)
        }
    }

    @Test func statesOfCloudItems() async throws {
        let harness = Harness()
        #expect(await harness.service.state(of: Self.file)?.availability == .cloudOnly)
        #expect(await harness.service.state(of: Self.folder)?.availability == .available)
        #expect(await harness.service.state(of: URL(fileURLWithPath: "/Users/alex/Documents/a.txt")) == nil, "outside cloud folders")
        #expect(await harness.service.state(of: Self.root.appendingPathComponent("missing")) == nil)
        let states = await harness.service.states(of: [Self.file, Self.folder, URL(fileURLWithPath: "/tmp/x")])
        #expect(states.count == 2)
        #expect(states[Self.file]?.availability == .cloudOnly)
        #expect(harness.service.provider(for: Self.file)?.providerName == "OneDrive")
        #expect(harness.service.isCloudItem(Self.file))
        #expect(!harness.service.isCloudItem(URL(fileURLWithPath: "/tmp/x")))
    }

    @Test func aPinnedAncestorPinsItsChildren() async {
        let harness = Harness()
        harness.access.update(Self.file) { $0.downloadingStatus = .current }
        harness.access.pin(Self.folder)
        #expect(await harness.service.isKeptOnDevice(Self.file), "the check mark shows for an ancestor's pin")
        #expect(await harness.service.state(of: Self.file)?.availability == .pinned)
        #expect(!(await harness.service.isKeptOnDevice(Self.other)))
    }

    // MARK: Always Keep on This Device (DEV-064)

    @Test func keepOnDeviceSetsThePinAndDownloads() async {
        let harness = Harness()
        let result = await harness.service.setKeepOnDevice(true, for: [Self.folder])
        #expect(result.succeeded)
        #expect(result.processed == [Self.folder], "the item whose own pin changed, for undo")
        #expect(harness.access.calls == [.setPinned(true, Self.folder.path), .startDownloading(Self.folder.path)])
        #expect(harness.access.pinnedPaths == [Self.folder.path], "folders: only the folder is pinned")
        let off = await harness.service.setKeepOnDevice(false, for: [Self.folder])
        #expect(off.processed == [Self.folder])
        #expect(harness.access.calls.last == .setPinned(false, Self.folder.path))
        #expect(harness.access.pinnedPaths.isEmpty)
        let unchanged = await harness.service.setKeepOnDevice(false, for: [Self.folder])
        #expect(unchanged.processed.isEmpty, "nothing to undo when the state did not change")
    }

    @Test func keepOnDeviceReportsFailuresPerItem() async {
        let harness = Harness()
        harness.access.failDownload(Self.file, with: CocoaError(.fileReadNoPermission))
        let result = await harness.service.setKeepOnDevice(true, for: [Self.file, Self.other])
        #expect(result.failures[Self.file]?.kind == .accessDenied)
        #expect(result.processed == [Self.other])
    }

    @Test func titles() {
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.keepOnDeviceTitle } == "Always Keep on This Device")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.keepOnDeviceTitle } == "Immer auf diesem Gerät beibehalten")
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.keepOnDeviceTooltip }.contains("Keep Downloaded"))
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.freeUpSpaceTitle } == "Free Up Space")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.freeUpSpaceTitle } == "Speicherplatz freigeben")
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.downloadNowTitle } == "Download Now")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.downloadNowTitle } == "Jetzt laden")
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.downloadingItemsText(count: 3) } == "Downloading 3 items…")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.downloadingItemsText(count: 3) } == "3 Objekte werden geladen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.downloadingItemsText(count: 1) } == "1 Objekt wird geladen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { [CloudStatusService.pauseSyncTitle, CloudStatusService.resumeSyncTitle] }
            == ["Pause Syncing", "Resume Syncing"])
        #expect(LocalizationOverride.withLanguage("de") { [CloudStatusService.pauseSyncTitle, CloudStatusService.resumeSyncTitle] }
            == ["Synchronisierung anhalten", "Synchronisierung fortsetzen"])
        #expect(LocalizationOverride.withLanguage("en") { [CloudStatusService.keepMyChangesTitle, CloudStatusService.useCloudVersionTitle] }
            == ["Keep My Changes", "Use the Version in the Cloud"])
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.excludeTitle } == "Don’t Sync This Item")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.excludeTitle } == "Dieses Objekt nicht synchronisieren")
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.excludeWarning("Plan.docx") }
            == "“Plan.docx” will no longer sync and will be removed from your other devices.")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.excludeWarning("Plan.docx") }
            == "„Plan.docx“ wird nicht mehr synchronisiert und von deinen anderen Geräten entfernt.")
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusService.excludeConfirmTitle } == "Don’t Sync")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.resolveConflictsTitle } == "Konflikte lösen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusService.iCloudSettingsTitle } == "iCloud-Einstellungen\u{00A0}…")
        #expect(CloudStatusService.iCloudSettingsURL.scheme == "x-apple.systempreferences")
    }

    // MARK: Free Up Space (DEV-065)

    @Test func freeUpSpaceUnpinsThenEvicts() async {
        let harness = Harness()
        harness.access.update(Self.file) { $0.downloadingStatus = .current }
        harness.access.pin(Self.file)
        let result = await harness.service.freeUpSpace([Self.file])
        #expect(result.succeeded)
        #expect(harness.access.calls == [.setPinned(false, Self.file.path), .evict(Self.file.path)])
        #expect(await harness.service.state(of: Self.file)?.availability == .cloudOnly)
    }

    @Test func aRefusedItemStaysPinned() async {
        let harness = Harness()
        harness.access.pin(Self.file)
        harness.access.failEvict(Self.file, with: NSError(domain: "NSFileProviderErrorDomain", code: -2007))
        let result = await LocalizationOverride.withLanguage("en") { await harness.service.freeUpSpace([Self.file]) }
        #expect(result.failures[Self.file]?.underlyingDescription == "“Plan.docx” can’t be made online-only because it hasn’t finished uploading.")
        #expect(harness.access.pinnedPaths == [Self.file.path], "the user's choice to keep the file is not lost")
    }

    @Test func itemsThatHaveNotFinishedUploadingReportTheReasonWhileOthersContinue() async {
        let harness = Harness()
        harness.access.failEvict(Self.file, with: CocoaError(.fileWriteUnknown))
        let result = await harness.service.freeUpSpace([Self.file, Self.other])
        #expect(result.processed == [Self.other])
        #expect(result.failures[Self.file]?.kind == .writeFailed)
        let english = await LocalizationOverride.withLanguage("en") { await harness.service.freeUpSpace([Self.file]) }
        #expect(english.failures[Self.file]?.underlyingDescription == "“Plan.docx” can’t be made online-only because it hasn’t finished uploading.")
        let german = await LocalizationOverride.withLanguage("de") { await harness.service.freeUpSpace([Self.file]) }
        #expect(german.failures[Self.file]?.underlyingDescription
            == "„Plan.docx“ kann nicht nur online verfügbar gemacht werden, da es noch nicht vollständig hochgeladen wurde.")
    }

    // MARK: Download Now (DEV-066)

    @Test func downloadNowStartsDownloads() async {
        let harness = Harness()
        let result = await harness.service.downloadNow([Self.file, Self.other])
        #expect(result.processed == [Self.file, Self.other])
        #expect(harness.access.calls == [.startDownloading(Self.file.path), .startDownloading(Self.other.path)])
        #expect(await harness.service.state(of: Self.file)?.availability == .syncing)
        harness.access.failDownload(Self.other, with: CocoaError(.ubiquitousFileUnavailable))
        let failed = await harness.service.downloadNow([Self.other])
        #expect(failed.failures[Self.other] != nil)
    }

    // MARK: Don't Sync This Item (DEV-073)

    @Test func excludingFromSync() async {
        let harness = Harness()
        let result = await harness.service.setExcludedFromSync(true, for: [Self.file])
        #expect(result.succeeded)
        #expect(harness.access.calls == [.setExcluded(true, Self.file.path)])
        #expect(await harness.service.state(of: Self.file)?.availability == .excluded)
        _ = await harness.service.setExcludedFromSync(false, for: [Self.file])
        #expect(await harness.service.state(of: Self.file)?.availability == .cloudOnly)
    }

    // MARK: Pause and resume (DEV-069)

    @Test func pauseAndResume() async throws {
        let harness = Harness()
        #expect(await harness.service.supportsSyncControls(Self.other))
        #expect(!(await harness.service.supportsSyncControls(Self.file)), "Pause Syncing appears only with provider support")
        try await harness.service.pauseSync(Self.other)
        #expect(await harness.service.state(of: Self.other)?.availability == .paused)
        #expect(await harness.service.state(of: Self.other)?.isSyncPaused == true)
        #expect(try await harness.service.resumeSync(Self.other) == .resumed)
        #expect(harness.access.calls.last == .resume(Self.other.path, .failOnConflict))
    }

    @Test func resumingWithAConflictAsksTheUser() async throws {
        let harness = Harness()
        harness.access.setConflictOnResume(true)
        try await harness.service.pauseSync(Self.other)
        #expect(try await harness.service.resumeSync(Self.other) == .conflict)
        #expect(try await harness.service.resumeSync(Self.other, choice: .keepLocalChanges) == .resumed)
        #expect(try await harness.service.resumeSync(Self.other, choice: .useCloudVersion) == .resumed)
        #expect(harness.access.calls.suffix(2) == [.resume(Self.other.path, .keepLocalChanges), .resume(Self.other.path, .useCloudVersion)])
        #expect(try await harness.service.resumeSync(Self.file) == .resumed, "without fail-on-conflict support local changes are kept")
        #expect(harness.access.calls.last == .resume(Self.file.path, .keepLocalChanges))
    }

    @Test func conflictErrorsAreRecognized() {
        #expect(SystemCloudResourceReader.isConflict(NSError(domain: "NSFileProviderErrorDomain", code: -2015)))
        #expect(SystemCloudResourceReader.isConflict(NSError(domain: NSCocoaErrorDomain, code: 1,
                                                             userInfo: [NSUnderlyingErrorKey: NSError(domain: "NSFileProviderErrorDomain", code: -2015)])))
        #expect(!SystemCloudResourceReader.isConflict(NSError(domain: "NSFileProviderErrorDomain", code: -1005)))
    }

    @Test func cloudRootsForTheVolumeSnapshot() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("Library/CloudStorage/OneDrive-Personal")
        let service = CloudStatusService(detector: CloudProviderDetector(homeDirectory: directory.url), access: DeviceFakeCloudAccess())
        let roots = await service.cloudRoots()
        #expect(roots.map(\.name) == ["OneDrive \u{2013} Personal"])
        #expect(await service.providers().count == 1)
    }
}

/// The real resource reader on local files: the pin attribute (DEV-064) works on any local file,
/// resource values of non-cloud files read as "not ubiquitous".
struct SystemCloudResourceReaderTests {
    @Test func pinAttributeOnTheItemAndItsAncestors() throws {
        let directory = try TemporaryDirectory()
        let root = try directory.createFolder("CloudStorage/Provider-Account")
        let folder = try directory.createFolder("CloudStorage/Provider-Account/Folder")
        let file = try directory.createFile("CloudStorage/Provider-Account/Folder/a.txt", contents: "a")
        let reader = SystemCloudResourceReader()
        #expect(!reader.hasPinAttribute(at: file))
        #expect(!reader.isPinned(file, domainRoot: root))
        try reader.setPinned(true, at: folder)
        #expect(reader.hasPinAttribute(at: folder))
        #expect(!reader.hasPinAttribute(at: file), "only the folder itself carries the attribute")
        #expect(reader.isPinned(file, domainRoot: root), "an ancestor's pin counts")
        var size = getxattr(folder.path, CloudPinAttribute.name, nil, 0, 0, 0)
        #expect(size == 1)
        var value: UInt8 = 0
        size = getxattr(folder.path, CloudPinAttribute.name, &value, 1, 0, 0)
        #expect(value == 0x31, "the value is \"1\"")
        try reader.setPinned(false, at: folder)
        #expect(!reader.isPinned(file, domainRoot: root))
        try reader.setPinned(false, at: folder)
        try reader.setPinned(true, at: root)
        #expect(reader.isPinned(file, domainRoot: root))
        #expect(!reader.isPinned(directory.url("CloudStorage"), domainRoot: root), "ancestors above the domain root do not count")
        #expect(throws: ExplorerError.self) { try reader.setPinned(true, at: directory.url("missing")) }
        #expect(CloudPinAttribute.name == "com.apple.fileprovider.pinned#PX")
    }

    @Test func snapshotOfALocalFile() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("plain.txt", contents: "x")
        let snapshot = try SystemCloudResourceReader().snapshot(of: file, domainRoot: directory.url)
        #expect(!snapshot.isUbiquitous)
        #expect(snapshot.name == "plain.txt")
        #expect(!snapshot.isPinned)
        #expect(snapshot.sharing == nil)
        #expect(!snapshot.hasUnresolvedConflicts)
        #expect(throws: (any Error).self) { try SystemCloudResourceReader().snapshot(of: directory.url("missing"), domainRoot: nil) }
    }
}
