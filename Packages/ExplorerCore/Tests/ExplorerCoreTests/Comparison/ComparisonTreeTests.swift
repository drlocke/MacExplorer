import Foundation
import Testing
@testable import ExplorerCore

/// Pairs, states, filters and the copy plan (CMP-001, CMP-003, CMP-004, CMP-008).
struct ComparisonTreeTests {
    private static let old = Date(timeIntervalSince1970: 1_000_000), new = Date(timeIntervalSince1970: 2_000_000)

    private static func file(_ name: String, _ size: Int64 = 1, _ date: Date = old) -> ComparisonEntry {
        ComparisonEntry(name: name, kind: .file, size: size, modified: date)
    }
    private static func folder(_ name: String) -> ComparisonEntry { ComparisonEntry(name: name, kind: .folder) }

    /// Texts/{Offer.md (left newer), Notes.txt (same), Contract.pdf (only left)}, Pictures/{a.png}
    /// (same), New/{x, y} (only left), Plan.txt (right newer), old.zip (only right).
    private static func sample() -> ComparisonTree {
        ComparisonTree(pairs: [
            ComparisonPair(relativePath: "New", left: folder("New"), right: nil, subtreeEnd: 3),
            ComparisonPair(relativePath: "New/x", left: file("x", 10), right: nil, parent: 0, depth: 1, subtreeEnd: 2),
            ComparisonPair(relativePath: "New/y", left: file("y", 20), right: nil, parent: 0, depth: 1, subtreeEnd: 3),
            ComparisonPair(relativePath: "Pictures", left: folder("Pictures"), right: folder("Pictures"), subtreeEnd: 5),
            ComparisonPair(relativePath: "Pictures/a.png", left: file("a.png"), right: file("a.png"), parent: 3, depth: 1, subtreeEnd: 5, verdict: .equal),
            ComparisonPair(relativePath: "Texts", left: folder("Texts"), right: folder("texts"), subtreeEnd: 9, rightRelativePath: "texts"),
            ComparisonPair(relativePath: "Texts/Contract.pdf", left: file("Contract.pdf", 5), right: nil, parent: 5, depth: 1, subtreeEnd: 7),
            ComparisonPair(relativePath: "Texts/Notes.txt", left: file("Notes.txt", 3, old), right: file("Notes.txt", 3, new), parent: 5, depth: 1,
                           subtreeEnd: 8, verdict: .equal, rightRelativePath: "texts/Notes.txt"),
            ComparisonPair(relativePath: "Texts/Offer.md", left: file("Offer.md", 4, new), right: file("Offer.md", 3, old), parent: 5, depth: 1,
                           subtreeEnd: 9, rightRelativePath: "texts/Offer.md"),
            ComparisonPair(relativePath: "Plan.txt", left: file("Plan.txt", 7, old), right: file("Plan.txt", 7, new), subtreeEnd: 10, verdict: .different),
            ComparisonPair(relativePath: "old.zip", left: nil, right: file("old.zip", 9), subtreeEnd: 11),
        ])
    }

    @Test func statesComeFromContentsThenDates() {
        let tree = Self.sample()
        #expect(tree.states == [.onlyLeft, .onlyLeft, .onlyLeft, .same, .same, .different, .onlyLeft, .same, .leftNewer, .rightNewer, .onlyRight])
        #expect(tree.differenceCount == 7)
        #expect(tree.counts[.same] == 2)
        #expect(tree.foldersWithDifferences == ["Texts"])
    }

    @Test func aQuickResultIsMarkedUntilTheContentsAreKnown() {
        var tree = ComparisonTree(pairs: [ComparisonPair(relativePath: "a", left: Self.file("a"), right: Self.file("a"), subtreeEnd: 1)])
        #expect(tree.states == [.same])
        #expect(tree.unverified == [true])
        #expect(tree.pairs[0].needsContentComparison)
        tree.apply([0: .different])
        #expect(tree.states == [.different])
        #expect(tree.unverified == [false])
    }

    @Test func aFileAgainstAFolderIsAlwaysDifferent() {
        let tree = ComparisonTree(pairs: [ComparisonPair(relativePath: "a", left: Self.file("a"), right: Self.folder("a"), subtreeEnd: 1)])
        #expect(tree.states == [.different])
        #expect(!tree.pairs[0].needsContentComparison)
        let plan = ComparisonCopyPlan(tree: tree, selection: [0], to: .right)
        #expect(plan.isEmpty)
        #expect(plan.kindMismatches == ["a"])
    }

    @Test func filtersKeepTheParentsOfMatches() {
        let tree = Self.sample()
        let all = Set(ComparisonState.allCases)
        #expect(tree.visibleRows(filter: all, expanded: []) == [0, 3, 5, 9, 10])
        #expect(tree.visibleRows(filter: all, expanded: ["Texts"]) == [0, 3, 5, 6, 7, 8, 9, 10])
        #expect(tree.visibleRows(filter: [.leftNewer], expanded: ["Texts"]) == [5, 8])
        #expect(tree.visibleRows(filter: [.same], expanded: ["Texts", "Pictures"]) == [3, 4, 5, 7])
    }

    @Test func differencesAreWalkedInOrder() {
        let tree = Self.sample()
        let all = Set(ComparisonState.allCases)
        #expect(tree.difference(after: nil, forward: true, filter: all) == 0)
        #expect(tree.difference(after: 6, forward: true, filter: all) == 8)
        #expect(tree.difference(after: 8, forward: false, filter: all) == 6)
        #expect(tree.difference(after: 10, forward: true, filter: all) == nil)
        #expect(tree.difference(after: nil, forward: false, filter: all) == 10)
    }

    @Test func copyingEverythingToTheRightShowsNewAndReplacedItems() {
        let plan = ComparisonCopyPlan(tree: Self.sample(), selection: Array(0 ..< 11), to: .right)
        #expect(plan.items.map(\.sourcePath) == ["New", "Texts/Contract.pdf", "Texts/Offer.md", "Plan.txt"])
        #expect(plan.items.map(\.targetPath) == ["New", "texts/Contract.pdf", "texts/Offer.md", "Plan.txt"])
        #expect(plan.items.map(\.action) == [.create, .create, .replaceOlder, .replaceNewer])
        #expect(plan.createdCount == 4)
        #expect(plan.replacedCount == 2)
        #expect(plan.newerReplacedCount == 1)
        #expect(plan.totalSize == 46)
        #expect(plan.needsConfirmation)
    }

    @Test func copyingFollowsTheFilterAndTheSelection() {
        let tree = Self.sample()
        #expect(ComparisonCopyPlan(tree: tree, selection: [5], to: .right, filter: [.leftNewer]).items.map(\.sourcePath) == ["Texts/Offer.md"])
        #expect(ComparisonCopyPlan(tree: tree, selection: [4, 7], to: .right).isEmpty, "same items are not copied")
        let single = ComparisonCopyPlan(tree: tree, selection: [10], to: .left)
        #expect(single.items.map(\.action) == [.create])
        #expect(!single.needsConfirmation)
        #expect(ComparisonCopyPlan(tree: tree, selection: [10], to: .right).isEmpty, "nothing to copy on that side")
        #expect(ComparisonCopyPlan(tree: tree, selection: [5, 8], to: .right).items.count == 2, "a selected child of a selected folder counts once")
    }

    @Test func namesPairExactlyThenWithoutCase() {
        let decomposed = "u\u{308}ber.txt"
        let pairs = ComparisonTree.align(left: [Self.file("b10"), Self.file("b2"), Self.folder("z"), Self.file("README"), Self.file(decomposed)],
                                         right: [Self.file("readme"), Self.file("b2"), Self.file("über.txt"), Self.file("x")])
        #expect(pairs.map { $0.left?.name ?? "-" } == ["z", "b2", "b10", "README", decomposed, "-"])
        #expect(pairs.map { $0.right?.name ?? "-" } == ["-", "b2", "-", "readme", "über.txt", "x"])
        let ambiguous = ComparisonTree.align(left: [Self.file("Readme")], right: [Self.file("README"), Self.file("readme")])
        #expect(ambiguous.count == 3)
    }

    @Test func requestsKnowTheirPlace() throws {
        let request = ComparisonRequest(left: URL(filePath: "/a/Project"), right: URL(filePath: "/b/Project"), innerPath: "Texts/Offer.md")
        #expect(request.url(.right).path == "/b/Project/Texts/Offer.md")
        #expect(request.title == "Offer.md")
        #expect(request.parent?.innerPath == "Texts")
        #expect(request.parent?.parent?.title == "Project (a) ↔ Project (b)")
        #expect(request.parent?.parent?.parent == nil)
        #expect(try JSONDecoder().decode(ComparisonRequest.self, from: JSONEncoder().encode(request)) == request)
        #expect(request.swapped.identityKey != request.identityKey)
    }
}
