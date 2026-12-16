import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// MAC-G051 in the preview pane: another app's progress on the previewed file reads "Being
/// downloaded by another app (45%)" / „Wird von einer anderen App geladen (45 %)“ (or "Being
/// written …"), with Pause/Resume only for pausable and Cancel only for cancellable progress.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct PreviewForeignProgressTests {
    @Test func textsInBothLanguages() {
        let download = PreviewForeignProgress(activity: .downloading, fraction: 0.459)
        #expect(download.percent == 45)
        #expect(LocalizationOverride.withLanguage("en") { download.text } == "Being downloaded by another app (45%)")
        // German puts a no-break space before the percent sign.
        let german = LocalizationOverride.withLanguage("de") { download.text }
        #expect(["\u{00A0}", "\u{202F}"].contains { german == "Wird von einer anderen App geladen (45\($0)%)" }, "\(german)")
        let write = PreviewForeignProgress(activity: .writing, fraction: 0.45)
        #expect(LocalizationOverride.withLanguage("en") { write.text } == "Being written by another app (45%)")
        let germanWrite = LocalizationOverride.withLanguage("de") { write.text }
        #expect(["\u{00A0}", "\u{202F}"].contains { germanWrite == "Wird von einer anderen App geschrieben (45\($0)%)" }, "\(germanWrite)")
        let indeterminate = PreviewForeignProgress(activity: .downloading, fraction: nil)
        #expect(indeterminate.percent == nil)
        #expect(LocalizationOverride.withLanguage("en") { indeterminate.text } == "Being downloaded by another app")
        #expect(LocalizationOverride.withLanguage("de") { PreviewForeignProgress(activity: .writing, fraction: nil).text } == "Wird von einer anderen App geschrieben")
        // Fractions are clamped.
        #expect(PreviewForeignProgress(activity: .writing, fraction: 1.7).fraction == 1)
        #expect(PreviewForeignProgress(activity: .writing, fraction: -1).fraction == 0)
    }

    @Test func downloadsAndReceivingAreDownloadsEverythingElseWrites() {
        #expect(PreviewForeignProgress.activity(fileOperationKind: Progress.FileOperationKind.downloading.rawValue) == .downloading)
        #expect(PreviewForeignProgress.activity(fileOperationKind: Progress.FileOperationKind.receiving.rawValue) == .downloading)
        #expect(PreviewForeignProgress.activity(fileOperationKind: Progress.FileOperationKind.copying.rawValue) == .writing)
        #expect(PreviewForeignProgress.activity(fileOperationKind: nil) == .writing)
    }

    @Test func theBarShowsTheProgressAndOnlyTheOfferedButtons() async throws {
        let folder = try TemporaryDirectory()
        let (pane, _, _) = PreviewPaneViewControllerTests.pane([FakeProvider()])
        let item = try await PreviewPaneViewControllerTests.file(folder)
        pane.show(.single(item))
        await pane.waitForRender()
        let bar = pane.foreignProgressViewForTesting
        #expect(bar.isHidden)
        var actions: [PreviewForeignProgressAction] = []
        pane.onForeignProgressAction = { actions.append($0) }

        // Chrome: cancellable, not pausable.
        LocalizationOverride.withLanguage("en") {
            pane.foreignProgress = PreviewForeignProgress(activity: .downloading, fraction: 0.45, additionalDescription: "12 MB of 80 MB",
                                                          isCancellable: true)
        }
        #expect(!bar.isHidden)
        #expect(bar.textField.stringValue == "Being downloaded by another app (45%)")
        #expect(bar.accessibilityLabel() == "Being downloaded by another app (45%)")
        #expect(bar.accessibilityRole() == .group)
        #expect(bar.detailField.stringValue == "12 MB of 80 MB")
        #expect(!bar.indicator.isIndeterminate)
        #expect(bar.indicator.doubleValue == 0.45)
        #expect(bar.pauseButton.isHidden)
        #expect(!bar.cancelButton.isHidden)
        bar.cancelButton.performClick(nil)
        #expect(actions == [.cancel])

        // A pausable publisher: Pause, then Resume while paused.
        LocalizationOverride.withLanguage("de") {
            pane.foreignProgress = PreviewForeignProgress(activity: .writing, fraction: nil, isPausable: true)
        }
        #expect(bar.textField.stringValue == "Wird von einer anderen App geschrieben")
        #expect(bar.indicator.isIndeterminate)
        #expect(bar.detailField.isHidden)
        #expect(!bar.pauseButton.isHidden)
        #expect(bar.cancelButton.isHidden)
        #expect(bar.pauseButton.title == "Anhalten")
        bar.pauseButton.performClick(nil)
        LocalizationOverride.withLanguage("de") {
            pane.foreignProgress = PreviewForeignProgress(activity: .writing, fraction: nil, isPausable: true, isPaused: true)
        }
        #expect(bar.pauseButton.title == "Fortsetzen")
        bar.pauseButton.performClick(nil)
        #expect(actions == [.cancel, .pause, .resume])

        // The progress ended.
        pane.foreignProgress = nil
        #expect(bar.isHidden)
    }

    @Test func anotherItemClearsTheProgressAndTheBarFollowsTheTextScale() async throws {
        let folder = try TemporaryDirectory()
        let (pane, _, _) = PreviewPaneViewControllerTests.pane([FakeProvider()])
        let first = try await PreviewPaneViewControllerTests.file(folder, "a.fake")
        pane.show(.single(first))
        await pane.waitForRender()
        pane.foreignProgress = PreviewForeignProgress(activity: .downloading, fraction: 0.1)
        #expect(pane.foreignProgressViewForTesting.textField.font?.pointSize == 11)
        pane.textScale = 2
        #expect(pane.foreignProgressViewForTesting.textField.font?.pointSize == 22)
        // The same item again keeps it; another item drops it.
        pane.show(.single(first))
        #expect(pane.foreignProgress != nil)
        pane.show(.single(try await PreviewPaneViewControllerTests.file(folder, "b.fake")))
        #expect(pane.foreignProgress == nil)
        #expect(pane.foreignProgressViewForTesting.isHidden)
        await pane.waitForRender()
    }
}
