import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// PANE-090: aliases, symbolic links and internet shortcuts.
@Suite(.timeLimit(.minutes(3)))
struct LinkPreviewTests {
    @Test func aliasToAPNGPreviewsThePNGWithTheBanner() async throws {
        let folder = try TemporaryDirectory()
        let png = try Fixtures.writeImage(to: folder.url("original.png"))
        let alias = try folder.createAlias("original alias", to: png)
        let (registry, _, _) = Registries.standard()
        let item = await PreviewItem.file(alias)
        #expect(item.kind == .alias)
        let state = await registry.render(item, context: PreviewContext())
        let linked = try #require(state.content as? LinkedPreviewContent)
        #expect(linked.target.url.standardizedFileURL == png.standardizedFileURL)
        #expect(linked.inner.content?.providerID == .image)
        #expect(LocalizationOverride.withLanguage("en") { linked.bannerText } == "Alias of original.png")
        #expect(LocalizationOverride.withLanguage("de") { linked.bannerText } == "Alias von original.png")
    }

    @Test func symbolicLinksUseTheirOwnBanner() async throws {
        let folder = try TemporaryDirectory()
        _ = try folder.createFile("target.txt", contents: "hello")
        let link = try folder.createSymlink("link.txt", to: "target.txt")
        let (registry, _, _) = Registries.standard()
        let state = await registry.render(await PreviewItem.file(link), context: PreviewContext())
        let linked = try #require(state.content as? LinkedPreviewContent)
        #expect(linked.inner.content?.providerID == .text)
        #expect(LocalizationOverride.withLanguage("en") { linked.bannerText } == "Symbolic link to target.txt")
        #expect(LocalizationOverride.withLanguage("de") { linked.bannerText } == "Symbolischer Link auf target.txt")
    }

    @Test func brokenSymbolicLinksShowTheLinkCard() async throws {
        let folder = try TemporaryDirectory()
        let link = try folder.createSymlink("dangling", to: "missing.txt")
        let (registry, _, _) = Registries.standard()
        let state = await registry.render(await PreviewItem.file(link), context: PreviewContext())
        let card = try #require(state.content as? LinkCardContent)
        #expect(card.kind == .brokenLink)
        #expect(LocalizationOverride.withLanguage("en") { card.headline } == "The original item can’t be found.")
        #expect(LocalizationOverride.withLanguage("de") { card.headline } == "Das Original wurde nicht gefunden.")
        #expect(card.storedDestination == "missing.txt")
    }

    @Test func weblocShowsTheURLWithoutFetching() async throws {
        let folder = try TemporaryDirectory()
        let plist = try PropertyListSerialization.data(fromPropertyList: ["URL": "https://example.com/page"], format: .xml, options: 0)
        let url = try folder.createFile("Site.webloc", data: plist)
        let item = await PreviewItem.file(url)
        #expect(InternetShortcutPreviewProvider().canPreview(item))
        let card = try #require(try await InternetShortcutPreviewProvider().prepare(item, context: PreviewContext()) as? LinkCardContent)
        #expect(card.kind == .internetShortcut(URL(string: "https://example.com/page")!))
        #expect(card.headline == "https://example.com/page")
    }

    @Test func windowsInternetShortcut() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("Site.url", contents: "[InternetShortcut]\r\nURL=https://example.org/\r\n")
        let card = try #require(try await InternetShortcutPreviewProvider().prepare(await PreviewItem.file(url), context: PreviewContext()) as? LinkCardContent)
        #expect(card.kind == .internetShortcut(URL(string: "https://example.org/")!))
    }

    @Test func windowsShortcutShowsItsStoredTarget() async throws {
        let folder = try TemporaryDirectory()
        let data = ShellLinkFixture.build(target: "C:\\Users\\alex\\report.docx", arguments: "/safe", workingDirectory: "C:\\Users\\alex")
        let url = try folder.createFile("report.lnk", data: data)
        let item = await PreviewItem.file(url)
        #expect(WindowsShortcutPreviewProvider().canPreview(item))
        let card = try #require(try await WindowsShortcutPreviewProvider().prepare(item, context: PreviewContext()) as? LinkCardContent)
        guard case .windowsShortcut(let target, let arguments, let working) = card.kind else { Issue.record("not a shortcut"); return }
        #expect(target == "C:\\Users\\alex\\report.docx")
        #expect(arguments == "/safe")
        #expect(working == "C:\\Users\\alex")
        #expect(LocalizationOverride.withLanguage("en") { card.headline } == "Shortcut to C:\\Users\\alex\\report.docx")
        #expect(LocalizationOverride.withLanguage("en") { card.details.map(\.0) } == ["Target", "Arguments", "Start in"])
    }

    @Test func corruptShortcutsFail() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("bad.lnk", contents: "nope")
        await #expect(throws: PreviewError.self) {
            _ = try await WindowsShortcutPreviewProvider().prepare(await PreviewItem.file(url), context: PreviewContext())
        }
        let web = try folder.createFile("bad.webloc", contents: "nope")
        await #expect(throws: PreviewError.self) {
            _ = try await InternetShortcutPreviewProvider().prepare(await PreviewItem.file(web), context: PreviewContext())
        }
    }

    @Test func resolverFollowsChains() throws {
        let folder = try TemporaryDirectory()
        let target = try folder.createFile("real.txt", contents: "x")
        _ = try folder.createSymlink("first", to: "real.txt")
        let second = try folder.createSymlink("second", to: "first")
        #expect(LinkResolver.resolveTarget(of: second, kind: .symlink)?.standardizedFileURL.resolvingSymlinksInPath() == target.standardizedFileURL.resolvingSymlinksInPath())
        let alias = try folder.createAlias("alias", to: target)
        #expect(LinkResolver.resolveTarget(of: alias, kind: .alias)?.lastPathComponent == "real.txt")
        try FileManager.default.removeItem(at: target)
        #expect(LinkResolver.resolveTarget(of: second, kind: .symlink) == nil)
    }
}

@Suite(.timeLimit(.minutes(3)))
@MainActor
struct LinkPreviewViewTests {
    @Test func showOriginalRevealsTheLink() async throws {
        let folder = try TemporaryDirectory()
        let png = try Fixtures.writeImage(to: folder.url("original.png"))
        let alias = try folder.createAlias("alias", to: png)
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, conditions: .testing())
        let delegate = RecordingPaneDelegate()
        pane.delegate = delegate
        _ = ViewTesting.window(for: pane)
        pane.show(.single(await PreviewItem.file(alias)))
        await pane.waitForRender()
        let controller = try #require(pane.contentController as? LinkedPreviewViewController)
        #expect(controller.innerController is ImagePreviewViewController)
        controller.showOriginalButton?.performClick(nil)
        #expect(delegate.revealed.map(\.lastPathComponent) == ["alias"])
    }

    @Test func linkCardOpensTheURL() async throws {
        let folder = try TemporaryDirectory()
        let plist = try PropertyListSerialization.data(fromPropertyList: ["URL": "https://example.com/"], format: .binary, options: 0)
        let url = try folder.createFile("Site.webloc", data: plist)
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, conditions: .testing())
        let delegate = RecordingPaneDelegate()
        pane.delegate = delegate
        _ = ViewTesting.window(for: pane)
        pane.show(.single(await PreviewItem.file(url)))
        await pane.waitForRender()
        let card = try #require(pane.contentController as? LinkCardViewController)
        card.actionButton?.performClick(nil)
        #expect(delegate.external == [URL(string: "https://example.com/")!])
    }
}
