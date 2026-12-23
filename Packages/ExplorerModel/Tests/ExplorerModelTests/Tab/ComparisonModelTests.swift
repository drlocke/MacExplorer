import CoreGraphics
import ExplorerCore
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Comparing folders and files in a tab (CMP-001 … CMP-010), on real files in a temporary folder.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct ComparisonModelTests {
    let directory: TemporaryDirectory
    private let old = Date(timeIntervalSince1970: 1_700_000_000)
    private let new = Date(timeIntervalSince1970: 1_700_100_000)

    init() throws { directory = try TemporaryDirectory() }

    private func makeProject() throws {
        try directory.createFile("A/Texts/offer.md", contents: "one\ntwo\n", modified: new)
        try directory.createFile("B/Texts/offer.md", contents: "one\ntwo!\nmore\n", modified: old)
        try directory.createFile("A/Texts/same.md", contents: "same", modified: old)
        try directory.createFile("B/Texts/same.md", contents: "same", modified: new)
        try directory.createFile("A/Same/x.txt", contents: "x", modified: old)
        try directory.createFile("B/Same/x.txt", contents: "x", modified: old)
        try directory.createFile("A/left.txt", contents: "l", modified: old)
        try directory.createFile("B/right.txt", contents: "r", modified: old)
    }

    private func open(_ fixture: ModelFixture, _ request: ComparisonRequest) async throws -> (TabModel, ComparisonModel) {
        fixture.fileSystem.addFolder(fixture.home + "/Start")
        let window = try await fixture.openWindow(at: "Start")
        let tab = try #require(window.activeTab)
        _ = await tab.navigate(to: .comparison(request))
        let model = try #require(tab.comparison)
        model.activate()
        await model.waitUntilComplete()
        return (tab, model)
    }

    private func english<T>(_ text: @autoclosure () -> T) -> T { LocalizationOverride.withLanguage("en") { text() } }

    private var folders: ComparisonRequest { ComparisonRequest(left: directory.url("A"), right: directory.url("B")) }

    private func paths(_ model: ComparisonModel) -> [String] { model.rows.map { model.tree.pairs[$0].relativePath } }

    @Test func aFolderComparisonShowsDifferencesOpen() async throws {
        try makeProject()
        let fixture = try await ModelFixture.make()
        let (tab, model) = try await open(fixture, folders)
        #expect(tab.titleInfo.baseTitle == "A ↔ B")
        #expect(paths(model) == ["Same", "Texts", "Texts/offer.md", "Texts/same.md", "left.txt", "right.txt"])
        #expect(model.filterCounts[.different] == 1)
        #expect(model.filterCounts[.leftNewer] == 1)
        #expect(model.filterCounts[.same] == 2)
        #expect(model.differenceCount == 3)
        #expect(!model.isWorking)
        #expect(english(model.statusText) == "5 pairs, 3 differences")
    }

    @Test func filtersCombineAndDropTheHiddenSelection() async throws {
        try makeProject()
        let fixture = try await ModelFixture.make()
        let (_, model) = try await open(fixture, folders)
        model.select(["left.txt", "right.txt"])
        model.toggle(.onlyLeft)
        #expect(paths(model) == ["left.txt"])
        #expect(model.selection == ["left.txt"])
        model.toggle(.different)
        #expect(paths(model) == ["Texts", "Texts/offer.md", "left.txt"])
        model.toggle(nil)
        #expect(model.rows.count == 6)
    }

    @Test func steppingOpensClosedFolders() async throws {
        try makeProject()
        let fixture = try await ModelFixture.make()
        let (_, model) = try await open(fixture, folders)
        model.setAllExpanded(false)
        #expect(paths(model) == ["Same", "Texts", "left.txt", "right.txt"])
        #expect(model.step(forward: true))
        #expect(model.selection == ["Texts/offer.md"])
        #expect(model.revealRequest?.row == 2)
        #expect(model.step(forward: true))
        #expect(model.step(forward: true))
        #expect(model.selection == ["right.txt"])
        #expect(!model.step(forward: true))
        #expect(model.step(forward: false))
        #expect(model.selection == ["left.txt"])
    }

    @Test func theCopyPlanBecomesAnApprovedCopy() async throws {
        try makeProject()
        let fixture = try await ModelFixture.make()
        let (_, model) = try await open(fixture, folders)
        model.select(["Texts", "left.txt"])
        let plan = model.copyPlan(to: .right)
        #expect(plan.items.map(\.targetPath) == ["Texts/offer.md", "left.txt"])
        #expect(plan.items.map(\.action) == [.replaceOlder, .create])
        guard case .comparisonCopy(let items, let replacements) = model.copyIntent(for: plan) else { return #expect(Bool(false)) }
        #expect(items.map(\.destinationName) == ["offer.md", "left.txt"])
        #expect(items.first?.destinationFolder.lastPathComponent == "Texts")
        #expect(replacements.count == 1)
        #expect(replacements[directory.url("B/Texts/offer.md").standardizedFileURL.path]?.size == 14)
    }

    @Test func aTextPairShowsAlignedLines() async throws {
        try makeProject()
        let fixture = try await ModelFixture.make()
        let (_, model) = try await open(fixture, folders.inner("Texts/offer.md"))
        let text = try #require(model.text)
        #expect(text.rows.map(\.kind) == [.same, .changed, .onlyRight])
        #expect(model.info(.left)?.encoding == "UTF-8")
        #expect(model.info(.left)?.lineEnding == "LF")
        #expect(english(model.statusText) == "1 difference – 1 changed")
        #expect(model.step(forward: true))
        #expect(english(model.differenceText) == "Difference 1 of 1")
        #expect(!model.canStep(forward: true))
        #expect(model.copyPlan(to: .right).items.map(\.action) == [.replaceOlder])
    }

    // MARK: Files that are only in the cloud (DEV-067)

    @Test func onlyAComparisonTheUserOpensMayDownloadFiles() async throws {
        try makeProject()
        let fixture = try await ModelFixture.make()
        let request = folders.inner("Texts/offer.md")
        let (tab, opened) = try await open(fixture, request)
        #expect(opened.usedPolicy == .materialize)

        // A tab of a restored session.
        let window = try #require(tab.window)
        let restoredTab = window.openTab(at: .comparison(request), origin: .restoration)
        let restored = try #require(restoredTab.comparison)
        restored.activate()
        await restored.waitUntilComplete()
        #expect(restored.usedPolicy == .doNotMaterialize)
        #expect(restored.text != nil, "files on this Mac are compared as always")

        // Try Again and ⌘R.
        restored.refresh()
        await restored.waitUntilComplete()
        #expect(restored.usedPolicy == .materialize)
    }

    @Test func textOptionsApplyWithoutReading() async throws {
        try directory.createFile("a.txt", contents: "Hello  World\r\n")
        try directory.createFile("b.txt", contents: "hello world\n")
        let fixture = try await ModelFixture.make()
        let (_, model) = try await open(fixture, ComparisonRequest(left: directory.url("a.txt"), right: directory.url("b.txt")))
        #expect(model.differenceCount == 1)
        #expect(model.info(.left)?.lineEnding == "CRLF")
        var settings = fixture.app.settings
        settings.ui.comparisonIgnoresCase = true
        settings.ui.comparisonIgnoresWhitespace = true
        fixture.app.apply(settings, changedKeys: ["ui.comparison.ignoresCase", "ui.comparison.ignoresWhitespace"])
        await model.waitUntilComplete()
        #expect(model.differenceCount == 0)
        #expect(!model.isByteEqual)
        #expect(english(model.statusText) == "No differences with the chosen options; the files are not identical")
        settings.ui.comparisonIgnoresLineEndings = false
        fixture.app.apply(settings, changedKeys: ["ui.comparison.ignoresLineEndings"])
        await model.waitUntilComplete()
        #expect(model.differenceCount == 1)
    }

    @Test func otherFilesAreComparedByteByByte() async throws {
        try directory.createFile("a.bin", data: Data([0, 1, 2, 3]))
        try directory.createFile("b.bin", data: Data([0, 1, 9, 3, 4]))
        let fixture = try await ModelFixture.make()
        let (_, model) = try await open(fixture, ComparisonRequest(left: directory.url("a.bin"), right: directory.url("b.bin")))
        #expect(model.bytes?.firstDifference == 2)
        #expect(english(model.statusText) == "First difference at byte 2, 1 byte differs, the right file is 1 byte longer")
    }

    @Test func imagesAreShownAsImages() async throws {
        try Fixtures.writeImage(to: directory.url("a.png"), width: 40, height: 20)
        try Fixtures.writeImage(to: directory.url("b.png"), width: 60, height: 20)
        let fixture = try await ModelFixture.make()
        let (_, model) = try await open(fixture, ComparisonRequest(left: directory.url("a.png"), right: directory.url("b.png")))
        guard case .images(let isEqual) = model.content else { return #expect(Bool(false)) }
        #expect(!isEqual)
        #expect(model.info(.left)?.pixelSize == CGSize(width: 40, height: 20))
        #expect(model.info(.right)?.pixelSize == CGSize(width: 60, height: 20))
    }

    @Test func impossibleComparisonsSayWhy() async throws {
        try makeProject()
        let fixture = try await ModelFixture.make()
        let (_, mixed) = try await LocalizationOverride.withLanguage("en") {
            try await open(fixture, ComparisonRequest(left: directory.url("A"), right: directory.url("B/right.txt")))
        }
        #expect(mixed.statusText == "A folder can only be compared with a folder, and a file with a file.")
        let (_, missing) = try await LocalizationOverride.withLanguage("en") {
            try await open(fixture, ComparisonRequest(left: directory.url("A"), right: directory.url("Gone")))
        }
        #expect(missing.statusText == "“Gone” can’t be found.")
    }

    @Test func upAndBackKeepTheFolderComparison() async throws {
        try makeProject()
        let fixture = try await ModelFixture.make()
        let (tab, model) = try await open(fixture, folders)
        model.select(["Texts/offer.md"])
        _ = await tab.navigate(to: .comparison(folders.inner("Texts/offer.md")))
        #expect(tab.titleInfo.baseTitle == "offer.md")
        _ = await tab.goBack()
        #expect(tab.comparison === model)
        #expect(model.selection == ["Texts/offer.md"])
        _ = await tab.goForward()
        _ = await tab.goUp()
        #expect(tab.location == .comparison(folders.inner("Texts")))
    }

    @Test func anOwnOperationRefreshesTheComparison() async throws {
        try makeProject()
        let fixture = try await ModelFixture.make()
        let (tab, model) = try await open(fixture, folders)
        try directory.createFile("B/left.txt", contents: "l", modified: old)
        tab.comparisons.operationFinished(OperationOutcome(createdItems: [directory.url("Elsewhere/x")]))
        #expect(!model.isWorking)
        tab.comparisons.operationFinished(OperationOutcome(createdItems: [directory.url("B/left.txt")]))
        #expect(model.isWorking)
        await model.waitUntilComplete()
        #expect(model.filterCounts[.onlyLeft] == 0)
    }
}
