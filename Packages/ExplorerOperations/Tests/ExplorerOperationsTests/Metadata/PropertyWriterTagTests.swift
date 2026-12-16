import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Finder tags written by the PropertyWriter (D-24, MAC-G021, MAC-G023): colors survive every
/// edit, drops add a tag once, renames keep position and color, recoloring, removal, the raw
/// `_kMDItemUserTags` format, the legacy label, one undo step, and per-file failures.
@Suite(.timeLimit(.minutes(3)))
struct PropertyWriterTagTests {
    static let red = FinderTag(name: "Red", color: .red)
    static let work = FinderTag(name: "Work", color: .blue)

    func write(_ targets: [URL], _ changes: [PropertyChange], context: WriterTestContext = WriterTestContext()) async throws -> OperationOutcome {
        try await PropertyWriteJob(targets: targets, changes: changes).run(in: context)
    }

    func tags(_ url: URL) throws -> [FinderTag] { try FinderMetadataWriter.tags(of: url) }

    func undo(_ outcome: OperationOutcome) async throws {
        let record = try #require(outcome.undo)
        for step in record.inverseSteps {
            guard case .restoreMetadata(let state, let values) = step,
                  let job = WriterUndo.restorationJob(values: values, at: URL(fileURLWithPath: state.path), dependencies: .init(passwords: ArchivePasswordStore()))
            else { continue }
            _ = try await job.run(in: WriterTestContext())
        }
    }

    @Test func tagsAreStoredLikeFinderStoresThem() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("t.txt", contents: "t")
        _ = try await write([file], [.tags([Self.red, FinderTag(name: "Plain")])])
        let raw = try #require(try WriterXattr.get(FinderMetadataWriter.tagsAttribute, of: file))
        #expect(raw.prefix(6) == Data("bplist".utf8))
        #expect(WriterXattr.propertyListValue(raw) as? [String] == ["Red\n6", "Plain\n0"])
        // The system reads the same names back.
        #expect(try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.tagNamesKey]).tagNames == ["Red", "Plain"])
        // The legacy Finder label follows the last colored tag.
        #expect(FinderMetadataWriter.label(of: file) == .red)
        _ = try await write([file], [.tags([])])
        #expect(try WriterXattr.get(FinderMetadataWriter.tagsAttribute, of: file) == nil)
        #expect(FinderMetadataWriter.label(of: file) == .none)
        #expect(try WriterXattr.get(FinderMetadataWriter.finderInfoAttribute, of: file) == nil)
    }

    @Test func tagsWrittenByTheSystemAreRead() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("s.txt", contents: "s")
        try WriterXattr.set(FinderMetadataWriter.tagsAttribute, try WriterXattr.propertyListData(["Projekt\n4", "Ohne", "Seltsam\n42"]), on: file)
        #expect(try tags(file) == [FinderTag(name: "Projekt", color: .blue), FinderTag(name: "Ohne"), FinderTag(name: "Seltsam")])
    }

    @Test func droppingOnATagAddsItOnceAndKeepsColors() async throws {
        let directory = try TemporaryDirectory()
        let files = try (0..<3).map { try directory.createFile("drop\($0).txt", contents: "\($0)") }
        try FinderMetadataWriter.setTags([Self.work], on: files[0])
        try FinderMetadataWriter.setTags([FinderTag(name: "red")], on: files[1])
        let outcome = try await write(files, [.addTags([Self.red])])
        #expect(try tags(files[0]) == [Self.work, Self.red])
        #expect(try tags(files[1]) == [FinderTag(name: "red")])
        #expect(try tags(files[2]) == [Self.red])
        // The files stay where they are.
        #expect(try directory.listing() == ["drop0.txt", "drop1.txt", "drop2.txt"])
        // One undo step restores every file's previous list.
        #expect(outcome.undo?.items.count == 3)
        #expect(outcome.undo?.kind == .setTags)
        try await undo(outcome)
        #expect(try tags(files[0]) == [Self.work])
        #expect(try tags(files[1]) == [FinderTag(name: "red")])
        #expect(try tags(files[2]).isEmpty)
    }

    @Test func aReadOnlyFileIsReportedAndTheOthersAreTagged() async throws {
        let directory = try TemporaryDirectory()
        let files = try (0..<3).map { try directory.createFile("f\($0).txt", contents: "\($0)") }
        try directory.setPermissions("f1.txt", 0o444)
        defer { try? directory.setPermissions("f1.txt", 0o644) }
        let context = WriterTestContext(recovery: { _ in .skip })
        let outcome = try await write(files, [.addTags([Self.red])], context: context)
        #expect(outcome.skippedItems == [files[1]])
        #expect(outcome.failures.count == 1)
        #expect(outcome.failures.first?.error.kind == .accessDenied)
        #expect(try tags(files[0]) == [Self.red])
        #expect(try tags(files[2]) == [Self.red])
    }

    @Test func renamingATagKeepsPositionAndColor() async throws {
        let directory = try TemporaryDirectory()
        let first = try directory.createFile("a.txt", contents: "a")
        let second = try directory.createFile("b.txt", contents: "b")
        let rot = FinderTag(name: "Rot", color: .red)
        try FinderMetadataWriter.setTags([FinderTag(name: "Alpha"), rot, FinderTag(name: "Omega")], on: first)
        try FinderMetadataWriter.setTags([rot, FinderTag(name: "Rot 2", color: .red)], on: second)
        let outcome = try await write([first, second], [.renameTag(from: "rot", to: FinderTag(name: "Rot 2"))])
        #expect(try tags(first) == [FinderTag(name: "Alpha"), FinderTag(name: "Rot 2", color: .red), FinderTag(name: "Omega")])
        #expect(try tags(second) == [FinderTag(name: "Rot 2", color: .red)])
        // Case-only renames work.
        _ = try await write([first], [.renameTag(from: "Rot 2", to: FinderTag(name: "ROT 2"))])
        #expect(try tags(first).map(\.name) == ["Alpha", "ROT 2", "Omega"])
        // Undo reverts the rename in one step.
        try await undo(outcome)
        #expect(try tags(first) == [FinderTag(name: "Alpha"), rot, FinderTag(name: "Omega")])
        #expect(try tags(second) == [rot, FinderTag(name: "Rot 2", color: .red)])
        // An item without the tag is untouched.
        let other = try directory.createFile("c.txt", contents: "c")
        _ = try await write([other], [.renameTag(from: "Rot", to: FinderTag(name: "X"))])
        #expect(try tags(other).isEmpty)
    }

    @Test func recoloringUpdatesTheSuffix() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("c.txt", contents: "c")
        try FinderMetadataWriter.setTags([Self.red, Self.work], on: file)
        _ = try await write([file], [.recolorTag(name: "red", color: .green)])
        #expect(try tags(file) == [FinderTag(name: "Red", color: .green), Self.work])
        #expect(WriterXattr.propertyListValue(try #require(try WriterXattr.get(FinderMetadataWriter.tagsAttribute, of: file))) as? [String]
            == ["Red\n2", "Work\n4"])
        _ = try await write([file], [.recolorTag(name: "Work", color: .none)])
        #expect(try tags(file) == [FinderTag(name: "Red", color: .green), FinderTag(name: "Work")])
        #expect(FinderMetadataWriter.label(of: file) == .green)
    }

    @Test func deletingATagRemovesItEverywhere() async throws {
        let directory = try TemporaryDirectory()
        let files = try (0..<3).map { try directory.createFile("d\($0).txt", contents: "\($0)") }
        for file in files { try FinderMetadataWriter.setTags([Self.red, Self.work], on: file) }
        _ = try await write(files, [.removeTags(["RED"])])
        for file in files { #expect(try tags(file) == [Self.work]) }
    }

    @Test func tagsOfFoldersAndLinksAreTheirOwn() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Folder")
        let target = try directory.createFile("target.txt", contents: "t")
        let link = try directory.createSymlink("link", to: target.path)
        _ = try await write([folder, link], [.addTags([Self.work])])
        #expect(try tags(folder) == [Self.work])
        #expect(try tags(link) == [Self.work])
        #expect(try tags(target).isEmpty)
    }

    @Test func tagCodingRoundTrips() {
        for tag in [Self.red, FinderTag(name: "Plain"), FinderTag(name: "Line\nName", color: .orange)] {
            #expect(FinderTagCoding.decode(FinderTagCoding.encode(tag)) == tag)
        }
        #expect(FinderTagCoding.decode("Odd\nx") == FinderTag(name: "Odd\nx"))
        #expect(FinderTagCoding.decode("Bare") == FinderTag(name: "Bare"))
        #expect(FinderTagCoding.decode("Unknown\n42") == FinderTag(name: "Unknown"))
        #expect(FinderMetadataWriter.deduplicated([Self.red, FinderTag(name: "RED"), FinderTag(name: ""), Self.work]) == [Self.red, Self.work])
    }
}
