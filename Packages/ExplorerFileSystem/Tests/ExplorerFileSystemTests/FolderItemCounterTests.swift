import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// FolderItemCounter: `itemCount` ("12 items", VIEWS-G242), the 200 ms budget, dataless folders
/// (VIEWS-G274) and the navigation pane's expand chevrons.
@Suite(.timeLimit(.minutes(3)))
struct FolderItemCounterTests {
    @Test func countsVisibleItemsLikeTheListing() async throws {
        let directory = try TemporaryDirectory()
        for index in 0..<12 { try directory.createFile("file\(index).txt") }
        try directory.createFile(".dot")
        try directory.createFile(".DS_Store")
        try directory.createFile("flagged.txt")
        try directory.setHidden("flagged.txt")
        let counter = FolderItemCounter()
        // Hidden items off: 12 (VIEWS-G242: the count excludes hidden entries).
        #expect(try await counter.itemCount(of: directory.url) == FolderItemCount(count: 12))
        // Hidden items on, protected files hidden: + .dot and flagged.txt, not .DS_Store.
        let hidden = FolderItemCounter.Visibility(showsHiddenItems: true)
        #expect(try await counter.itemCount(of: directory.url, visibility: hidden) == FolderItemCount(count: 14))
        // Everything visible: the O(1) entry count.
        let everything = FolderItemCounter.Visibility(showsHiddenItems: true, hidesProtectedSystemFiles: false)
        #expect(try await counter.itemCount(of: directory.url, visibility: everything) == FolderItemCount(count: 15))
        #expect(FolderItemCounter.entryCount(atPath: directory.url.path) == 15)
    }

    @Test func legacyCloudStubsCountAsTheirItems() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile(".Report.pdf.icloud", data: try TestFiles.plist(["NSURLNameKey": "Report.pdf", "NSURLFileSizeKey": 10]))
        try directory.createFile("a.txt")
        #expect(try await FolderItemCounter().itemCount(of: directory.url)?.count == 2)
    }

    @Test func theTimeBudgetMakesALowerBound() async throws {
        let directory = try TemporaryDirectory()
        TestFiles.createFiles(count: 50, in: directory.url)
        let exhausted = FolderItemCounter(timeBudget: .zero)
        let count = try #require(try await exhausted.itemCount(of: directory.url))
        #expect(count.isLowerBound)
        #expect(count.count < 50)
        let complete = try #require(try await FolderItemCounter().itemCount(of: directory.url))
        #expect(!complete.isLowerBound)
        #expect(complete.count == 50)
    }

    @Test func emptyMissingAndNonFolderItems() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("Empty")
        let file = try directory.createFile("file.txt")
        let counter = FolderItemCounter()
        #expect(try await counter.itemCount(of: directory.url("Empty")) == FolderItemCount(count: 0))
        await #expect(throws: ExplorerError.self) { _ = try await counter.itemCount(of: directory.url("missing")) }
        do {
            _ = try await counter.itemCount(of: file)
            Issue.record("A file has no item count")
        } catch let error as ExplorerError {
            #expect(error.posixCode == ENOTDIR)
        }
        try directory.createFolder("Closed")
        TestFiles.chmod(directory.url("Closed"), 0o000)
        defer { TestFiles.chmod(directory.url("Closed"), 0o755) }
        do {
            _ = try await counter.itemCount(of: directory.url("Closed"))
            Issue.record("An unreadable folder cannot be counted")
        } catch let error as ExplorerError {
            #expect(error.kind == .accessDenied)
        }
    }

    @Test func subfoldersForTheExpandChevron() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Files/a.txt")
        try directory.createFile("Packages/Tool.app/Contents/Info.plist")
        try directory.createFolder("Nested/Child")
        try directory.createFolder("HiddenOnly/.secret")
        let counter = FolderItemCounter()
        #expect(try await !counter.hasSubfolders(directory.url("Files")))
        #expect(try await !counter.hasSubfolders(directory.url("Packages")))
        #expect(try await counter.hasSubfolders(directory.url("Nested")))
        #expect(try await !counter.hasSubfolders(directory.url("HiddenOnly")))
        #expect(try await counter.hasSubfolders(directory.url("HiddenOnly"), visibility: .init(showsHiddenItems: true)))
        // Without time to look, the chevron is shown.
        #expect(try await FolderItemCounter(timeBudget: .zero).hasSubfolders(directory.url("Files")))
    }

    @Test func countsRunOnTheMetadataLaneWithTheDatalessPolicyOff() async throws {
        let scheduler = IOScheduler(labelPrefix: "test.counter")
        let policy = try await scheduler.run(.metadata) { DatalessIOPolicy.currentThread }
        #expect(policy == .doNotMaterialize)
        let directory = try TemporaryDirectory()
        try directory.createFile("x.txt")
        #expect(try await FolderItemCounter(scheduler: scheduler).itemCount(of: directory.url)?.count == 1)
    }
}
