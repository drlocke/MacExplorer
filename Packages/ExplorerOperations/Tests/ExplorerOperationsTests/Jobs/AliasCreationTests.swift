import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Aliases, symbolic and hard links and internet shortcuts (OPS-101, OPS-103, OPS-104, D-11).
@Suite(.timeLimit(.minutes(3)))
struct AliasCreationTests {
    // MARK: Aliases (OPS-101, D-11)

    @Test func createAliasNamesAliasesLikeWindows() async throws {
        let harness = try EngineHarness()
        let target = try harness.file("A/Report.pdf", "pdf")
        let first = try await LocalizationOverride.withLanguage("en") {
            try await harness.run(CreateAliasJob(targets: [target], services: harness.services))
        }
        let second = try await LocalizationOverride.withLanguage("en") {
            try await harness.run(CreateAliasJob(targets: [target], services: harness.services))
        }
        #expect(first.createdItems.map(\.lastPathComponent) == ["Report.pdf - Alias"])
        #expect(second.createdItems.map(\.lastPathComponent) == ["Report.pdf - Alias (2)"])
        var alias = harness.url("A/Report.pdf - Alias")
        alias.removeAllCachedResourceValues()
        #expect(try alias.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true, "Finder recognises the alias")
        // The alias follows its target when the target moves.
        try FileManager.default.createDirectory(at: harness.url("Moved"), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: target, to: harness.url("Moved/Report.pdf"))
        let resolved = try URL(resolvingAliasFileAt: harness.url("A/Report.pdf - Alias"), options: [.withoutUI, .withoutMounting])
        #expect(resolved.lastPathComponent == "Report.pdf")
        #expect(resolved.deletingLastPathComponent().lastPathComponent == "Moved")
        #expect(CrashSafetyTests.leftovers(harness, "A").isEmpty)
        let undo = try #require(first.undo)
        #expect(undo.kind == .createAlias)
        guard case .moveToTrash = undo.inverseSteps.first else {
            Issue.record("undo trashes the alias")
            return
        }
    }

    @Test func aliasNamesFollowStyleAndLanguage() async throws {
        let finder = try EngineHarness(settings: settings { $0.files.copyNaming = .finder })
        let target = try finder.file("A/Report.pdf", "pdf")
        _ = try await LocalizationOverride.withLanguage("en") { try await finder.run(CreateAliasJob(targets: [target], services: finder.services)) }
        _ = try await LocalizationOverride.withLanguage("de") { try await finder.run(CreateAliasJob(targets: [target], services: finder.services)) }
        // "Report.pdf Alias" collides with "Report.pdf alias" on a case-insensitive volume.
        #expect(finder.names("A") == ["Report.pdf", "Report.pdf Alias 2", "Report.pdf alias"])
        let german = try EngineHarness()
        let other = try german.file("A/a.txt", "a")
        _ = try await LocalizationOverride.withLanguage("de") { try await german.run(CreateAliasJob(targets: [other], services: german.services)) }
        #expect(german.names("A") == ["a.txt", "a.txt - Alias"])
    }

    @Test func pasteAliasCreatesAliasesInTheTargetFolder() async throws {
        let harness = try EngineHarness()
        let a = try harness.file("A/a.txt", "a")
        let b = try harness.folder("A/Folder")
        try harness.folder("B")
        let outcome = try await LocalizationOverride.withLanguage("en") {
            try await harness.run(CreateAliasJob(targets: [a, b], in: harness.url("B"), kind: .pasteAlias, services: harness.services))
        }
        #expect(harness.names("B") == ["Folder - Alias", "a.txt - Alias"])
        #expect(outcome.undo?.kind == .pasteAlias)
        #expect(outcome.undo?.items.count == 2, "one undo group")
    }

    @Test func aliasKindSymbolicLinkCreatesLinks() async throws {
        let harness = try EngineHarness(settings: settings { $0.files.aliasKind = .symbolicLink })
        let target = try harness.file("A/a.txt", "a")
        _ = try await LocalizationOverride.withLanguage("en") { try await harness.run(CreateAliasJob(targets: [target], services: harness.services)) }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: harness.url("A/a.txt - Alias").path) == "a.txt")
    }

    @Test func aReadOnlyFolderOffersTheDesktop() async throws {
        let harness = try EngineHarness()
        let target = try harness.file("RO/a.txt", "a")
        try harness.directory.setPermissions("RO", 0o555)
        defer { try? harness.directory.setPermissions("RO", 0o755) }
        harness.interaction.answer(["aliasDestinationNotWritable": .yes])
        let outcome = try await LocalizationOverride.withLanguage("en") { try await harness.run(CreateAliasJob(targets: [target], services: harness.services)) }
        let question = try #require(harness.interaction.askedQuestions.first)
        let text = texts { question.message }
        #expect(text.en == "MacExplorer can’t create an alias here. Do you want the alias to be placed on the Desktop instead?")
        #expect(text.de == "MacExplorer kann hier keinen Alias erstellen. Möchtest du den Alias stattdessen auf dem Schreibtisch ablegen?")
        #expect(question.choices == [.yes, .no])
        #expect(outcome.createdItems.map(\.path) == [harness.url("Home/Desktop/a.txt - Alias").path])
        let no = try EngineHarness()
        let other = try no.file("RO/b.txt", "b")
        try no.directory.setPermissions("RO", 0o555)
        defer { try? no.directory.setPermissions("RO", 0o755) }
        no.interaction.answer(["aliasDestinationNotWritable": .no])
        let skipped = try await no.run(CreateAliasJob(targets: [other], services: no.services))
        #expect(skipped.createdItems.isEmpty && skipped.skippedItems == [other])
    }

    // MARK: Symbolic and hard links (OPS-104)

    @Test func symbolicLinksAreRelativeInsideTheFolderAndAbsoluteOtherwise() async throws {
        let harness = try EngineHarness()
        let inside = try harness.file("A/Sub/inner.txt", "i")
        let outside = try harness.file("Elsewhere/far.txt", "f")
        _ = try await LocalizationOverride.withLanguage("en") {
            try await harness.run(SymbolicLinkJob(target: inside, in: harness.url("A"), services: harness.services))
        }
        let absolute = try await harness.run(SymbolicLinkJob(target: outside, in: harness.url("A"), name: "far link", services: harness.services))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: harness.url("A/inner.txt - Alias").path) == "Sub/inner.txt")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: harness.url("A/far link").path) == outside.standardizedFileURL.path)
        #expect(harness.contents("A/inner.txt - Alias") == "i" && harness.contents("A/far link") == "f", "both resolve")
        #expect(SymbolicLinkJob.linkText(for: inside, in: harness.url("A")) == "Sub/inner.txt")
        #expect(absolute.undo?.kind == .createSymbolicLink)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: try #require(absolute.undo)))
        #expect(!harness.exists("A/far link"), "undo moves the link to the Trash")
        #expect(harness.names("Trash") == ["far link"])
    }

    @Test func hardLinksShareTheInode() async throws {
        let harness = try EngineHarness()
        let target = try harness.file("A/a.txt", "a")
        let outcome = try await harness.run(HardLinkJob(target: target, in: harness.url("A"), name: "second.txt", services: harness.services))
        let link = try #require(outcome.createdItems.first)
        #expect(harness.inode("A/a.txt") == MetadataPreservationTests.status(link).st_ino)
        #expect(outcome.undo?.kind == .createHardLink)
    }

    @Test(.enabled(if: DiskImage.isSupported)) func hardLinksAcrossVolumesFail() async throws {
        let image = try await DiskImage.make(.apfs)
        let harness = try EngineHarness()
        let target = try harness.file("A/a.txt", "a")
        _ = try await harness.run(HardLinkJob(target: target, in: image.mountPoint, services: harness.services))
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .crossDeviceLinkUnsupported)
        #expect(!failure.isRetryable)
    }

    // MARK: Internet shortcuts (OPS-103)

    @Test func webLocationsOnMacVolumes() async throws {
        let harness = try EngineHarness()
        try harness.folder("A")
        let link = try #require(URL(string: "https://example.com/page?x=1"))
        let outcome = try await harness.run(InternetShortcutJob(link: link, title: "Example: Title / Page", in: harness.url("A"), services: harness.services))
        let created = try #require(outcome.createdItems.first)
        #expect(created.pathExtension == "webloc")
        #expect(!FileNameCodec.display(fromPOSIX: created.lastPathComponent).contains(":"), "names are sanitized")
        let plist = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: created), format: nil) as? [String: String])
        #expect(plist == ["URL": "https://example.com/page?x=1"])
        #expect(outcome.undo?.kind == .createInternetShortcut)
        let hostOnly = try await harness.run(InternetShortcutJob(link: link, in: harness.url("A"), services: harness.services))
        #expect(hostOnly.createdItems.first?.lastPathComponent == "example.com.webloc")
    }

    @Test func urlFilesWithTheSettingAndOnWindowsVolumes() async throws {
        let forced = try EngineHarness(settings: settings { $0.files.internetShortcutFormat = .url })
        try forced.folder("A")
        let link = try #require(URL(string: "https://example.com/"))
        let outcome = try await forced.run(InternetShortcutJob(link: link, title: "Example", in: forced.url("A"), services: forced.services))
        let created = try #require(outcome.createdItems.first)
        #expect(created.lastPathComponent == "Example.url")
        #expect(try String(contentsOf: created, encoding: .utf8) == "[InternetShortcut]\r\nURL=https://example.com/\r\n")
        #expect(InternetShortcutJob.format(setting: .automatic, fileSystemType: "msdos") == .url)
        #expect(InternetShortcutJob.format(setting: .automatic, fileSystemType: "exfat") == .url)
        #expect(InternetShortcutJob.format(setting: .automatic, fileSystemType: "smbfs") == .url)
        #expect(InternetShortcutJob.format(setting: .automatic, fileSystemType: "apfs") == .webloc)
        #expect(InternetShortcutJob.format(setting: .webloc, fileSystemType: "msdos") == .webloc)
        let fat = try EngineHarness(adjust: { $0.fileSystemType = "msdos" })
        try fat.folder("A")
        let automatic = try await fat.run(InternetShortcutJob(link: link, title: "What? A: Title", in: fat.url("A"), services: fat.services))
        let name = try #require(automatic.createdItems.first?.lastPathComponent)
        #expect(name.hasSuffix(".url"))
        #expect(!name.contains("?") && !name.contains(":"))
    }
}
