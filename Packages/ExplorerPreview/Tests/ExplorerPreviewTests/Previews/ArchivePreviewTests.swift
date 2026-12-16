import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// PANE-093: archive contents through the injected `ArchiveListing`.
@Suite(.timeLimit(.minutes(3)))
struct ArchivePreviewTests {
    static let contents = ArchiveContents(archiveURL: URL(fileURLWithPath: "/tmp/fixture.zip"), format: .zip, entries: [
        ArchiveEntry(path: "docs/readme.txt", size: 1_000, compressedSize: 400, dateModified: Date(timeIntervalSince1970: 1_000_000)),
        ArchiveEntry(path: "docs/img/logo.png", size: 2_000, compressedSize: 1_900),
        ArchiveEntry(path: "a.txt", size: 500, compressedSize: 100),
    ])

    @Test func zipWithThreeFilesInTwoFoldersShowsTheTreeAndTotals() async throws {
        let provider = ArchivePreviewProvider(listing: FakeArchiveListing(contents: Self.contents))
        let item = PreviewItem(url: URL(fileURLWithPath: "/tmp/fixture.zip"))
        #expect(provider.canPreview(item))
        let content = try #require(try await provider.prepare(item, context: PreviewContext()) as? ArchivePreviewContent)
        // Folders first, then files, in natural order.
        #expect(content.root.children.map(\.name) == ["docs", "a.txt"])
        let docs = try #require(content.root.child("docs"))
        #expect(docs.isDirectory)
        #expect(docs.children.map(\.name) == ["img", "readme.txt"])
        #expect(docs.child("img")?.child("logo.png")?.size == 2_000)
        #expect(content.itemCount == 5)
        #expect(content.uncompressedSize == 3_500)
        #expect(content.compressedSize == 2_400)
        let sizes = SizeFormatter(locale: Locale(identifier: "en_US"))
        // Size units are localized too, so the expected sizes are formatted in the same language.
        LocalizationOverride.withLanguage("en") {
            #expect(content.totalsText(sizeFormatter: sizes)
                == "5 items, \(sizes.string(fromByteCount: 3_500)) (compressed \(sizes.string(fromByteCount: 2_400)))")
        }
        let german = SizeFormatter(locale: Locale(identifier: "de_DE"))
        LocalizationOverride.withLanguage("de") {
            #expect(content.totalsText(sizeFormatter: german)
                == "5 Objekte, \(german.string(fromByteCount: 3_500)) (komprimiert \(german.string(fromByteCount: 2_400)))")
        }
    }

    @Test func totalsWithoutCompressedSizes() async throws {
        let contents = ArchiveContents(archiveURL: URL(fileURLWithPath: "/tmp/a.tar"), format: .tar, entries: [ArchiveEntry(path: "x", size: 10)])
        let content = try #require(try await ArchivePreviewProvider(listing: FakeArchiveListing(contents: contents))
            .prepare(PreviewItem(url: URL(fileURLWithPath: "/tmp/a.tar")), context: PreviewContext()) as? ArchivePreviewContent)
        let sizes = SizeFormatter(locale: Locale(identifier: "en_US"))
        LocalizationOverride.withLanguage("en") {
            #expect(content.totalsText(sizeFormatter: sizes) == "1 item, 10 bytes")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(content.totalsText(sizeFormatter: SizeFormatter(locale: Locale(identifier: "de_DE"))) == "1 Objekt, 10 Bytes")
        }
    }

    @Test func encryptedEntriesAreMarked() async throws {
        let contents = ArchiveContents(archiveURL: URL(fileURLWithPath: "/tmp/s.zip"), format: .zip,
                                       entries: [ArchiveEntry(path: "secret.txt", size: 1, isEncrypted: true)])
        let content = try #require(try await ArchivePreviewProvider(listing: FakeArchiveListing(contents: contents))
            .prepare(PreviewItem(url: URL(fileURLWithPath: "/tmp/s.zip")), context: PreviewContext()) as? ArchivePreviewContent)
        #expect(content.hasEncryptedEntries)
        #expect(content.root.child("secret.txt")?.isEncrypted == true)
    }

    @Test func encryptedNamesShowTheMessage() async throws {
        let listing = FakeArchiveListing(error: ExplorerError(.archiveError(.encryptionUnsupported)))
        let content = try #require(try await ArchivePreviewProvider(listing: listing)
            .prepare(PreviewItem(url: URL(fileURLWithPath: "/tmp/s.7z")), context: PreviewContext()) as? ArchivePreviewContent)
        #expect(content.hasEncryptedNames)
    }

    @Test func listingFailuresBecomeErrors() async {
        let listing = FakeArchiveListing(error: ExplorerError(.archiveError(.corrupt)))
        await #expect(throws: PreviewError.self) {
            _ = try await ArchivePreviewProvider(listing: listing).prepare(PreviewItem(url: URL(fileURLWithPath: "/tmp/x.zip")), context: PreviewContext())
        }
    }

    @Test(arguments: ["a.zip", "a.7z", "a.rar", "a.tar", "a.tar.gz", "a.tgz", "a.tar.bz2", "a.tar.xz", "a.iso"])
    func archiveFormatsArePreviewed(name: String) {
        #expect(ArchivePreviewProvider(listing: FakeArchiveListing()).canPreview(PreviewItem(url: URL(fileURLWithPath: "/tmp/\(name)"))))
    }

    @Test func singleFileCompressionIsNotAnArchive() {
        #expect(!ArchivePreviewProvider(listing: FakeArchiveListing()).canPreview(PreviewItem(url: URL(fileURLWithPath: "/tmp/a.gz"))))
    }
}

@Suite(.timeLimit(.minutes(3)))
@MainActor
struct ArchivePreviewViewTests {
    @Test func extractAllOpensTheExtractDialog() async throws {
        let registry = PreviewProviderRegistry(providers: [ArchivePreviewProvider(listing: FakeArchiveListing(contents: ArchivePreviewTests.contents))])
        let pane = PreviewPaneViewController(registry: registry, conditions: .testing())
        let delegate = RecordingPaneDelegate()
        pane.delegate = delegate
        _ = ViewTesting.window(for: pane)
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("fixture.zip", contents: "zip")
        pane.show(.single(await PreviewItem.file(url)))
        await pane.waitForRender()
        let controller = try #require(pane.contentController as? ArchivePreviewViewController)
        #expect(controller.outlineView.numberOfRows == 2)
        controller.outlineView.expandItem(nil, expandChildren: true)
        #expect(controller.outlineView.numberOfRows == 5)
        controller.extractButton.performClick(nil)
        #expect(delegate.extracted == [url])
    }
}
