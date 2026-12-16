import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// OPS-G012: the destination folder of an interrupted MacExplorer copy shows the badge "Partial
/// copy" / „Unvollständige Kopie“ (a folder Finder left: "Partial copy (Finder)") in every item
/// view and for VoiceOver, until the copy is resumed.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct PartialCopyBadgeTests {
    /// Documents with an interrupted copy "Backup", Finder's "Photos" and a complete "Other";
    /// the markers come from the fake probe (the Model reads the xattr in production).
    private func makeFixture() async throws -> (BrowserFixture, PartialCopyMarkers) {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Backup", "Photos", "Other"], in: "Documents")
        let markers = PartialCopyMarkers(["Backup": .macExplorer(UUID()), "Photos": .finder])
        fixture.app.itemFacts.partialCopyProbe = { url in markers.state(of: url) }
        return (fixture, markers)
    }

    /// The Model's badge text of a folder (`nil` language: the process language, as the views).
    private func label(_ fixture: BrowserFixture, _ name: String, language: String?) throws -> String? {
        let item = try #require(fixture.tab.contents.item(withID: fixture.rowID(name)))
        return LocalizationOverride.$language.withValue(language) { fixture.app.itemFacts.partialCopyBadge(of: item) }
    }

    @Test func aPartialCopyFolderShowsItsBadgeInTheIconLayoutsAndForVoiceOver() async throws {
        let (fixture, markers) = try await makeFixture()
        let grid = try await fixture.openGrid("Documents", layout: .largeIcons)
        func badgeLabel(_ name: String) -> String? {
            for badge in fixture.gridView(name)?.iconView.badgePlan.badges ?? [] {
                if case .partialCopy(let label) = badge.kind { return label }
            }
            return nil
        }
        try await eventuallyOnMain("the badges appear") { badgeLabel("Backup") != nil && badgeLabel("Photos") != nil }
        #expect(badgeLabel("Other") == nil)
        let backup = try #require(badgeLabel("Backup"))
        let expected = try label(fixture, "Backup", language: nil)
        #expect(backup == expected)
        let backupView = try #require(fixture.gridView("Backup"))
        let badge = try #require(backupView.iconView.badgePlan.badges.first { $0.kind == .partialCopy(backup) })
        #expect(badge.frame.midX > backupView.iconView.iconRect.midX && badge.frame.midY < backupView.iconView.iconRect.midY, "bottom-right")
        // VoiceOver hears it after the name.
        let spoken = try #require(grid.accessibilityDescriptor(for: fixture.rowID("Backup"))?.label)
        #expect(spoken.contains(backup))
        #expect(grid.accessibilityDescriptor(for: fixture.rowID("Other"))?.label.contains(backup) == false)
        // The texts in English and German.
        #expect(try label(fixture, "Backup", language: "en") == "Partial copy")
        #expect(try label(fixture, "Backup", language: "de") == "Unvollständige Kopie")
        #expect(try label(fixture, "Photos", language: "en") == "Partial copy (Finder)")
        #expect(try label(fixture, "Photos", language: "de") == "Unvollständige Kopie (Finder)")

        // The copy is resumed: the marker goes, and so does the badge.
        markers.complete("Backup")
        fixture.app.itemFacts.invalidatePartialCopies()
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents") > 0 }
        let added = fixture.fileSystem.addFile(fixture.home + "/Documents/notes.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [added.url]), in: fixture.home + "/Documents")
        try await eventuallyOnMain("the badge is removed") { fixture.gridView("notes.txt") != nil && badgeLabel("Backup") == nil }
        #expect(badgeLabel("Photos") != nil)
    }

    /// A Resume Copy that ends drops the Model's cache and invalidates the folder's appearance
    /// (ExplorerCommands): the badge and the VoiceOver suffix go at once, without a scroll or
    /// another contents change.
    @Test func invalidatingTheAppearanceAfterAResumeRemovesTheBadgeWithoutScrolling() async throws {
        let (fixture, markers) = try await makeFixture()
        let grid = try await fixture.openGrid("Documents", layout: .largeIcons)
        func badgeLabel(_ name: String) -> String? {
            for badge in fixture.gridView(name)?.iconView.badgePlan.badges ?? [] {
                if case .partialCopy(let label) = badge.kind { return label }
            }
            return nil
        }
        try await eventuallyOnMain("the badge appears") { badgeLabel("Backup") != nil }
        let backup = try #require(badgeLabel("Backup"))
        let id = fixture.rowID("Backup")
        #expect(grid.accessibilityDescriptor(for: id)?.label.contains(backup) == true)

        markers.complete("Backup")
        fixture.app.itemFacts.invalidatePartialCopies()
        try #require(fixture.controller).invalidateAppearance(of: [id])
        try await eventuallyOnMain("the badge is removed") { badgeLabel("Backup") == nil }
        #expect(grid.accessibilityDescriptor(for: id)?.label.contains(backup) == false, "VoiceOver no longer hears it")
        #expect(badgeLabel("Photos") != nil, "the other folder keeps its badge")
    }

    @Test func detailsShowsTheBadgeAndFilesAreNeverAsked() async throws {
        let (fixture, _) = try await makeFixture()
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        func nameCell(_ name: String) -> NameCellView? {
            guard let row = details.tree.firstRow(of: fixture.rowID(name)) else { return nil }
            return fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView
        }
        func hasBadge(_ name: String) -> Bool {
            nameCell(name)?.iconView.badgePlan.badges.contains { badge in
                if case .partialCopy = badge.kind { return true }
                return false
            } ?? false
        }
        try await eventuallyOnMain("the Details row shows the badge") { hasBadge("Backup") }
        #expect(!hasBadge("Other"))
        let backup = try #require(try label(fixture, "Backup", language: nil))
        #expect(nameCell("Backup")?.iconView.accessibilityBadgeStates.contains(backup) == true)
        // Only folders carry the marker; files are never asked.
        let file = FileItem(url: URL(filePath: fixture.home + "/Documents/a.txt"), kind: .file)
        #expect(!BrowserContext.mayBePartialCopy(file))
        #expect(fixture.context.partialCopyLabel(of: file) == nil)
    }
}

/// The partial-copy markers of the test folders, by name.
nonisolated final class PartialCopyMarkers: @unchecked Sendable {
    // @unchecked: the dictionary is only touched under the lock.
    private let lock = NSLock()
    private var states: [String: ItemFactsProvider.PartialCopyState]

    init(_ states: [String: ItemFactsProvider.PartialCopyState]) {
        self.states = states
    }

    func state(of url: URL) -> ItemFactsProvider.PartialCopyState {
        lock.withLock { states[url.lastPathComponent] ?? .complete }
    }

    func complete(_ name: String) {
        lock.withLock { states[name] = .complete }
    }
}
