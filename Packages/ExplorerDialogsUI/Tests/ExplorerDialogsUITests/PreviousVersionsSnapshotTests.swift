import AppKit
import ExplorerCore
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Previous Versions without a snapshot mounter (DEV-155, D-55): the note points to Time Machine
/// and [Open in Time Machine] stands next to it with the accent emphasis.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PreviousVersionsSnapshotTests {
    @Test func localSnapshotsOfferOpenInTimeMachineNextToTheNote() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/Report.txt")
        let note = "“Macintosh HD” has local snapshots. To see versions from them, choose File ▸ Browse Time Machine Backups…"
        fixture.dataSource.setVersions(FileVersionList(itemURL: url, versions: [], notes: [note], localSnapshotsInTimeMachine: true), for: url)
        let controller = try await fixture.open([url], tab: .previousVersions)
        let tab = try #require(controller.tab(.previousVersions) as? PreviousVersionsTab)
        await tab.pendingLoad?.value
        #expect(tab.notesLabel.stringValue == note)
        #expect(!tab.snapshotsButton.isHidden)
        #expect(tab.snapshotsButton.bezelColor == .controlAccentColor)
        tab.snapshotsButton.performClick(nil)
        #expect(fixture.openedURLs.last == PreviousVersionsTab.timeMachineAppURL)
    }

    @Test func withoutLocalSnapshotsTheButtonIsHidden() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/Plain.txt")
        fixture.dataSource.setVersions(FileVersionList(itemURL: url, versions: [], notes: []), for: url)
        let controller = try await fixture.open([url], tab: .previousVersions)
        let tab = try #require(controller.tab(.previousVersions) as? PreviousVersionsTab)
        await tab.pendingLoad?.value
        #expect(tab.snapshotsButton.isHidden)
    }
}
