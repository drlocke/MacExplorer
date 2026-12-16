import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Tools ▸ Quick Actions ▸ in the real menu bar (MAC-G009): for pictures and PDFs it ends with
    /// Markup when the system's Markup extension can handle the selection, otherwise with Open
    /// With ▸ Preview; other files get neither. Markup, Rotate and Trim inside the Quick Look panel
    /// stay Finder-only (the help says so; HelpContentE2ETests).
    @Suite(.timeLimit(.minutes(2))) struct QuickActionsE2ETests {
        /// The entries of Quick Actions ▸ for the selection of a tab, after the submenu opened.
        static func quickActionEntries(selecting urls: [URL], in tab: TabModel, fixture: AppTestFixture) async throws -> [MenuItemCommand] {
            try await fixture.select(urls, in: tab)
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let submenu = try #require(builder.items(for: .toolsQuickActions).first?.submenu, "Tools ▸ Quick Actions ▸ has a submenu")
            builder.menuWillOpen(submenu)
            defer { builder.menuDidClose(submenu) }
            func dynamicEntries() -> [MenuItemCommand] {
                submenu.items.compactMap { $0.representedObject as? MenuItemCommand }.filter { $0.role == .dynamic }
            }
            // The list is filled asynchronously; a selection without entries stays empty.
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while dynamicEntries().isEmpty, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
            return dynamicEntries()
        }

        static func isMarkup(_ entry: MenuItemCommand) -> Bool {
            if entry.command == .toolsQuickActions, case .string("markup")? = entry.payload { return true }
            return false
        }

        static func isOpenWithPreview(_ entry: MenuItemCommand, preview: URL?) -> Bool {
            guard entry.command == .fileOpenWith, case .url(let url)? = entry.payload, let preview else { return false }
            return url.standardizedFileURL == preview.standardizedFileURL
        }

        @Test func picturesAndPDFsEndWithMarkupOrOpenWithPreview() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let picture = try fixture.picture("Documents/Pictures/photo.png")
            let pdf = try fixture.pdf("Documents/Pictures/paper.pdf")
            let (_, tab) = try await fixture.openKeyWindow(at: picture.deletingLastPathComponent())
            let preview = await Task.detached { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") }.value
            for item in [picture, pdf] {
                let entries = try await Self.quickActionEntries(selecting: [item], in: tab, fixture: fixture)
                let canMarkup = QuickActionService.canMarkup([item])
                if canMarkup {
                    #expect(entries.last.map(Self.isMarkup) == true, "\(item.lastPathComponent): Markup ends the list: \(entries.map(\.command))")
                    #expect(!entries.contains { Self.isOpenWithPreview($0, preview: preview) }, "no Preview fallback while Markup is offered")
                } else if preview != nil {
                    #expect(entries.last.map { Self.isOpenWithPreview($0, preview: preview) } == true,
                            "\(item.lastPathComponent): without Markup, Open With ▸ Preview ends the list: \(entries.map(\.command))")
                    #expect(!entries.contains(where: Self.isMarkup))
                }
            }
        }

        @Test func otherFilesGetNeitherMarkupNorPreview() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let text = try fixture.file("Documents/Notes/notes.txt", contents: "plain text")
            let (_, tab) = try await fixture.openKeyWindow(at: text.deletingLastPathComponent())
            let preview = await Task.detached { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") }.value
            let entries = try await Self.quickActionEntries(selecting: [text], in: tab, fixture: fixture)
            #expect(entries.contains(where: Self.isMarkup) == QuickActionService.canMarkup([text]), "Markup only where the extension handles the file")
            #expect(!entries.contains { Self.isOpenWithPreview($0, preview: preview) }, "no Preview fallback for a text file")
        }
    }
}
