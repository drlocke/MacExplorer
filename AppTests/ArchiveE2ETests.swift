import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The temporary copies of archive entries (DEV-078): Quick Look and the preview pane read
    /// entries from copies below `NSTemporaryDirectory()/MacExplorer/archives`; the app removes
    /// them when it quits and again at the next launch.
    @Suite(.timeLimit(.minutes(2))) struct ArchiveE2ETests {
        /// A store on a private root with one archive's extracted entries (read-only, as the
        /// preview copies are).
        func populatedStore(in directory: TemporaryDirectory) throws -> ArchiveTemporaryStore {
            let store = ArchiveTemporaryStore(root: directory.url.appending(component: "archives", directoryHint: .isDirectory))
            let archive = directory.url.appending(component: "Archive.zip")
            try Data("PK".utf8).write(to: archive)
            let folder = try store.directory(for: archive)
            let entry = folder.appending(components: "sub", "report.txt")
            try FileManager.default.createDirectory(at: entry.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("entry".utf8).write(to: entry)
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: entry.path)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: entry.deletingLastPathComponent().path)
            #expect(FileManager.default.fileExists(atPath: entry.path))
            return store
        }

        @Test func theCopiesAreRemovedAtQuit() throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerArchives")
            let store = try populatedStore(in: directory)
            #expect(AppDelegate.removeArchiveCopiesBeforeExit(store: store), "done within the quit's two seconds")
            #expect(!FileManager.default.fileExists(atPath: store.root.path), "read-only copies are removed too")
        }

        @Test func theCopiesAreRemovedAtTheNextLaunch() async throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerArchives")
            let store = try populatedStore(in: directory)
            await AppDelegate.removeArchiveCopies(store: store)
            #expect(!FileManager.default.fileExists(atPath: store.root.path))
            // Nothing to remove is fine too.
            await AppDelegate.removeArchiveCopies(store: store)
            #expect(AppDelegate.removeArchiveCopiesBeforeExit(store: store))
        }

        @Test func theAppUsesTheSharedTemporaryFolder() {
            let root = ArchiveTemporaryStore.shared.root.standardizedFileURL.path
            #expect(root.hasPrefix(URL(fileURLWithPath: NSTemporaryDirectory()).standardizedFileURL.path))
            #expect(root.hasSuffix("/MacExplorer/archives"))
        }
    }
}
