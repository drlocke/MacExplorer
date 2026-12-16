import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-068: Resolve Conflicts… with an in-memory version store.
@Suite(.timeLimit(.minutes(3)))
struct CloudConflictResolverTests {
    struct Harness {
        let directory: TemporaryDirectory
        let store = DeviceMemoryVersionStore()
        let resolver: CloudConflictResolver
        let item: URL

        init() throws {
            directory = try TemporaryDirectory()
            item = try directory.createFile("Report.docx", contents: "current")
            let mine = try directory.createFile(".versions/mine", contents: "mine")
            let theirs = try directory.createFile(".versions/theirs", contents: "theirs")
            store.set([
                CloudFileVersion(id: "older", isCurrent: false, modificationDate: Date(timeIntervalSince1970: 100), savingComputer: "Alex's iMac",
                                 contentsURL: theirs),
                CloudFileVersion(id: "current", isCurrent: true, modificationDate: Date(timeIntervalSince1970: 50), savingComputer: nil,
                                 contentsURL: item),
                CloudFileVersion(id: "newer", isCurrent: false, modificationDate: Date(timeIntervalSince1970: 200),
                                 savingComputer: "Alex's MacBook Pro", contentsURL: mine),
            ], for: item)
            resolver = CloudConflictResolver(store: store)
        }
    }

    @Test func theCurrentVersionComesFirstThenNewestConflicts() async throws {
        let harness = try Harness()
        let versions = try await harness.resolver.versions(of: harness.item)
        #expect(versions.map(\.id) == ["current", "newer", "older"])
        #expect(versions[1].savingComputer == "Alex's MacBook Pro")
    }

    @Test func keepThisVersionReplacesAndResolvesEverything() async throws {
        let harness = try Harness()
        try await harness.resolver.keepVersion("newer", of: harness.item)
        #expect(harness.store.calls == ["replace newer", "resolve newer,older", "removeOthers"])
        #expect(harness.store.resolvedIDs == ["newer", "older"])
        let current = try Harness()
        try await current.resolver.keepVersion("current", of: current.item)
        #expect(current.store.calls == ["resolve newer,older", "removeOthers"], "keeping the current version replaces nothing")
        await #expect(throws: ExplorerError.self) { try await current.resolver.keepVersion("unknown", of: current.item) }
    }

    @Test func keepBothSavesTheOtherVersionAsACopy() async throws {
        let harness = try Harness()
        let copy = try await LocalizationOverride.withLanguage("en") { try await harness.resolver.keepBoth("newer", of: harness.item) }
        #expect(copy.lastPathComponent == "Report - Copy.docx")
        #expect(try String(contentsOf: copy, encoding: .utf8) == "mine")
        #expect(harness.store.resolvedIDs == ["newer"])
        #expect(try String(contentsOf: harness.item, encoding: .utf8) == "current", "the current item stays")
        let second = try await LocalizationOverride.withLanguage("en") { try await harness.resolver.keepBoth("older", of: harness.item) }
        #expect(second.lastPathComponent == "Report - Copy (2).docx")
        await #expect(throws: ExplorerError.self) { _ = try await harness.resolver.keepBoth("current", of: harness.item) }
    }

    @Test func keepBothUsesTheDuplicateNamingStyle() async throws {
        let harness = try Harness()
        let finder = try await LocalizationOverride.withLanguage("en") {
            try await harness.resolver.keepBoth("newer", of: harness.item, namingStyle: .finder)
        }
        #expect(finder.lastPathComponent == "Report copy.docx")
        let german = try Harness()
        let kopie = try await LocalizationOverride.withLanguage("de") { try await german.resolver.keepBoth("newer", of: german.item) }
        #expect(kopie.lastPathComponent == "Report - Kopie.docx")
    }

    @Test func keepAllSavesEveryConflict() async throws {
        let harness = try Harness()
        let copies = try await LocalizationOverride.withLanguage("en") { try await harness.resolver.keepAll(of: harness.item) }
        #expect(copies.map(\.lastPathComponent) == ["Report - Copy.docx", "Report - Copy (2).docx"])
        #expect(harness.store.resolvedIDs == ["newer", "older"])
        #expect(harness.store.calls.last == "removeOthers")
    }

    @Test func texts() {
        #expect(LocalizationOverride.withLanguage("en") {
            [CloudConflictResolver.keepThisVersionTitle, CloudConflictResolver.keepBothTitle, CloudConflictResolver.keepAllTitle]
        } == ["Keep This Version", "Keep Both", "Keep All"])
        #expect(LocalizationOverride.withLanguage("de") {
            [CloudConflictResolver.keepThisVersionTitle, CloudConflictResolver.keepBothTitle, CloudConflictResolver.keepAllTitle]
        } == ["Diese Version behalten", "Beide behalten", "Alle behalten"])
        #expect(LocalizationOverride.withLanguage("en") { CloudConflictResolver.savedOnText("Alex's iMac") } == "Saved on “Alex's iMac”")
        #expect(LocalizationOverride.withLanguage("de") { CloudConflictResolver.savedOnText("iMac") } == "Gesichert auf „iMac“")
    }

    /// The real `NSFileVersion` store on a local file without conflicts.
    @Test func systemStoreListsTheCurrentVersionOfALocalFile() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("local.txt", contents: "x")
        let versions = try SystemFileVersionStore().versions(of: file)
        #expect(versions.count == 1)
        #expect(versions.first?.isCurrent == true)
    }
}
