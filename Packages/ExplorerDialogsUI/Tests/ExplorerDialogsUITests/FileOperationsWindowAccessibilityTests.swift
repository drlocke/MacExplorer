import AppKit
import ExplorerCore
import ExplorerDesign
@testable import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// VoiceOver in the File Operations window (A11Y-G012): row groups, the progress value
/// description, throttled value changes, button help and the current item.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct FileOperationsWindowAccessibilityTests {
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func rowView(_ row: FileOperationRow, clock: @escaping () -> TimeInterval = { 0 }) -> FileOperationRowView {
        FileOperationRowView(row: row, showsDetails: true, environment: AccessibilityEnvironment(source: FakeAccessibilitySource()), clock: clock)
    }

    private func state(_ progress: OperationProgress, waiting: Bool = false) -> OperationJobState {
        OperationJobState(id: progress.id, progress: progress, origin: .none, isWaitingForUser: waiting, providerRenames: [], submittedAt: 0)
    }

    @Test func rowsAreGroupsLabelledWithTheOperationSentence() {
        LocalizationOverride.withLanguage("en") {
            let row = FileOperationRow(state: state(progress(items: 12, bytes: 100, doneBytes: 45)), formatter: DialogFormatter(settings: AppSettings()))
            let view = rowView(row)
            #expect(view.accessibilityRole() == .group)
            #expect(view.accessibilityLabel() == "Copying 12 items from “Documents” to “Downloads”")
            #expect(view.accessibilityIdentifier() == "progress.row.\(row.id.uuidString)")
            #expect(view.progressBar.accessibilityRole() == .progressIndicator)
            #expect(view.progressBar.accessibilityMinValue() as? Int == 0)
            #expect(view.progressBar.accessibilityMaxValue() as? Int == 100)
            #expect(view.acceptsFirstResponder)
        }
    }

    @Test func theValueDescriptionNamesPercentTimeAndSpeed() {
        LocalizationOverride.withLanguage("en") {
            let job = progress(items: 12, bytes: 1_000_000_000, doneBytes: 450_000_000, started: Self.start, updated: Self.start.addingTimeInterval(20),
                               speed: 4_583_333)
            let row = FileOperationRow(state: state(job), formatter: DialogFormatter(settings: AppSettings()))
            #expect(row.accessibilityValue.hasPrefix("45 percent, about 2 minutes remaining, "))
            #expect(row.accessibilityValue.hasSuffix(" per second"))
            let view = rowView(row)
            #expect(view.progressBar.accessibilityValueDescription() == row.accessibilityValue)
            #expect(view.progressBar.accessibilityValue() as? Int == 45)
        }
        LocalizationOverride.withLanguage("de") {
            let job = progress(items: 12, bytes: 1_000_000_000, doneBytes: 450_000_000, started: Self.start, updated: Self.start.addingTimeInterval(20),
                               speed: 4_583_333)
            let row = FileOperationRow(state: state(job), formatter: DialogFormatter(settings: AppSettings()))
            #expect(row.accessibilityValue.hasPrefix("45 Prozent, noch etwa 2 Minuten, "))
            #expect(row.accessibilityValue.hasSuffix(" pro Sekunde"))
        }
    }

    @Test func pausedAndWaitingRowsSayWhatIsGoingOn() {
        LocalizationOverride.withLanguage("en") {
            let paused = FileOperationRow(state: state(progress(items: 2, bytes: 100, doneBytes: 45, phase: .paused)),
                                          formatter: DialogFormatter(settings: AppSettings()))
            #expect(paused.accessibilityValue == "Paused, 45 percent")
            let waiting = FileOperationRow(state: state(progress(items: 2, bytes: 100, doneBytes: 45), waiting: true),
                                           formatter: DialogFormatter(settings: AppSettings()))
            #expect(waiting.accessibilityValue.hasPrefix("45 percent, waiting for your decision"))
            #expect(waiting.tint == .attention)
        }
        LocalizationOverride.withLanguage("de") {
            let paused = FileOperationRow(state: state(progress(items: 2, bytes: 100, doneBytes: 45, phase: .paused)),
                                          formatter: DialogFormatter(settings: AppSettings()))
            #expect(paused.accessibilityValue == "Angehalten, 45 Prozent")
        }
    }

    @Test func buttonsCarryHelpNamingTheJob() {
        LocalizationOverride.withLanguage("en") {
            let row = FileOperationRow(state: state(progress(.copy, items: 2)), formatter: DialogFormatter(settings: AppSettings()))
            let view = rowView(row)
            #expect(view.cancelButton.accessibilityLabel() == "Cancel")
            #expect(view.cancelButton.accessibilityHelp() == "Cancel copying to “Downloads”")
            #expect(view.pauseButton.accessibilityLabel() == "Pause")
            #expect(view.pauseButton.accessibilityHelp() == "Pause copying to “Downloads”")
            let trash = FileOperationRow(state: state(progress(.moveToTrash, items: 2)), formatter: DialogFormatter(settings: AppSettings()))
            #expect(trash.cancelHelp == "Cancel moving to the Trash")
        }
        LocalizationOverride.withLanguage("de") {
            let row = FileOperationRow(state: state(progress(.copy, items: 2)), formatter: DialogFormatter(settings: AppSettings()))
            #expect(row.cancelHelp == "Kopieren nach „Downloads“ abbrechen")
            #expect(row.pauseHelp == "Kopieren nach „Downloads“ anhalten")
            let move = FileOperationRow(state: state(progress(.move, items: 2)), formatter: DialogFormatter(settings: AppSettings()))
            #expect(move.resumeHelp == "Bewegen nach „Downloads“ fortsetzen")
        }
    }

    @Test func theCurrentItemIsAnnouncedWithTheVerb() {
        LocalizationOverride.withLanguage("de") {
            let row = FileOperationRow(state: state(progress(.copy, items: 2, current: "IMG_4211.HEIC")), formatter: DialogFormatter(settings: AppSettings()))
            #expect(row.currentItemAccessibilityText == "Wird kopiert: IMG_4211.HEIC")
            #expect(row.currentItemText == "Name: IMG_4211.HEIC")
        }
    }

    // MARK: Throttling (at most once per second, 5-percent steps)

    @Test func theThrottleAcceptsFivePercentStepsAtMostOncePerSecond() {
        var throttle = ProgressAccessibilityThrottle()
        let first = throttle.offer(value: "10", percent: 10, phaseKey: "run", at: 0)
        let smallStep = throttle.offer(value: "12", percent: 12, phaseKey: "run", at: 2)
        let tooSoon = throttle.offer(value: "15", percent: 15, phaseKey: "run", at: 0.5)
        let accepted = throttle.offer(value: "15", percent: 15, phaseKey: "run", at: 1.2)
        #expect(first)
        #expect(!smallStep, "not a 5 % step")
        #expect(!tooSoon, "too soon")
        #expect(accepted)
        #expect(throttle.value == "15")
        let phaseChange = throttle.offer(value: "Paused, 16", percent: 16, phaseKey: "paused", at: 1.3)
        let same = throttle.offer(value: "Paused, 16", percent: 16, phaseKey: "paused", at: 5)
        #expect(phaseChange, "phase changes always pass")
        #expect(!same)
    }

    @Test func aSixtySecondJobPostsFewValueChanges() {
        LocalizationOverride.withLanguage("en") {
            var now: TimeInterval = 0
            let formatter = DialogFormatter(settings: AppSettings())
            var job = progress(items: 100, bytes: 6_000, doneBytes: 0, started: Self.start, updated: Self.start)
            let view = rowView(FileOperationRow(state: state(job), formatter: formatter)) { now }
            // Ten updates per second for 60 s, 100 bytes per second.
            for tick in 1...600 {
                now = Double(tick) / 10
                job.completedBytes = Int64(tick * 10)
                job.updatedAt = Self.start.addingTimeInterval(now)
                job.bytesPerSecond = 100
                view.update(FileOperationRow(state: state(job), formatter: formatter), showsDetails: true)
            }
            let count = view.progressBar.valueChangeNotificationCount
            #expect(count <= 22, "\(count) value changes")
            #expect(count >= 19)
            #expect(view.progressBar.valueDescription?.hasPrefix("100 percent") == true)
        }
    }

    @Test func reduceMotionStopsTheIndeterminateAnimation() {
        let source = FakeAccessibilitySource(AccessibilityEnvironment.Snapshot(reduceMotion: true))
        let row = FileOperationRow(state: state(progress(items: nil, phase: .discovering)), formatter: DialogFormatter(settings: AppSettings()))
        let view = FileOperationRowView(row: row, showsDetails: false, environment: AccessibilityEnvironment(source: source), clock: { 0 })
        view.frame = NSRect(x: 0, y: 0, width: FileOperationRowView.contentWidth, height: 80)
        view.layoutSubtreeIfNeeded()
        #expect(view.progressBar.fraction == nil)
        #expect(view.progressBar.reducesMotion)
        #expect(!view.progressBar.isAnimating)
        let moving = FileOperationRowView(row: row, showsDetails: false, environment: AccessibilityEnvironment(source: FakeAccessibilitySource()), clock: { 0 })
        moving.frame = NSRect(x: 0, y: 0, width: FileOperationRowView.contentWidth, height: 80)
        moving.layoutSubtreeIfNeeded()
        #expect(moving.progressBar.isAnimating)
    }

    @Test func increaseContrastBordersTheTrack() {
        let row = FileOperationRow(state: state(progress(items: 2, bytes: 10, doneBytes: 5)), formatter: DialogFormatter(settings: AppSettings()))
        let contrast = FileOperationRowView(row: row, showsDetails: false,
                                            environment: AccessibilityEnvironment(source: FakeAccessibilitySource(.init(increaseContrast: true))),
                                            clock: { 0 })
        #expect(contrast.progressBar.showsTrackBorder)
        #expect(!rowView(row).progressBar.showsTrackBorder)
    }

    @Test func barColoursAreSemanticSystemColours() {
        #expect(OperationProgressBar.color(for: .accent) == .controlAccentColor)
        #expect(OperationProgressBar.color(for: .paused) == .systemOrange)
        #expect(OperationProgressBar.color(for: .attention) == .systemRed)
    }
}
