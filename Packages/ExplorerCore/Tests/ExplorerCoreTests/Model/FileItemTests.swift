import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCore

/// The item model and its compact record (VIEWS-G280): ≤ 256 bytes per item on average in a
/// 100,000-item folder, including the names and the natural-sort key of the active column.
@Suite("FileItem and the compact item record", .timeLimit(.minutes(2)))
struct FileItemTests {
    /// A listing item built like ExplorerFileSystem's `FileItemFactory` does from a bulk record.
    static func listingItem(_ name: String, in parent: String, kind: ItemKind = .file, typeDescription: String = "Plain Text Document",
                            contentType: UTType? = .plainText, size: Int64? = 1_234, date: Date = Date(timeIntervalSinceReferenceDate: 800_000_000),
                            accessed: Bool = true) -> FileItem {
        let path = parent == "/" ? "/" + name : parent + "/" + name
        let isContainer = kind == .folder || kind == .package || kind == .volume
        return FileItem(
            id: ItemID(rawValue: path),
            url: URL(filePath: path, directoryHint: isContainer ? .isDirectory : .notDirectory),
            name: name,
            displayName: FileNameCodec.display(name),
            kind: kind,
            contentType: contentType,
            typeDescription: typeDescription,
            size: isContainer ? nil : size,
            allocatedSize: isContainer ? nil : size.map { ($0 / 4_096 + 1) * 4_096 },
            dateCreated: date.addingTimeInterval(-3_600),
            dateModified: date,
            dateAccessed: accessed ? date.addingTimeInterval(60) : nil,
            dateAdded: accessed ? date.addingTimeInterval(-60) : nil,
            flags: name.hasPrefix(".") ? [.hidden] : []
        )
    }

    static let sampleItems: [FileItem] = {
        let parent = "/Users/alex/Documents"
        var items = [
            listingItem("Report.txt", in: parent),
            listingItem("Invoices", in: parent, kind: .folder, typeDescription: "Folder", contentType: .folder),
            listingItem("Keynote.key", in: parent, kind: .package, typeDescription: "Keynote Presentation", contentType: nil),
            listingItem(".hidden", in: parent, typeDescription: "File", contentType: nil, size: 0, accessed: false),
            listingItem("a:b.txt", in: parent),
            listingItem("Applications", in: "/", kind: .folder, typeDescription: "Folder", contentType: .folder),
            listingItem("Ünïcödé 名前 🎉.txt", in: parent, size: nil),
        ]
        // Localized system name, tags, cloud state, link target, extra values.
        var desktop = listingItem("Desktop", in: "/Users/alex", kind: .folder, typeDescription: "Folder", contentType: .folder)
        desktop.displayName = "Schreibtisch"
        desktop.tags = [FinderTag(name: "Rot", color: .red), FinderTag(name: "Projekt")]
        desktop.cloudStatus = .downloading(progress: 0.5)
        desktop.extra = [.itemCount: .integer(12), .comments: .string("A comment")]
        items.append(desktop)
        var alias = listingItem("Report alias", in: parent, kind: .alias, typeDescription: "Alias", contentType: .aliasFile)
        alias.linkTarget = URL(filePath: "/Users/alex/Documents/Report.txt")
        items.append(alias)
        var failed = listingItem("Broken.pages", in: parent, kind: .package, typeDescription: "Pages Document", contentType: nil)
        failed.cloudStatus = .error(message: "The provider is not responding.")
        items.append(failed)
        // Virtual items: identities and URLs that do not follow from parent and name.
        items.append(FileItem(id: ItemID(rawValue: "tag:rot"), url: URL(filePath: "/"), name: "Rot", kind: .virtual,
                              typeDescription: "Tag", tags: [FinderTag(name: "Rot", color: .red)], extra: [.itemCount: .integer(3)]))
        items.append(FileItem(id: ItemID(rawValue: "archive:/Users/alex/a.zip#docs/readme.txt"), url: URL(filePath: "/Users/alex/a.zip"),
                              name: "readme.txt", kind: .archiveEntry, typeDescription: "Plain Text Document", size: 99,
                              archivePath: "docs/readme.txt"))
        items.append(FileItem(url: URL(fileURLWithPath: "/Volumes/USB", isDirectory: true), kind: .volume, typeDescription: "USB Drive",
                              size: 64_000_000_000, flags: [.mountPoint]))
        return items
    }()

    @Test func compactRowsMaterializeTheStoredItems() throws {
        let table = CompactItemTable(Self.sampleItems)
        #expect(table.count == Self.sampleItems.count)
        for (index, item) in Self.sampleItems.enumerated() {
            #expect(table[index] == item, "\(item.name)")
            #expect(table.index(of: item.id) == index, "\(item.id)")
            #expect(table.item(withID: item.id) == item)
            #expect(table.id(at: index) == item.id)
            #expect(table.name(at: index) == item.name)
            #expect(table.kind(at: index) == item.kind)
            #expect(table.size(at: index) == item.size)
            #expect(table.dateModified(at: index) == item.dateModified)
            #expect(table.dateCreated(at: index) == item.dateCreated)
            #expect(table.flags(at: index) == item.flags)
            #expect(table.typeDescription(at: index) == item.typeDescription)
        }
        #expect(Array(table) == Self.sampleItems)
        #expect(table.ids == Self.sampleItems.map(\.id))
        #expect(!table.contains(ItemID(rawValue: "/Users/alex/Documents/missing.txt")))
        #expect(CompactItemTable().isEmpty)
        #expect(CompactItemTable().index(of: ItemID(rawValue: "/x")) == nil)
    }

    @Test func laterDuplicatesReplaceEarlierRowsInPlace() {
        let parent = "/Users/alex/Documents"
        var renamed = Self.listingItem("Report.txt", in: parent, size: 99)
        renamed.tags = [FinderTag(name: "Blau", color: .blue)]
        let table = CompactItemTable([Self.listingItem("Report.txt", in: parent), Self.listingItem("Other.txt", in: parent), renamed])
        #expect(table.count == 2)
        #expect(table[0] == renamed)
        #expect(table.size(at: 0) == 99)
        let appended = table.appending([Self.listingItem("Third.txt", in: parent), Self.listingItem("Other.txt", in: parent, size: 7)])
        #expect(appended.count == 3)
        #expect(appended.map(\.name) == ["Report.txt", "Other.txt", "Third.txt"])
        #expect(appended.size(at: 1) == 7)
        #expect(table.count == 2, "appending returns a new table")
    }

    @Test func replacingAndRemovingKeepTheIdentityIndex() throws {
        var table = CompactItemTable(Self.sampleItems)
        let parent = "/Users/alex/Documents"
        // A rename changes the identity: the old one is gone, the new one points at the row.
        let longer = Self.listingItem("Report with a much longer name than before.txt", in: parent)
        let replaced = table.replace(at: 0, with: longer)
        #expect(replaced)
        #expect(table[0] == longer)
        #expect(table.index(of: longer.id) == 0)
        #expect(!table.contains(Self.sampleItems[0].id))
        let outOfRange = table.replace(at: table.count, with: longer)
        #expect(!outOfRange, "out of range")
        // Removing keeps the order of the other rows.
        let removed: Set<ItemID> = [Self.sampleItems[1].id, Self.sampleItems[4].id]
        table.remove(ids: removed)
        let expected = ([longer] + Self.sampleItems.dropFirst()).filter { !removed.contains($0.id) }
        #expect(Array(table) == expected)
        for (index, item) in expected.enumerated() { #expect(table.index(of: item.id) == index) }
        // Compacting drops the bytes of replaced names and keeps every row.
        let compacted = table.compacted()
        #expect(Array(compacted) == expected)
        #expect(compacted.memoryFootprint <= table.memoryFootprint)
        // Renaming onto an existing identity merges the rows.
        var merging = CompactItemTable([Self.listingItem("A.txt", in: parent), Self.listingItem("B.txt", in: parent)])
        merging.replace(at: 0, with: Self.listingItem("B.txt", in: parent, size: 5))
        #expect(merging.count == 1)
        #expect(merging[0].name == "B.txt" && merging[0].size == 5)
    }

    /// Renames onto identities that are already in the table merge the two rows, whatever the
    /// probe order of the identity index; every other row keeps its identity and position.
    @Test func renamesOntoExistingIdentitiesNeverDuplicateAnIdentity() throws {
        let parent = "/Users/alex/Documents"
        var expected = (0..<64).map { Self.listingItem("File \($0).txt", in: parent) }
        var table = CompactItemTable(expected)
        for (source, target) in [(3, 40), (50, 7), (0, 63), (20, 21), (10, 9)] {
            let targetName = "File \(target).txt"
            let sourceRow = try #require(table.index(of: ItemID(rawValue: parent + "/File \(source).txt")))
            let targetRow = try #require(table.index(of: ItemID(rawValue: parent + "/" + targetName)))
            let renamed = Self.listingItem(targetName, in: parent, size: Int64(source))
            let replaced = table.replace(at: sourceRow, with: renamed)
            #expect(replaced)
            expected[sourceRow] = renamed
            expected.remove(at: targetRow)
            #expect(Array(table) == expected, "\(source) → \(target)")
            #expect(Set(table.ids).count == table.count, "\(source) → \(target): identities are unique")
            for (row, item) in expected.enumerated() { #expect(table.index(of: item.id) == row, "\(item.name)") }
        }
        #expect(table.count == 59)
    }

    /// VIEWS-G280: a 100,000-item folder model uses at most 256 bytes per item on average,
    /// names and the ≈ 40-byte natural-sort key of the active column included.
    @Test func hundredThousandItemsFitTheBudget() throws {
        let words = ["Quarterly report", "IMG", "Invoice", "Holiday photo", "Übersicht", "data", "New folder", "Screenshot 2026-09-25 at"]
        let types: [(String, UTType?)] = [("JPEG image", .jpeg), ("PDF document", .pdf), ("Plain Text Document", .plainText), ("Folder", .folder)]
        let parent = "/Users/alex/Pictures/Imports 2026"
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var items: [FileItem] = []
        items.reserveCapacity(100_000)
        for index in 0..<100_000 {
            let (type, contentType) = types[index % types.count]
            let isFolder = type == "Folder"
            let name = "\(words[index % words.count]) \(index)" + (isFolder ? "" : (index % 3 == 0 ? ".jpeg" : ".pdf"))
            items.append(Self.listingItem(name, in: parent, kind: isFolder ? .folder : .file, typeDescription: type, contentType: contentType,
                                          size: Int64(index * 37), date: base.addingTimeInterval(Double(index))))
        }
        let averageName = Double(items.reduce(0) { $0 + $1.name.utf8.count }) / Double(items.count)
        #expect(averageName > 15, "realistic names (\(averageName) bytes)")
        let table = CompactItemTable(items)
        #expect(table.count == 100_000)
        let naturalSortKey = 40.0
        #expect(table.bytesPerItem + naturalSortKey <= 256, "\(table.bytesPerItem) bytes per item")
        let compacted = table.compacted()
        #expect(compacted.bytesPerItem + naturalSortKey <= 256, "\(compacted.bytesPerItem) bytes per item")
        // A FileItem per row cannot meet the budget: its inline stride alone is above it.
        #expect(MemoryLayout<FileItem>.stride + Int(naturalSortKey) > 256)
        for index in [0, 1, 4_999, 50_000, 99_999] {
            #expect(table[index] == items[index], "row \(index)")
            #expect(table.index(of: items[index].id) == index)
        }
    }

    /// Every item flag has its own bit (MAC-G052 added `partialDownload`).
    @Test func itemFlagBitsAreDistinct() {
        let flags: [ItemFlags] = [
            .hidden, .locked, .readOnly, .system, .extensionHidden, .package, .executable, .quarantined, .dataless, .unreadable,
            .customIcon, .hasExtendedAttributes, .hasACL, .mountPoint, .compressed, .excludedFromBackup, .linkTargetIsDirectory, .busy,
            .partialDownload,
        ]
        for flag in flags { #expect(flag.rawValue.nonzeroBitCount == 1) }
        #expect(Set(flags.map(\.rawValue)).count == flags.count)
        let item: ItemFlags = [.partialDownload, .package]
        #expect(item.contains(.partialDownload) && !item.contains(.busy))
    }
}
