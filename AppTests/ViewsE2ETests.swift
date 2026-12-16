import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The layouts, sorting, grouping and filtering of a folder through the View menu's commands
    /// and key equivalents, checked in the model and in the browser view that shows it
    /// (VIEW-001 … VIEW-011, VIEW-040 ff., VIEW-057, VIEW-065).
    @Suite(.timeLimit(.minutes(2))) struct ViewsE2ETests {
        /// A folder with files of known sizes, types and dates.
        static func makeFolder(_ fixture: AppTestFixture) throws -> URL {
            let folder = try fixture.folder("Documents/Mixed")
            let reference = Date(timeIntervalSinceReferenceDate: 800_000_000)
            let files: [(String, Int, Int)] = [("alpha.txt", 300, 3), ("beta.md", 10, 1), ("gamma.txt", 2_000, 2), ("delta.csv", 50, 4)]
            for (name, size, age) in files {
                let url = try fixture.file("Documents/Mixed/\(name)", contents: String(repeating: "x", count: size))
                let date = reference.addingTimeInterval(TimeInterval(-age * 86_400))
                try FileManager.default.setAttributes([.modificationDate: date, .creationDate: date], ofItemAtPath: url.path)
            }
            return folder
        }

        /// Opens the folder and waits until its view is resolved (a layout set earlier would be
        /// replaced by the resolution).
        static func open(_ folder: URL, in fixture: AppTestFixture) async throws -> (WindowModel, TabModel) {
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await eventuallyOnMain(timeout: .seconds(5), "the view is resolved") { tab.resolvedView.resolution != nil }
            return (window, tab)
        }

        @Test func everyLayoutCommandSwitchesTheModelAndTheBrowserView() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (_, tab) = try await Self.open(try Self.makeFolder(fixture), in: fixture)
            let cases: [(CommandID, ViewLayout, BrowserLayoutFamily)] = [
                (.viewLayoutExtraLargeIcons, .extraLargeIcons, .icons), (.viewLayoutLargeIcons, .largeIcons, .icons),
                (.viewLayoutMediumIcons, .mediumIcons, .icons), (.viewLayoutSmallIcons, .smallIcons, .icons), (.viewLayoutList, .list, .list),
                (.viewLayoutTiles, .tiles, .tiles), (.viewLayoutContent, .content, .content), (.viewLayoutDetails, .details, .details),
            ]
            for (command, layout, family) in cases {
                _ = await fixture.environment.menuTarget.perform(command)?.value
                try await eventuallyOnMain(timeout: .seconds(5), "\(layout.rawValue) is shown") {
                    tab.viewSettings.layout == layout && (tab.browserView as? BrowserViewController)?.layoutFamily == family
                }
                let browser = try #require(tab.browserView as? BrowserViewController)
                #expect(Set(browser.visibleItemIDs).isSuperset(of: tab.contents.snapshot.itemIDs.prefix(2)), "\(layout.rawValue) shows the items")
            }
        }

        @Test func layoutKeyEquivalentsReachTheView() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let (window, tab) = try await Self.open(try Self.makeFolder(fixture), in: fixture)
            try await fixture.press("2", keyCode: KeyCode.two, modifiers: [.control, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌃⇧2 shows Large icons") { tab.viewSettings.layout == .largeIcons }
            try await fixture.press("6", keyCode: KeyCode.six, modifiers: [.control, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌃⇧6 shows Details") { tab.viewSettings.layout == .details }
        }

        @Test func sortCommandsReorderTheItems() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (_, tab) = try await Self.open(try Self.makeFolder(fixture), in: fixture)
            let target = fixture.environment.menuTarget
            _ = await target.perform(.sortByName)?.value
            _ = await target.perform(.sortAscending)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "by name") { tab.listedNames == ["alpha.txt", "beta.md", "delta.csv", "gamma.txt"] }
            _ = await target.perform(.sortBySize)?.value
            _ = await target.perform(.sortAscending)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "by size ascending") { tab.listedNames == ["beta.md", "delta.csv", "alpha.txt", "gamma.txt"] }
            _ = await target.perform(.sortDescending)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "by size descending") { tab.listedNames == ["gamma.txt", "alpha.txt", "delta.csv", "beta.md"] }
            _ = await target.perform(.sortByDateModified)?.value
            _ = await target.perform(.sortDescending)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "newest first") { tab.listedNames == ["beta.md", "gamma.txt", "alpha.txt", "delta.csv"] }
            #expect(tab.viewSettings.sort.first?.key == .dateModified)
        }

        @Test func groupByTypeMakesGroupsAndFiltersNarrowThem() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (_, tab) = try await Self.open(try Self.makeFolder(fixture), in: fixture)
            _ = await fixture.environment.menuTarget.perform(.viewLayoutDetails)?.value
            _ = await fixture.environment.menuTarget.perform(.groupByType)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "three type groups") { tab.contents.snapshot.groups.count == 3 }
            #expect(tab.viewSettings.groupBy == .type)
            let snapshot = tab.contents.snapshot
            let textGroup = try #require(snapshot.groups.first { group in snapshot.items[group.rows].contains { $0.name == "alpha.txt" } })
            #expect(Set(snapshot.items[textGroup.rows].map(\.name)) == ["alpha.txt", "gamma.txt"])
            // A filter on the Type column keeps only that group's items (VIEW-065).
            tab.columnFilters = [ColumnFilterSelection(key: .type, selectedBuckets: [textGroup.id])]
            try await eventuallyOnMain(timeout: .seconds(5), "filtered to the text files") { Set(tab.listedNames) == ["alpha.txt", "gamma.txt"] }
            _ = await fixture.environment.menuTarget.perform(.viewClearFilters)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "filters cleared") { tab.listedNames.count == 4 }
            _ = await fixture.environment.menuTarget.perform(.groupNone)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "no groups") { tab.contents.snapshot.groups.count <= 1 }
            #expect(tab.viewSettings.groupBy == nil)
        }

        /// VIEW-076: the view of a folder is remembered when the folder is opened again.
        @Test func theFoldersViewIsRememberedAcrossNavigation() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try Self.makeFolder(fixture)
            let (_, tab) = try await Self.open(folder, in: fixture)
            _ = await fixture.environment.menuTarget.perform(.viewLayoutTiles)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "Tiles") { tab.viewSettings.layout == .tiles }
            _ = await tab.navigate(to: .appFolder(fixture.home))
            try await fixture.waitUntilLoaded(tab)
            _ = await tab.navigate(to: .appFolder(folder))
            try await fixture.waitUntilLoaded(tab)
            try await eventuallyOnMain(timeout: .seconds(5), "the folder opens in Tiles again") {
                tab.resolvedView.resolution != nil && tab.viewSettings.layout == .tiles
            }
        }

        @Test func hiddenItemsFollowTheViewCommand() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Hidden")
            try fixture.file("Documents/Hidden/visible.txt")
            try fixture.file("Documents/Hidden/.secret")
            let (_, tab) = try await Self.open(folder, in: fixture)
            try await eventuallyOnMain(timeout: .seconds(5), "hidden items are hidden") { tab.listedNames == ["visible.txt"] }
            _ = await fixture.environment.menuTarget.perform(.viewHiddenItems)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "hidden items are shown") { Set(tab.listedNames) == [".secret", "visible.txt"] }
            _ = await fixture.environment.menuTarget.perform(.viewHiddenItems)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "hidden again") { tab.listedNames == ["visible.txt"] }
        }
    }
}
