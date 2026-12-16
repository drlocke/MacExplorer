import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Status bar, details pane, preview pane and command bar criteria of the second acceptance
/// round: "Limited access" (NAV-G026), sync issues (DEV-068), the search backends and what a
/// result matched (SRCH-099, SRCH-108), Git following its repository (DEV-127), ⇥ leaving the
/// status bar (A11Y-G133), paused folder sizes (TABS-G12), the tag tokens (A11Y-G016), the header
/// thumbnail (layout), Share on a folder (CMD-019) and the merged New ▾ menu (OPS-096).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct PanesRoundTwoTests {
    private func statusBar(_ fixture: ChromeFixture, window: WindowModel) -> StatusBarView {
        let status = StatusBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(status, size: NSSize(width: 1_000, height: StatusBarView.height))
        status.update()
        return status
    }

    // MARK: NAV-G026 · List-only folders

    @Test func aListOnlyFolderSaysLimitedAccessInTheStatusBar() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Restricted/names.txt")
        fixture.fileSystem.setAccessClass(.listOnly, for: fixture.home + "/Restricted")
        let window = try await fixture.openWindow(at: "Restricted")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the folder is known to be list-only") {
            tab.directory?.isLimitedAccess == true || tab.directory?.accessClass == .listOnly
        }
        let status = statusBar(fixture, window: window)
        LocalizationOverride.withLanguage("en") { status.update() }
        #expect(status.noteLabel.stringValue.contains("Limited access"))
        #expect(!status.noteLabel.isHidden)
        #expect(status.itemCountLabel.stringValue == LocalizationOverride.withLanguage("en") { tab.contents.counts.itemsText }, "the names are counted")
        LocalizationOverride.withLanguage("de") { status.update() }
        #expect(status.noteLabel.stringValue.contains("Eingeschränkter Zugriff"))
        // An ordinary folder has no such note.
        let plain = try await fixture.openWindow(at: "Documents")
        let plainStatus = statusBar(fixture, window: plain)
        LocalizationOverride.withLanguage("en") { plainStatus.update() }
        #expect(!plainStatus.noteLabel.stringValue.contains("Limited access"))
    }

    @Test func itemsOfAListOnlyFolderShowNoPreviewContent() async throws {
        let fixture = try await ChromeFixture.make()
        // A real folder with r but without x: its file cannot be opened.
        let folder = try fixture.temp.createFolder("ListOnly")
        let file = folder.appending(component: "secret.txt")
        try Data("secret".utf8).write(to: file)
        #expect(chmod(folder.path, 0o400) == 0)
        defer { _ = chmod(folder.path, 0o700) }
        fixture.fileSystem.addFile(file.chromePath)
        fixture.fileSystem.setAccessClass(.listOnly, for: folder.chromePath)
        let provider = RecordingPreviewProvider()
        fixture.dependencies.previewPaneFactory = { PreviewPaneViewController(registry: PreviewProviderRegistry(providers: [provider])) }
        let window = try await fixture.openWindow(at: .folder(URL(filePath: folder.chromePath, directoryHint: .isDirectory)))
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the name is listed") { tab.contents.snapshot.items.contains { $0.name == "secret.txt" } }
        let host = RightPaneViewController(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(host.view, size: NSSize(width: 320, height: 500))
        host.setMode(.preview)
        try fixture.select(["secret.txt"], in: tab)
        host.showSelectionNow()
        let preview = try #require(host.preview)
        await preview.waitForRender()
        // NAV-G026: the pane knows the item is listed in a list-only folder, says why there is
        // no preview and reads nothing.
        #expect(preview.state.name == "limitedAccess", "the item cannot be previewed: \(preview.state.name)")
        let selected = try #require(tab.selection.selectedItems.first)
        #expect(host.previewItem(for: selected).isLimitedAccess)
        #expect(provider.rendered.isEmpty, "no renderer reads the file")
    }

    // MARK: DEV-068 · Sync issues

    @Test func theStatusBarCountsSyncIssuesOfTheShownCloudFolder() async throws {
        let fixture = try await ChromeFixture.make()
        let location = fixture.location("Cloud")
        fixture.folders(["Cloud"])
        var failed = FileItem(url: fixture.url("Cloud/upload.txt"), kind: .file)
        failed.cloudStatus = .error(message: "Upload failed")
        var fine = FileItem(url: fixture.url("Cloud/fine.txt"), kind: .file)
        fine.cloudStatus = .downloaded
        fixture.serve(location, items: [failed, fine])
        let window = try await fixture.openWindow(at: location)
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the items are shown") { tab.contents.snapshot.items.count == 2 }
        let status = statusBar(fixture, window: window)
        LocalizationOverride.withLanguage("en") { status.update() }
        #expect(!status.syncIssuesButton.isHidden)
        #expect(status.syncIssuesButton.title == "1 sync issue")
        #expect(status.syncIssuesButton.accessibilityLabel() == "1 sync issue")
        #expect(status.syncIssuesButton.accessibilityHelp() == "Selects the items with sync issues")
        #expect(!status.noteLabel.stringValue.contains("sync issue"), "the count is the button, not a second note")
        #expect(status.keyViews.contains { $0 === status.syncIssuesButton }, "the button is reachable from the keyboard")
        LocalizationOverride.withLanguage("de") { status.update() }
        #expect(status.syncIssuesButton.title == "1 Synchronisierungsproblem")
        #expect(status.syncIssuesButton.accessibilityHelp() == "Wählt die Objekte mit Synchronisierungsproblemen aus")
        #expect(LocalizationOverride.withLanguage("en") { loc("statusBar.cloud.syncIssues \(3)") } == "3 sync issues")
        #expect(LocalizationOverride.withLanguage("de") { loc("statusBar.cloud.syncIssues \(3)") } == "3 Synchronisierungsprobleme")

        // A click selects the affected items (and only them).
        try fixture.select(["fine.txt"], in: tab)
        status.syncIssuesButton.performClick(nil)
        #expect(tab.selection.selectedItems.map(\.name) == ["upload.txt"])
        #expect(tab.selection.focusedID == failed.id)
        // Space on the focused button does the same.
        try fixture.select(["fine.txt"], in: tab)
        status.syncIssuesButton.keyDown(with: Events.key(ChromeKeyCode.space, characters: " ", window: status.window))
        #expect(tab.selection.selectedItems.map(\.name) == ["upload.txt"])
    }

    @Test func theSyncIssueButtonGoesAwayWhenNoItemReportsAnIssue() async throws {
        let fixture = try await ChromeFixture.make()
        let location = fixture.location("Synced")
        fixture.folders(["Synced"])
        var fine = FileItem(url: fixture.url("Synced/fine.txt"), kind: .file)
        fine.cloudStatus = .downloaded
        fixture.serve(location, items: [fine])
        let window = try await fixture.openWindow(at: location)
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the item is shown") { tab.contents.snapshot.items.count == 1 }
        let status = statusBar(fixture, window: window)
        #expect(status.syncIssuesButton.isHidden)
        #expect(!status.keyViews.contains { $0 === status.syncIssuesButton })
        // Clicking nothing selects nothing.
        status.selectSyncIssueItems()
        #expect(tab.selection.isEmpty)
    }

    // MARK: SRCH-099, SRCH-108 · Search results in the panes

    /// A search with two results: one matched by its contents in Spotlight, one by name.
    private func searchResults(_ fixture: ChromeFixture) async throws -> (WindowModel, TabModel, FileItem) {
        fixture.installPaneHandlers()
        fixture.files(["report.pdf", "budget.xlsx"])
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        await tab.search.search("budget", commit: true)
        try await eventuallyOnMain("the search is shown") { tab.search.isActive }
        let byContents = FileItem(url: fixture.url("Documents/report.pdf"), kind: .file)
        let byName = FileItem(url: fixture.url("Documents/budget.xlsx"), kind: .file)
        try await eventuallyOnMain("the search runs") { tab.search.isRunning }
        fixture.fakes.search.send(.added([.init(item: byContents, sources: [.spotlight], matchedIn: [.contents]),
                                          .init(item: byName, sources: [.spotlight], matchedIn: [.name])]), query: "budget")
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.spotlight], hitCount: 2)), query: "budget")
        try await eventuallyOnMain("the results settle") { tab.search.run?.isSettled == true && tab.contents.snapshot.count == 2 }
        return (window, tab, byContents)
    }

    @Test func theStatusBarNamesTheSearchBackends() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, tab, _) = try await searchResults(fixture)
        let status = statusBar(fixture, window: window)
        let expected = LocalizationOverride.withLanguage("en") { tab.search.sourceStatusText }
        let text = try #require(expected)
        LocalizationOverride.withLanguage("en") { status.update() }
        #expect(status.noteLabel.stringValue.contains(text))
        #expect(!status.noteLabel.isHidden)
        // Back to the folder: no backend line.
        _ = await tab.goBack()
        try await eventuallyOnMain { !tab.search.isActive }
        status.update()
        #expect(status.noteLabel.stringValue.isEmpty || !status.noteLabel.stringValue.contains(text))
    }

    @Test func theDetailsAndPreviewPanesShowTheSelectedResultAndWhatItMatched() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, tab, result) = try await searchResults(fixture)
        try fixture.select(["report.pdf"], in: tab)
        let details = DetailsPaneModel(windowModel: window, dependencies: fixture.dependencies)
        details.setActive(true)
        LocalizationOverride.withLanguage("en") { details.refreshNow() }
        #expect(details.content.mode == .single)
        #expect(details.content.header.items.first?.url.chromePath == result.url.chromePath)
        #expect(details.content.header.title.hasPrefix("report"))
        #expect(details.content.matchedIn == "Matched in: Contents")
        LocalizationOverride.withLanguage("de") { details.rebuild() }
        #expect(details.content.matchedIn == "Übereinstimmung in: Inhalt")
        // The preview pane renders the same result.
        let provider = RecordingPreviewProvider()
        fixture.dependencies.previewPaneFactory = { PreviewPaneViewController(registry: PreviewProviderRegistry(providers: [provider])) }
        let host = RightPaneViewController(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(host.view, size: NSSize(width: 320, height: 500))
        host.setMode(.preview)
        host.showSelectionNow()
        guard case .single(let previewed) = host.previewSelection else {
            Issue.record("expected the result in the preview pane, got \(host.previewSelection)")
            return
        }
        #expect(previewed.url.chromePath == result.url.chromePath)
        // A folder item outside search results has no "Matched in" line.
        _ = await tab.goBack()
        try await eventuallyOnMain { !tab.search.isActive }
        try await eventuallyOnMain("the folder lists its items") { tab.contents.snapshot.items.contains { $0.name == "report.pdf" } }
        try fixture.select(["report.pdf"], in: tab)
        details.refreshNow()
        #expect(details.content.matchedIn == nil)
    }

    // MARK: DEV-127 · Git follows its repository

    @Test func gitLinesFollowChangesOfTheRepository() async throws {
        let fixture = try await ChromeFixture.make()
        let git = ChangingGitSummaries()
        git.summary = GitSummary(branch: "main")
        fixture.dependencies.gitSummaries = git
        fixture.folders(["Repo"])
        let window = try await fixture.openWindow(at: "Repo")
        let status = statusBar(fixture, window: window)
        try await eventuallyOnMain("the summary shows") { status.gitSummary?.branch == "main" }
        let details = DetailsPaneModel(windowModel: window, dependencies: fixture.dependencies)
        details.setActive(true)
        details.refreshNow()
        await details.waitForLoads()
        try await eventuallyOnMain("both panes subscribe to the repository") { git.subscriberCount >= 2 }
        let requests = git.requests.count
        // A commit on disk: the repository's FSEvents report a change.
        git.summary = GitSummary(branch: "feature", ahead: 1)
        git.sendChange()
        try await fixture.advance(until: "the status bar re-queries") { status.gitSummary?.branch == "feature" }
        #expect(StatusBarView.gitText(try #require(status.gitSummary)).hasPrefix("feature ↑1"))
        try await fixture.advance(until: "the details pane re-queries") {
            details.content.rows.contains { $0.id == "git.branch" && $0.valueText == "feature" }
        }
        #expect(git.requests.count >= requests + 2)
    }

    // MARK: A11Y-G133 · ⇥ leaves the status bar

    @Test func tabFromTheStatusBarMovesOnInsteadOfStaying() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let (_, controller) = try await fixture.paneWindow(at: "Documents")
        let status = controller.panes.statusBar
        try #require(controller.statusBarView === status)
        controller.focus(.statusBar)
        #expect(controller.currentFocusStop == .statusBar)
        // Keyboard navigation off (the default here): the bar's controls are F6 stops only.
        status.keyDown(with: Events.key(ChromeKeyCode.tab, characters: "\t", window: controller.window))
        #expect(controller.currentFocusStop != .statusBar, "⇥ left the status bar")
        // ⇧⇥ from the bar goes back to the area before it.
        controller.focus(.statusBar)
        status.keyDown(with: Events.key(ChromeKeyCode.tab, characters: "\u{19}", modifiers: .shift, window: controller.window))
        #expect(controller.currentFocusStop != .statusBar)
    }

    // MARK: TABS-G12 · Folder sizes pause

    @Test func detailsPaneFolderSizesPauseUnderMemoryPressureAndResume() async throws {
        let fixture = try await ChromeFixture.make()
        let sizes = FakeFolderSizes()
        sizes.holds = true
        fixture.dependencies.folderSizes = sizes
        fixture.folders(["Documents/Big"])
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain { tab.contents.snapshot.items.contains { $0.name == "Big" } }
        try fixture.select(["Big"], in: tab)
        let details = DetailsPaneModel(windowModel: window, dependencies: fixture.dependencies)
        details.setActive(true)
        details.refreshNow()
        try await eventuallyOnMain("the walk starts") { sizes.requests.count == 1 }
        let folder = try #require(tab.selection.selectedItems.first?.url)
        #expect(!details.isSizePaused(folder))
        fixture.app.resources.handle(memoryLevel: .warning)
        try await eventuallyOnMain("the walk pauses") { details.isSizePaused(folder) }
        #expect(details.content.row(for: .size)?.value == .calculating, "the size still reads Calculating…")
        fixture.app.resources.handle(memoryLevel: .normal)
        try await eventuallyOnMain("the walk resumes") { sizes.requests.count == 2 && !details.isSizePaused(folder) }
        sizes.release()
        await details.waitForLoads()
    }

    @Test func statusBarPackageSizesPauseUnderMemoryPressureAndResume() async throws {
        let fixture = try await ChromeFixture.make()
        let sizes = FakeFolderSizes()
        sizes.holds = true
        fixture.dependencies.folderSizes = sizes
        let package = fixture.fileSystem.addFile(fixture.home + "/Documents/Tool.app", size: 0, kind: .package)
        sizes.setResult(FolderSizeProgress(logicalSize: 5 * 1_048_576, fileCount: 10, folderCount: 2, isComplete: true), for: package.url)
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain { tab.contents.snapshot.items.contains { $0.name == "Tool.app" } }
        let status = statusBar(fixture, window: window)
        try fixture.select(["Tool.app"], in: tab)
        LocalizationOverride.withLanguage("en") { status.update() }
        #expect(status.runningPackageWalks == 1)
        try await eventuallyOnMain("the walk starts") { sizes.requests.count == 1 }
        // Memory pressure (or a tab that is no longer foreground) stops the walk; the selection
        // keeps reading "Calculating…".
        fixture.app.resources.handle(memoryLevel: .warning)
        #expect(status.sizesArePaused)
        LocalizationOverride.withLanguage("en") { status.update() }
        #expect(status.runningPackageWalks == 0, "the walk stops")
        #expect(status.selectionLabel.stringValue == "1 item selected  Calculating…")
        #expect(!status.activities.isRunning(.folderSize))
        // Back to normal: the walk starts again and finishes.
        fixture.app.resources.handle(memoryLevel: .normal)
        try await eventuallyOnMain("the walk resumes") {
            LocalizationOverride.withLanguage("en") { status.update() }
            return sizes.requests.count == 2 && status.runningPackageWalks == 1
        }
        sizes.release()
        try await eventuallyOnMain("the size arrives") {
            LocalizationOverride.withLanguage("en") { status.update(); return status.selectionLabel.stringValue } == "1 item selected  5.00 MB"
        }
    }

    // MARK: A11Y-G016 · Tag tokens

    @Test func editableTagsAreOneTokenPerTag() async throws {
        let field = DetailsTagTokenField()
        field.setTags([FinderTag(name: "Work", color: .red), FinderTag(name: "Home", color: .none)])
        #expect((field.objectValue as? [String]) == ["Work", "Home"], "one token per tag")
        #expect(field.currentNames == ["Work", "Home"])
        let labels = LocalizationOverride.withLanguage("en") { field.tokenAccessibilityLabels }
        #expect(labels.count == 2)
        #expect(labels.first?.contains("Work") == true)
        var changes: [[String]] = []
        field.onChange = { changes.append($0) }
        field.objectValue = ["Work", "Home", "Travel"]
        field.publish()
        #expect(changes.last == ["Work", "Home", "Travel"])
        var submitted = false
        var cancelled = false
        field.onSubmit = { submitted = true }
        field.onCancel = { cancelled = true }
        _ = field.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        #expect(submitted)
        #expect(field.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        #expect(cancelled)
    }

    // MARK: Details pane header layout

    @Test func theHeaderThumbnailNeverReachesTheNameAndTypeLines() {
        for width in stride(from: CGFloat(120), through: 900, by: 40) {
            let edge = DetailsPaneView.thumbnailEdge(for: CGSize(width: width, height: DetailsPaneView.thumbnailAreaHeight))
            #expect(edge <= DetailsPaneView.thumbnailAreaHeight, "width \(width)")
            #expect(edge <= width)
            #expect(edge == min(width, DetailsPaneView.thumbnailAreaHeight, 220))
        }
        #expect(DetailsPaneView.thumbnailEdge(for: .zero) == 0)
    }

    // MARK: CMD-019 · Share on a folder

    @Test func shareIsEnabledWithAFolderSelected() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        fixture.folders(["Documents/Projects"])
        let window = try await fixture.openWindow(at: "Documents")
        let bar = CommandBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 1_400, height: CommandBarView.height))
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain { tab.contents.snapshot.items.contains { $0.name == "Projects" } }
        bar.update()
        #expect(bar.buttons[.shareShare]?.isEnabled == false)
        try fixture.select(["Projects"], in: tab)
        #expect(tab.selection.selectedItems.first?.kind == .folder)
        bar.update()
        #expect(bar.buttons[.shareShare]?.isEnabled == true)
        #expect(bar.states[.shareShare] == fixture.app.dispatcher.state(of: .shareShare, in: bar.context()))
    }

    // MARK: OPS-096 · New ▾ sorts templates with the fixed items

    @Test func theNewMenuMergesTemplatesWithTheFixedItemsInOneOrder() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        fixture.dependencies.commandMenuEntries = { source, _, _ in
            guard source == .templates else { return [] }
            let german = LocalizationOverride.effectiveLanguage == "de"
            return [
                ChromeMenuEntry(command: .fileNewFromTemplate, title: german ? "Pages-Dokument" : "Pages Document", payload: .string("pages")),
                ChromeMenuEntry(command: .fileNewFromTemplate, title: german ? "Microsoft Word-Dokument" : "Microsoft Word Document", payload: .string("docx")),
            ]
        }
        fixture.folders(["NewMenu"])
        let window = try await fixture.openWindow(at: "NewMenu")
        let bar = CommandBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 1_400, height: CommandBarView.height))
        bar.update()
        let newButton = try #require(bar.buttons[.fileNewMenu])
        func group(_ menu: NSMenu) -> [String] {
            let titles = menu.itemTitles
            guard let first = titles.firstIndex(of: "—") else { return [] }
            let rest = titles[(first + 1)...]
            return Array(rest.prefix { $0 != "—" })
        }
        await withLanguage("en") {
            bar.openMenu(of: newButton)
            await bar.waitForMenu()
        }
        let english = try #require(bar.lastMenu)
        #expect(Array(english.itemTitles.prefix(3)) == ["New Folder", "Alias…", "Symbolic Link…"])
        #expect(group(english) == ["Bitmap Image", "Compressed (zipped) Folder", "Microsoft Word Document", "Pages Document", "Rich Text Document",
                                   "Text Document"])
        await withLanguage("de") {
            bar.openMenu(of: newButton)
            await bar.waitForMenu()
        }
        let german = try #require(bar.lastMenu)
        #expect(german.itemTitles.first == "Neuer Ordner")
        #expect(group(german) == ["Bitmapbild", "Microsoft Word-Dokument", "Pages-Dokument", "RTF-Dokument", "Textdokument", "ZIP-komprimierter Ordner"])
    }
}
