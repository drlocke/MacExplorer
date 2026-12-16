import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// DEV-125: inside a repository the icon layouts badge items with their Git status letter
/// (C, U, A, S, R, M); folders show their contents' highest-priority status (D-29); clean items,
/// List and Details show none.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct GitBadgeTests {
    @Test func iconLayoutsBadgeItemsWithTheirGitStatus() async throws {
        let fixture = try await BrowserFixture.make()
        let repo = fixture.home + "/Documents/Repo"
        for name in ["conflict.txt", "new.txt", "edited.txt", "staged.txt", "clean.txt"] { fixture.fileSystem.addFile(repo + "/" + name) }
        fixture.fileSystem.addFile(repo + "/Mixed/changed.swift")
        fixture.fileSystem.addFile(repo + "/Mixed/fresh.swift")
        fixture.fileSystem.addFile(repo + "/Tidy/done.swift")
        fixture.fakes.git.setRepository(at: repo, entries: [
            .init(kind: .unmerged, path: "conflict.txt"),
            .init(kind: .untracked, path: "new.txt"),
            .init(kind: .changed, worktreeStatus: "M", path: "edited.txt"),
            .init(kind: .changed, indexStatus: "M", path: "staged.txt"),
            .init(kind: .changed, worktreeStatus: "M", path: "Mixed/changed.swift"),
            .init(kind: .untracked, path: "Mixed/fresh.swift"),
        ])
        try await fixture.openGrid("Documents/Repo", layout: .largeIcons)
        func badge(_ name: String) -> GitBadgeStatus? { fixture.gridView(name)?.iconView.content?.gitStatus }
        try await eventuallyOnMain("the statuses arrive") {
            fixture.fakes.scheduler.advance(by: 0.1)
            return fixture.tab.git.isInsideRepository && badge("edited.txt") == .modified
        }
        #expect(badge("conflict.txt") == .mergeConflict)
        #expect(badge("new.txt") == .untracked)
        #expect(badge("staged.txt") == .staged)
        #expect(badge("Mixed") == .untracked, "a folder shows its contents' highest-priority status")
        #expect(badge("Tidy") == nil)
        #expect(badge("clean.txt") == nil)
        let edited = try #require(fixture.gridView("edited.txt"))
        #expect(edited.iconView.badgePlan.badges.contains { $0.kind == .icon(.gitStatus(.modified)) })
        #expect([GitBadgeStatus.untracked, .added, .staged, .stagedRenamed, .modified, .renamed].map(\.letter) == ["U", "A", "S", "R", "M", "R"])
        // VoiceOver hears the status.
        let label = try #require(fixture.grid?.accessibilityDescriptor(for: fixture.rowID("edited.txt"))?.label)
        #expect(label.contains(GitBadgeStatus.modified.label))
        LocalizationOverride.$language.withValue("en") { #expect(GitBadgeStatus.modified.label == "Modified") }
        LocalizationOverride.$language.withValue("de") { #expect(GitBadgeStatus.modified.label == "Geändert") }

        // Tiles and Content keep the badge; List does not.
        try await fixture.switchLayout(.tiles)
        #expect(badge("edited.txt") == .modified)
        try await fixture.switchLayout(.list)
        #expect(badge("edited.txt") == nil)
    }

    @Test func theHeaderMenuOffersTheGitColumnsInsideARepositoryOnly() async throws {
        let fixture = try await BrowserFixture.make()
        let repo = fixture.home + "/Documents/Repo"
        fixture.fileSystem.addFile(repo + "/edited.txt")
        fixture.files(["plain.txt"], in: "Downloads")
        fixture.fakes.git.setRepository(at: repo, entries: [.init(kind: .changed, worktreeStatus: "M", path: "edited.txt")])
        try await fixture.open("Documents/Repo")
        try await eventuallyOnMain("the repository is known") {
            fixture.fakes.scheduler.advance(by: 0.1)
            return fixture.tab.git.isInsideRepository
        }
        let details = try #require(fixture.details)
        let inside = ColumnHeaderMenu(controller: details, context: fixture.context, key: .name).menuColumns
        #expect(inside.contains(.gitStatus))
        #expect(inside.contains(.gitLastCommitMessage))
        #expect(fixture.tab.propertyLocationContext.isInsideGitRepository)
        // The menu shows them as columns to check.
        details.headerMenuRequested(.name, invocation: .keyboard(anchorRect: NSRect(x: 0, y: 0, width: 80, height: 20), modifierFlags: []),
                                    in: details.headerView)
        let menu = try #require(fixture.popper.lastMenu)
        menu.delegate?.menuNeedsUpdate?(menu)
        let gitTitle = try #require(PropertyCatalog.descriptor(for: .gitStatus)?.title)
        #expect(menu.items.contains { $0.title == gitTitle })

        _ = await fixture.tab.navigate(to: fixture.location("Downloads"))
        try await fixture.waitUntilLoaded(fixture.tab)
        let outside = ColumnHeaderMenu(controller: try #require(fixture.details), context: fixture.context, key: .name).menuColumns
        #expect(!outside.contains(.gitStatus))
    }

    @Test func outsideARepositoryNoItemHasAGitBadge() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        await fixture.settleGrid()
        #expect(!fixture.tab.git.isInsideRepository)
        #expect(fixture.gridView("a.txt")?.iconView.content?.gitStatus == nil)
    }
}
