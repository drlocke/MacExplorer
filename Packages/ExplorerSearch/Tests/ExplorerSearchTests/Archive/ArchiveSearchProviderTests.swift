import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSearch

/// Search inside archives (SRCH-017, SRCH-068) and the fallback lister (D-53).
@Suite(.timeLimit(.minutes(3)))
struct ArchiveSearchProviderTests {
    let directory: TemporaryDirectory

    init() throws {
        directory = try TemporaryDirectory()
    }

    func matcher(_ query: String, settings: SearchSettings = SearchSettings()) -> SearchMatcher {
        SearchMatcher(query: TestSupport.parse(query), settings: settings)
    }

    func makeSource() throws -> URL {
        try directory.createFile("src/sub/invoice.pdf", contents: "pdf")
        try directory.createFile("src/readme.txt", contents: "hello")
        try directory.createFile("src/.hidden", contents: "x")
        return directory.url("src")
    }

    @Test(arguments: ["archive.zip", "archive.tar.gz", "archive.7z", "archive.tar"])
    func entriesMatchByNameWithTheArchiveFolder(_ name: String) async throws {
        let source = try makeSource()
        let archive = directory.url(name)
        if name.hasSuffix(".zip") {
            try Fixtures.writeZip(of: source, to: archive)
        } else {
            try Fixtures.writeArchive(of: source, to: archive)
        }
        let provider = ArchiveSearchProvider(listing: FallbackArchiveLister())
        guard case .hits(let hits) = await provider.search(archive, matcher: matcher("invoice"), showsHiddenItems: false) else {
            Issue.record("\(name) was skipped")
            return
        }
        #expect(hits.map(\.item.name) == ["invoice.pdf"])
        let hit = try #require(hits.first)
        #expect(hit.item.kind == .archiveEntry)
        #expect(hit.item.url == archive)
        #expect(hit.item.archivePath == "sub/invoice.pdf")
        #expect(hit.item.extra[.folder] == .string("\(name)/sub"))
        #expect(hit.item.id.rawValue == "archive:" + archive.path + "#sub/invoice.pdf")
        #expect(hit.sources == [.archive])
        #expect(hit.item.size == 3)
    }

    @Test func extensionsSizesAndFoldersMatchThroughTheEvaluator() async throws {
        let source = try makeSource()
        let archive = try Fixtures.writeZip(of: source, to: directory.url("a.zip"))
        let provider = ArchiveSearchProvider(listing: FallbackArchiveLister())
        guard case .hits(let pdfs) = await provider.search(archive, matcher: matcher("ext:pdf"), showsHiddenItems: false),
              case .hits(let small) = await provider.search(archive, matcher: matcher("size:<4"), showsHiddenItems: false),
              case .hits(let folders) = await provider.search(archive, matcher: matcher("kind:folder"), showsHiddenItems: false),
              case .hits(let hidden) = await provider.search(archive, matcher: matcher(""), showsHiddenItems: true),
              case .hits(let inner) = await provider.search(archive, innerPath: "sub", matcher: matcher(""), showsHiddenItems: false) else {
            Issue.record("skipped")
            return
        }
        #expect(pdfs.map(\.item.name) == ["invoice.pdf"])
        #expect(small.map(\.item.name) == ["invoice.pdf"])
        #expect(folders.map(\.item.name) == ["sub"])
        #expect(hidden.map(\.item.name).contains(".hidden"))
        #expect(inner.map(\.item.name) == ["invoice.pdf"])
    }

    @Test func tooManyEntriesEncryptedNamesAndBombsAreSkipped() async throws {
        let many = directory.url("many.zip")
        let encrypted = directory.url("secret.7z")
        let bomb = directory.url("bomb.zip")
        let entries = (0...100_000).map { ArchiveEntry(path: "f\($0).txt", size: 1, compressedSize: 1) }
        let listing = FakeArchiveListing(contentsByPath: [
            many.path: ArchiveContents(archiveURL: many, format: .zip, entries: entries),
            encrypted.path: ArchiveContents(archiveURL: encrypted, format: .sevenZip, entries: [], hasEncryptedNames: true),
            bomb.path: ArchiveContents(archiveURL: bomb, format: .zip, entries: [ArchiveEntry(path: "big.bin", size: 5_000_000_000, compressedSize: 1_000)]),
        ])
        let provider = ArchiveSearchProvider(listing: listing)
        for (url, reason) in [(many, SkippedArchiveReason.tooManyEntries), (encrypted, .encrypted), (bomb, .suspiciousCompressionRatio)] {
            guard case .skipped(let skipped) = await provider.search(url, matcher: matcher("f1"), showsHiddenItems: false) else {
                Issue.record("\(url.lastPathComponent) was searched")
                continue
            }
            #expect(skipped.reason == reason)
            #expect(skipped.url == url)
        }
        guard case .skipped(let unreadable) = await provider.search(directory.url("missing.zip"), matcher: matcher("x"), showsHiddenItems: false) else {
            Issue.record("missing archive searched")
            return
        }
        #expect(unreadable.reason == .unreadable)
        let summary = SearchSummary(skippedArchives: [unreadable])
        #expect(LocalizationOverride.withLanguage("en") { summary.skippedArchivesMessage } == "Some archives couldn’t be searched.")
        #expect(LocalizationOverride.withLanguage("de") { summary.skippedArchivesMessage } == "Einige Archive konnten nicht durchsucht werden.")
    }

    @Test func cloudOnlyArchivesAreSkippedAndSaySo() async {
        let archive = directory.url("cloud.zip")
        let provider = ArchiveSearchProvider(listing: FakeArchiveListing(contentsByPath: [:], error: ExplorerError(.notDownloaded, url: archive)))
        guard case .skipped(let skipped) = await provider.search(archive, matcher: matcher("x"), showsHiddenItems: false) else {
            Issue.record("the archive was searched")
            return
        }
        #expect(skipped == SkippedArchive(url: archive, reason: .cloudOnly))
        #expect(LocalizationOverride.withLanguage("en") { skipped.reason.localizedDescription } == "The item is stored only in the cloud.")
    }

    @Test func impliedFoldersAndAppleDoubleEntries() {
        let archive = URL(fileURLWithPath: "/x/a.zip")
        let contents = ArchiveContents(archiveURL: archive, format: .zip, entries: [
            ArchiveEntry(path: "a/b/c.txt", size: 1), ArchiveEntry(path: "__MACOSX/a/._c.txt", size: 1), ArchiveEntry(path: "d/", isDirectory: true),
        ])
        let items = ArchiveSearchProvider.items(of: contents)
        #expect(items.map(\.archivePath) == ["a", "a/b", "a/b/c.txt", "d"])
        #expect(items.first { $0.archivePath == "a/b" }?.kind == .archiveFolder)
        #expect(items.first { $0.archivePath == "a/b/c.txt" }?.extra[.folder] == .string("a.zip/a/b"))
        #expect(ArchiveSearchProvider.items(of: contents, innerPath: "a", recursive: false).map(\.archivePath) == ["a/b"])
    }

    @Test func officeDocumentsAreNotArchives() {
        #expect(ArchiveSearchProvider.isSearchableArchive(FileItem(url: URL(fileURLWithPath: "/a/b.zip"), kind: .file)))
        #expect(ArchiveSearchProvider.isSearchableArchive(FileItem(url: URL(fileURLWithPath: "/a/b.tar.gz"), kind: .file)))
        #expect(!ArchiveSearchProvider.isSearchableArchive(FileItem(url: URL(fileURLWithPath: "/a/b.docx"), kind: .file)))
        #expect(!ArchiveSearchProvider.isSearchableArchive(FileItem(url: URL(fileURLWithPath: "/a/b.txt"), kind: .file)))
        #expect(!ArchiveSearchProvider.isSearchableArchive(FileItem(url: URL(fileURLWithPath: "/a/b.zip"), kind: .folder)))
    }
}

@Suite(.timeLimit(.minutes(3)))
struct FallbackArchiveListerTests {
    @Test func zipListingHasCompressedSizesAndMethods() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("src/big.txt", contents: String(repeating: "abc", count: 10_000))
        let archive = try Fixtures.writeZip(of: directory.url("src"), to: directory.url("a.zip"))
        let contents = try await FallbackArchiveLister().contents(of: archive, password: nil)
        let entry = try #require(contents.entries.first { $0.name == "big.txt" })
        #expect(entry.size == 30_000)
        #expect((entry.compressedSize ?? 0) < 30_000)
        #expect(entry.compressionMethod == "Deflate")
        #expect(contents.format == .zip)
        var data = Data()
        for try await chunk in FallbackArchiveLister().entryData("big.txt", in: archive, password: nil, maximumSize: nil) { data += chunk }
        #expect(data.count == 30_000)
    }

    @Test func mtreeListingOfOtherFormats() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("src/a b/ä.txt", contents: "12345")
        let archive = try Fixtures.writeArchive(of: directory.url("src"), to: directory.url("a.tar.gz"))
        let contents = try await FallbackArchiveLister().contents(of: archive, password: nil)
        let file = try #require(contents.entries.first { $0.name.precomposedStringWithCanonicalMapping == "ä.txt" })
        #expect(file.parentPath == "a b")
        #expect(file.size == 5)
        #expect(contents.entries.contains { $0.path == "a b" && $0.isDirectory })
        var data = Data()
        for try await chunk in FallbackArchiveLister().entryData(file.path, in: archive, password: nil, maximumSize: nil) { data += chunk }
        #expect(String(decoding: data, as: UTF8.self) == "12345")
    }

    @Test func mtreeParsing() {
        let entries = FallbackArchiveLister.parseMtree("""
        #mtree
        . time=1.0 type=dir
        ./a\\040b time=1790413161.5 type=dir
        ./a\\040b/f\\303\\244.txt time=1790413161.25 type=file size=6
        ./link time=1.0 type=link link=target\\040x
        """)
        #expect(entries.map(\.path) == ["a b", "a b/fä.txt", "link"])
        #expect(entries[1].size == 6)
        #expect(entries[1].dateModified == Date(timeIntervalSince1970: 1_790_413_161.25))
        #expect(entries[2].isSymbolicLink && entries[2].linkTarget == "target x")
        #expect(FallbackArchiveLister.unescapeMtree(#"a\\b"#) == #"a\b"#)
    }

    @Test func failuresAndEncryptionFromTar() async throws {
        let archive = URL(fileURLWithPath: "/x/secret.7z")
        let encrypted = FallbackArchiveLister(runner: FakeProcessRunner { _ in ProcessResult(exitStatus: 1, standardError: Data("tar: The archive header is encrypted, but currently not supported".utf8)) })
        let contents = try await encrypted.contents(of: archive, password: nil)
        #expect(contents.hasEncryptedNames)
        let broken = FallbackArchiveLister(runner: FakeProcessRunner { _ in ProcessResult(exitStatus: 1, standardError: Data("tar: Unrecognized archive format".utf8)) })
        await #expect(throws: ExplorerError.self) { _ = try await broken.contents(of: archive, password: nil) }
    }
}

struct ZipReaderTests {
    @Test func readsStoredAndDeflatedEntries() throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("src/a.txt", contents: String(repeating: "zip ", count: 1_000))
        try directory.createFile("src/dir/b.txt", contents: "b")
        let archive = try Fixtures.writeZip(of: directory.url("src"), to: directory.url("a.zip"))
        #expect(ZipReader.isZip(archive))
        let reader = try ZipReader(url: archive)
        #expect(reader.entry("a.txt") != nil)
        #expect(reader.data(at: "a.txt").map { String(decoding: $0, as: UTF8.self) } == String(repeating: "zip ", count: 1_000))
        #expect(reader.data(at: "dir/b.txt") == Data("b".utf8))
        #expect(reader.data(at: "missing") == nil)
        #expect(throws: (any Error).self) { _ = try reader.data(of: try #require(reader.entry("a.txt")), maximumSize: 10) }
        #expect(throws: (any Error).self) { _ = try ZipReader(url: try directory.createFile("plain.txt", contents: "not a zip")) }
        #expect(!ZipReader.isZip(directory.url("plain.txt")))
    }
}

struct XMLTextTests {
    @Test func textFieldsAndElements() {
        let text = XMLText.text(of: Data(#"<w:document xmlns:w="w"><w:p><w:r><w:t>Hello</w:t></w:r><w:r><w:t> world</w:t></w:r></w:p><w:p><w:t>Next</w:t></w:p><w:x>skip</w:x></w:document>"#.utf8), elements: ["w:t"])
        #expect(text.contains("Hello world"))
        #expect(text.contains("Next"))
        #expect(!text.contains("skip"))
        let fields = XMLText.simpleFields(of: Data("<root><a>1</a><b>two</b><b>three</b></root>".utf8))
        #expect(fields["a"] == ["1"] && fields["b"] == ["two", "three"])
        let nested = XMLText.simpleFields(of: Data("<doc><meta><t>x</t></meta></doc>".utf8), below: "meta")
        #expect(nested["t"] == ["x"])
        let elements = XMLText.elements(of: Data(#"<p><property name="A"><vt:i4>3</vt:i4></property></p>"#.utf8), named: ["property"])
        #expect(elements.first?.attributes["name"] == "A")
        #expect(elements.first?.attributes["__valueType"] == "i4")
        #expect(elements.first?.text == "3")
        #expect(OfficeDocumentReader.isoDuration("PT1H2M3S") == 3_723)
        #expect(OfficeDocumentReader.isoDuration("P1D") == 86_400)
        #expect(OfficeDocumentReader.isoDuration("bad") == nil)
    }
}
