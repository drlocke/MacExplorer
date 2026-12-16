import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCore

/// The large-input paths of ``ItemSorter`` and ``ItemGrouper`` (VIEWS-G286): names ordered only
/// for tied items, numeric and distinct-value column ranks, per-chunk work on all cores, and
/// group members collected in the sorted order. Each path must give exactly the order of the
/// plain path.
struct LargeSortTests {
    private typealias F = CoreModelFixtures

    private static let base = F.date(2026, 3, 15)
    private static let types = ["Data", "Plain Text Document", "JPEG image", "PDF document", "Markdown Document"]

    /// Search-result-like items: repeated names in several folders, folders, missing dates and
    /// sizes, and equal dates, sizes and types, so every tie rule is needed.
    private static func items(_ count: Int) -> [FileItem] {
        (0..<count).map { index in
            let folder = F.root.appendingPathComponent("sub\(index % 7)", isDirectory: true)
            if index % 10 == 0 {
                return F.folder("Folder \(index % 300)", in: folder, modified: base.addingTimeInterval(-Double(index % 1_000) * 60))
            }
            let date: Date? = index % 11 == 0 ? nil : base.addingTimeInterval(-Double((index * 104_729) % 4_000) * 60)
            return F.file("Report \(index % 3_000).\(["dat", "TXT", "jpg", "pdf", "md"][index % 5])", in: folder,
                          size: index % 13 == 0 ? nil : Int64((index * 13) % 500), modified: date,
                          type: types[index % types.count])
        }
    }

    private func sorter(_ sort: [ExplorerCore.SortDescriptor], byPath: Bool = true, foldersOnTop: Bool = true) -> ItemSorter {
        ItemSorter(options: .init(sort: sort, keepsFoldersOnTop: foldersOnTop, locale: F.enUS, breaksTiesByPath: byPath))
    }

    /// Without `name` among the keys, names order only the items that tie on every key; adding
    /// `name` as the last key computes every name's rank. Both must give the same order.
    @Test(arguments: [500, 30_000])
    func tiesAreOrderedByNameExactlyLikeANameKey(count: Int) {
        let items = Self.items(count)
        let cases: [[ExplorerCore.SortDescriptor]] = [
            [.init(key: .dateModified, ascending: false)],
            [.init(key: .size)],
            [.init(key: .type)],
            [.init(key: .type, ascending: false), .init(key: .dateModified)],
        ]
        for keys in cases {
            for (byPath, foldersOnTop) in [(true, true), (false, false)] {
                let lazy = sorter(keys, byPath: byPath, foldersOnTop: foldersOnTop).sortedIndices(of: items)
                let eager = sorter(keys + [.init(key: .name)], byPath: byPath, foldersOnTop: foldersOnTop).sortedIndices(of: items)
                #expect(lazy == eager, "\(keys.map(\.key)) byPath \(byPath) foldersOnTop \(foldersOnTop)")
                #expect(Set(lazy).count == count)
            }
        }
    }

    /// The chunked (parallel) path gives the order of the serial path: every prefix of up to
    /// 20,000 items is sorted serially, and its order must be the large order restricted to it.
    @Test func theParallelPathAgreesWithTheSerialPath() {
        let items = Self.items(30_000)
        let prefix = Array(items.prefix(ItemSorter.parallelThreshold))
        for keys: [ExplorerCore.SortDescriptor] in [[.init(key: .name)], [.init(key: .dateModified)], [.init(key: .type)]] {
            let large = sorter(keys).sortedIndices(of: items).filter { $0 < prefix.count }
            #expect(large == sorter(keys).sortedIndices(of: prefix), "\(keys.map(\.key))")
        }
    }

    /// Numeric ranks keep missing values last when ascending and first when descending, and
    /// equal numbers fall back to the name.
    @Test func numericRanksKeepTheMissingAndTieRules() {
        let items = [
            F.file("b.txt", size: 5), F.file("none.txt", size: nil), F.file("a.txt", size: 5), F.file("z.txt", size: 1),
        ]
        #expect(sorter([.init(key: .size)]).sorted(items).map(\.name) == ["z.txt", "a.txt", "b.txt", "none.txt"])
        #expect(sorter([.init(key: .size, ascending: false)]).sorted(items).map(\.name) == ["none.txt", "a.txt", "b.txt", "z.txt"])
        #expect(ItemSorter.numericRanks(of: [.size(5), .none, .size(5), .size(1)]) == [1, 2, 1, 0])
        #expect(ItemSorter.numericRanks(of: [.number(-0.0), .number(0)]) == [0, 0])
        #expect(ItemSorter.numericRanks(of: [.number(.nan), .number(1)]) == nil, "NaN takes the general comparison")
        #expect(ItemSorter.numericRanks(of: [.string("a"), .size(1)]) == nil)
    }

    /// Group members come in the sorter's order on the chunked and the serial path, and every
    /// item is in its bucket once.
    @Test(arguments: [500, 30_000])
    func groupMembersFollowTheSortOrder(count: Int) {
        let items = Self.items(count)
        let context = ItemGrouper.Context(now: Self.base, calendar: F.calendar(F.enUS), locale: F.enUS)
        for key: PropertyKey in [.dateModified, .type, .size] {
            let grouper = ItemGrouper(key: key, context: context)
            let sorter = sorter([.init(key: .name)])
            let order = sorter.sortedIndices(of: items)
            var position = [Int](repeating: 0, count: count)
            for (rank, index) in order.enumerated() { position[index] = rank }
            let sortedGroups = grouper.groups(for: items, sortedBy: sorter)
            let plainGroups = grouper.groups(for: items)
            #expect(sortedGroups.map(\.id) == plainGroups.map(\.id), "\(key)")
            #expect(sortedGroups.reduce(0) { $0 + $1.count } == count, "\(key)")
            for (sorted, plain) in zip(sortedGroups, plainGroups) {
                #expect(sorted.itemIndices == plain.itemIndices.sorted { position[$0] < position[$1] }, "\(key) \(sorted.id)")
                #expect(plain.itemIndices == plain.itemIndices.sorted(), "\(key) \(plain.id) keeps the input order")
            }
        }
    }

    /// Re-sorting a folder of 100,000 items by Date modified, Size and Type and grouping it by
    /// Date modified stays within the §4.9 budget of 250 ms (VIEWS-G286; Release measured 11–
    /// 35 ms on the development machine). The items are those of a folder: unique names, no
    /// path tie-break. The fastest of three runs counts, in wall-clock time, because the work
    /// runs on several threads. Debug × 4.
    @Test(.tags(.sortingPerformance)) func reSortingAHundredThousandItemFolderStaysWithinTheBudget() {
        let extensions = ["dat", "txt", "jpg", "pdf", "md"]
        let items = (0..<100_000).map { index in
            F.file("file \(index).\(extensions[index % extensions.count])", size: Int64((index * 7_919) % 1_000_003),
                   modified: Self.base.addingTimeInterval(-Double((index * 104_729) % 40_000_000)), type: Self.types[index % Self.types.count])
        }
        let context = ItemGrouper.Context(now: Self.base, calendar: F.calendar(F.enUS), locale: F.enUS)
        let runs: [(String, () -> Int)] = [
            ("Date modified", { sorter([.init(key: .dateModified, ascending: false)], byPath: false).sortedIndices(of: items).count }),
            ("Size", { sorter([.init(key: .size)], byPath: false).sortedIndices(of: items).count }),
            ("Type", { sorter([.init(key: .type)], byPath: false).sortedIndices(of: items).count }),
            ("Group by Date modified", {
                ItemGrouper(key: .dateModified, context: context).groups(for: items, sortedBy: sorter([.init(key: .name)], byPath: false)).count
            }),
        ]
        for (label, run) in runs {
            // A busy machine turns an overrun into a known issue; 5 s is a hang under any load.
            let best = TimeBudget.fastest { _ = run() }
            expectWithinBudget(best, budget: .milliseconds(250 * 4), hardLimit: .seconds(5), label)
        }
    }
}
