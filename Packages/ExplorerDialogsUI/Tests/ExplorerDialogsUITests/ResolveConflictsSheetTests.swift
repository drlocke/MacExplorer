import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// An in-memory version store: one current version and its conflicts.
nonisolated final class MemoryVersionStore: CloudVersionStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [CloudFileVersion]
    private var resolvedIDs: [String] = []
    private var copies: [(String, URL)] = []
    private var replacedWith: String?

    init(_ versions: [CloudFileVersion]) {
        stored = versions
    }

    var resolved: [String] { lock.withLock { resolvedIDs } }
    var copiedVersions: [(String, URL)] { lock.withLock { copies } }
    var replacement: String? { lock.withLock { replacedWith } }

    func versions(of url: URL) throws -> [CloudFileVersion] { lock.withLock { stored } }
    func replaceItem(at url: URL, with versionID: String) throws { lock.withLock { replacedWith = versionID } }
    func copyVersion(_ versionID: String, of url: URL, to destination: URL) throws {
        lock.withLock { copies.append((versionID, destination)) }
        try Data(versionID.utf8).write(to: destination)
    }
    func markResolved(_ versionIDs: [String], of url: URL) throws { lock.withLock { resolvedIDs += versionIDs } }
    func removeOtherVersions(of url: URL) throws { lock.withLock { stored.removeAll { !$0.isCurrent } } }
}

/// Resolve Conflicts… (DEV-068): the versions with date and computer, Keep This Version,
/// Keep Both and Keep All.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ResolveConflictsSheetTests {
    static let current = CloudFileVersion(id: "current", isCurrent: true, modificationDate: Date(timeIntervalSinceReferenceDate: 800_000_000),
                                          savingComputer: "Alex’s MacBook Pro", contentsURL: URL(filePath: "/tmp/current"))
    static let conflict = CloudFileVersion(id: "conflict", isCurrent: false, modificationDate: Date(timeIntervalSinceReferenceDate: 800_100_000),
                                           savingComputer: "Alex’s iMac", contentsURL: URL(filePath: "/tmp/conflict"))

    private func start(_ fixture: CoordinatorFixture, store: MemoryVersionStore, item: URL)
        async throws -> (Task<ResolveConflictsOutcome, Never>, ResolveConflictsSheet) {
        let cloud = fixture.coordinator.cloud
        let anchor = fixture.anchor
        let resolver = CloudConflictResolver(store: store)
        let task = Task { await cloud.resolveConflicts(of: item, resolver: resolver, namingStyle: .windows, anchor: anchor) }
        _ = try await fixture.base.waitForPresentation()
        return (task, try #require(cloud.currentConflictsSheet))
    }

    @Test func theSheetListsTheCurrentAndTheConflictingVersions() async throws {
        let fixture = try await CoordinatorFixture.make()
        let item = try fixture.base.temp.createFile("Users/alex/Report.docx", contents: "now")
        let store = MemoryVersionStore([Self.conflict, Self.current])
        try await inLanguage("en") {
            let (task, sheet) = try await start(fixture, store: store, item: item)
            #expect(sheet.window.title == "Resolve Conflicts for “Report.docx”")
            #expect(sheet.tableView.numberOfRows == 2)
            #expect(sheet.versions.map(\.id) == ["current", "conflict"], "the current version first")
            let first = sheet.texts(of: sheet.versions[0])
            #expect(first.kind == "Current version")
            #expect(first.computer == "Saved on “Alex’s MacBook Pro”")
            #expect(!first.date.isEmpty)
            #expect(sheet.texts(of: sheet.versions[1]).kind == "Conflicting version")
            #expect(sheet.keepThisButton.title == "Keep This Version")
            #expect(sheet.keepBothButton.title == "Keep Both")
            #expect(sheet.keepAllButton.title == "Keep All")
            #expect(!sheet.keepBothButton.isEnabled, "Keep Both needs a conflicting version")
            sheet.select("conflict")
            #expect(sheet.keepBothButton.isEnabled)
            await sheet.perform("cancel")
            #expect(await task.value == .cancelled)
            #expect(store.resolved.isEmpty)
        }
    }

    @Test func keepThisVersionMarksTheConflictResolved() async throws {
        let fixture = try await CoordinatorFixture.make()
        let item = try fixture.base.temp.createFile("Users/alex/Report.docx", contents: "now")
        let store = MemoryVersionStore([Self.current, Self.conflict])
        let (task, sheet) = try await start(fixture, store: store, item: item)
        sheet.select("conflict")
        await sheet.perform("keepThis")
        #expect(await task.value == .keptVersion("conflict"))
        #expect(store.replacement == "conflict")
        #expect(store.resolved == ["conflict"])
    }

    @Test func keepBothSavesACopyWithTheDuplicateName() async throws {
        let fixture = try await CoordinatorFixture.make()
        let item = try fixture.base.temp.createFile("Users/alex/Report.docx", contents: "now")
        let store = MemoryVersionStore([Self.current, Self.conflict])
        let (task, sheet) = try await start(fixture, store: store, item: item)
        sheet.select("conflict")
        await sheet.perform("keepBoth")
        guard case .keptBoth(let copy) = await task.value else {
            Issue.record("Keep Both saves a copy")
            return
        }
        // The resolver names the copy on its own queue, in the process language.
        #expect(["Report - Copy.docx", "Report - Kopie.docx"].contains(copy.lastPathComponent), "the duplicate naming style")
        #expect(store.copiedVersions.map(\.0) == ["conflict"])
        #expect(store.resolved == ["conflict"])
    }

    @Test func keepAllAndGermanTexts() async throws {
        let fixture = try await CoordinatorFixture.make()
        let item = try fixture.base.temp.createFile("Users/alex/Bericht.docx", contents: "now")
        let store = MemoryVersionStore([Self.current, Self.conflict])
        try await inLanguage("de") {
            let (task, sheet) = try await start(fixture, store: store, item: item)
            #expect(sheet.window.title == "Konflikte für „Bericht.docx“ lösen")
            #expect(sheet.keepThisButton.title == "Diese Version behalten")
            #expect(sheet.keepBothButton.title == "Beide behalten")
            #expect(sheet.keepAllButton.title == "Alle behalten")
            #expect(sheet.texts(of: Self.conflict).kind == "Konfliktversion")
            await sheet.perform("keepAll")
            guard case .keptAll(let copies) = await task.value else {
                Issue.record("Keep All")
                return
            }
            #expect(copies.count == 1)
            #expect(store.resolved == ["conflict"])
        }
    }
}
