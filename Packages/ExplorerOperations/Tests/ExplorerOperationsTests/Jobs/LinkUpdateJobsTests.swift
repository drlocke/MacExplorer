import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Pointing links at something else under the same name: Fix Alias (DEV-177, DEV-178), the
/// editable Target of a symbolic link (PANE-154) and the URL of an Internet shortcut (PANE-158).
@Suite(.timeLimit(.minutes(3)))
struct LinkUpdateJobsTests {
    /// Runs the inverse steps of an outcome's undo record through ``WriterUndo`` (what the
    /// engine's `UndoExecutor` does with the injected metadata restorer).
    func undo(_ outcome: OperationOutcome) async throws {
        let record = try #require(outcome.undo)
        #expect(record.action == .changeProperties)
        for step in record.inverseSteps {
            guard case .restoreMetadata(let state, let values) = step else { continue }
            #expect(values.keys.allSatisfy { WriterUndo.handles($0) })
            let job = try #require(WriterUndo.restorationJob(values: values, at: URL(fileURLWithPath: state.path),
                                                             dependencies: .init(passwords: ArchivePasswordStore())))
            let result = try await job.run(in: WriterTestContext())
            #expect(result.failures.isEmpty)
        }
    }

    static func setTag(_ name: String, on url: URL) throws {
        let data = FinderTag.userTagsAttribute(for: [FinderTag(name: name, color: .red)])
        let status = data.withUnsafeBytes { setxattr(url.path, FinderTag.userTagsAttributeName, $0.baseAddress, data.count, 0, XATTR_NOFOLLOW) }
        guard status == 0 else { throw ExplorerError.posix(errno, url: url) }
    }

    static func tags(of url: URL) -> [FinderTag] {
        let size = getxattr(url.path, FinderTag.userTagsAttributeName, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return [] }
        var data = Data(count: size)
        _ = data.withUnsafeMutableBytes { getxattr(url.path, FinderTag.userTagsAttributeName, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        return FinderTag.tags(fromUserTagsAttribute: data)
    }

    static func resolved(_ alias: URL) throws -> String {
        try URL(resolvingAliasFileAt: alias, options: [.withoutUI, .withoutMounting]).resolvingSymlinksInPath().path
    }

    // MARK: Fix Alias (DEV-177, DEV-178)

    @Test func fixAliasPointsTheAliasAtTheNewOriginalAndUndoRestoresTheOldOne() async throws {
        let directory = try TemporaryDirectory()
        let old = try directory.createFile("Old/Report.txt", contents: "old")
        let new = try directory.createFile("New/Report 2.txt", contents: "new")
        let alias = try directory.createAlias("Report alias", to: old)
        try Self.setTag("Work", on: alias)
        let created = try #require(try alias.resourceValues(forKeys: [.creationDateKey]).creationDate)
        #expect(try Self.resolved(alias) == old.resolvingSymlinksInPath().path)

        let job = ReplaceAliasJob(alias: alias, newTarget: new)
        #expect(job.newTarget == new)
        #expect(job.kind == .writeProperties)
        let outcome = try await job.run(in: WriterTestContext())
        #expect(outcome.affectedItems == [alias])
        #expect(outcome.failures.isEmpty)
        #expect(try Self.resolved(alias) == new.resolvingSymlinksInPath().path)
        // The alias keeps its name, its tags, its alias flag and its creation date; no temporary
        // file is left behind.
        var fresh = alias
        fresh.removeAllCachedResourceValues()
        let values = try fresh.resourceValues(forKeys: [.isAliasFileKey, .creationDateKey])
        #expect(values.isAliasFile == true)
        #expect(values.creationDate == created)
        #expect(Self.tags(of: alias) == [FinderTag(name: "Work", color: .red)])
        #expect(try directory.listing().filter { $0.contains(".mx-") }.isEmpty)

        try await undo(outcome)
        #expect(try Self.resolved(alias) == old.resolvingSymlinksInPath().path)
        #expect(Self.tags(of: alias) == [FinderTag(name: "Work", color: .red)])
    }

    static func birthTime(of url: URL) throws -> timespec {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw ExplorerError.posix(errno, url: url) }
        return info.st_birthtimespec
    }

    /// The rewritten file keeps its creation time to the nanosecond (a `Date` round trip would
    /// round it to about 240 ns and made the creation date comparison flaky).
    @Test func rewritingKeepsTheExactCreationTime() async throws {
        let directory = try TemporaryDirectory()
        let old = try directory.createFile("Old.txt", contents: "old")
        let new = try directory.createFile("New.txt", contents: "new")
        let alias = try directory.createAlias("Old alias", to: old)
        let shortcut = try directory.createFile("Site.webloc", contents: """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict><key>URL</key><string>https://example.com/old</string></dict></plist>
            """)
        let exact = timespec(tv_sec: 1_700_000_000, tv_nsec: 123_456_789)
        for item in [alias, shortcut] { try WriterPOSIX.setCreationTime(exact, of: item) }
        #expect(try Self.birthTime(of: alias).tv_nsec == exact.tv_nsec)

        let aliasOutcome = try await ReplaceAliasJob(alias: alias, newTarget: new).run(in: WriterTestContext())
        #expect(aliasOutcome.failures.isEmpty)
        let url = try #require(URL(string: "https://example.com/new"))
        let shortcutOutcome = try await InternetShortcutUpdateJob(file: shortcut, url: url).run(in: WriterTestContext())
        #expect(shortcutOutcome.failures.isEmpty)
        for item in [alias, shortcut] {
            let time = try Self.birthTime(of: item)
            #expect(time.tv_sec == exact.tv_sec && time.tv_nsec == exact.tv_nsec, "\(item.lastPathComponent): \(time.tv_sec).\(time.tv_nsec)")
        }
        try await undo(aliasOutcome)
        let restored = try Self.birthTime(of: alias)
        #expect(restored.tv_sec == exact.tv_sec && restored.tv_nsec == exact.tv_nsec)
    }

    @Test func fixAliasFixesABrokenAlias() async throws {
        let directory = try TemporaryDirectory()
        let old = try directory.createFile("Gone.txt", contents: "x")
        let alias = try directory.createAlias("Gone alias", to: old)
        try FileManager.default.removeItem(at: old)
        let replacement = try directory.createFile("Found/Gone.txt", contents: "y")
        let outcome = try await ReplaceAliasJob(alias: alias, newTarget: replacement).run(in: WriterTestContext())
        #expect(outcome.failures.isEmpty)
        #expect(try Self.resolved(alias) == replacement.resolvingSymlinksInPath().path)
    }

    @Test func onlyAliasFilesAreRewritten() async throws {
        let directory = try TemporaryDirectory()
        let plain = try directory.createFile("Plain.txt", contents: "plain")
        let target = try directory.createFile("Target.txt")
        let context = WriterTestContext(recovery: { _ in .skip })
        let outcome = try await ReplaceAliasJob(alias: plain, newTarget: target).run(in: context)
        #expect(outcome.skippedItems == [plain])
        #expect(outcome.failures.first?.error.kind == .unsupported)
        #expect(outcome.undo == nil)
        #expect(try directory.contents(of: "Plain.txt") == "plain")
    }

    // MARK: Symbolic link target (PANE-154)

    @Test func relativeLinksStayRelative() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Docs/a.txt", contents: "a")
        let b = try directory.createFile("Other/Deep/b.txt", contents: "b")
        let link = try directory.createSymlink("Links/current", to: "../Docs/a.txt")
        let outcome = try await SymbolicLinkRetargetJob(link: link, newTarget: b).run(in: WriterTestContext())
        #expect(outcome.affectedItems == [link])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "../Other/Deep/b.txt")
        #expect(try String(contentsOf: link, encoding: .utf8) == "b")
        try await undo(outcome)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "../Docs/a.txt")
        #expect(try String(contentsOf: link, encoding: .utf8) == "a")
    }

    @Test func absoluteAndDanglingLinksAreRetargeted() async throws {
        let directory = try TemporaryDirectory()
        let target = try directory.createFile("Target.txt", contents: "t")
        let link = try directory.createSymlink("Dangling", to: "/nonexistent/place")
        try Self.setTag("Work", on: link)
        let outcome = try await SymbolicLinkRetargetJob(link: link, newTarget: target).run(in: WriterTestContext())
        #expect(outcome.failures.isEmpty)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.standardizedFileURL.path)
        // The link's own extended attributes travel to the new link.
        #expect(Self.tags(of: link) == [FinderTag(name: "Work", color: .red)])
        #expect(try directory.listing().filter { $0.contains(".mx-") }.isEmpty)
        try await undo(outcome)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "/nonexistent/place")
    }

    @Test func lockedLinksAndOtherItemsAreRefused() async throws {
        let directory = try TemporaryDirectory()
        let target = try directory.createFile("Target.txt")
        let file = try directory.createFile("NotALink.txt", contents: "x")
        let context = WriterTestContext(recovery: { _ in .skip })
        let notLink = try await SymbolicLinkRetargetJob(link: file, newTarget: target).run(in: context)
        #expect(notLink.failures.first?.error.kind == .unsupported)
        let link = try directory.createSymlink("Locked", to: "Target.txt")
        #expect(lchflags(link.path, UInt32(UF_IMMUTABLE)) == 0)
        defer { _ = lchflags(link.path, 0) }
        let locked = try await SymbolicLinkRetargetJob(link: link, newTarget: file).run(in: context)
        #expect(locked.failures.first?.error.kind == .itemLocked)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "Target.txt")
    }

    @Test func linkTextsAndRelativePaths() {
        let link = URL(fileURLWithPath: "/Users/alex/Links/current")
        let target = URL(fileURLWithPath: "/Users/alex/Docs/a.txt")
        #expect(SymbolicLinkRetargetJob.linkText(for: target, link: link, previousText: "old.txt") == "../Docs/a.txt")
        #expect(SymbolicLinkRetargetJob.linkText(for: target, link: link, previousText: "/Volumes/X/old") == "/Users/alex/Docs/a.txt")
        #expect(SymbolicLinkRetargetJob.relativePath(from: "/a/b", to: "/a/b") == ".")
        #expect(SymbolicLinkRetargetJob.relativePath(from: "/a/b", to: "/a/b/c/d") == "c/d")
        #expect(SymbolicLinkRetargetJob.relativePath(from: "/a/b/c", to: "/x") == "../../../x")
        #expect(SymbolicLinkRetargetJob.relativePath(from: "/", to: "/x/y") == "x/y")
    }

    // MARK: Internet shortcuts (PANE-158)

    @Test func weblocFilesKeepTheirFormatAndOtherKeys() async throws {
        let directory = try TemporaryDirectory()
        for format in [PropertyListSerialization.PropertyListFormat.binary, .xml] {
            let name = format == .binary ? "Binary.webloc" : "XML.webloc"
            let data = try PropertyListSerialization.data(fromPropertyList: ["URL": "https://old.example.com/", "Extra": 7],
                                                          format: format, options: 0)
            let file = try directory.createFile(name, data: data)
            try Self.setTag("Web", on: file)
            let outcome = try await InternetShortcutUpdateJob(file: file, url: try #require(URL(string: "https://new.example.com/page")))
                .run(in: WriterTestContext())
            #expect(outcome.failures.isEmpty)
            var readFormat = PropertyListSerialization.PropertyListFormat.openStep
            let written = try Data(contentsOf: file)
            let plist = try #require(try PropertyListSerialization.propertyList(from: written, options: [], format: &readFormat) as? [String: Any])
            #expect(readFormat == format, "\(name)")
            #expect(plist["URL"] as? String == "https://new.example.com/page")
            #expect(plist["Extra"] as? Int == 7)
            #expect(Self.tags(of: file) == [FinderTag(name: "Web", color: .red)])
            try await undo(outcome)
            #expect(try Data(contentsOf: file) == data)
        }
    }

    @Test func windowsURLFilesKeepTheirOtherLinesAndLineEndings() throws {
        let url = try #require(URL(string: "https://new.example.com/"))
        let original = "[{000214A0-0000-0000-C000-000000000046}]\r\nProp3=19,11\r\n[InternetShortcut]\r\nIDList=\r\nURL=https://old.example.com/\r\nIconIndex=0\r\n"
        let updated = String(decoding: InternetShortcutUpdateJob.updatedWindowsShortcut(Data(original.utf8), url: url), as: UTF8.self)
        #expect(updated == original.replacingOccurrences(of: "URL=https://old.example.com/", with: "URL=https://new.example.com/"))
        // A URL line in another section is not the shortcut's address.
        let other = "[Other]\nURL=https://keep.example.com/\n[InternetShortcut]\nWorkingDirectory=C:\\\n"
        let fixed = String(decoding: InternetShortcutUpdateJob.updatedWindowsShortcut(Data(other.utf8), url: url), as: UTF8.self)
        #expect(fixed == "[Other]\nURL=https://keep.example.com/\n[InternetShortcut]\nURL=https://new.example.com/\nWorkingDirectory=C:\\\n")
        // Without the section it is appended; an empty file gets Windows line endings.
        let appended = String(decoding: InternetShortcutUpdateJob.updatedWindowsShortcut(Data(), url: url), as: UTF8.self)
        #expect(appended == "[InternetShortcut]\r\nURL=https://new.example.com/\r\n")
        // Windows-1252 text stays Windows-1252.
        let ansi = try #require("[InternetShortcut]\r\nURL=https://old.example.com/\r\nName=Café\r\n".data(using: .windowsCP1252))
        let ansiUpdated = InternetShortcutUpdateJob.updatedWindowsShortcut(ansi, url: url)
        #expect(String(data: ansiUpdated, encoding: .utf8) == nil)
        #expect(String(data: ansiUpdated, encoding: .windowsCP1252) == "[InternetShortcut]\r\nURL=https://new.example.com/\r\nName=Café\r\n")
    }

    @Test func urlFilesAreUpdatedAndUndone() async throws {
        let directory = try TemporaryDirectory()
        let text = "[InternetShortcut]\r\nURL=https://old.example.com/\r\n"
        let file = try directory.createFile("Site.url", contents: text)
        let outcome = try await InternetShortcutUpdateJob(file: file, url: try #require(URL(string: "ftp://files.example.com/pub")))
            .run(in: WriterTestContext())
        #expect(try directory.contents(of: "Site.url") == "[InternetShortcut]\r\nURL=ftp://files.example.com/pub\r\n")
        try await undo(outcome)
        #expect(try directory.contents(of: "Site.url") == text)
    }

    @Test func otherFilesAreNotShortcuts() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("notes.txt", contents: "x")
        let outcome = try await InternetShortcutUpdateJob(file: file, url: try #require(URL(string: "https://example.com")))
            .run(in: WriterTestContext(recovery: { _ in .skip }))
        #expect(outcome.failures.first?.error.kind == .unsupported)
        #expect(try directory.contents(of: "notes.txt") == "x")
    }

    @Test func typedAddressesAreValidated() {
        #expect(InternetShortcutUpdateJob.validatedURL("https://example.com/a?b=c")?.absoluteString == "https://example.com/a?b=c")
        #expect(InternetShortcutUpdateJob.validatedURL("  mailto:alex@example.com ")?.absoluteString == "mailto:alex@example.com")
        #expect(InternetShortcutUpdateJob.validatedURL("smb://server/share") != nil)
        #expect(InternetShortcutUpdateJob.validatedURL("file:///Users/alex") != nil)
        for invalid in ["", "example.com", "https://", "http:// spaced.example.com", "mailto:", "not a url"] {
            #expect(InternetShortcutUpdateJob.validatedURL(invalid) == nil, "\(invalid)")
        }
    }

    @Test func undoKeysBelongToTheWriters() {
        for key in [ReplaceAliasJob.undoKey, SymbolicLinkRetargetJob.undoKey, InternetShortcutUpdateJob.undoKey] {
            #expect(WriterUndo.handles(key))
        }
        #expect(!WriterUndo.handles("link.somethingElse"))
    }
}
