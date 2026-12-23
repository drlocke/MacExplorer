import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The copy preview of a comparison (CMP-008).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit)) struct ComparisonCopySheetTests {
    private static func entry(_ name: String, _ kind: ComparisonEntry.Kind = .file, size: Int64 = 2_000, day: Double = 0) -> ComparisonEntry {
        ComparisonEntry(name: name, kind: kind, size: size, modified: Date(timeIntervalSince1970: 1_780_000_000 + day * 86_400))
    }

    static let request: ComparisonCopyRequest = {
        let pairs = [
            ComparisonPair(relativePath: "Images", left: entry("Images", .folder, size: 0), right: nil, subtreeEnd: 2),
            ComparisonPair(relativePath: "Images/logo.png", left: entry("logo.png", size: 48_000), right: nil, parent: 0, depth: 1, subtreeEnd: 2),
            ComparisonPair(relativePath: "Invoice.md", left: entry("Invoice.md", day: 3), right: entry("Invoice.md", size: 1_500), subtreeEnd: 3, verdict: .different),
            ComparisonPair(relativePath: "Offer.md", left: entry("Offer.md"), right: entry("Offer.md", size: 2_400, day: 5), subtreeEnd: 4, verdict: .different),
            ComparisonPair(relativePath: "Mixed", left: entry("Mixed", .folder, size: 0), right: entry("Mixed"), subtreeEnd: 5, verdict: .different),
        ]
        let plan = ComparisonCopyPlan(tree: ComparisonTree(pairs: pairs), selection: 0 ..< 5, to: .right)
        return ComparisonCopyRequest(plan: plan, source: URL(filePath: "/Users/alex/Project"), target: URL(filePath: "/Volumes/Backup/Project"))
    }()

    private static func content(_ language: String) -> ComparisonCopyContent {
        LocalizationOverride.withLanguage(language) { ComparisonCopyContent(request, home: URL(filePath: "/Users/alex"), formatter: DialogFormatter(settings: AppSettings())) }
    }

    @Test func thePreviewNamesEveryChange() {
        let content = Self.content("en")
        #expect(content.title == "Copy 4 items to the right?")
        #expect(content.from == "~/Project")
        #expect(content.rows.map(\.action) == ["new, with 1 item", "replaces the older file", "replaces the newer file"])
        #expect(content.rows.map(\.isRisky) == [false, false, true])
        #expect(content.summary == "2 new, 2 replaced. Replaced files go to the Trash, Undo brings them back.")
        #expect(content.note == "1 item is left out: a folder stands against a file.")
        #expect(Self.content("de").title == "4 Objekte nach rechts kopieren?")
    }

    @Test func returnCopiesAndEscapeCancels() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator, anchor = fixture.anchor
        let copy = Task { await coordinator.confirmComparisonCopy(Self.request, anchor: anchor) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(coordinator.currentComparisonCopySheet)
        #expect(deliver(Keys.returnKey, to: sheet.window))
        #expect(await copy.value)
        let cancelled = Task { await coordinator.confirmComparisonCopy(Self.request, anchor: anchor) }
        _ = try await fixture.base.waitForPresentation()
        let second = try #require(coordinator.currentComparisonCopySheet)
        second.cancelButton.performClick(nil)
        #expect(await cancelled.value == false)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MX_RENDER_DIR"] != nil)) func render() throws {
        try LocalizationOverride.withLanguage("de") {
            let sheet = ComparisonCopySheet(content: Self.content("de"))
            try ReviewRendering.write(try #require(sheet.window.contentView), name: "comparison-copy-de", drawsThroughAppKit: true)
        }
    }
}
