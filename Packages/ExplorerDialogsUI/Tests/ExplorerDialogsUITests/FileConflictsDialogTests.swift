import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The detailed "File Conflicts" dialog (OPS-060, A11Y-G014, D-41, CMD-455).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct FileConflictsDialogTests {
    static let job = progress(.copy, source: "Documents", destination: "Downloads", items: 12)
    static let base = Date(timeIntervalSinceReferenceDate: 800_000_000)

    static var threeConflicts: [FileConflict] {
        [conflict("a.txt"), conflict("b.txt"), conflict("c.txt")]
    }

    // MARK: D-41 semantics

    @Test func theBoxesDecideReplaceKeepExistingKeepBothOrSkip() {
        let model = FileConflictsModel(conflicts: Self.threeConflicts + [conflict("d.txt")], job: Self.job)
        #expect(model.resolutions == [.skip, .skip, .skip, .skip], "no row is preselected")
        model.set(.incoming, of: 0, to: true)
        model.set(.existing, of: 1, to: true)
        model.set(.incoming, of: 2, to: true)
        model.set(.existing, of: 2, to: true)
        #expect(model.resolutions == [.replace, .skip, .keepBoth, .skip])
        #expect(model.answer == ConflictAnswer(resolutions: [.replace, .skip, .keepBoth, .skip], standing: [:], skipsIdenticalFiles: false))
    }

    @Test func columnHeadersAreTriStateAndToggleTheColumn() {
        let model = FileConflictsModel(conflicts: Self.threeConflicts, job: Self.job)
        #expect(model.headerState(.incoming) == .off)
        model.set(.incoming, of: 1, to: true)
        #expect(model.headerState(.incoming) == .mixed)
        model.toggleColumn(.incoming)
        #expect(model.headerState(.incoming) == .on)
        #expect(model.resolutions == [.replace, .replace, .replace])
        model.toggleColumn(.incoming)
        #expect(model.headerState(.incoming) == .off)
        model.toggleColumn(.existing)
        #expect(model.resolutions == [.skip, .skip, .skip])
        #expect(model.headerState(.existing) == .on)
    }

    @Test func identicalFilesAreSkippedWithinOneOrTwoSeconds() {
        let conflicts = [
            conflict("same.txt", sourceSize: 10, destinationSize: 10, sourceDate: Self.base, destinationDate: Self.base.addingTimeInterval(1)),
            conflict("fat.txt", sourceSize: 10, destinationSize: 10, sourceDate: Self.base, destinationDate: Self.base.addingTimeInterval(2), fat: true),
            conflict("apfs.txt", sourceSize: 10, destinationSize: 10, sourceDate: Self.base, destinationDate: Self.base.addingTimeInterval(2)),
            conflict("size.txt", sourceSize: 10, destinationSize: 11, sourceDate: Self.base, destinationDate: Self.base),
        ]
        let model = FileConflictsModel(conflicts: conflicts, job: Self.job)
        #expect(model.rows.map(\.isIdentical) == [true, true, false, false])
        #expect(model.identicalCount == 2)
        model.toggleColumn(.incoming)
        model.skipsIdenticalFiles = true
        #expect(!model.isEditable(0))
        #expect(model.resolutions == [.skip, .skip, .replace, .replace])
        #expect(model.answer.skipsIdenticalFiles)
        model.toggle(.existing, of: 0)
        #expect(!model.isChecked(.existing, of: 0), "identical rows cannot be changed while they are skipped")
    }

    // MARK: Texts (A11Y-G014)

    @Test func summaryAndHeadersInBothLanguages() {
        let conflicts = (0..<12).map { conflict("f\($0).txt") }
        let model = FileConflictsModel(conflicts: conflicts, job: Self.job)
        for index in 0..<3 { model.set(.incoming, of: index, to: true) }
        for index in 3..<5 {
            model.set(.incoming, of: index, to: true)
            model.set(.existing, of: index, to: true)
        }
        LocalizationOverride.withLanguage("en") {
            #expect(model.summaryText == "3 of 12 files will be replaced, 2 kept, 7 skipped")
            #expect(model.title == "12 File Conflicts")
            #expect(model.incomingHeader == "Files from Documents")
            #expect(model.existingHeader == "Files already in Downloads")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(model.summaryText == "3 von 12 Dateien werden ersetzt, 2 behalten, 7 übersprungen")
            #expect(model.title == "12 Dateikonflikte")
            #expect(model.incomingHeader == "Dateien aus Documents")
            #expect(model.existingHeader == "Bereits in Downloads vorhandene Dateien")
        }
    }

    @Test func checkboxLabelsAreSelfContainedWithNewerAndLarger() {
        let model = FileConflictsModel(conflicts: [conflict("report.docx", sourceSize: 14_336, destinationSize: 2_048)], job: Self.job)
        LocalizationOverride.withLanguage("en") {
            let formatter = DialogFormatter(settings: AppSettings())
            let incoming = model.accessibilityLabel(.incoming, of: 0, formatter: formatter)
            #expect(incoming.hasPrefix("Keep report.docx from “Documents”, 14.0 kilobytes, modified "))
            #expect(incoming.hasSuffix(", newer, larger"))
            let existing = model.accessibilityLabel(.existing, of: 0, formatter: formatter)
            #expect(existing.hasPrefix("Keep report.docx already in “Downloads”, 2.00 kilobytes"))
            #expect(!existing.contains("newer"))
            #expect(model.dateText(.incoming, of: 0, formatter: formatter, marksComparisons: true).hasSuffix(" (newer)"))
            #expect(model.sizeText(.incoming, of: 0, formatter: formatter, marksComparisons: true) == "14.0 KB (larger)")
            #expect(model.sizeText(.incoming, of: 0, formatter: formatter, marksComparisons: false) == "14.0 KB")
        }
        LocalizationOverride.withLanguage("de") {
            let formatter = DialogFormatter(settings: AppSettings())
            let incoming = model.accessibilityLabel(.incoming, of: 0, formatter: formatter)
            #expect(incoming.hasPrefix("report.docx aus „Documents“ behalten, 14,0 Kilobyte"))
            #expect(incoming.hasSuffix(", neuer, größer"))
        }
    }

    // MARK: The dialog

    @Test func theDialogShowsBoldComparisonsAndUpdatesTheSummary() async throws {
        let fixture = try await DialogFixture.make()
        try await inLanguage("en") {
            let dialog = FileConflictsDialog(conflicts: [conflict("a.txt", sourceSize: 5_000, destinationSize: 1_000)], job: Self.job,
                                             environment: fixture.environment)
            #expect(dialog.window.contentMinSize == FileConflictsDialog.minimumSize)
            #expect(dialog.window.styleMask.contains(.resizable))
            #expect(dialog.window.title == "1 File Conflict")
            let cell = try #require(dialog.tableView.view(atColumn: 0, row: 0, makeIfNecessary: true) as? ConflictCellView)
            #expect(cell.nameLabel.stringValue == "a.txt")
            #expect(cell.incomingSide.sizeLabel.font == .boldSystemFont(ofSize: NSFont.smallSystemFontSize))
            #expect(cell.existingSide.sizeLabel.font == .systemFont(ofSize: NSFont.smallSystemFontSize))
            #expect(cell.incomingSide.dateLabel.font == .boldSystemFont(ofSize: NSFont.smallSystemFontSize))
            #expect(cell.incomingSide.thumbnailView.isAccessibilityElement() == false)
            #expect(cell.incomingSide.checkbox.accessibilityLabel()?.contains("newer") == true)
            #expect(dialog.summaryLabel.stringValue == "0 of 1 file will be replaced, 0 kept, 1 skipped")
            #expect(dialog.continueButton.accessibilityHelp() == dialog.summaryLabel.stringValue)
            #expect(dialog.continueButton.isEnabled, "Continue is always enabled (D-41)")
            cell.incomingSide.checkbox.performClick(nil)
            #expect(dialog.model.resolutions == [.replace])
            #expect(dialog.summaryLabel.stringValue == "1 of 1 file will be replaced, 0 kept, 0 skipped")
            #expect(dialog.incomingHeaderBox.state == .on)
            dialog.existingHeaderBox.performClick(nil)
            #expect(dialog.model.resolutions == [.keepBoth])
        }
    }

    @Test func differentiateWithoutColorAddsVisibleMarkers() async throws {
        let fixture = try await DialogFixture.make(accessibility: AccessibilityEnvironmentSnapshot.withoutColor)
        try await inLanguage("en") {
            let dialog = FileConflictsDialog(conflicts: [conflict("a.txt", sourceSize: 5_000, destinationSize: 1_000)], job: Self.job,
                                             environment: fixture.environment)
            let cell = try #require(dialog.tableView.view(atColumn: 0, row: 0, makeIfNecessary: true) as? ConflictCellView)
            #expect(cell.incomingSide.sizeLabel.stringValue.hasSuffix("(larger)"))
            #expect(cell.incomingSide.dateLabel.stringValue.hasSuffix("(newer)"))
            #expect(!cell.existingSide.sizeLabel.stringValue.contains("("))
        }
    }

    @Test func returnContinuesAndEscapeCancels() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = FileConflictsDialog(conflicts: Self.threeConflicts, job: Self.job, environment: fixture.environment)
        dialog.set(.incoming, of: 0, to: true)
        fixture.host.onPresent = { presentation in _ = deliver(Keys.returnKey, to: presentation.window) }
        let result = await dialog.run(host: fixture.host, placement: .applicationModal)
        #expect(result == .continue(ConflictAnswer(resolutions: [.replace, .skip, .skip])))
        let second = FileConflictsDialog(conflicts: Self.threeConflicts, job: Self.job, environment: fixture.environment)
        fixture.host.onPresent = { presentation in _ = deliver(Keys.escape, to: presentation.window) }
        #expect(await second.run(host: fixture.host, placement: .applicationModal) == .cancel)
    }

    @Test func spaceTogglesTheFocusedBoxAndArrowsChooseTheSide() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = FileConflictsDialog(conflicts: Self.threeConflicts, job: Self.job, environment: fixture.environment)
        #expect(dialog.window.initialFirstResponder === dialog.tableView)
        dialog.tableView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        dialog.tableView.keyDown(with: Keys.space)
        #expect(dialog.model.resolutions == [.skip, .replace, .skip])
        dialog.tableView.keyDown(with: Keys.right)
        #expect(dialog.tableView.focusedSide == .existing)
        dialog.tableView.keyDown(with: Keys.space)
        #expect(dialog.model.resolutions == [.skip, .keepBoth, .skip])
        dialog.tableView.keyDown(with: Keys.left)
        dialog.tableView.keyDown(with: Keys.space)
        #expect(dialog.model.resolutions == [.skip, .skip, .skip], "only the existing box is left: keep the existing file")
        #expect(dialog.model.isChecked(.existing, of: 1))
    }

    @Test func clickingASideTogglesAndDoubleClickingOpensTheFile() async throws {
        let fixture = try await DialogFixture.make()
        fixture.installNavigation()
        let dialog = FileConflictsDialog(conflicts: Self.threeConflicts, job: Self.job, environment: fixture.environment)
        dialog.toggle(.existing, of: 2)
        #expect(dialog.model.isChecked(.existing, of: 2))
        dialog.open(.incoming, of: 2)
        #expect(fixture.openedItems == [URL(filePath: "/Users/alex/Documents/c.txt")])
    }

    // MARK: Scale (OPS-060: 10 000 conflicts, thumbnails for visible rows only)

    @Test func tenThousandConflictsOpenQuicklyAndOnlyVisibleRowsRequestThumbnails() async throws {
        let fixture = try await DialogFixture.make()
        let conflicts = (0..<10_000).map { conflict("file \($0).jpg") }
        let clock = ContinuousClock()
        let start = clock.now
        let dialog = FileConflictsDialog(conflicts: conflicts, job: Self.job, environment: fixture.environment)
        dialog.window.contentView?.layoutSubtreeIfNeeded()
        dialog.tableView.layoutSubtreeIfNeeded()
        let elapsed = clock.now - start
        #expect(elapsed < .seconds(1), "\(elapsed)")
        #expect(dialog.model.rows.count == 10_000)
        let visible = dialog.tableView.rows(in: dialog.tableView.visibleRect)
        #expect(visible.length < 20)
        for row in visible.location..<NSMaxRange(visible) {
            _ = dialog.tableView.view(atColumn: 0, row: row, makeIfNecessary: true)
        }
        try await eventuallyOnMain { dialog.thumbnails.requestCount >= visible.length * 2 }
        await fixture.settle()
        #expect(dialog.thumbnails.requestCount <= visible.length * 2)
        #expect(fixture.images.snapshot.thumbnails <= visible.length * 2)
        dialog.toggle(.incoming, of: 9_999)
        #expect(dialog.model.summary.replaced == 1)
    }
}

/// Accessibility snapshots used by the tests.
enum AccessibilityEnvironmentSnapshot {
    static var withoutColor: AccessibilityEnvironment.Snapshot {
        AccessibilityEnvironment.Snapshot(differentiateWithoutColor: true)
    }
}
