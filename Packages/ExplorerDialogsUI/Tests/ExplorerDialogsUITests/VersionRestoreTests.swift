import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerDialogsUI

/// A trash that moves items into a folder of the test's temporary directory (never the user's
/// Trash).
nonisolated final class RecordingFolderTrash: ItemTrashing, Sendable {
    let folder: URL
    private let trashed = Mutex<[URL]>([])

    init(folder: URL) {
        self.folder = folder
    }

    var trashedItems: [URL] { trashed.withLock { $0 } }

    func trashItem(at url: URL) throws -> URL {
        let destination = folder.appending(component: UUID().uuidString + "-" + url.lastPathComponent) // posix-name: on-disk name of the trashed item
        try FileManager.default.moveItem(at: url, to: destination)
        trashed.withLock { $0.append(destination) }
        return destination
    }
}

/// Previous Versions ▸ Restore To… and the undo of a restore go through ExplorerSystem's
/// `FileVersionService` (NAV-G001): names are display names (a "/" in them is a ":" on disk),
/// replaced items go to the service's injected trash, and Properties calls no file-system API
/// itself.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct VersionRestoreTests {
    /// A version of `AC:DC.txt` (display name "AC/DC.txt") whose contents are "old".
    private func scene() throws -> (temp: TemporaryDirectory, folder: URL, current: URL, version: FileVersion, trash: RecordingFolderTrash) {
        let temp = try TemporaryDirectory(prefix: "VersionRestoreTests")
        let folder = try temp.createFolder("Restore")
        let current = try temp.createFile("Restore/AC:DC.txt", contents: "current")
        let content = try temp.createFile("Versions/old.txt", contents: "old")
        let trash = RecordingFolderTrash(folder: try temp.createFolder("Trash"))
        let version = FileVersion(id: "v1", itemURL: current, name: "AC/DC.txt", modificationDate: Date(timeIntervalSinceReferenceDate: 800_000_000),
                                  size: 3, source: .document(identifier: Data([1])), contentURL: content)
        return (temp, folder, current, version, trash)
    }

    private func dataSource(trash: RecordingFolderTrash, temp: TemporaryDirectory) -> LivePropertiesDataSource {
        let versions = FileVersionService(trash: trash, sessionTemporaryDirectory: temp.url("Session"))
        return LivePropertiesDataSource(fileSystem: FileSystemService(), versions: versions, computerName: "Test Mac")
    }

    @Test func restoreToReplacesTheItemOfTheDisplayNameThroughTheServicesTrash() async throws {
        let (temp, folder, current, version, trash) = try scene()
        let source = dataSource(trash: trash, temp: temp)
        let restored = try await source.restore(version, to: folder, name: "AC/DC.txt", replacing: true)
        #expect(restored.lastPathComponent == "AC:DC.txt", "the display name's “/” is a “:” on disk") // posix-name: assertion on the on-disk name
        #expect(try String(contentsOf: restored, encoding: .utf8) == "old")
        #expect(trash.trashedItems.count == 1, "the replaced item went to the injected trash")
        let replaced = try #require(trash.trashedItems.first)
        #expect(try String(contentsOf: replaced, encoding: .utf8) == "current")
        #expect(!FileManager.default.fileExists(atPath: folder.appending(component: "AC").path), "no nested “AC/DC.txt” path is built") // posix-name: the wrong nested path
        _ = current

        // Undo puts the replaced item back.
        try await source.undoRestore(of: restored, replacedVersion: replaced)
        #expect(try String(contentsOf: restored, encoding: .utf8) == "current")
    }

    @Test func restoreToKeepsBothUnderTheNumberedDisplayName() async throws {
        let (temp, folder, _, version, trash) = try scene()
        let source = dataSource(trash: trash, temp: temp)
        let copy = try await source.restore(version, to: folder, name: "AC/DC (2).txt", replacing: false)
        #expect(copy.lastPathComponent == "AC:DC (2).txt") // posix-name: assertion on the on-disk name
        #expect(try String(contentsOf: copy, encoding: .utf8) == "old")
        #expect(trash.trashedItems.isEmpty, "keeping both trashes nothing")
        let error = await #expect(throws: ExplorerError.self, "a taken name is reported, not overwritten") {
            _ = try await source.restore(version, to: folder, name: "AC/DC.txt", replacing: false)
        }
        #expect(error?.kind == .alreadyExists)
    }

    @Test func theKeepBothNameProbesTheOnDiskName() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/AC:DC.txt")
        fixture.file("Restored/AC:DC.txt")
        let target = fixture.folder("Restored")
        fixture.dataSource.setVersions(FileVersionList(itemURL: url, versions: [], notes: []), for: url)
        let controller = try await fixture.open([url], tab: .previousVersions)
        let tab = try #require(controller.tab(.previousVersions) as? PreviousVersionsTab)
        await tab.pendingLoad?.value
        let name = await tab.keepBothName(for: "AC/DC.txt", in: target)
        #expect(name != "AC/DC.txt", "the existing “AC:DC.txt” is found under its display name")
        #expect(name.hasPrefix("AC/DC") && name.hasSuffix(".txt"), "the numbered name is a display name too: \(name)")
        fixture.file("Restored/" + FileNameCodec.posix(fromDisplay: name))
        let next = await tab.keepBothName(for: "AC/DC.txt", in: target)
        #expect(next != name, "the next free number follows")
    }
}
