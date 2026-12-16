import ExplorerCore
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The texts of A11Y-G021 in both languages.
@Suite struct OperationAnnouncementTextTests {
    typealias Texts = OperationAnnouncements

    @Test func verbsGroupTheKinds() {
        #expect(Texts.Verb(.copy) == .copy)
        #expect(Texts.Verb(.duplicate) == .copy)
        #expect(Texts.Verb(.move) == .move)
        #expect(Texts.Verb(.moveToTrash) == .trash)
        #expect(Texts.Verb(.emptyTrash) == .delete)
        #expect(Texts.Verb(.deletePermanently) == .delete)
        #expect(Texts.Verb(.addToArchive) == .compress)
        #expect(Texts.Verb(.extract) == .extract)
        #expect(Texts.Verb(.restoreFromTrash) == .restore)
        #expect(Texts.Verb(.rename) == .other)
    }

    @Test func startAndFinishTextsInEnglish() {
        LocalizationOverride.withLanguage("en") {
            #expect(Texts.startText(verb: .copy, count: 12, destination: "Downloads", source: "") == "Copying 12 items to Downloads")
            #expect(Texts.startText(verb: .move, count: 1, destination: "Documents", source: "") == "Moving 1 item to Documents")
            #expect(Texts.startText(verb: .trash, count: 3, destination: "", source: "") == "Moving 3 items to the Trash")
            #expect(Texts.startText(verb: .extract, count: 1, destination: "", source: "Archive.zip") == "Extracting Archive.zip")
            #expect(Texts.startText(verb: .other, count: 1, destination: "", source: "") == nil)
            #expect(Texts.finishedText(verb: .copy, count: 12, destination: "Downloads", source: "") == "Copied 12 items to Downloads")
            #expect(Texts.finishedText(verb: .trash, count: 1, destination: "", source: "") == "Moved 1 item to the Trash")
            #expect(Texts.finishedText(verb: .delete, count: 2, destination: "", source: "") == "Deleted 2 items permanently")
            #expect(Texts.finishedText(verb: .compress, count: 2, destination: "Archive.zip", source: "") == "Compressed 2 items into Archive.zip")
            #expect(Texts.finishedText(verb: .restore, count: 1, destination: "", source: "") == "Restored 1 item")
        }
    }

    @Test func startAndFinishTextsInGerman() {
        LocalizationOverride.withLanguage("de") {
            #expect(Texts.startText(verb: .copy, count: 12, destination: "Downloads", source: "") == "12 Objekte werden nach „Downloads“ kopiert")
            #expect(Texts.startText(verb: .move, count: 1, destination: "Dokumente", source: "") == "1 Objekt wird nach „Dokumente“ verschoben")
            #expect(Texts.finishedText(verb: .copy, count: 1, destination: "Downloads", source: "") == "1 Objekt nach „Downloads“ kopiert")
            #expect(Texts.finishedText(verb: .trash, count: 3, destination: "", source: "") == "3 Objekte in den Papierkorb gelegt")
            #expect(Texts.finishedText(verb: .extract, count: 1, destination: "", source: "Archiv.zip") == "„Archiv.zip“ extrahiert")
        }
    }

    @Test func partialResultsNameBothCountsAndTheSkippedItems() {
        let english = Locale(identifier: "en_US")
        let german = Locale(identifier: "de_DE")
        LocalizationOverride.withLanguage("en") {
            #expect(Texts.partialText(verb: .copy, done: 10, total: 12, skipped: 2, destination: "Downloads", locale: english)
                == "Copied 10 of 12 items to Downloads. 2 items were skipped.")
            #expect(Texts.partialText(verb: .copy, done: 0, total: 1, skipped: 1, destination: "Downloads", locale: english)
                == "No items copied. 1 item was skipped.")
            #expect(Texts.partialText(verb: .trash, done: 1_200, total: 1_500, skipped: 300, destination: "", locale: english)
                == "Moved 1,200 of 1,500 items to the Trash. 300 items were skipped.")
            #expect(Texts.partialText(verb: .extract, done: 1, total: 2, skipped: 1, destination: "", locale: english) == nil)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(Texts.partialText(verb: .move, done: 1_200, total: 1_500, skipped: 300, destination: "Dokumente", locale: german)
                == "1.200 von 1.500 Objekten nach „Dokumente“ verschoben. 300 Objekte wurden übersprungen.")
            #expect(Texts.partialText(verb: .delete, done: 0, total: 1, skipped: 1, destination: "", locale: german)
                == "Keine Objekte gelöscht. 1 Objekt wurde übersprungen.")
        }
    }

    @Test func failureCancelAndProgressTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(Texts.failedText(verb: .copy, reason: "The disk is full.") == "Copy failed: The disk is full.")
            #expect(Texts.cancelledText(verb: .move) == "Move cancelled")
            #expect(Texts.progressText(verb: .copy, destination: "Downloads", source: "", percent: 50, locale: Locale(identifier: "en_US"))
                == "Copying to Downloads, 50 percent")
            #expect(Texts.progressText(verb: .other, destination: "", source: "", percent: 25, locale: Locale(identifier: "en_US")) == "Working, 25 percent")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(Texts.failedText(verb: .trash, reason: "Keine Berechtigung.") == "In den Papierkorb legen fehlgeschlagen: Keine Berechtigung.")
            #expect(Texts.cancelledText(verb: .copy) == "Kopieren abgebrochen")
            #expect(Texts.progressText(verb: .move, destination: "Dokumente", source: "", percent: 75, locale: Locale(identifier: "de_DE"))
                == "Verschieben nach „Dokumente“, 75 Prozent")
        }
    }

    // MARK: OPS-050

    @Test func notificationTexts() {
        func state(_ kind: FileOperationKind, outcome: OperationOutcome?, failure: OperationFailure? = nil) -> OperationJobState {
            var state = OperationJobState(id: UUID(), progress: OperationProgress(kind: kind, destinationName: "Downloads", startedAt: Date(timeIntervalSinceReferenceDate: 0)),
                                          origin: .none, isWaitingForUser: false, providerRenames: [], submittedAt: 0)
            state.outcome = outcome
            state.failure = failure
            return state
        }
        let three = (1...3).map { URL(filePath: "/d/\($0)") }
        LocalizationOverride.withLanguage("en") {
            #expect(Texts.notificationText(for: state(.copy, outcome: OperationOutcome(createdItems: three)))?.body == "Copied 3 items to “Downloads”")
            #expect(Texts.notificationText(for: state(.copy, outcome: OperationOutcome(createdItems: three)))?.title == "File operation finished")
            #expect(Texts.notificationText(for: state(.moveToTrash, outcome: OperationOutcome(affectedItems: three)))?.body == "Moved 3 items to the Trash")
            #expect(Texts.notificationText(for: state(.copy, outcome: OperationOutcome(wasCancelled: true))) == nil)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(Texts.notificationText(for: state(.move, outcome: OperationOutcome(createdItems: [three[0]])))?.body == "1 Objekt nach „Downloads“ verschoben")
            #expect(Texts.notificationText(for: state(.deletePermanently, outcome: OperationOutcome(affectedItems: three)))?.body == "3 Objekte gelöscht")
        }
    }
}

/// The events of A11Y-G021 through the app model.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct OperationAnnouncementEventTests {
    private func copy(_ fixture: ModelFixture, count: Int = 12) async throws -> UUID {
        let sources = (0..<count).map { fixture.url("Documents/\($0).txt") }
        return try #require(await fixture.app.operations.submit(.copy(sources: sources, destination: fixture.url("Downloads"))))
    }

    @Test func startIsAnnouncedOnlyWhenTheJobRunsLongerThanOneSecond() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            // Created inside the scope so the model's own tasks render in the same language.
            let fixture = try await ModelFixture.make()
            let quick = try await copy(fixture, count: 2)
            try await eventuallyOnMain { fixture.app.operations.job(quick) != nil }
            fixture.fakes.runner.finish(quick, outcome: OperationOutcome(createdItems: [fixture.url("Downloads/0.txt"), fixture.url("Downloads/1.txt")]))
            _ = await fixture.app.operations.completion(of: quick)
            fixture.scheduler.advance(by: 2)
            #expect(fixture.fakes.announcements.texts == ["Copied 2 items to Downloads"])

            let slow = try await copy(fixture)
            try await eventuallyOnMain { fixture.app.operations.job(slow) != nil }
            fixture.scheduler.advance(by: 1.1)
            #expect(fixture.fakes.announcements.texts.last == "Copying 12 items to Downloads")
            #expect(fixture.fakes.announcements.posts.last?.priority == .low)
        }
    }

    @Test func partialAndFailedResults() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            // Created inside the scope so the model's own tasks render in the same language.
            let fixture = try await ModelFixture.make()
            let id = try await copy(fixture, count: 3)
            try await eventuallyOnMain { fixture.app.operations.job(id) != nil }
            let skipped = [fixture.url("Documents/2.txt")]
            fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [fixture.url("Downloads/0.txt"), fixture.url("Downloads/1.txt")], skippedItems: skipped))
            _ = await fixture.app.operations.completion(of: id)
            #expect(fixture.fakes.announcements.texts.last == "Copied 2 of 3 items to Downloads. 1 item was skipped.")

            fixture.scheduler.advance(by: 0.6)
            let failing = try await copy(fixture, count: 1)
            try await eventuallyOnMain { fixture.app.operations.job(failing) != nil }
            let error = ExplorerError(.diskFull)
            fixture.fakes.runner.fail(failing, failure: OperationFailure(error: error))
            _ = await fixture.app.operations.completion(of: failing)
            #expect(fixture.fakes.announcements.texts.last == "Copy failed: " + error.message)
            #expect(fixture.fakes.announcements.posts.last?.priority == .high)
        }
    }

    @Test func cancelledJobsSayCancelled() async throws {
        try await LocalizationOverride.$language.withValue("de") {
            // Created inside the scope so the model's own tasks render in the same language.
            let fixture = try await ModelFixture.make()
            let id = try await copy(fixture, count: 3)
            try await eventuallyOnMain { fixture.app.operations.job(id) != nil }
            fixture.fakes.runner.finish(id, outcome: OperationOutcome(wasCancelled: true))
            _ = await fixture.app.operations.completion(of: id)
            #expect(fixture.fakes.announcements.texts.last == "Kopieren abgebrochen")
        }
    }

    @Test func milestonesOnlyWithTheProgressSetting() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            // Created inside the scope so the model's own tasks render in the same language.
            let fixture = try await ModelFixture.make()
            let id = try await copy(fixture, count: 4)
            try await eventuallyOnMain { fixture.app.operations.job(id) != nil }
            fixture.fakes.runner.report(id, completedItems: 2)
            await fixture.settle()
            #expect(!fixture.fakes.announcements.texts.contains { $0.contains("percent") })

            try await fixture.set(true, for: AppSettings.Keys.accessibilityAnnounceProgress)
            fixture.fakes.runner.report(id, completedItems: 1)
            try await eventuallyOnMain { fixture.fakes.announcements.texts.last == "Copying to Downloads, 25 percent" }
            fixture.fakes.runner.report(id, completedItems: 1)
            fixture.scheduler.advance(by: 0.6)
            await fixture.settle()
            #expect(fixture.fakes.announcements.texts.filter { $0.contains("25 percent") }.count == 1, "a milestone is announced once")
            fixture.fakes.runner.report(id, completedItems: 3)
            await fixture.settle()
            // The start announcement (after 1 s) and the milestone share the throttle.
            fixture.scheduler.advance(by: 1)
            try await eventuallyOnMain { fixture.fakes.announcements.texts.contains("Copying to Downloads, 75 percent") }
        }
    }

    @Test func theOperationsSwitchSilencesEverything() async throws {
        let fixture = try await ModelFixture.make()
        try await fixture.set(false, for: AppSettings.Keys.accessibilityAnnounceOperations)
        let id = try await copy(fixture, count: 1)
        try await eventuallyOnMain { fixture.app.operations.job(id) != nil }
        fixture.scheduler.advance(by: 1.5)
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [fixture.url("Downloads/0.txt")]))
        _ = await fixture.app.operations.completion(of: id)
        #expect(fixture.fakes.announcements.posts.isEmpty)
    }
}
