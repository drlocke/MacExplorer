import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCore

/// Changes to the compact item record (VIEW-204, VIEWS-G280): automatic refresh applies the
/// file system's change batches to the folder model's `CompactItemTable`. Additions, updates and
/// renames touch only their rows, and removals move the fixed-width columns instead of rebuilding
/// the table, so a batch costs what it changes rather than the size of the folder.
@Suite("Compact item record changes", .timeLimit(.minutes(3)))
struct CompactItemTableChangeTests {
    /// A deterministic generator (SplitMix64), so a failing sequence can be replayed.
    struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }
    }

    static let parent = "/Users/alex/Documents/Changing"

    /// An item of the generated folder; every seventh carries side-table values (tags, a stored
    /// display name, cloud state, extra values), every eleventh is a virtual item whose identity
    /// and URL do not follow from parent and name.
    static func item(_ number: Int, revision: Int = 0, in parent: String = parent) -> FileItem {
        let name = "File \(number).txt"
        var item = FileItemTests.listingItem(name, in: parent, size: Int64(number * 10 + revision),
                                             date: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(number)))
        if number % 7 == 0 {
            item.tags = [FinderTag(name: "Tag \(number % 3)", color: .green)]
            item.displayName = "Datei \(number)"
            item.cloudStatus = .downloading(progress: Double(revision % 10) / 10)
            item.extra = [.itemCount: .integer(Int64(number + revision))]
        }
        if number % 11 == 0 {
            item = withID(ItemID(rawValue: "archive:\(parent)/bundle.zip#\(name)"), item)
            item.archivePath = "inner/\(name)"
        }
        return item
    }

    /// `item` under another identity.
    static func withID(_ id: ItemID, _ item: FileItem) -> FileItem {
        FileItem(id: id, url: item.url, name: item.name, displayName: item.displayName, kind: item.kind, contentType: item.contentType,
                 typeDescription: item.typeDescription, size: item.size, allocatedSize: item.allocatedSize, dateCreated: item.dateCreated,
                 dateModified: item.dateModified, dateAccessed: item.dateAccessed, dateAdded: item.dateAdded, flags: item.flags,
                 tags: item.tags, cloudStatus: item.cloudStatus, linkTarget: item.linkTarget, archivePath: item.archivePath, extra: item.extra)
    }

    /// Asserts that the table holds exactly `expected`, in order, with a working identity index.
    static func expectTable(_ table: CompactItemTable, equals expected: [FileItem], _ comment: String,
                            sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(table.count == expected.count, Comment(rawValue: comment), sourceLocation: sourceLocation)
        #expect(Array(table) == expected, Comment(rawValue: comment), sourceLocation: sourceLocation)
        #expect(table.ids == expected.map(\.id), Comment(rawValue: comment), sourceLocation: sourceLocation)
        for (row, item) in expected.enumerated() where table.index(of: item.id) != row {
            Issue.record(Comment(rawValue: "\(comment): \(item.id) is not found at row \(row)"), sourceLocation: sourceLocation)
        }
    }

    /// A long random sequence of additions, updates, renames, renames onto existing identities
    /// and removals gives the same rows, order and lookups as a plain array of items.
    @Test func aRandomSequenceOfChangesMatchesAPlainList() {
        var generator = SeededGenerator(state: 0x5EED_0204)
        var reference = (0..<150).map { Self.item($0) }
        var table = CompactItemTable(reference)
        var nextNumber = 150
        var gone: [ItemID] = []
        for step in 0..<1_200 {
            let operation = Int.random(in: 0..<6, using: &generator)
            switch operation {
            case 0:
                // A created file.
                let item = Self.item(nextNumber)
                nextNumber += 1
                table.upsert(item)
                reference.append(item)
            case 1 where !reference.isEmpty:
                // A changed file (same identity, new values) through upsert.
                let row = Int.random(in: 0..<reference.count, using: &generator)
                var item = reference[row]
                item.size = (item.size ?? 0) + 1
                item.tags = item.tags.isEmpty && step % 2 == 0 ? [FinderTag(name: "Neu")] : []
                table.upsert(item)
                reference[row] = item
            case 2 where !reference.isEmpty:
                // A rename: the row keeps its position under a new identity.
                let row = Int.random(in: 0..<reference.count, using: &generator)
                let renamed = Self.item(nextNumber, revision: step)
                nextNumber += 1
                gone.append(reference[row].id)
                let replaced = table.replace(at: row, with: renamed)
                #expect(replaced)
                reference[row] = renamed
            case 3 where reference.count > 1:
                // A rename onto an existing identity: the two rows merge at the renamed row.
                let row = Int.random(in: 0..<reference.count, using: &generator)
                var other = Int.random(in: 0..<reference.count, using: &generator)
                if other == row { other = (row + 1) % reference.count }
                var merged = reference[other]
                merged.size = Int64(step)
                gone.append(reference[row].id)
                let replaced = table.replace(at: row, with: merged)
                #expect(replaced)
                reference[row] = merged
                reference.remove(at: other)
            case 4 where !reference.isEmpty:
                // Deleted files (some identities are not in the table).
                let picks = Int.random(in: 1...6, using: &generator)
                var removed = Set<ItemID>()
                for _ in 0..<picks { removed.insert(reference[Int.random(in: 0..<reference.count, using: &generator)].id) }
                removed.insert(ItemID(rawValue: Self.parent + "/missing \(step).txt"))
                table.remove(ids: removed)
                gone.append(contentsOf: removed)
                reference.removeAll { removed.contains($0.id) }
            default:
                // A batch like ItemTable.applying: removals first, then updates and additions,
                // applied to a copy while the previous version stays alive (copy-on-write).
                let previous = table
                var next = previous
                let victim = reference.isEmpty ? nil : reference[Int.random(in: 0..<reference.count, using: &generator)].id
                if let victim {
                    next.remove(ids: [victim])
                    gone.append(victim)
                    reference.removeAll { $0.id == victim }
                }
                let added = Self.item(nextNumber)
                nextNumber += 1
                next.upsert(added)
                reference.append(added)
                #expect(previous.count == reference.count + (victim == nil ? 0 : 1) - 1, "the previous version is unchanged")
                table = next
            }
            Self.expectTable(table, equals: reference, "step \(step), operation \(operation)")
            if let last = gone.last, !reference.contains(where: { $0.id == last }) {
                #expect(!table.contains(last), "step \(step): \(last) is gone")
            }
        }
        #expect(Set(table.ids).count == table.count, "identities stay unique")
        Self.expectTable(table.compacted(), equals: reference, "compacted")
    }

    /// Removing rows keeps every other row's side-table values (tags, display names, cloud
    /// state, stored identities and URLs, extra values) with that row, wherever it moves.
    @Test func sideTableValuesStayWithTheirRowsWhenEarlierRowsAreRemoved() {
        let items = (0..<200).map { Self.item($0) }
        var table = CompactItemTable(items)
        let removed = Set(stride(from: 0, to: 200, by: 3).map { items[$0].id })
        table.remove(ids: removed)
        let expected = items.filter { !removed.contains($0.id) }
        Self.expectTable(table, equals: expected, "after removing every third row")
        let tagged = expected.filter { !$0.tags.isEmpty }
        #expect(!tagged.isEmpty)
        for item in tagged {
            let row = table.index(of: item.id)
            #expect(row.map { table[$0].tags } == item.tags)
            #expect(row.map { table[$0].displayName } == item.displayName)
        }
        let virtual = expected.filter { $0.archivePath != nil }
        #expect(!virtual.isEmpty)
        for item in virtual { #expect(table.item(withID: item.id) == item) }
        // The removed rows' values are gone with them: re-adding an identity starts clean.
        let plain = Self.withID(items[0].id, FileItemTests.listingItem("File 0.txt", in: Self.parent))
        table.upsert(plain)
        #expect(table.item(withID: items[0].id) == plain)
    }

    /// VIEW-204: 500 created and 500 deleted files in a 100,000-item folder, delivered as 500
    /// change batches (one deletion and one creation each, like FSEvents under load), are applied
    /// to the compact record within a few seconds even in a Debug build. Each batch copies the
    /// previous version (the folder model's tables are immutable values) and neither rebuilds
    /// the table nor rewrites its name arena.
    @Test func aThousandChangesApplyQuicklyToAHundredThousandItemTable() {
        let parent = "/Users/alex/Pictures/Imports 2026"
        var items: [FileItem] = []
        items.reserveCapacity(100_000)
        for index in 0..<100_000 {
            items.append(FileItemTests.listingItem("IMG_\(String(format: "%06d", index)).jpeg", in: parent, typeDescription: "JPEG image",
                                                   contentType: .jpeg, size: Int64(index), accessed: false))
        }
        var table = CompactItemTable(items)
        let arenaBefore = table.nameArenaByteCount
        let clock = ContinuousClock()
        let started = clock.now
        for batch in 0..<500 {
            let previous = table
            var next = previous
            next.remove(ids: [ItemID(rawValue: parent + "/IMG_\(String(format: "%06d", batch * 200)).jpeg")])
            next.upsert(FileItemTests.listingItem("new-\(batch).jpeg", in: parent, typeDescription: "JPEG image", contentType: .jpeg, accessed: false))
            table = next
        }
        let elapsed = clock.now - started
        #expect(table.count == 100_000)
        #expect(table.contains(ItemID(rawValue: parent + "/new-499.jpeg")))
        #expect(!table.contains(ItemID(rawValue: parent + "/IMG_099800.jpeg")))
        #expect(table.index(of: ItemID(rawValue: parent + "/IMG_099999.jpeg")) == 100_000 - 500 - 1)
        // Removed names stay as garbage below the rewrite threshold, added names are appended.
        let addedBytes = (0..<500).reduce(0) { $0 + "new-\($1).jpeg".utf8.count }
        #expect(table.nameArenaByteCount == arenaBefore + addedBytes, "the arena is never rewritten for these changes")
        // About 0.4 s in Debug; the previous implementation rebuilt all 100,000 rows for every
        // batch with a removal (about 130 ms per batch in Debug, over a minute for these 500).
        #expect(elapsed < .seconds(10), "500 change batches took \(elapsed)")
    }

    /// Updates that keep the name reuse its bytes; renames append the new name, and the arena is
    /// rewritten once the garbage outweighs the live names, so it stays bounded.
    @Test func theNameArenaStaysBoundedThroughRenames() {
        let parent = "/Users/alex/Documents"
        let items = (0..<50).map { FileItemTests.listingItem("Item \($0).txt", in: parent) }
        var table = CompactItemTable(items)
        let arena = table.nameArenaByteCount
        var updated = items[3]
        updated.size = 99
        table.upsert(updated)
        #expect(table.nameArenaByteCount == arena, "an update keeps the name bytes")
        #expect(table[3] == updated)
        var current = items[0]
        for round in 0..<400 {
            let renamed = FileItemTests.listingItem(String(repeating: "x", count: 900) + " \(round).txt", in: parent)
            let replaced = table.replace(at: 0, with: renamed)
            #expect(replaced)
            current = renamed
            let live = items.dropFirst().reduce(0) { $0 + $1.name.utf8.count } + current.name.utf8.count
            #expect(table.nameArenaByteCount <= 2 * live + 64 * 1_024 + 1_000, "round \(round)")
        }
        #expect(table.nameArenaByteCount < 400 * 900, "the garbage was dropped")
        var expected = items
        expected[0] = current
        expected[3] = updated
        Self.expectTable(table, equals: expected, "after 400 renames")
    }

    /// The parent folder is sliced from the URL's path (the hottest step of storing a row).
    @Test func parentPathsAreSlicedFromThePath() {
        #expect(CompactItemTable.parentPath(of: URL(filePath: "/Users/alex/Documents/Report.txt")) == "/Users/alex/Documents")
        #expect(CompactItemTable.parentPath(of: URL(filePath: "/Users/alex/Documents/Invoices", directoryHint: .isDirectory)) == "/Users/alex/Documents")
        #expect(CompactItemTable.parentPath(of: URL(filePath: "/Volumes/USB", directoryHint: .isDirectory)) == "/Volumes")
        #expect(CompactItemTable.parentPath(of: URL(filePath: "/Applications", directoryHint: .isDirectory)) == "/")
        #expect(CompactItemTable.parentPath(of: URL(filePath: "/")) == "/")
        #expect(CompactItemTable.parentPath(of: URL(filePath: "/Users/alex/Ünïcödé 名前/🎉.txt")) == "/Users/alex/Ünïcödé 名前")
        #expect(CompactItemTable.parentPath(of: URL(filePath: "/Users/alex/a:b/c.txt")) == "/Users/alex/a:b")
    }

    /// Identities are compared byte for byte, like their index hash: a decomposed spelling of a
    /// stored precomposed name is a different identity, and both can be stored and found.
    @Test func identitiesAreComparedByTheirBytes() throws {
        let parent = "/Users/alex/Documents"
        let composed = FileItemTests.listingItem("Caf\u{E9}.txt", in: parent)
        let decomposed = FileItemTests.listingItem("Cafe\u{301}.txt", in: parent, size: 7)
        var table = CompactItemTable([composed])
        #expect(table.index(of: composed.id) == 0)
        table.upsert(decomposed)
        #expect(table.count == 2)
        #expect(table.index(of: decomposed.id) == 1)
        #expect(table[1].size == 7)
        // A rename of a row to the other spelling keeps the index consistent.
        let replaced = table.replace(at: 0, with: FileItemTests.listingItem("Caf\u{E9} 2.txt", in: parent))
        #expect(replaced)
        #expect(table.index(of: ItemID(rawValue: parent + "/Caf\u{E9} 2.txt")) == 0)
        #expect(table.index(of: decomposed.id) == 1)
        #expect(table.id(at: 1).rawValue.unicodeScalars.contains { $0.value == 0x301 }, "the decomposed spelling is kept")
    }
}
