import Foundation
import Testing
@testable import ExplorerTestSupport

struct TemporaryDirectoryTests {
    @Test func createsTreeAndRemovesItOnDeinit() throws {
        var root: URL?
        do {
            let directory = try TemporaryDirectory()
            root = directory.url
            try directory.createTree(["Docs/": "", "Docs/a.txt": "A", "b.md": "# B"])
            try directory.createSymlink("link", to: "b.md")
            #expect(try directory.listing() == ["Docs/", "Docs/a.txt", "b.md", "link"])
            #expect(try directory.contents(of: "Docs/a.txt") == "A")
        }
        #expect(FileManager.default.fileExists(atPath: root!.path) == false)
    }

    @Test func lockedItemsAreRemovedToo() throws {
        var root: URL?
        do {
            let directory = try TemporaryDirectory()
            root = directory.url
            try directory.createFile("locked.txt", contents: "x")
            try directory.setLocked("locked.txt")
        }
        #expect(FileManager.default.fileExists(atPath: root!.path) == false)
    }

    @Test func aliasResolvesToTarget() throws {
        let directory = try TemporaryDirectory()
        let target = try directory.createFile("target.txt", contents: "t")
        let alias = try directory.createAlias("alias", to: target)
        let resolved = try URL(resolvingAliasFileAt: alias)
        #expect(resolved.resolvingSymlinksInPath().path == target.path)
    }

    @Test func fixturesAreReadable() throws {
        let directory = try TemporaryDirectory()
        let jpeg = try Fixtures.writeImage(to: directory.url("photo.jpg"), type: .jpeg)
        let pdf = try Fixtures.writePDF(to: directory.url("doc.pdf"), pages: 3)
        try directory.createTree(["src/a.txt": "a", "src/sub/b.txt": "b"])
        let zip = try Fixtures.writeZip(of: directory.url("src"), to: directory.url("src.zip"))
        let sevenZip = try Fixtures.writeArchive(of: directory.url("src"), to: directory.url("src.7z"))
        for url in [jpeg, pdf, zip, sevenZip] {
            #expect(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 > 0)
        }
    }

    @Test func eventuallyWaitsForCondition() async throws {
        let start = ContinuousClock.now
        try await eventually { ContinuousClock.now - start > .milliseconds(50) }
        await #expect(throws: EventuallyTimeoutError.self) {
            try await eventually(timeout: .milliseconds(50)) { false }
        }
    }
}
