import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Metadata, links, sparse and special files, hidden items, locked and read-only items, long
/// paths and names (OPS-054, OPS-056, OPS-057, OPS-068, OPS-117, OPS-118, OPS-120).
@Suite(.timeLimit(.minutes(3)))
struct MetadataPreservationTests {
    static let created = Date(timeIntervalSince1970: 1_500_000_000)
    static let modified = Date(timeIntervalSince1970: 1_600_000_000)
    static let quarantine = Data("0081;5f5e1000;Safari;F643CD5F-6071-46AB-83AB-390BCBB3AC89".utf8)

    static func status(_ url: URL) -> stat {
        var info = stat()
        lstat(url.path, &info)
        return info
    }

    static func tags(_ url: URL) -> [String] {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        return (try? fresh.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
    }

    static func acl(_ url: URL) throws -> String {
        let listing = try Fixtures.run("/bin/ls", ["-led", url.path])
        return listing.split(separator: "\n").dropFirst().map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
    }

    /// A source file with dates, mode, tags, a Finder comment, quarantine and an ACL.
    static func richFile(_ harness: EngineHarness, _ path: String) throws -> URL {
        let url = try harness.file(path, "payload")
        try harness.directory.setDates(path, modified: modified, created: created)
        try harness.directory.setPermissions(path, 0o640)
        try (url as NSURL).setResourceValue(["Red", "Project X"] as NSArray, forKey: .tagNamesKey)
        let comment = try PropertyListSerialization.data(fromPropertyList: "a comment", format: .binary, options: 0)
        harness.setXattr(path, "com.apple.metadata:kMDItemFinderComment", comment)
        harness.setXattr(path, "com.apple.quarantine", quarantine)
        _ = try Fixtures.run("/bin/chmod", ["+a", "everyone deny delete", url.path])
        try harness.directory.setDates(path, modified: modified, created: created)
        return url
    }

    @Test func aCopyKeepsEveryPieceOfMetadata() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let source = try Self.richFile(harness, "A/rich.txt")
        try harness.folder("B")
        _ = try await harness.copy(["A/rich.txt"], to: "B")
        let copy = harness.url("B/rich.txt")
        let info = Self.status(copy)
        #expect(Date(timespec: info.st_mtimespec) == Self.modified)
        #expect(Date(timespec: info.st_birthtimespec) == Self.created, "copies keep the creation date (Finder behaviour)")
        #expect(info.st_mode & 0o777 == 0o640)
        #expect(Self.tags(copy) == ["Red", "Project X"])
        #expect(harness.xattr("B/rich.txt", "com.apple.metadata:kMDItemFinderComment") == harness.xattr("A/rich.txt", "com.apple.metadata:kMDItemFinderComment"))
        #expect(harness.xattr("B/rich.txt", "com.apple.quarantine") == Self.quarantine, "quarantine survives copies (OPS-120)")
        #expect(try Self.acl(copy) == Self.acl(source))
        #expect(try Self.acl(copy).contains("deny delete"))
        #expect(info.st_uid == getuid(), "ownership becomes the current user")
    }

    @Test func copiesCanGetANewCreationDate() async throws {
        let harness = try EngineHarness(adjust: withoutClones, settings: settings { $0.files.copiesGetNewCreationDate = true })
        _ = try Self.richFile(harness, "A/rich.txt")
        try harness.folder("B")
        let before = Date()
        _ = try await harness.copy(["A/rich.txt"], to: "B")
        let info = Self.status(harness.url("B/rich.txt"))
        #expect(Date(timespec: info.st_birthtimespec).timeIntervalSince(before) > -2, "the copy time (Windows)")
        #expect(Date(timespec: info.st_mtimespec) == Self.modified)
    }

    @Test func clonesKeepTheCreationDateToo() async throws {
        let harness = try EngineHarness()
        _ = try Self.richFile(harness, "A/rich.txt")
        try harness.folder("B")
        _ = try await harness.copy(["A/rich.txt"], to: "B")
        let info = Self.status(harness.url("B/rich.txt"))
        #expect(Date(timespec: info.st_birthtimespec) == Self.created)
        #expect(harness.xattr("B/rich.txt", "com.apple.quarantine") == Self.quarantine)
    }

    @Test func aLockedSourceYieldsALockedCopy() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/locked.txt", "l")
        try harness.directory.setHidden("A/locked.txt")
        try harness.directory.setLocked("A/locked.txt")
        try harness.folder("B")
        _ = try await harness.copy(["A/locked.txt"], to: "B")
        let flags = harness.flags("B/locked.txt")
        #expect(flags & UInt32(UF_IMMUTABLE) != 0, "the locked flag is applied last")
        #expect(flags & UInt32(UF_HIDDEN) != 0)
        #expect(harness.contents("B/locked.txt") == "l")
    }

    @Test func foldersGetTheirTimesAndFlagsAfterTheirContents() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/F/inner.txt", "i")
        try harness.directory.setDates("A/F", modified: Self.modified, created: Self.created)
        try harness.directory.setHidden("A/F")
        try harness.directory.setDates("A/F", modified: Self.modified, created: Self.created)
        try harness.folder("B")
        _ = try await harness.copy(["A/F"], to: "B")
        let info = Self.status(harness.url("B/F"))
        #expect(Date(timespec: info.st_mtimespec) == Self.modified, "directory times are set after the contents")
        #expect(Date(timespec: info.st_birthtimespec) == Self.created)
        #expect(info.st_flags & UInt32(UF_HIDDEN) != 0)
        #expect(!BusyItemDetector.hasFinderBusyMarker(harness.url("B/F")), "the busy marker is cleared at the end")
        #expect(OperationRecovery.partialCopyOperationID(of: harness.url("B/F")) == nil)
    }

    // MARK: Links, sparse and special files (OPS-056)

    @Test func symbolicLinksAreCopiedAsLinksAndAliasesAsFiles() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/target.txt", "t")
        try harness.directory.createSymlink("A/relative-link", to: "target.txt")
        try harness.directory.createSymlink("A/absolute-link", to: "/nonexistent/place")
        try harness.directory.createAlias("A/an alias", to: harness.url("A/target.txt"))
        try harness.folder("B")
        _ = try await harness.copy(["A/relative-link", "A/absolute-link", "A/an alias"], to: "B")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: harness.url("B/relative-link").path) == "target.txt")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: harness.url("B/absolute-link").path) == "/nonexistent/place")
        #expect(try Data(contentsOf: harness.url("B/an alias")) == Data(contentsOf: harness.url("A/an alias")), "aliases are copied byte-identical")
        var fresh = harness.url("B/an alias")
        fresh.removeAllCachedResourceValues()
        #expect(try fresh.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true)
    }

    @Test func sparseFilesStaySparse() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.folder("A")
        let sparse = harness.url("A/sparse.bin")
        let fd = open(sparse.path, O_CREAT | O_WRONLY | O_CLOEXEC, 0o644)
        #expect(fd >= 0)
        #expect(ftruncate(fd, 1 << 30) == 0)
        _ = pwrite(fd, "end", 3, (1 << 30) - 3)
        close(fd)
        try harness.folder("B")
        _ = try await harness.copy(["A/sparse.bin"], to: "B")
        let info = Self.status(harness.url("B/sparse.bin"))
        #expect(info.st_size == 1 << 30)
        #expect(Int64(info.st_blocks) * 512 < 10 << 20, "a 1 GB sparse file keeps an allocated size below 10 MB")
    }

    @Test func specialFilesAreSkippedAndListed() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/F/normal.txt", "n")
        #expect(mkfifo(harness.url("A/F/fifo").path, 0o644) == 0)
        try harness.folder("B")
        let outcome = try await harness.copy(["A/F"], to: "B")
        #expect(harness.names("B/F") == ["normal.txt"])
        let note = try #require(outcome.notes.first { if case .specialFileSkipped = $0 { return true }; return false })
        let text = texts { note.text }
        #expect(text.en == "“fifo” is a special file and can’t be copied.")
        #expect(text.de == "„fifo“ ist eine Spezialdatei und kann nicht kopiert werden.")
        #expect(outcome.failures.contains { $0.error.kind == .specialFile })
        #expect(outcome.skippedItems.map(\.lastPathComponent) == ["fifo"])
    }

    @Test func hardLinksBecomeIndependentFiles() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/F/one.txt", "shared")
        #expect(link(harness.url("A/F/one.txt").path, harness.url("A/F/two.txt").path) == 0)
        try harness.folder("B")
        _ = try await harness.copy(["A/F"], to: "B")
        #expect(harness.contents("B/F/one.txt") == "shared" && harness.contents("B/F/two.txt") == "shared")
        #expect(harness.inode("B/F/one.txt") != harness.inode("B/F/two.txt"))
        #expect(Self.status(harness.url("B/F/one.txt")).st_nlink == 1)
    }

    // MARK: Hidden, locked and read-only items (OPS-117, OPS-118)

    @Test func movesAndDeletesIncludeHiddenItems() async throws {
        let harness = try EngineHarness()
        try harness.file("A/F/.DS_Store", "d")
        try harness.file("A/F/.env", "e")
        try harness.file("A/F/visible.txt", "v")
        try harness.directory.setHidden("A/F/visible.txt")
        try harness.folder("B")
        _ = try await harness.move(["A/F"], to: "B")
        #expect(harness.names("B/F") == [".DS_Store", ".env", "visible.txt"])
        #expect(!harness.exists("A/F"))
        let outcome = try await harness.run(DeletePermanentlyJob(items: [harness.url("B/F")], services: harness.services))
        #expect(!harness.exists("B/F"))
        #expect(outcome.affectedItems.count == 1)
    }

    @Test func movingALockedItemAsksAndLocksItAgain() async throws {
        let harness = try EngineHarness()
        try harness.file("A/locked.txt", "l")
        try harness.directory.setLocked("A/locked.txt")
        try harness.folder("B")
        harness.interaction.answer(["lockedItem": .continue])
        _ = try await harness.move(["A/locked.txt"], to: "B")
        let question = try #require(harness.interaction.askedQuestions.first)
        let message = texts { question.message }
        #expect(message.en == "“locked.txt” is locked. Do you want to move it anyway?")
        #expect(message.de == "„locked.txt“ ist geschützt. Möchtest du es trotzdem bewegen?")
        #expect(question.choices == [.continue, .stop])
        #expect(harness.exists("B/locked.txt") && !harness.exists("A/locked.txt"))
        #expect(harness.flags("B/locked.txt") & UInt32(UF_IMMUTABLE) != 0)
    }

    @Test func stopKeepsALockedItemInPlace() async throws {
        let harness = try EngineHarness()
        try harness.file("A/locked.txt", "l")
        try harness.directory.setLocked("A/locked.txt")
        try harness.folder("B")
        harness.interaction.answer(["lockedItem": .stop])
        let outcome = try await harness.move(["A/locked.txt"], to: "B")
        #expect(harness.exists("A/locked.txt") && !harness.exists("B/locked.txt"))
        #expect(harness.flags("A/locked.txt") & UInt32(UF_IMMUTABLE) != 0)
        #expect(outcome.skippedItems.count == 1)
    }

    @Test func readOnlyFilesMoveWithoutAPromptAndAreReplacedWithoutWritingIntoThem() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/ro.txt", "read-only")
        try harness.directory.setPermissions("A/ro.txt", 0o444)
        try harness.folder("B")
        _ = try await harness.move(["A/ro.txt"], to: "B")
        #expect(harness.interaction.askedQuestions.isEmpty)
        #expect(harness.contents("B/ro.txt") == "read-only")
        try harness.file("C/ro.txt", "replacement")
        let oldInode = harness.inode("B/ro.txt")
        harness.interaction.resolveAll(.replace)
        _ = try await harness.copy(["C/ro.txt"], to: "B")
        #expect(harness.contents("B/ro.txt") == "replacement")
        #expect(harness.inode("B/ro.txt") != oldInode, "the backup method, never an in-place write")
        #expect(harness.contents("Trash/ro.txt") == "read-only")
    }

    // MARK: Long paths and names (OPS-057, OPS-068)

    /// Creates a chain of `depth` folders named with `component`, descriptor-relative (the total
    /// path exceeds `PATH_MAX`), with a file at the bottom.
    static func deepTree(at root: URL, depth: Int, component: String) throws {
        var fd = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        for _ in 0..<depth {
            mkdirat(fd, component, 0o755)
            let next = openat(fd, component, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            close(fd)
            fd = next
        }
        let file = openat(fd, "bottom.txt", O_CREAT | O_WRONLY | O_CLOEXEC, 0o644)
        _ = write(file, "deep", 4)
        close(file)
        close(fd)
    }

    /// Reads the bottom file of a deep tree.
    static func readDeepTree(at root: URL, depth: Int, component: String) -> String? {
        var fd = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        for _ in 0..<depth {
            let next = openat(fd, component, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            close(fd)
            guard next >= 0 else { return nil }
            fd = next
        }
        defer { close(fd) }
        let file = openat(fd, "bottom.txt", O_RDONLY | O_CLOEXEC)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var buffer = [UInt8](repeating: 0, count: 16)
        let count = read(file, &buffer, 16)
        return count > 0 ? String(decoding: buffer.prefix(count), as: UTF8.self) : nil
    }

    @Test func treesDeeperThanPathMaxAreCopiedMovedAndDeleted() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let component = String(repeating: "d", count: 100)
        try harness.folder("A/Deep")
        try Self.deepTree(at: harness.url("A/Deep"), depth: 30, component: component)
        try harness.folder("B")
        let copy = try await harness.copy(["A/Deep"], to: "B")
        #expect(copy.failures.isEmpty)
        #expect(Self.readDeepTree(at: harness.url("B/Deep"), depth: 30, component: component) == "deep")
        try harness.folder("C")
        _ = try await harness.move(["B/Deep"], to: "C")
        #expect(Self.readDeepTree(at: harness.url("C/Deep"), depth: 30, component: component) == "deep")
        let delete = try await harness.run(DeletePermanentlyJob(items: [harness.url("C/Deep"), harness.url("A/Deep")], services: harness.services))
        #expect(delete.failures.isEmpty)
        #expect(!harness.exists("C/Deep") && !harness.exists("A/Deep"))
    }

    @Test func aNameOf255BytesCopiesToAPFS() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let name = String(repeating: "n", count: 251) + ".txt"
        try harness.file("A/\(name)", "x")
        try harness.folder("B")
        _ = try await harness.copy(["A/\(name)"], to: "B")
        #expect(harness.contents("B/\(name)") == "x")
    }

    @Test(.enabled(if: DiskImage.isSupported)) func aNameTooLongForTheDestinationOffersRename() async throws {
        let image = try await DiskImage.make(.hfs)
        // 150 × "ä" (NFC) is 154 characters, fine on APFS (255 characters), but HFS+ stores it
        // decomposed: 304 UTF-16 units, more than its limit of 255.
        let long = String(repeating: "\u{E4}", count: 150) + ".txt"
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.folder("A")
        // Foundation would decompose the name (URL file system representation); POSIX keeps NFC.
        let fd = open(harness.url("A").path + "/" + long, O_CREAT | O_WRONLY | O_CLOEXEC, 0o644)
        #expect(fd >= 0)
        _ = write(fd, "long", 4)
        close(fd)
        harness.interaction.onError { failure in
            if failure.error.kind == .nameTooLong { return ErrorRecoveryDecision(.retry, action: .rename("short.txt")) }
            return ErrorRecoveryDecision(.skip)
        }
        let source = URL(fileURLWithPath: harness.url("A").path + "/" + long)
        _ = try await harness.run(TransferJob(mode: .copy, sources: [source], destination: image.mountPoint, services: harness.services))
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .nameTooLong)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.title == "Destination Path Too Long")
        #expect(presentation.de.title == "Zielpfad zu lang")
        #expect(presentation.en.message == "The file name would be too long for the destination folder. You can shorten the file name and try again, or try a location that has a shorter path.")
        #expect(presentation.en.buttons == [.rename, .tryAgain, .skip, .cancel])
        let names = try FileManager.default.contentsOfDirectory(atPath: image.mountPoint.path).filter { !$0.hasPrefix(".") }
        #expect(names == ["short.txt"], "the job continued with the shorter name")
        #expect(try String(contentsOf: image.url("short.txt"), encoding: .utf8) == "long")
    }

    @Test func alwaysKeepsTheQuarantineAcrossVolumes() async throws {
        try await Self.checkQuarantineAcrossVolumes(avoidAppleDouble: false)
        try await Self.checkQuarantineAcrossVolumes(avoidAppleDouble: true)
    }

    static func checkQuarantineAcrossVolumes(avoidAppleDouble: Bool) async throws {
        guard DiskImage.isSupported else { return }
        let image = try await DiskImage.make(.apfs)
        let harness = try EngineHarness(settings: settings { $0.files.avoidAppleDoubleFiles = avoidAppleDouble })
        try harness.file("A/q.txt", "q")
        harness.setXattr("A/q.txt", "com.apple.quarantine", quarantine)
        _ = try await harness.run(TransferJob(mode: .move, sources: [harness.url("A/q.txt")], destination: image.mountPoint, services: harness.services))
        let size = getxattr(image.url("q.txt").path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW)
        var data = Data(count: max(size, 0))
        _ = data.withUnsafeMutableBytes { getxattr(image.url("q.txt").path, "com.apple.quarantine", $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        #expect(data == quarantine, "a cross-volume move keeps the quarantine (avoidAppleDouble \(avoidAppleDouble))")
    }
}
