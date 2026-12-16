import ExplorerCore
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The Git status and last-commit columns (DEV-125) and their suspension in background tabs
/// (TABS-G12).
@MainActor
@Suite("Git columns acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct GitColumnsAcceptanceTests {
    /// A repository in Documents/Repo with one file per status, a folder with a modified and an
    /// untracked file, and a clean folder.
    private func makeFixture() async throws -> (ModelFixture, String) {
        let fixture = try await ModelFixture.make()
        let repo = fixture.home + "/Documents/Repo"
        for name in ["conflict.txt", "new.txt", "added.txt", "staged.txt", "moved.txt", "edited.txt", "renamed.txt", "clean.txt"] {
            fixture.fileSystem.addFile(repo + "/" + name)
        }
        fixture.fileSystem.addFile(repo + "/Mixed/changed.swift")
        fixture.fileSystem.addFile(repo + "/Mixed/fresh.swift")
        fixture.fileSystem.addFile(repo + "/Tidy/done.swift")
        fixture.fakes.git.setRepository(at: repo, entries: [
            GitStatusEntry(kind: .unmerged, path: "conflict.txt"),
            GitStatusEntry(kind: .untracked, path: "new.txt"),
            GitStatusEntry(kind: .changed, indexStatus: "A", path: "added.txt"),
            GitStatusEntry(kind: .changed, indexStatus: "M", path: "staged.txt"),
            GitStatusEntry(kind: .renamedOrCopied, indexStatus: "R", path: "moved.txt", originalPath: "old.txt"),
            GitStatusEntry(kind: .changed, worktreeStatus: "M", path: "edited.txt"),
            GitStatusEntry(kind: .renamedOrCopied, worktreeStatus: "R", path: "renamed.txt", originalPath: "before.txt"),
            GitStatusEntry(kind: .changed, worktreeStatus: "M", path: "Mixed/changed.swift"),
            GitStatusEntry(kind: .untracked, path: "Mixed/fresh.swift"),
        ])
        return (fixture, repo)
    }

    private func value(_ tab: TabModel, _ path: String, _ key: PropertyKey = .gitStatus) -> PropertyValue? {
        tab.directory?.extendedValue(of: ItemID(url: URL(filePath: path)), key: key)
    }

    // MARK: DEV-125

    @Test func theStatusColumnShowsEachStatusAndFoldersTheirMostImportantOne() async throws {
        let (fixture, repo) = try await makeFixture()
        let window = try await fixture.openWindow(at: "Documents/Repo")
        let tab = try #require(window.activeTab)
        tab.metadata.setColumns([.name, .gitStatus])
        tab.metadata.update(visible: tab.contents.snapshot.items.map(\.id))

        try await eventuallyOnMain("the repository is found") { tab.git.isInsideRepository }
        #expect(tab.propertyLocationContext.isInsideGitRepository)
        let offered = PropertyCatalog.headerMenuColumns(for: .generalItems, currentColumns: [.name], context: tab.propertyLocationContext)
        #expect(offered.contains(.gitStatus) && offered.contains(.gitLastCommitMessage) && offered.contains(.gitLastCommitDate))
        try await eventuallyOnMain("the statuses are stored") { value(tab, repo + "/edited.txt") != nil }

        let expected: [(String, GitFileStatus)] = [
            ("conflict.txt", .mergeConflict), ("new.txt", .untracked), ("added.txt", .added), ("staged.txt", .staged),
            ("moved.txt", .stagedRenamed), ("edited.txt", .modified), ("renamed.txt", .renamed),
        ]
        for (name, status) in expected {
            #expect(value(tab, repo + "/" + name) == status.propertyValue, "\(name)")
            #expect(tab.git.fileStatus(of: ItemID(url: URL(filePath: repo + "/" + name))) == status, "\(name)")
        }
        // D-29: a folder shows its contents' highest-priority status; clean items are blank.
        #expect(value(tab, repo + "/Mixed") == GitFileStatus.untracked.propertyValue)
        #expect(value(tab, repo + "/Tidy") == PropertyValue.none)
        #expect(value(tab, repo + "/clean.txt") == PropertyValue.none)
        #expect(tab.git.fileStatus(of: ItemID(url: URL(filePath: repo + "/clean.txt"))) == nil)

        LocalizationOverride.withLanguage("en") {
            #expect(GitFileStatus.allCases.map(\.label) == ["Merge Conflict", "Untracked", "Added", "Staged", "Staged (renamed)", "Modified", "Renamed"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(GitFileStatus.allCases.map(\.label) == ["Zusammenführungskonflikt", "Nicht nachverfolgt", "Hinzugefügt", "Bereitgestellt",
                                                             "Bereitgestellt (umbenannt)", "Geändert", "Umbenannt"])
        }
        #expect(GitFileStatus.allCases.map(\.badgeLetter) == ["C", "U", "A", "S", "R", "M", "R"])

        // A change of the repository (a commit, git add) is read again.
        fixture.fakes.git.setEntries([GitStatusEntry(kind: .changed, indexStatus: "M", path: "edited.txt")], at: repo)
        let reads = fixture.fakes.git.statusReads
        fixture.fakes.git.sendChange(of: repo)
        try await eventuallyOnMain("the new status") { value(tab, repo + "/edited.txt") == GitFileStatus.staged.propertyValue }
        #expect(fixture.fakes.git.statusReads > reads)
        #expect(value(tab, repo + "/new.txt") == PropertyValue.none)

        // Outside the repository the columns are not offered.
        _ = await tab.navigate(to: fixture.location("Downloads"))
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("left the repository") { !tab.git.isInsideRepository }
        #expect(!tab.propertyLocationContext.isInsideGitRepository)
    }

    @Test func lastCommitsAreReadOnlyForTheVisibleRows() async throws {
        let (fixture, repo) = try await makeFixture()
        fixture.fakes.git.setLastCommit(GitCommitInfo(message: "Fix the parser", author: "Alex", date: Date(timeIntervalSinceReferenceDate: 800_000_000)),
                                        for: repo + "/edited.txt")
        let window = try await fixture.openWindow(at: "Documents/Repo")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain { tab.git.isInsideRepository }
        let visible = [ItemID(url: URL(filePath: repo + "/edited.txt")), ItemID(url: URL(filePath: repo + "/new.txt"))]

        // Without a last-commit column nothing is read.
        tab.metadata.setColumns([.name, .gitStatus])
        tab.metadata.update(visible: visible)
        await fixture.settle()
        #expect(fixture.fakes.git.lastCommitRequests.isEmpty)

        tab.metadata.setColumns([.name, .gitStatus, .gitLastCommitMessage, .gitLastCommitAuthor, .gitLastCommitDate])
        try await eventuallyOnMain("the commit of the visible row") { value(tab, repo + "/edited.txt", .gitLastCommitMessage) != nil }
        #expect(Set(fixture.fakes.git.lastCommitRequests.flatMap { $0 }.map(\.modelPath)) == [repo + "/edited.txt", repo + "/new.txt"],
                "only the visible rows")
        #expect(value(tab, repo + "/edited.txt", .gitLastCommitMessage) == .string("Fix the parser"))
        #expect(value(tab, repo + "/edited.txt", .gitLastCommitAuthor) == .string("Alex"))
        #expect(value(tab, repo + "/edited.txt", .gitLastCommitDate) == .date(Date(timeIntervalSinceReferenceDate: 800_000_000)))
        #expect(value(tab, repo + "/new.txt", .gitLastCommitMessage) == PropertyValue.none)
        #expect(value(tab, repo + "/clean.txt", .gitLastCommitMessage) == nil, "rows that were never visible are not read")

        // Scrolling reads only the rows that became visible.
        let requests = fixture.fakes.git.lastCommitRequests.count
        tab.metadata.update(visible: visible + [ItemID(url: URL(filePath: repo + "/clean.txt"))])
        try await eventuallyOnMain { fixture.fakes.git.lastCommitRequests.count == requests + 1 }
        #expect(fixture.fakes.git.lastCommitRequests.last?.map(\.modelPath) == [repo + "/clean.txt"])
    }

    // MARK: TABS-G12

    @Test func gitRunsOnlyForTheForegroundTab() async throws {
        let (fixture, repo) = try await makeFixture()
        let window = try await fixture.openWindow(at: "Documents/Repo")
        let tab = try #require(window.activeTab)
        tab.metadata.setColumns([.name, .gitStatus])
        tab.metadata.update(visible: tab.contents.snapshot.items.map(\.id))
        try await eventuallyOnMain { value(tab, repo + "/edited.txt") != nil }

        let other = window.openTab(at: fixture.location("Downloads"), activate: true)
        try await fixture.waitUntilLoaded(other)
        try await eventuallyOnMain("the background tab suspends Git") { tab.git.isSuspended }
        let reads = fixture.fakes.git.statusReads
        fixture.fakes.git.sendChange(of: repo)
        await fixture.settle()
        #expect(fixture.fakes.git.statusReads == reads, "no git call for a background tab")

        // A background tab that is shown reads the status again.
        window.select(tab)
        try await eventuallyOnMain("the shown tab reads again") { fixture.fakes.git.statusReads > reads }
        #expect(!tab.git.isSuspended)
    }
}
