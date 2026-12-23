import ExplorerCore
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Freeing the space of files after their upload (DEV-210, DEV-211). Everything is a fake: no
/// file and no real cloud folder is touched.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct CloudSpaceCenterTests {
    private static let cloudID = "OneDrive-Personal"

    private struct Setup {
        let fixture: ModelFixture
        var center: CloudSpaceCenter { fixture.app.cloudSpace }
        var space: FakeCloudSpace { fixture.fakes.cloudSpace }
        var now: Date { fixture.scheduler.date }
        var queue: CloudSpaceQueue { fixture.app.stores.cloudSpace.queue }

        func path(_ name: String) -> String { fixture.home + "/Library/CloudStorage/OneDrive-Personal/" + name }

        /// Reports a finished operation.
        func finish(_ kind: FileOperationKind, created: [String]) {
            center.operationFinished(OperationOutcome(createdItems: created.map { URL(filePath: $0) }), kind: kind)
        }

        /// Reports a finished move.
        func move(_ from: String, _ to: String, kind: FileOperationKind = .move) {
            center.operationFinished(OperationOutcome(affectedItems: [URL(filePath: to)], undo: undoRecord(kind, from: from, to: to)), kind: kind)
        }

        /// Lets time pass, in steps, because every look sets the next timer.
        func pass(_ seconds: TimeInterval, step: TimeInterval = 60) async {
            var left = seconds
            while left > 0 {
                fixture.scheduler.advance(by: min(step, left))
                left -= step
                await center.waitUntilIdle()
            }
        }
    }

    private func make(_ policy: AppSettings.CloudFreePolicy?, starts: Bool = true) async throws -> Setup {
        let settings: [String: SettingValue] = policy.map { [AppSettings.Keys.filesCloudFreeAfterUpload.name: [Self.cloudID: $0].settingValue] } ?? [:]
        let fixture = try await ModelFixture.make(settings: settings)
        fixture.fakes.cloudSpace.setClouds([FakeCloudSpace.oneDrive(home: URL(filePath: fixture.home, directoryHint: .isDirectory))])
        if starts { fixture.app.cloudSpace.start() }
        return Setup(fixture: fixture)
    }

    @Test func nothingHappensWithoutTheSetting() async throws {
        let setup = try await make(nil)
        setup.space.addFile(setup.path("a.pdf"))
        setup.finish(.copy, created: [setup.path("a.pdf")])
        #expect(setup.center.waitingCount == 0)
        await setup.pass(3_600)
        #expect(setup.space.surveyed.isEmpty)
        #expect(setup.space.freed.isEmpty)
    }

    @Test func aCopiedFileIsFreedOnceItIsUploaded() async throws {
        let setup = try await make(.afterUpload)
        let file = setup.path("a.pdf")
        setup.space.addFile(file, obstacle: .notUploaded)
        setup.finish(.copy, created: [file, setup.fixture.home + "/Documents/b.pdf"])
        #expect(setup.queue.tickets.map(\.path) == [file], "only what is in the cloud")
        await setup.pass(600)
        #expect(setup.space.freed.isEmpty)
        let looks = setup.space.surveyed.count
        #expect((2...4).contains(looks), "looks less and less often: \(looks)")
        setup.space.setObstacle(nil, for: file)
        await setup.pass(3_600)
        #expect(setup.space.freed == [file])
        #expect(setup.queue.tickets.isEmpty)
    }

    @Test func theEndOfAnUploadIsASignal() async throws {
        let setup = try await make(.afterUpload)
        let file = setup.path("a.pdf")
        setup.space.addFile(file, obstacle: .notUploaded)
        setup.finish(.copy, created: [file])
        await setup.pass(1_300) // the next look is minutes away now
        setup.space.setObstacle(nil, for: file)
        setup.fixture.fakes.cloud.send(.finished(job: UUID(), allUploaded: true))
        try await eventuallyOnMain { setup.queue.nextLook.map { $0 <= setup.now } == true }
        await setup.pass(2, step: 1)
        #expect(setup.space.freed == [file])
    }

    @Test func aFileThatWasOpenedWaitsAgain() async throws {
        let setup = try await make(.afterOneDay)
        let file = setup.path("a.pdf")
        setup.space.addFile(file)
        setup.finish(.move, created: []) // a move without a record says nothing
        setup.move(setup.fixture.home + "/Documents/a.pdf", file)
        await setup.pass(80_000, step: 3_600)
        #expect(setup.space.freed.isEmpty)
        setup.space.addFile(file, lastUsed: setup.now) // the user opens it
        await setup.pass(80_000, step: 3_600)
        #expect(setup.space.freed.isEmpty)
        await setup.pass(12_000, step: 3_600)
        #expect(setup.space.freed == [file])
    }

    @Test func onlyTheFilesTheUserPutIntoAFolderAreFreed() async throws {
        let setup = try await make(.afterUpload)
        let folder = setup.path("Trip")
        setup.space.addFile(folder + "/mine.jpg", dateAdded: setup.now)
        setup.space.addFile(folder + "/later.jpg", dateAdded: setup.now.addingTimeInterval(500))
        setup.space.addFile(folder + "/unknown.jpg", dateAdded: nil)
        setup.space.addFile(setup.path("Trip 2/other.jpg"))
        setup.finish(.copy, created: [folder])
        await setup.pass(120)
        #expect(setup.space.freed == [folder + "/mine.jpg"])
        #expect(setup.queue.tickets.isEmpty)
    }

    @Test(arguments: [CloudSpaceObstacle.keptOnDevice, .excluded, .notInCloud, .notAPlainFile])
    func aFileThatHasToStayIsForgotten(_ obstacle: CloudSpaceObstacle) async throws {
        let setup = try await make(.afterUpload)
        setup.space.addFile(setup.path("a.pdf"), obstacle: obstacle)
        setup.finish(.duplicate, created: [setup.path("a.pdf")])
        await setup.pass(120)
        #expect(setup.space.freed.isEmpty)
        #expect(setup.queue.tickets.isEmpty)
    }

    @Test func movesWithinTheCloudAreFollowedAndAddNothing() async throws {
        let setup = try await make(.afterUpload)
        setup.move(setup.path("old.pdf"), setup.path("new.pdf"))
        #expect(setup.queue.tickets.isEmpty, "it was in the cloud before")
        setup.finish(.copy, created: [setup.path("a.pdf")])
        setup.move(setup.path("a.pdf"), setup.path("b.pdf"), kind: .rename)
        #expect(setup.queue.tickets.map(\.path) == [setup.path("b.pdf")])
        setup.move(setup.path("b.pdf"), setup.fixture.home + "/Documents/b.pdf")
        #expect(setup.queue.tickets.isEmpty, "it left the cloud")
    }

    @Test func aCloudThatRefusesIsAskedThreeTimesAndTheUserHearsItOnce() async throws {
        let setup = try await make(.afterUpload)
        setup.space.refuse(.noEffect)
        for name in ["a", "b", "c", "d", "e"] { setup.space.addFile(setup.path(name)) }
        setup.finish(.copy, created: ["a", "b", "c", "d", "e"].map(setup.path))
        await setup.pass(90_000, step: 3_600)
        #expect(setup.space.freed.count == CloudSpaceQueue.refusalLimit, "no further attempts")
        #expect(setup.center.problems == [Self.cloudID: .refused])
        try await eventuallyOnMain { setup.fixture.notifications.posted.count == 1 }
        let note = try #require(setup.fixture.notifications.posted.first)
        #expect(note.title.contains("OneDrive"))
        setup.fixture.app.notificationButtonChosen(try #require(note.buttons.first).id, requestID: note.id)
        try await eventuallyOnMain { setup.space.opened == [Self.cloudID] }

        setup.space.refuse(nil)
        setup.center.tryAgain(Self.cloudID)
        await setup.pass(600)
        #expect(setup.center.problems.isEmpty)
        #expect(setup.queue.tickets.isEmpty)
        #expect(setup.fixture.notifications.posted.count == 1)
    }

    @Test func aCloudThatNeverSaysWhetherFilesAreUploadedKeepsThem() async throws {
        let setup = try await make(.afterUpload)
        setup.space.addFile(setup.path("a"), obstacle: .unknownStatus)
        setup.finish(.copy, created: [setup.path("a")])
        await setup.pass(90_000, step: 3_600)
        #expect(setup.space.freed.isEmpty)
        #expect(setup.center.problems == [Self.cloudID: .unknownStatus])
        try await eventuallyOnMain { setup.fixture.notifications.posted.count == 1 }
    }

    @Test func nothingIsFreedWhileMacExplorerIsBusyOrTheMacSavesEnergy() async throws {
        let setup = try await make(.afterUpload)
        let file = setup.path("a.pdf")
        setup.space.addFile(file)
        setup.finish(.copy, created: [file])
        let job = try #require(await setup.fixture.app.operations.submit(.newFolder(in: setup.fixture.url("Documents"), name: nil)))
        try await eventuallyOnMain { setup.fixture.app.operations.hasActiveJobs }
        await setup.pass(600)
        #expect(setup.space.surveyed.isEmpty)
        setup.fixture.fakes.runner.finish(job, outcome: OperationOutcome())
        _ = await setup.fixture.app.operations.completion(of: job)
        setup.fixture.app.resources.handle(lowPowerMode: true)
        await setup.pass(600)
        #expect(setup.space.surveyed.isEmpty)
        setup.fixture.app.resources.handle(lowPowerMode: false)
        await setup.pass(CloudSpaceCenter.busyDelay + 60)
        #expect(setup.space.freed == [file])
    }

    @Test func turningTheSettingOffForgetsWhatWaits() async throws {
        let setup = try await make(.afterSevenDays)
        setup.space.addFile(setup.path("a"))
        setup.finish(.copy, created: [setup.path("a")])
        #expect(setup.center.freeAfterUpload(URL(filePath: setup.path("rule"))))
        _ = setup.fixture.app.stores.settings.set([Self.cloudID: .never], for: AppSettings.Keys.filesCloudFreeAfterUpload)
        try await eventuallyOnMain { setup.queue.tickets.map(\.path) == [setup.path("rule")] }
    }

    @Test func aRuleFreesWhateverTheSettingSays() async throws {
        let setup = try await make(nil)
        setup.space.addFile(setup.path("a"))
        #expect(setup.center.freeAfterUpload(URL(filePath: setup.path("a"))))
        #expect(!setup.center.freeAfterUpload(setup.fixture.url("Documents/a")), "not in a cloud")
        await setup.pass(120)
        #expect(setup.space.freed == [setup.path("a")])
    }

    @Test func aFinishedCopyReachesTheList() async throws {
        let setup = try await make(.afterUpload)
        let file = setup.path("a.pdf")
        let id = try #require(await setup.fixture.app.operations.submit(.copy(sources: [setup.fixture.url("Documents/a.pdf")],
                                                                              destination: URL(filePath: setup.path("")))))
        setup.fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [URL(filePath: file)]))
        try await eventuallyOnMain { setup.queue.tickets.map(\.path) == [file] }
    }

    @Test func nothingIsRecordedInAnAppThatFreesNothing() async throws {
        let setup = try await make(.afterUpload, starts: false)
        setup.finish(.copy, created: [setup.path("a.pdf")])
        #expect(setup.queue.tickets.isEmpty)
    }
}
