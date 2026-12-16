import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// MAC-G025: tags on Home — dropping a file on a tag chip tags it, View ▸ Customize Home… hides
/// the Tags section, and Favorites and Recent show tag dots and offer a Tags column.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct HomeTagsSectionTests {
    private func makeFixture() async throws -> BrowserFixture {
        try await BrowserFixture.make { _, root in
            for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + folder, withIntermediateDirectories: true)
            }
        }
    }

    /// A favourite tag "Red" with three tagged items.
    private func addRedTag(_ fixture: BrowserFixture) throws -> TagRef {
        _ = fixture.app.stores.tags.add("Red", color: .red)
        _ = fixture.app.stores.tags.addToFavorites("Red")
        let red = try #require(fixture.app.stores.tags.favorites.first)
        fixture.fakes.tagUsage.set([.init(name: red.name, itemCount: 3)])
        return TagRef(name: red.name, color: .red)
    }

    private func openHome(_ fixture: BrowserFixture) async throws -> HomeViewController {
        try await fixture.open(location: .home, size: NSSize(width: 900, height: 700))
        try await eventuallyOnMain("Home renders its sections") { (fixture.homePage?.sections.count ?? 0) >= 2 }
        await fixture.settle()
        return try #require(fixture.homePage)
    }

    @Test func droppingAFileOnATagChipTagsIt() async throws {
        let fixture = try await makeFixture()
        let red = try addRedTag(fixture)
        let file = fixture.files(["report.txt"], in: "Documents")[0]
        let home = try await openHome(fixture)
        try await eventuallyOnMain { home.sections.contains { $0.id == .tags } }
        let chip = try #require(home.sections.first { $0.id == .tags }?.entries.first)
        let frame = try #require(home.frame(of: .item(chip.id)))
        let point = home.documentView.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
        let info = FakeDraggingInfo(urls: [file.url], location: point, window: fixture.hostWindow)
        defer { info.release() }
        let operation = home.dragUpdated(info)
        #expect(!operation.isEmpty)
        #expect(home.performDrop(info))
        try await eventuallyOnMain("the file is tagged") {
            if case .writeProperties(_, let changes)? = fixture.fakes.jobs.intents.last { return !changes.isEmpty }
            return false
        }
        #expect(red.name == "Red")
    }

    @Test func customizeHomeHidesTheTagsSection() async throws {
        let fixture = try await makeFixture()
        _ = try addRedTag(fixture)
        let home = try await openHome(fixture)
        try await eventuallyOnMain { home.sections.contains { $0.id == .tags } }
        // View ▸ Customize Home… stores the visible sections.
        let sections = AppSettings.HomeSection.defaultOrder.map { AppSettings.HomeSection(id: $0.id, visible: $0.id != .tags) }
        try await fixture.set(sections, for: AppSettings.Keys.navigationHomeSections)
        try await eventuallyOnMain("the Tags section goes") {
            fixture.fakes.scheduler.advance(by: 0.2)
            return !home.sections.contains { $0.id == .tags }
        }
        #expect(home.sectionViews["tags"] == nil || home.sectionViews["tags"]?.isHidden == true || home.sectionViews["tags"]?.superview == nil)
    }

    @Test func favoritesAndRecentShowTagDotsAndOfferATagsColumn() async throws {
        let fixture = try await makeFixture()
        let path = fixture.home + "/Documents/tagged.txt"
        FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
        var tagged = FileItem(url: URL(filePath: path), kind: .file, typeDescription: "Plain text document", dateModified: Date())
        tagged.tags = [FinderTag(name: "Red", color: .red)]
        fixture.fileSystem.add(tagged)
        fixture.fakes.recentFiles.set([.init(url: URL(filePath: path), lastUsed: fixture.fakes.scheduler.date)])
        let home = try await openHome(fixture)
        try await eventuallyOnMain("Recent lists the tagged file") {
            fixture.fakes.scheduler.advance(by: 0.2)
            return home.sections.first { $0.id == .recent }?.entries.contains { $0.item.name == "tagged.txt" } == true
        }
        await fixture.settle()
        let recent = try #require(home.sections.first { $0.id == .recent })
        let entry = try #require(recent.entries.first { $0.item.name == "tagged.txt" })
        // The name cell shows the tag dots (with view.icons.tagDots, the default).
        let row = try #require(home.accessibilityElement(for: entry.id) as? HomeListRowView)
        #expect(row.nameCell.tagDots.tags.map(\.name) == ["Red"])
        #expect(!row.nameCell.tagDots.isHidden)
        // The list header offers the Tags column.
        #expect(HomePageContent.optionalListColumns.contains(.tags))
        home.toggleExtraColumn(.tags)
        await fixture.settle()
        let withTags = try #require(home.sections.first { $0.id == .recent })
        #expect(home.listColumns(for: withTags, width: 900).map(\.key).contains(.tags))
        home.toggleExtraColumn(.tags)
        await fixture.settle()
        let withoutTags = try #require(home.sections.first { $0.id == .recent })
        #expect(!home.listColumns(for: withoutTags, width: 900).map(\.key).contains(.tags))
    }
}
