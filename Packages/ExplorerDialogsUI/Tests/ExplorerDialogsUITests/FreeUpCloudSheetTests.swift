import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Free Up Space in a cloud (DEV-212): count first, then free what the user chose, then say what
/// happened. The cloud is a fake; no real cloud folder is looked at.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct FreeUpCloudSheetTests {
    static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private struct Setup {
        let fixture: CoordinatorFixture
        let cloud: CloudProvider
        var space: FakeCloudSpace { fixture.base.fakes.cloudSpace }
        var root: String { Location.normalizedPath(cloud.rootURL.path(percentEncoded: false)) }

        @MainActor func makeSheet() -> FreeUpCloudSheet {
            let model = FreeUpCloudModel(cloud: cloud, service: space, center: fixture.base.app.cloudSpace, now: now)
            return FreeUpCloudSheet(model: model, formatter: fixture.base.environment.formatter)
        }
    }

    private func setup() async throws -> Setup {
        let fixture = try await CoordinatorFixture.make()
        let cloud = FakeCloudSpace.oneDrive(home: fixture.base.app.homeDirectory)
        let setup = Setup(fixture: fixture, cloud: cloud)
        setup.space.setClouds([cloud])
        setup.space.addFile(setup.root + "/old.mov", bytes: 3_000_000, lastUsed: Self.now.addingTimeInterval(-100 * 86_400))
        setup.space.addFile(setup.root + "/month.mov", bytes: 2_000_000, lastUsed: Self.now.addingTimeInterval(-40 * 86_400))
        setup.space.addFile(setup.root + "/new.mov", bytes: 1_000_000, lastUsed: Self.now)
        setup.space.addFile(setup.root + "/pinned.mov", bytes: 500_000, obstacle: .keptOnDevice)
        setup.space.addFile(setup.root + "/waiting.mov", bytes: 250_000, obstacle: .notUploaded)
        return setup
    }

    @Test func itCountsFirstAndSaysWhatStays() async throws {
        let setup = try await setup()
        await inLanguage("en") {
            let sheet = setup.makeSheet()
            #expect(sheet.form.isHidden && !sheet.freeButton.isEnabled, "nothing to press while it counts")
            sheet.model.count()
            await sheet.model.waitUntilIdle()
            #expect(sheet.model.phase == .ready)
            #expect(sheet.model.survey.stored == .init(count: 5, bytes: 6_750_000))
            #expect(sheet.model.selected == .init(count: 3, bytes: 6_000_000))
            #expect(sheet.keptLabel.stringValue.contains(CloudSpaceObstacle.keptOnDevice.text))
            #expect(sheet.keptLabel.stringValue.contains(CloudSpaceObstacle.notUploaded.text))
            #expect(sheet.freeButton.isEnabled)
            #expect(sheet.freeableLabel.stringValue.hasSuffix("(3 files)"))
            #expect(setup.space.freed.isEmpty, "counting frees nothing")
        }
    }

    @Test func theAgeLimitsWhatIsFreed() async throws {
        let setup = try await setup()
        let sheet = setup.makeSheet()
        sheet.model.count()
        await sheet.model.waitUntilIdle()
        sheet.model.age = .thirtyDays
        #expect(sheet.model.files.map(\.path) == [setup.root + "/month.mov", setup.root + "/old.mov"].sorted())
        sheet.model.age = .ninetyDays
        #expect(sheet.model.files.map(\.path) == [setup.root + "/old.mov"])
        sheet.model.free()
        await sheet.model.waitUntilIdle()
        #expect(setup.space.freed == [setup.root + "/old.mov"], "only the chosen file")
        guard case .finished(let summary) = sheet.model.phase else {
            Issue.record("the sheet sums up")
            return
        }
        #expect(summary.freed == .init(count: 1, bytes: 3_000_000))
    }

    @Test func theSummaryIsHonestAboutARefusal() async throws {
        let setup = try await setup()
        setup.space.refuse(.refused("Not supported"))
        await inLanguage("en") {
            let sheet = setup.makeSheet()
            sheet.model.count()
            await sheet.model.waitUntilIdle()
            sheet.model.free()
            await sheet.model.waitUntilIdle()
            #expect(sheet.explanation.stringValue.hasPrefix("No space was freed."))
            #expect(!sheet.noteLabel.isHidden, "says that the cloud refuses")
            #expect(!sheet.openAppButton.isHidden, "offers the app of the cloud")
            #expect(sheet.cancelButton.title == "Done" && sheet.freeButton.isHidden)
        }
    }

    @Test func theDialogRunsAndCancelFreesNothing() async throws {
        let setup = try await setup()
        let fixture = setup.fixture
        let task = Task { await fixture.coordinator.cloud.freeUpSpace(in: setup.cloud, app: fixture.base.app, anchor: fixture.anchor) }
        let window = try #require(try await fixture.base.waitForPresentation().window as? DialogWindow)
        #expect(window.title.contains("OneDrive"))
        window.cancelButton?.performClick(nil)
        #expect(await task.value == false)
        #expect(setup.space.freed.isEmpty)
    }
}
