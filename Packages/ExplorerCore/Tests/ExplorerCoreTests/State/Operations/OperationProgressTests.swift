import Foundation
import Testing
@testable import ExplorerCore

struct OperationProgressTests {
    let start = Date(timeIntervalSince1970: 1_000_000)
    let fixedPercent: @Sendable (Double) -> String = { "\(Int(($0 * 100).rounded(.down)))%" }
    let fixedSize: @Sendable (Int64) -> String = { "\($0) B" }

    private func progress(_ phase: OperationProgress.Phase = .running, items: Int? = 10, bytes: Int64? = 1000, doneItems: Int = 0,
                          doneBytes: Int64 = 0, elapsed: TimeInterval = 0, rate: Double? = nil) -> OperationProgress {
        OperationProgress(kind: .copy, phase: phase, sourceName: "A", destinationName: "B", totalItems: items, totalBytes: bytes,
                          completedItems: doneItems, completedBytes: doneBytes, startedAt: start,
                          updatedAt: start.addingTimeInterval(elapsed), bytesPerSecond: rate)
    }

    @Test func fractionUsesBytesThenItems() {
        #expect(progress(doneItems: 5, doneBytes: 250).fractionCompleted == 0.25)
        #expect(progress(bytes: nil, doneItems: 5).fractionCompleted == 0.5)
        #expect(progress(bytes: 0, doneItems: 3).fractionCompleted == 0.3)
        #expect(progress(.discovering, items: nil, bytes: nil).fractionCompleted == nil)
        #expect(progress(.finished, items: 0, bytes: 0).fractionCompleted == 1)
        #expect(progress(doneBytes: 2000).fractionCompleted == 1)
        #expect(progress(doneBytes: 999).percentComplete == 99)
        #expect(progress(.finished, doneBytes: 999).percentComplete == 100)
        #expect(progress(doneItems: 4, doneBytes: 400).remainingItems == 6)
        #expect(progress(doneItems: 4, doneBytes: 400).remainingBytes == 600)
    }

    @Test func estimateNeedsTwoSecondsAndARate() {
        #expect(progress(doneBytes: 500, elapsed: 1, rate: 100).estimatedTimeRemaining == nil, "Calculating… for the first 2 s")
        #expect(progress(doneBytes: 500, elapsed: 3, rate: 100).estimatedTimeRemaining == 5)
        #expect(progress(doneBytes: 500, elapsed: 3, rate: nil).estimatedTimeRemaining == nil)
        #expect(progress(.discovering, doneBytes: 500, elapsed: 3, rate: 100).estimatedTimeRemaining == nil)
        #expect(progress(.paused, doneBytes: 500, elapsed: 3, rate: 100).estimatedTimeRemaining == nil)
    }

    @Test func englishTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(progress(items: 1).headline == "Copying 1 item from “A” to “B”")
            #expect(progress(items: 3).headline == "Copying 3 items from “A” to “B”")
            #expect(progress(.discovering, items: nil, bytes: nil).statusText(formatPercent: fixedPercent) == "Discovering items…")
            #expect(progress(doneBytes: 450).statusText(formatPercent: fixedPercent) == "45% complete")
            #expect(progress(.paused, doneBytes: 450).statusText(formatPercent: fixedPercent) == "Paused – 45% complete")
            #expect(progress(.waitingForAdmission).statusText() == "Waiting…")
            #expect(progress(.waitingForNetwork).statusText() == "Waiting for network…")
            #expect(progress(.waitingForVolume(name: "KINGSTON")).statusText() == "Waiting for “KINGSTON”…")
            #expect(progress(items: nil, bytes: nil).statusText(formatPercent: fixedPercent) == "Calculating…")
            #expect(progress(doneBytes: 100, elapsed: 1, rate: 10).timeRemainingText == "Time remaining: Calculating…")
            #expect(progress(doneBytes: 100, elapsed: 5, rate: 7.5).timeRemainingText == "Time remaining: About 2 minutes")
            #expect(progress(doneItems: 4, doneBytes: 400).itemsRemainingText(formatSize: fixedSize) == "Items remaining: 6 (600 B)")
            #expect(progress(rate: 1234.4).speedText(formatSize: fixedSize) == "Speed: 1234 B/s")
            var named = progress()
            named.currentItemName = "report.pdf"
            #expect(named.currentItemText == "Name: report.pdf")
            #expect(progress(rate: nil).speedText(formatSize: fixedSize) == nil)
        }
    }

    @Test func germanTexts() {
        LocalizationOverride.withLanguage("de") {
            #expect(progress(items: 1).headline == "1 Objekt wird von „A“ nach „B“ kopiert")
            #expect(progress(items: 3).headline == "3 Objekte werden von „A“ nach „B“ kopiert")
            #expect(progress(.discovering, items: nil, bytes: nil).statusText() == "Objekte werden ermittelt\u{00A0}…")
            #expect(progress(doneBytes: 450).statusText(formatPercent: fixedPercent) == "45% abgeschlossen")
            #expect(progress(.paused, doneBytes: 450).statusText(formatPercent: fixedPercent) == "Angehalten – 45% abgeschlossen")
            #expect(progress(.waitingForVolume(name: "KINGSTON")).statusText() == "Warten auf „KINGSTON“\u{00A0}…")
            #expect(progress(doneBytes: 100, elapsed: 5, rate: 7.5).timeRemainingText == "Verbleibende Zeit: Ungefähr 2 Minuten")
            #expect(progress(items: 100, doneItems: 58, doneBytes: 400).itemsRemainingText(formatSize: { _ in "3,20 GB" }) == "Verbleibende Objekte: 42 (3,20 GB)")
            #expect(progress(rate: 99).speedText(formatSize: fixedSize) == "Geschwindigkeit: 99 B/s")
        }
    }

    static let headlines: [(FileOperationKind, String, String)] = [
        (.copy, "Copying 2 items from “Src” to “Dst”", "2 Objekte werden von „Src“ nach „Dst“ kopiert"),
        (.move, "Moving 2 items from “Src” to “Dst”", "2 Objekte werden von „Src“ nach „Dst“ verschoben"),
        (.duplicate, "Duplicating 2 items in “Dst”", "2 Objekte werden in „Dst“ dupliziert"),
        (.moveToTrash, "Moving 2 items to the Trash", "2 Objekte werden in den Papierkorb gelegt"),
        (.deletePermanently, "Deleting 2 items", "2 Objekte werden gelöscht"),
        (.emptyTrash, "Emptying the Trash", "Papierkorb wird entleert"),
        (.restoreFromTrash, "Restoring 2 items", "2 Objekte werden wiederhergestellt"),
        (.compress, "Compressing 2 items into “Dst”", "2 Objekte werden in „Dst“ komprimiert"),
        (.extract, "Extracting 2 items from “Src” to “Dst”", "2 Objekte werden aus „Src“ nach „Dst“ extrahiert"),
        (.addToArchive, "Adding 2 items to “Dst”", "2 Objekte werden zu „Dst“ hinzugefügt"),
        (.batchRename, "Renaming 2 items", "2 Objekte werden umbenannt"),
        (.newFolder, "Creating 2 items in “Dst”", "2 Objekte werden in „Dst“ erstellt"),
        (.setTags, "Changing the properties of 2 items", "Eigenschaften von 2 Objekten werden geändert"),
    ]

    @Test(arguments: headlines)
    func headlinesInBothLanguages(kind: FileOperationKind, english: String, german: String) {
        LocalizationOverride.withLanguage("en") {
            #expect(kind.headline(itemCount: 2, sourceName: "Src", destinationName: "Dst") == english)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(kind.headline(itemCount: 2, sourceName: "Src", destinationName: "Dst") == german)
        }
    }

    /// DEV-081: ⌘C on two archive entries and ⌘V in a folder extracts both with the progress
    /// text "Extracting 2 items from “Archive.zip” to “Desktop”".
    @Test func extractHeadlineCountsTheEntries() {
        LocalizationOverride.withLanguage("en") {
            #expect(FileOperationKind.extract.headline(itemCount: 2, sourceName: "Archive.zip", destinationName: "Desktop") == "Extracting 2 items from “Archive.zip” to “Desktop”")
            #expect(FileOperationKind.extract.headline(itemCount: 1, sourceName: "Archive.zip", destinationName: "Desktop") == "Extracting 1 item from “Archive.zip” to “Desktop”")
            // Before the entries are counted, the header names only the archive.
            #expect(FileOperationKind.extract.headline(itemCount: 0, sourceName: "Archive.zip", destinationName: "Desktop") == "Extracting “Archive.zip” to “Desktop”")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FileOperationKind.extract.headline(itemCount: 2, sourceName: "Archive.zip", destinationName: "Schreibtisch") == "2 Objekte werden aus „Archive.zip“ nach „Schreibtisch“ extrahiert")
            #expect(FileOperationKind.extract.headline(itemCount: 1, sourceName: "Archive.zip", destinationName: "Schreibtisch") == "1 Objekt wird aus „Archive.zip“ nach „Schreibtisch“ extrahiert")
            #expect(FileOperationKind.extract.headline(itemCount: 0, sourceName: "Archive.zip", destinationName: "Schreibtisch") == "„Archive.zip“ wird nach „Schreibtisch“ extrahiert")
        }
        var extracting = OperationProgress(kind: .extract, startedAt: start)
        extracting.totalItems = 2
        extracting.sourceName = "Archive.zip"
        extracting.destinationName = "Desktop"
        LocalizationOverride.withLanguage("en") {
            #expect(extracting.headline == "Extracting 2 items from “Archive.zip” to “Desktop”")
        }
    }

    @Test func singularHeadlines() {
        LocalizationOverride.withLanguage("en") {
            #expect(FileOperationKind.moveToTrash.headline(itemCount: 1, sourceName: nil, destinationName: nil) == "Moving 1 item to the Trash")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FileOperationKind.moveToTrash.headline(itemCount: 1, sourceName: nil, destinationName: nil) == "1 Objekt wird in den Papierkorb gelegt")
            #expect(FileOperationKind.writeProperties.headline(itemCount: 1, sourceName: nil, destinationName: nil) == "Eigenschaften von 1 Objekt werden geändert")
        }
    }

    @Test func windowSubtitle() {
        let jobs = [progress(doneBytes: 500), progress(bytes: 3000, doneBytes: 300)]
        LocalizationOverride.withLanguage("en") {
            #expect(OperationProgress.windowSubtitle(for: [jobs[0]], formatPercent: fixedPercent) == "50% complete")
            #expect(OperationProgress.windowSubtitle(for: jobs, formatPercent: fixedPercent) == "2 operations – 20% complete")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(OperationProgress.windowSubtitle(for: jobs, formatPercent: fixedPercent) == "2 Vorgänge – 20% abgeschlossen")
        }
        #expect(OperationProgress.windowSubtitle(for: [progress(.finished)]) == nil)
        #expect(OperationProgress.overallFraction(of: [progress(bytes: nil, doneItems: 5), progress(bytes: nil, doneItems: 10)]) == 0.75)
    }

    @Test func defaultPercentFormatterFollowsTheLocale() {
        #expect(OperationProgress.defaultPercentFormat(0.45).contains("45"))
    }

    // MARK: Meter

    @Test func meterSmoothsThroughputAndThrottlesSnapshots() throws {
        var meter = OperationProgress.Meter(progress: OperationProgress(kind: .copy, startedAt: start))
        meter.setTotals(items: 10, bytes: 10_000, at: start)
        #expect(meter.progress.phase == .running)
        let first = meter.update(completedItems: 1, completedBytes: 250, currentItemName: "a", at: start.addingTimeInterval(0.25))
        #expect(first != nil)
        #expect(meter.progress.bytesPerSecond == 1000)
        #expect(meter.progress.speedSamples.count == 1)
        let throttled = meter.update(completedItems: 1, completedBytes: 260, currentItemName: "a", at: start.addingTimeInterval(0.3))
        #expect(throttled == nil, "at most 10 snapshots per second")
        let snapshot = meter.update(completedItems: 2, completedBytes: 750, currentItemName: "b", at: start.addingTimeInterval(0.5))
        let later = try #require(snapshot)
        // Sample: 500 bytes in 0.25 s = 2000 B/s; EMA 1000 + 0.3 × 1000 = 1300.
        #expect(abs((later.bytesPerSecond ?? 0) - 1300) < 0.001)
        #expect(later.speedSamples.last?.percentComplete == 7.5)
        let paused = meter.setPhase(.paused, at: start.addingTimeInterval(0.6))
        #expect(paused.phase == .paused)
        _ = meter.update(completedItems: 2, completedBytes: 750, currentItemName: "b", at: start.addingTimeInterval(5))
        #expect(meter.progress.speedSamples.count == 2, "no samples while paused")
        _ = meter.setPhase(.running, at: start.addingTimeInterval(10))
        _ = meter.update(completedItems: 3, completedBytes: 1000, currentItemName: "c", at: start.addingTimeInterval(10.25))
        #expect(meter.progress.speedSamples.count == 3)
        #expect(abs((meter.progress.bytesPerSecond ?? 0) - (1300 + 0.3 * (1000 - 1300))) < 0.001, "the pause does not count as time")
    }

    @Test func meterCapsTheGraph() {
        var meter = OperationProgress.Meter(progress: OperationProgress(kind: .move, startedAt: start))
        meter.setTotals(items: 1, bytes: 1_000_000, at: start)
        for step in 1...500 {
            _ = meter.update(completedItems: 0, completedBytes: Int64(step * 100), currentItemName: nil, at: start.addingTimeInterval(Double(step) * 0.25))
        }
        #expect(meter.progress.speedSamples.count == OperationProgress.Meter.maximumSamples)
    }

    @Test func codableSnapshots() throws {
        let snapshot = progress(.waitingForVolume(name: "USB"), doneBytes: 10, rate: 5)
        #expect(try JSONDecoder().decode(OperationProgress.self, from: JSONEncoder().encode(snapshot)) == snapshot)
        #expect(OperationProgress.Phase.cancelled.isTerminal && !OperationProgress.Phase.paused.isTerminal)
    }
}

/// "About 5 seconds", "About 2 minutes", "About 1 hour and 5 minutes" (OPS-042).
struct DurationPhraseTests {
    static let english: [(TimeInterval, String)] = [
        (0, "About 5 seconds"), (1, "About 5 seconds"), (5, "About 5 seconds"), (6, "About 10 seconds"),
        (44, "About 45 seconds"), (55, "About 55 seconds"), (56, "About 1 minute"), (89, "About 1 minute"),
        (90, "About 2 minutes"), (125, "About 2 minutes"), (59 * 60 + 29, "About 59 minutes"), (59 * 60 + 31, "About 1 hour"),
        (3600, "About 1 hour"), (3900, "About 1 hour and 5 minutes"), (2 * 3600 + 60, "About 2 hours and 1 minute"),
        (7200, "About 2 hours"), (.infinity, "About 5 seconds"), (-3, "About 5 seconds"),
    ]

    @Test(arguments: english)
    func englishPhrases(seconds: TimeInterval, phrase: String) {
        LocalizationOverride.withLanguage("en") {
            #expect(OperationProgress.remainingTimePhrase(seconds) == phrase)
        }
    }

    static let german: [(TimeInterval, String)] = [
        (5, "Ungefähr 5 Sekunden"), (60, "Ungefähr 1 Minute"), (120, "Ungefähr 2 Minuten"), (3600, "Ungefähr 1 Stunde"),
        (3900, "Ungefähr 1 Stunde und 5 Minuten"), (2 * 3600 + 60, "Ungefähr 2 Stunden und 1 Minute"),
    ]

    @Test(arguments: german)
    func germanPhrases(seconds: TimeInterval, phrase: String) {
        LocalizationOverride.withLanguage("de") {
            #expect(OperationProgress.remainingTimePhrase(seconds) == phrase)
        }
    }
}
