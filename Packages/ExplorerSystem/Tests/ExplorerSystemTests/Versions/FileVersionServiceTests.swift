import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// Document versions kept in memory: each version's contents live in a file of the fixture.
final class DocumentVersionFixture: DocumentVersionStore, @unchecked Sendable {
    private let lock = NSLock()
    var records: [DocumentVersionRecord] = []
    private(set) var replaced: [(URL, Data)] = []
    private(set) var removed: [Data] = []

    func add(contentsAt url: URL, date: Date) {
        let identifier = Data(UUID().uuidString.utf8)
        lock.withLock { records.append(DocumentVersionRecord(identifier: identifier, modificationDate: date, url: url)) }
    }

    func versions(of url: URL) throws -> [DocumentVersionRecord] { lock.withLock { records } }

    func replaceItem(at url: URL, withVersion identifier: Data) throws {
        guard let record = lock.withLock({ records.first { $0.identifier == identifier } }) else { throw ExplorerError(.notFound) }
        try Data(contentsOf: record.url).write(to: url)
        lock.withLock { replaced.append((url, identifier)) }
    }

    func removeVersion(_ identifier: Data, of url: URL) throws {
        lock.withLock {
            records.removeAll { $0.identifier == identifier }
            removed.append(identifier)
        }
    }
}

final class CoordinatorRecorder: FileCoordinating, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var coordinated: [URL] = []
    func coordinateReplacing(at url: URL, _ body: (URL) throws -> Void) throws {
        lock.withLock { coordinated.append(url) }
        try body(url)
    }
}

final class SnapshotMounterFixture: SnapshotMounting, @unchecked Sendable {
    private let lock = NSLock()
    let mountPoints: [String: URL]
    private(set) var mounted: [String] = []
    private(set) var unmounted: [URL] = []
    init(mountPoints: [String: URL]) { self.mountPoints = mountPoints }
    func mount(snapshot: String, ofVolume volume: URL) async throws -> URL {
        lock.withLock { mounted.append(snapshot) }
        guard let point = mountPoints[snapshot] else { throw ExplorerError(.notFound) }
        return point
    }
    func unmount(_ mountPoint: URL) async throws { lock.withLock { unmounted.append(mountPoint) } }
}

@Suite(.timeLimit(.minutes(3)))
struct FileVersionServiceTests {
    struct Fixture {
        let directory: TemporaryDirectory
        let item: URL
        let store = DocumentVersionFixture()
        let coordinator = CoordinatorRecorder()
        let trash: TrashIntoFolder
        let scheduler = ManualWorkScheduler()
        let workspace = WorkspaceRecorder()

        init() throws {
            directory = try TemporaryDirectory()
            item = try directory.createFile("Volume/Users/alex/Report.txt", contents: "current", modified: Date(timeIntervalSince1970: 1_790_000_000))
            trash = TrashIntoFolder(folder: directory.url("Trash"))
        }

        var volumeRoot: URL { directory.url("Volume") }

        func service(runner: ProcessScript = ProcessScript { _ in .failure(1, error: "No machine directory found for host.") },
                     mounter: (any SnapshotMounting)? = nil) -> FileVersionService {
            let root = volumeRoot
            return FileVersionService(documentStore: store, coordinator: coordinator, processRunner: runner, snapshotMounter: mounter,
                                      scheduler: scheduler, trash: trash, workspace: workspace,
                                      sessionTemporaryDirectory: directory.url("Session"),
                                      volumeInfo: { _ in (root, "Macintosh HD") })
        }
    }

    @Test func documentVersionsAreListedAndGroupedByDate() async throws {
        let fixture = try Fixture()
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let calendar = Calendar(identifier: .gregorian)
        let today = try fixture.directory.createFile("v/today.txt", contents: "today")
        let old = try fixture.directory.createFile("v/old.txt", contents: "old")
        fixture.store.add(contentsAt: today, date: now.addingTimeInterval(-600))
        fixture.store.add(contentsAt: old, date: now.addingTimeInterval(-86_400 * 40))
        let list = await fixture.service().versions(of: fixture.item)
        #expect(list.versions.count == 2)
        #expect(list.versions.map(\.modificationDate) == [now.addingTimeInterval(-600), now.addingTimeInterval(-86_400 * 40)])
        #expect(list.emptyMessage == nil)
        let groups = list.groupedByDate(now: now, calendar: calendar)
        #expect(groups.first?.bucket == .today)
        #expect(groups.count == 2)
        LocalizationOverride.withLanguage("en") { #expect(list.versions[0].locationText == "Document version") }
        LocalizationOverride.withLanguage("de") { #expect(list.versions[0].locationText == "Dokumentversion") }
        #expect(list.versions[0].canBeDeleted)
    }

    @Test func anItemWithoutVersionsSaysSo() async throws {
        let fixture = try Fixture()
        let list = await fixture.service().versions(of: fixture.item)
        #expect(list.versions.isEmpty)
        LocalizationOverride.withLanguage("en") { #expect(list.emptyMessage == "No previous versions available.") }
        LocalizationOverride.withLanguage("de") { #expect(list.emptyMessage == "Keine Vorgängerversionen verfügbar.") }
    }

    @Test func restoringADocumentVersionIsCoordinatedAndKeepsTheReplacedVersionInTheTrash() async throws {
        let fixture = try Fixture()
        let old = try fixture.directory.createFile("v/old.txt", contents: "old contents")
        fixture.store.add(contentsAt: old, date: Date(timeIntervalSince1970: 1_780_000_000))
        let service = fixture.service()
        let version = try #require(await service.versions(of: fixture.item).versions.first)
        let result = try await service.restore(version)
        #expect(try String(contentsOf: fixture.item, encoding: .utf8) == "old contents")
        #expect(fixture.coordinator.coordinated == [fixture.item])
        let trashed = try #require(result.replacedVersionInTrash)
        #expect(trashed.lastPathComponent == "Report.txt")
        #expect(try String(contentsOf: trashed, encoding: .utf8) == "current")
    }

    @Test func restoreToCopiesIntoAFolderAndReportsConflicts() async throws {
        let fixture = try Fixture()
        let old = try fixture.directory.createFile("v/old.txt", contents: "old")
        fixture.store.add(contentsAt: old, date: .distantPast)
        let service = fixture.service()
        let version = try #require(await service.versions(of: fixture.item).versions.first)
        let target = try fixture.directory.createFolder("Restored")
        let copy = try await service.restore(version, to: target)
        #expect(copy == target.appendingPathComponent("Report.txt"))
        #expect(try String(contentsOf: copy, encoding: .utf8) == "old")
        await #expect(throws: ExplorerError.self) { try await service.restore(version, to: target) }
        try await service.delete(version)
        #expect(fixture.store.records.isEmpty)
    }

    @Test func versionNamesAreDisplayNamesAndCopiesGetTheOnDiskName() async throws {
        // NAV-G001: "AC:DC.txt" on disk is "AC/DC.txt" in the version list and the restore
        // question; the copies made from a version get the on-disk name back, and a display name
        // chosen for Restore To lands with ":".
        let fixture = try Fixture()
        let item = try fixture.directory.createFile("Volume/Users/alex/AC:DC.txt", contents: "current")
        let old = try fixture.directory.createFile("v/old.txt", contents: "old")
        fixture.store.add(contentsAt: old, date: .distantPast)
        let service = fixture.service()
        let version = try #require(await service.versions(of: item).versions.first)
        #expect(version.name == "AC/DC.txt")
        LocalizationOverride.withLanguage("en") {
            #expect(FileVersionService.restoreConfirmation(for: version).contains("“AC/DC.txt”"))
        }
        let target = try fixture.directory.createFolder("Restored")
        let copy = try await service.restore(version, to: target)
        #expect(copy.lastPathComponent == "AC:DC.txt")
        #expect(copy.deletingLastPathComponent().standardizedFileURL.path == target.standardizedFileURL.path)
        #expect(try String(contentsOf: copy, encoding: .utf8) == "old")
        let named = try await service.restore(version, to: target, name: "AC/DC - Copy.txt")
        #expect(named.lastPathComponent == "AC:DC - Copy.txt")
        #expect(named.deletingLastPathComponent().standardizedFileURL.path == target.standardizedFileURL.path)
        let readOnly = try await service.openReadOnlyCopy(of: version)
        #expect(readOnly.lastPathComponent == "AC:DC.txt")
    }

    @Test func backupFoldersOfAVolumeWithASlashInItsNameAreFound() throws {
        // NAV-G001: Time Machine names the backup folder after the volume; a "/" in the volume
        // name is a ":" in the folder name.
        let fixture = try Fixture()
        let backup = try fixture.directory.createFolder("Backups/2026-09-25-101500.backup")
        let inBackup = try fixture.directory.createFile("Backups/2026-09-25-101500.backup/Work:Data/Users/alex/Report.txt", contents: "old")
        let found = FileVersionService.backupLocation(of: fixture.item, volumeRoot: fixture.volumeRoot, volumeName: "Work/Data", backup: backup)
        #expect(found?.standardizedFileURL.path == inBackup.standardizedFileURL.path)
        #expect(FileVersionService.backupLocation(of: fixture.item, volumeRoot: fixture.volumeRoot, volumeName: "Other", backup: backup) == nil)
    }

    @Test func restoreToCanReplaceTheExistingItemByMovingItToTheTrash() async throws {
        // OPS-059 [Replace]: the item of the same name goes to the (injected) Trash, the version
        // takes its place; without replacing, the conflict is reported and nothing changes.
        let fixture = try Fixture()
        let old = try fixture.directory.createFile("v/old.txt", contents: "old")
        fixture.store.add(contentsAt: old, date: .distantPast)
        let service = fixture.service()
        let version = try #require(await service.versions(of: fixture.item).versions.first)
        let target = try fixture.directory.createFolder("Restored")
        let existing = try fixture.directory.createFile("Restored/Report.txt", contents: "other")
        await #expect(throws: ExplorerError.self) { try await service.restore(version, to: target, replacing: false) }
        #expect(try String(contentsOf: existing, encoding: .utf8) == "other")
        let copy = try await service.restore(version, to: target, replacing: true)
        #expect(copy.lastPathComponent == "Report.txt")
        #expect(try String(contentsOf: copy, encoding: .utf8) == "old")
        let trashed = try #require(fixture.trash.trashed.first)
        #expect(try String(contentsOf: trashed, encoding: .utf8) == "other")
        // Replacing where nothing is in the way just copies.
        let fresh = try await service.restore(version, to: target, name: "Fresh.txt", replacing: true)
        #expect(try String(contentsOf: fresh, encoding: .utf8) == "old")
        #expect(fixture.trash.trashed.count == 1)
    }

    @Test func undoingARestorePutsTheReplacedVersionBack() async throws {
        let fixture = try Fixture()
        let old = try fixture.directory.createFile("v/old.txt", contents: "old contents")
        fixture.store.add(contentsAt: old, date: Date(timeIntervalSince1970: 1_780_000_000))
        let service = fixture.service()
        let version = try #require(await service.versions(of: fixture.item).versions.first)
        let trashed = try #require(try await service.restore(version).replacedVersionInTrash)
        #expect(try String(contentsOf: fixture.item, encoding: .utf8) == "old contents")
        try await service.undoRestore(of: fixture.item, replacedVersion: trashed)
        #expect(try String(contentsOf: fixture.item, encoding: .utf8) == "current")
        #expect(!FileManager.default.fileExists(atPath: trashed.path))
        // The item was removed meanwhile: the replaced version moves back to its place.
        let again = try #require(try await service.restore(version).replacedVersionInTrash)
        try FileManager.default.removeItem(at: fixture.item)
        try await service.undoRestore(of: fixture.item, replacedVersion: again)
        #expect(try String(contentsOf: fixture.item, encoding: .utf8) == "current")
        await #expect(throws: ExplorerError.self) {
            try await service.undoRestore(of: fixture.item, replacedVersion: fixture.directory.url("missing.txt"))
        }
    }

    @Test func openingAVersionOpensAReadOnlyCopy() async throws {
        let fixture = try Fixture()
        let old = try fixture.directory.createFile("v/old.txt", contents: "old")
        fixture.store.add(contentsAt: old, date: .distantPast)
        let service = fixture.service()
        let version = try #require(await service.versions(of: fixture.item).versions.first)
        let copy = try await service.openReadOnlyCopy(of: version)
        #expect(IntegrationSupport.path(copy.path, isInside: fixture.directory.url("Session").path))
        #expect((try FileManager.default.attributesOfItem(atPath: copy.path)[.posixPermissions] as? Int) == 0o444)
        #expect(fixture.workspace.calls == [.openURL(copy)])
    }

    @Test func timeMachineVersionsAppearOnlyWhenTheyDiffer() async throws {
        let fixture = try Fixture()
        let relative = "Users/alex/Report.txt"
        func backup(_ name: String, contents: String, modified: Date) throws -> URL {
            let folder = try fixture.directory.createFolder("Backups/\(name).backup/\(name).backup")
            _ = try fixture.directory.createFile("Backups/\(name).backup/\(name).backup/Macintosh HD - Data/\(relative)", contents: contents, modified: modified)
            return folder
        }
        let b1 = try backup("2026-09-01-100000", contents: "first", modified: Date(timeIntervalSince1970: 1_788_000_000))
        let b2 = try backup("2026-09-10-100000", contents: "first", modified: Date(timeIntervalSince1970: 1_788_000_000))
        let b3 = try backup("2026-09-20-100000", contents: "current", modified: Date(timeIntervalSince1970: 1_790_000_000))
        let b4 = try backup("2026-09-21-100000", contents: "second version", modified: Date(timeIntervalSince1970: 1_789_000_000))
        let destination = try PropertyListSerialization.data(fromPropertyList: ["Destinations": [["Name": "Backup Disk", "Kind": "Local"]]],
                                                              format: .xml, options: 0)
        let runner = ProcessScript { request in
            switch request.arguments.first {
            case "listbackups": .text([b1, b2, b3, b4].map(\.path).joined(separator: "\n") + "\n")
            case "destinationinfo": ProcessScript.Response(status: 0, output: destination)
            default: .failure(1, error: "unsupported")
            }
        }
        let service = fixture.service(runner: runner)
        #expect(await service.timeMachineAvailability() == .available)
        let versions = try #require(try? await service.timeMachineVersions(of: fixture.item).get())
        #expect(versions.count == 2, "identical versions are listed once, the current one not at all")
        #expect(versions.map(\.size) == [14, 5])
        #expect(versions.allSatisfy { if case .timeMachine(_, "Backup Disk") = $0.source { true } else { false } })
        LocalizationOverride.withLanguage("en") { #expect(versions[0].locationText == "Time Machine (Backup Disk)") }
        #expect(runner.requests.first?.arguments == ["listbackups", "-m"])

        let restore = try await service.restore(versions[1])
        #expect(try String(contentsOf: fixture.item, encoding: .utf8) == "first")
        #expect(restore.replacedVersionInTrash.map { try? String(contentsOf: $0, encoding: .utf8) } == "current")
    }

    @Test func backupsThatNeedFullDiskAccessAddANote() async throws {
        let fixture = try Fixture()
        let runner = ProcessScript { request in
            request.arguments.first == "listbackups" ? .failure(1, error: "tmutil: listbackups requires Full Disk Access privileges.\nOperation not permitted") : .failure(1, error: "")
        }
        let service = fixture.service(runner: runner)
        #expect(await service.timeMachineAvailability() == .needsFullDiskAccess)
        let list = await LocalizationOverride.withLanguage("en") { await service.versions(of: fixture.item) }
        #expect(list.notes == ["To show Time Machine backups, allow Full Disk Access for MacExplorer."])
        #expect(await fixture.service().timeMachineAvailability() == .noDestination)
    }

    /// DEV-155 under D-55: without a snapshot mounter (the app has no privileged helper), local
    /// snapshots are not mounted and the list points to Time Machine, which shows them.
    @Test func snapshotsWithoutAMounterPointToTimeMachine() async throws {
        let fixture = try Fixture()
        let runner = ProcessScript { request in
            request.arguments.first == "listlocalsnapshots"
                ? .text("Snapshots for disk /:\ncom.apple.TimeMachine.2026-09-25-101500.local\n") : .failure(1, error: "No machine directory found")
        }
        let service = fixture.service(runner: runner)
        let list = await LocalizationOverride.withLanguage("en") { await service.versions(of: fixture.item) }
        #expect(list.versions.isEmpty)
        #expect(list.localSnapshotsInTimeMachine)
        #expect(list.notes == ["“Macintosh HD” has local snapshots. To see versions from them, choose File ▸ Browse Time Machine Backups…"])
        let german = await LocalizationOverride.withLanguage("de") { await service.versions(of: fixture.item) }
        #expect(german.notes == ["„Macintosh HD“ hat lokale Schnappschüsse. Wähle „Ablage“ ▸ „Time Machine-Backups durchsuchen\u{00A0}…“, um Versionen daraus anzuzeigen."])
        LocalizationOverride.withLanguage("en") {
            #expect(FileVersionService.localSnapshotsNote(volumeName: nil)
                == "This volume has local snapshots. To see versions from them, choose File ▸ Browse Time Machine Backups…")
            #expect(FileVersionService.localSnapshotsNote(volumeName: "") == FileVersionService.localSnapshotsNote(volumeName: nil))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FileVersionService.localSnapshotsNote(volumeName: nil)
                == "Dieses Volume hat lokale Schnappschüsse. Wähle „Ablage“ ▸ „Time Machine-Backups durchsuchen\u{00A0}…“, um Versionen daraus anzuzeigen.")
        }
        #expect(!runner.requests.contains { $0.arguments.contains("mount") || $0.executable.lastPathComponent == "mount_apfs" },
                "nothing is mounted and no administrator prompt appears")
    }

    @Test func aVolumeWithoutSnapshotsHasNoSnapshotNote() async throws {
        let fixture = try Fixture()
        let runner = ProcessScript { request in
            request.arguments.first == "listlocalsnapshots" ? .text("Snapshots for disk /:\n") : .failure(1, error: "No machine directory found")
        }
        let list = await fixture.service(runner: runner).versions(of: fixture.item)
        #expect(!list.localSnapshotsInTimeMachine)
        #expect(list.notes.isEmpty)
    }

    /// D-55: no text of the versions area offers or mentions a helper to install.
    @Test func noVersionsTextMentionsAHelper() throws {
        let catalogURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/ExplorerSystem/Resources/ExplorerSystem.xcstrings")
        let catalog = try LocalizationAudit.Catalog(contentsOf: catalogURL)
        for entry in catalog.entries where entry.key.hasPrefix("versions.") {
            for values in entry.values.values {
                for value in values {
                    let text = value.text.lowercased()
                    #expect(!text.contains("helper") && !text.contains("hilfsprogramm") && !text.contains("install"), "\(entry.key): \(value.text)")
                }
            }
        }
    }

    @Test func snapshotsOfAMounterAppearAndAreUnmountedAfterFiveIdleMinutes() async throws {
        let fixture = try Fixture()
        let mountPoint = try fixture.directory.createFolder("Mounts/snap1")
        _ = try fixture.directory.createFile("Mounts/snap1/Users/alex/Report.txt", contents: "snapshot", modified: Date(timeIntervalSince1970: 1_785_000_000))
        let mounter = SnapshotMounterFixture(mountPoints: ["com.apple.TimeMachine.2026-09-25-101500.local": mountPoint])
        let runner = ProcessScript { request in
            request.arguments.first == "listlocalsnapshots"
                ? .text("Snapshots for disk /:\ncom.apple.TimeMachine.2026-09-25-101500.local\n") : .failure(1, error: "No machine directory found")
        }
        let service = fixture.service(runner: runner, mounter: mounter)
        let list = await service.versions(of: fixture.item)
        #expect(list.versions.count == 1)
        #expect(list.versions.first?.source == .localSnapshot(name: "com.apple.TimeMachine.2026-09-25-101500.local"))
        LocalizationOverride.withLanguage("de") { #expect(list.versions.first?.locationText == "Lokaler Schnappschuss") }
        #expect(service.mountedSnapshotNames == ["com.apple.TimeMachine.2026-09-25-101500.local"])
        _ = await service.versions(of: fixture.item)
        #expect(mounter.mounted.count == 1, "a mounted snapshot is reused")
        await fixture.scheduler.advance(by: .seconds(299))
        #expect(mounter.unmounted.isEmpty)
        await fixture.scheduler.advance(by: .seconds(2))
        #expect(mounter.unmounted == [mountPoint])
        #expect(service.mountedSnapshotNames.isEmpty)
    }

    @Test func snapshotsOfAVolumeAreUnmountedBeforeItGoesAway() async throws {
        // DEVICES-G10: a mounted snapshot keeps its volume busy; the service is a VolumeUser.
        let fixture = try Fixture()
        let mountPoint = try fixture.directory.createFolder("Mounts/snap1")
        _ = try fixture.directory.createFile("Mounts/snap1/Users/alex/Report.txt", contents: "snapshot", modified: Date(timeIntervalSince1970: 1_785_000_000))
        let mounter = SnapshotMounterFixture(mountPoints: ["com.apple.TimeMachine.2026-09-25-101500.local": mountPoint])
        let runner = ProcessScript { request in
            request.arguments.first == "listlocalsnapshots"
                ? .text("Snapshots for disk /:\ncom.apple.TimeMachine.2026-09-25-101500.local\n") : .failure(1, error: "No machine directory found")
        }
        let service = fixture.service(runner: runner, mounter: mounter)
        _ = await service.versions(of: fixture.item)
        #expect(service.mountedSnapshotNames.count == 1)
        let user: any VolumeUser = service
        await user.releaseVolume(DeviceFixtures.record(.usbDrive, name: "Other"))
        #expect(mounter.unmounted.isEmpty, "snapshots of other volumes stay mounted")
        await user.releaseVolume(DeviceFixtures.record(.internalDisk, name: "Data", mountPoint: fixture.volumeRoot.path))
        #expect(mounter.unmounted == [mountPoint])
        #expect(service.mountedSnapshotNames.isEmpty)
        // The idle timer of the released snapshot does nothing any more.
        await fixture.scheduler.advance(by: .seconds(301))
        #expect(mounter.unmounted == [mountPoint])
    }

    @Test func parsers() {
        #expect(FileVersionService.parseBackupList("/Volumes/.timemachine/A/2026.backup/2026.backup\n\nnoise\n/x/y\n").map(\.path)
            == ["/Volumes/.timemachine/A/2026.backup/2026.backup", "/x/y"])
        #expect(FileVersionService.parseSnapshotList("Snapshots for disk /:\ncom.apple.TimeMachine.2026-09-25-101500.local\nother\n")
            == ["com.apple.TimeMachine.2026-09-25-101500.local"])
        let date = FileVersionService.snapshotDate("com.apple.TimeMachine.2026-09-25-101500.local")
        #expect(date != nil)
        #expect(FileVersionService.snapshotDate("garbage") == nil)
    }

    @Test func restoreConfirmationNamesTheItemAndTheDate() throws {
        let version = FileVersion(id: "x", itemURL: URL(fileURLWithPath: "/a/X.txt"), name: "X.txt",
                                  modificationDate: Date(timeIntervalSince1970: 1_790_236_920), size: 1, source: .localSnapshot(name: "s"),
                                  contentURL: URL(fileURLWithPath: "/a/X.txt"))
        let utc = TimeZone(identifier: "Europe/Berlin") ?? .current
        LocalizationOverride.withLanguage("de") {
            #expect(FileVersionService.restoreConfirmation(for: version, locale: Locale(identifier: "de_DE"), timeZone: utc)
                == "Die aktuelle Version von „X.txt“ durch die Version vom 24.09.2026 10:02 ersetzen?")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(FileVersionService.restoreConfirmation(for: version, locale: Locale(identifier: "en_US"), timeZone: utc)
                .hasPrefix("Replace the current version of “X.txt” with the version from 9/24/2026"))
        }
        #expect(!version.canBeDeleted)
    }

    static var documentRevisionsSupported: Bool { FileManager.default.fileExists(atPath: "/System/Library/CoreServices/Finder.app") }

    @Test(.enabled(if: FileVersionServiceTests.documentRevisionsSupported))
    func theRealDocumentStoreListsAndRestoresVersions() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("Autosaved.txt", contents: "version 1")
        let older = try directory.createFile("older.txt", contents: "version 0")
        guard (try? NSFileVersion.addOfItem(at: file, withContentsOf: older, options: [])) != nil else { return }
        defer { try? NSFileVersion.removeOtherVersionsOfItem(at: file) }
        let service = FileVersionService(trash: TrashIntoFolder(folder: directory.url("Trash")))
        let versions = await service.documentVersions(of: file)
        #expect(versions.count >= 1)
        let version = try #require(versions.first)
        _ = try await service.restore(version)
        #expect(try String(contentsOf: file, encoding: .utf8) == "version 0")
    }
}
