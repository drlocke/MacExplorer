import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// The copy-engine matrix (CHECK OPS-053): copy, move, replace, merge and case-only rename on
/// APFS, case-sensitive APFS, HFS+, exFAT and FAT32 images (OPS-053, OPS-090, OPS-G005 …
/// OPS-G007).
@Suite(.timeLimit(.minutes(3)))
struct CopyEngineMatrixTests {
    static let modified = Date(timeIntervalSince1970: 1_600_000_000)

    /// The files of the test tree (relative path → contents).
    static let tree: [String: String] = [
        "Tree/a.txt": "alpha",
        "Tree/big.bin": String(repeating: "0123456789", count: 30_000),
        "Tree/Sub/b.txt": "beta",
        "Tree/Sub/Deeper/c.txt": "gamma",
        "Tree/.hidden": "h",
        "Tree/empty.txt": "",
    ]

    static func makeTree(_ harness: EngineHarness) throws {
        for (path, contents) in tree { try harness.file("S/" + path, contents) }
        try harness.directory.setDates("S/Tree/Sub", modified: modified)
        try harness.directory.setDates("S/Tree", modified: modified)
    }

    static func verifyTree(at root: URL, fileSystem: DiskImage.FileSystem) throws {
        for (path, contents) in tree {
            let url = root.appending(path: path)
            #expect(try String(contentsOf: url, encoding: .utf8) == contents, "\(fileSystem.rawValue): \(path)")
        }
        for folder in ["Tree", "Tree/Sub"] {
            var info = stat()
            lstat(root.appending(path: folder).path, &info)
            let tolerance: TimeInterval = fileSystem == .fat32 || fileSystem == .exfat ? 2 : 0.001
            #expect(abs(Date(timespec: info.st_mtimespec).timeIntervalSince(modified)) <= tolerance,
                    "\(fileSystem.rawValue): \(folder) keeps its modification date")
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Tree").path)
        #expect(!names.contains { TemporaryNames.isTemporaryName($0) }, "\(fileSystem.rawValue): no temp is left")
    }

    @Test(.enabled(if: DiskImage.isSupported), arguments: DiskImage.FileSystem.allCases)
    func theMatrix(_ fileSystem: DiskImage.FileSystem) async throws {
        let image = try await DiskImage.make(fileSystem, sizeMB: 64)
        let harness = try EngineHarness()
        try Self.makeTree(harness)
        let services = harness.services

        // Copy onto the image.
        let copy = try await harness.run(TransferJob(mode: .copy, sources: [harness.url("S/Tree")], destination: image.mountPoint, services: services))
        #expect(copy.failures.isEmpty, "\(fileSystem.rawValue): \(copy.failures.map(\.error.kind))")
        try Self.verifyTree(at: image.mountPoint, fileSystem: fileSystem)

        // Merge onto the copy: new files join, existing ones are asked about (replace).
        try harness.file("M/Tree/Sub/new.txt", "new")
        try harness.file("M/Tree/a.txt", "replaced alpha")
        harness.interaction.resolveAll(.replace)
        _ = try await harness.run(TransferJob(mode: .copy, sources: [harness.url("M/Tree")], destination: image.mountPoint, services: services))
        #expect(try String(contentsOf: image.url("Tree/a.txt"), encoding: .utf8) == "replaced alpha", "\(fileSystem.rawValue): replace")
        #expect(try String(contentsOf: image.url("Tree/Sub/new.txt"), encoding: .utf8) == "new", "\(fileSystem.rawValue): merge")
        #expect(try String(contentsOf: image.url("Tree/Sub/b.txt"), encoding: .utf8) == "beta")
        #expect(harness.contents("Trash/a.txt") == "alpha", "\(fileSystem.rawValue): the replaced original is in the Trash")
        #expect(!harness.hooks.events(of: .renameSwap).contains { $0.path.contains(image.mountPoint.path) } || fileSystem == .apfs || fileSystem == .caseSensitiveAPFS)

        // Move within the image (a rename) and case-only rename (OPS-090).
        try FileManager.default.createDirectory(at: image.url("Inside"), withIntermediateDirectories: true)
        let inode = try #require(try FileManager.default.attributesOfItem(atPath: image.url("Tree/Sub/b.txt").path)[.systemFileNumber] as? Int)
        _ = try await harness.run(TransferJob(mode: .move, sources: [image.url("Tree/Sub/b.txt")], destination: image.url("Inside"), services: services))
        #expect(!FileManager.default.fileExists(atPath: image.url("Tree/Sub/b.txt").path))
        if fileSystem != .fat32, fileSystem != .exfat {
            #expect(try FileManager.default.attributesOfItem(atPath: image.url("Inside/b.txt").path)[.systemFileNumber] as? Int == inode, "same-volume moves keep the inode")
        }
        try Data("r".utf8).write(to: image.url("Inside/report.txt"))
        _ = try await harness.run(RenameJob(item: image.url("Inside/report.txt"), newName: "Report.txt", services: services))
        let renamed = try FileManager.default.contentsOfDirectory(atPath: image.url("Inside").path).filter { !$0.hasPrefix(".") }.sorted()
        #expect(renamed == ["Report.txt", "b.txt"], "\(fileSystem.rawValue): case-only rename")
        #expect(harness.interaction.askedFailures.isEmpty, "\(fileSystem.rawValue): \(harness.interaction.askedFailures.map(\.error.kind))")

        // Move the tree back to the temporary folder (cross-volume: copy, barrier, delete).
        try harness.folder("Back")
        let back = try await harness.run(TransferJob(mode: .move, sources: [image.url("Tree")], destination: harness.url("Back"), services: services))
        #expect(back.failures.isEmpty, "\(fileSystem.rawValue): \(back.failures.map(\.error.kind))")
        #expect(!FileManager.default.fileExists(atPath: image.url("Tree").path), "\(fileSystem.rawValue): the moved source folder is gone")
        #expect(harness.contents("Back/Tree/Sub/Deeper/c.txt") == "gamma")
        #expect(harness.contents("Back/Tree/a.txt") == "replaced alpha")
        #expect(harness.contents("Back/Tree/big.bin") == Self.tree["Tree/big.bin"])
        let undo = try #require(back.undo)
        #expect(undo.items.count == 1, "a completely moved folder is one undo item")
        #expect(harness.journalFiles.isEmpty)
    }

    @Test(.enabled(if: DiskImage.isSupported), arguments: [DiskImage.FileSystem.apfs, .hfs])
    func linksSurviveMacFileSystems(_ fileSystem: DiskImage.FileSystem) async throws {
        let image = try await DiskImage.make(fileSystem)
        let harness = try EngineHarness()
        try harness.file("S/L/target.txt", "t")
        try harness.directory.createSymlink("S/L/link", to: "target.txt")
        _ = try await harness.run(TransferJob(mode: .copy, sources: [harness.url("S/L")], destination: image.mountPoint, services: harness.services))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: image.url("L/link").path) == "target.txt")
    }

    @Test(.enabled(if: DiskImage.isSupported)) func symbolicLinksAreConstraintViolationsOnFAT() async throws {
        let image = try await DiskImage.make(.fat32)
        let harness = try EngineHarness()
        try harness.file("S/L/target.txt", "t")
        try harness.directory.createSymlink("S/L/link", to: "target.txt")
        harness.interaction.answer(["constraintViolations": .skip])
        _ = try await harness.run(TransferJob(mode: .copy, sources: [harness.url("S/L")], destination: image.mountPoint, services: harness.services))
        let question = try #require(harness.interaction.askedQuestions.first)
        guard case .constraintViolations(let issues, let destination) = question.kind else {
            Issue.record("expected constraint violations")
            return
        }
        #expect(issues.map(\.name) == ["link"])
        #expect(destination == "FATIMG")
        let line = texts { issues[0].line }
        #expect(line.en.hasPrefix("link"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: image.url("L").path).filter { !$0.hasPrefix(".") } == ["target.txt"])
    }
}
