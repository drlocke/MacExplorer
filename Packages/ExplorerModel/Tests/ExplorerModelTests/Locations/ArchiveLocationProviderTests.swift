import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// DEV-078, DEV-079, DEV-091: browsing archives as folders.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct ArchiveLocationProviderTests {
    static let modified = Date(timeIntervalSinceReferenceDate: 780_000_000)

    private func fixture(settings: [String: SettingValue] = [:]) async throws -> (ModelFixture, URL) {
        var archive: URL?
        let fixture = try await ModelFixture.make(settings: settings) { fakes, root in
            let url = URL(filePath: root + "/Users/alex/Downloads/Archive.zip")
            archive = url
            fakes.fileSystem.addFile(url.modelPath, size: 4_096)
            fakes.archiveListing.setEntries([
                ArchiveEntry(path: "readme.txt", size: 1_000, compressedSize: 400, dateModified: Self.modified, compressionMethod: "Deflate"),
                ArchiveEntry(path: "stored.bin", size: 100, compressedSize: 100, dateModified: Self.modified, compressionMethod: "Stored"),
                ArchiveEntry(path: "sub/deep/file.pdf", size: 2_000, compressedSize: 1_500, isEncrypted: true),
                ArchiveEntry(path: "__MACOSX/._readme.txt", size: 10),
                ArchiveEntry(path: "._stored.bin", size: 10),
            ], of: url)
        }
        return (fixture, try #require(archive))
    }

    @Test func theArchiveRootListsEntriesAndImpliedFolders() async throws {
        let (fixture, archive) = try await fixture()
        let tab = try await fixture.open(.archive(archiveURL: archive, innerPath: ""))
        #expect(fixture.names(of: tab) == ["readme.txt", "stored.bin", "sub"])
        let sub = try #require(fixture.items(of: tab).first { $0.name == "sub" })
        #expect(sub.kind == .archiveFolder && sub.archivePath == "sub")
        let readme = try #require(fixture.items(of: tab).first { $0.name == "readme.txt" })
        #expect(readme.kind == .archiveEntry && readme.url.modelPath == archive.modelPath)
        #expect(tab.capabilities.viewTemplate == .archive)
        #expect(!tab.capabilities.canPaste && !tab.capabilities.canCreateItems && tab.capabilities.dropBehavior == .refuse)
    }

    @Test func innerFoldersNavigateAndBreadcrumbsContinueInside() async throws {
        let (fixture, archive) = try await fixture()
        let tab = try await fixture.open(.archive(archiveURL: archive, innerPath: "sub"))
        #expect(fixture.names(of: tab) == ["deep"])
        let deep = try #require(fixture.items(of: tab).first)
        #expect(fixture.app.openIntents.intent(for: deep, gesture: .primary) == .navigate(.archive(archiveURL: archive, innerPath: "sub/deep"), selecting: []))
        _ = await tab.navigate(to: .archive(archiveURL: archive, innerPath: "sub/deep"))
        try await fixture.waitForItems(of: tab) { $0.map(\.name) == ["file.pdf"] }
        let crumbs = BreadcrumbModel(location: tab.location, context: fixture.app.breadcrumbContext).segments.map(\.title)
        #expect(crumbs.suffix(3) == ["Archive.zip", "sub", "deep"])
        #expect(fixture.fakes.archiveListing.listingCount == 1, "the parsed tree is cached per archive version")
    }

    // MARK: Archives that are only in the cloud (DEV-067)

    @Test func aCloudOnlyArchiveIsNotListedByItself() async throws {
        let (fixture, archive) = try await fixture()
        fixture.fileSystem.addFile(archive.modelPath, size: 4_096, flags: .dataless)
        await #expect(throws: ExplorerError.self) { _ = try await fixture.app.archiveTrees.tree(of: archive) }
        #expect(fixture.fakes.archiveListing.listingCount == 0)
        #expect(fixture.fakes.cloud.requestedDownloads.isEmpty)
    }

    @Test func openingACloudOnlyArchiveDownloadsItFirst() async throws {
        let (fixture, archive) = try await fixture()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let fileSystem = fixture.fileSystem
        let item = fileSystem.addFile(archive.modelPath, size: 4_096, flags: .dataless)
        fixture.fakes.cloud.onDownloadRequest = { url in fileSystem.addFile(url.path(percentEncoded: false), size: 4_096) }
        await fixture.app.openIntents.open([item], in: tab)
        #expect(fixture.fakes.cloud.requestedDownloads.map(\.modelPath) == [archive.modelPath])
        try await fixture.waitForItems(of: tab) { $0.map(\.name) == ["readme.txt", "stored.bin", "sub"] }
    }

    @Test func macMetadataIsHiddenUnlessTheSettingIsOff() async throws {
        let (fixture, archive) = try await fixture()
        let tab = try await fixture.open(.archive(archiveURL: archive, innerPath: ""))
        #expect(!fixture.names(of: tab).contains("__MACOSX") && !fixture.names(of: tab).contains("._stored.bin"))
        let (visible, visibleArchive) = try await self.fixture(settings: [AppSettings.Keys.filesArchivesHideMacMetadata.name: .bool(false)])
        let shown = try await visible.open(.archive(archiveURL: visibleArchive, innerPath: ""))
        #expect(visible.names(of: shown).contains("__MACOSX"))
    }

    @Test func missingInnerFoldersAreUnavailable() async throws {
        let (fixture, archive) = try await fixture()
        let tab = try await fixture.open(.archive(archiveURL: archive, innerPath: "nothing/here"))
        guard case .failed(let failure)? = tab.directory?.loadState else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.kind == .unavailable(remountURL: nil))
    }

    @Test func aChangedArchiveIsListedAgain() async throws {
        let (fixture, archive) = try await fixture()
        let tab = try await fixture.open(.archive(archiveURL: archive, innerPath: ""))
        fixture.fakes.archiveListing.setEntries([ArchiveEntry(path: "new.txt", size: 1)], of: archive)
        fixture.fileSystem.addFile(archive.modelPath, size: 8_192, modified: Date(timeIntervalSinceReferenceDate: 790_000_000))
        try await eventuallyOnMain("watching the folder") { fixture.fakes.watcher.contentSubscriptionCount(for: archive.deletingLastPathComponent().modelPath) > 0 }
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(modified: [archive]), in: archive.deletingLastPathComponent().modelPath)
        try await fixture.advance(until: "the new listing") { fixture.items(of: tab).map(\.name) == ["new.txt"] }
    }

    @Test func archivesOpenAsFoldersOrWithArchiveUtility() async throws {
        let (fixture, archive) = try await fixture()
        let file = FileItem(url: archive, kind: .file)
        #expect(fixture.app.openIntents.intent(for: file, gesture: .primary) == .navigate(.archive(archiveURL: archive, innerPath: ""), selecting: []))
        try await fixture.set(.archiveUtility, for: AppSettings.Keys.filesArchivesOpen)
        #expect(fixture.app.openIntents.intent(for: file, gesture: .primary) == .openFiles([archive]))
    }
}
