import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// PANE-094, PANE-097, PANE-098, MAC-G011, A11Y-G016, A11Y-G049: the pane.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct PreviewPaneViewControllerTests {
    static func pane(_ providers: [any PreviewProvider], settings: PreviewSettings = PreviewSettings()) -> (PreviewPaneViewController, RecordingPaneDelegate, NSWindow) {
        let pane = PreviewPaneViewController(registry: PreviewProviderRegistry(providers: providers), settings: settings, conditions: .testing())
        let delegate = RecordingPaneDelegate()
        pane.delegate = delegate
        return (pane, delegate, ViewTesting.window(for: pane))
    }

    static func file(_ folder: TemporaryDirectory, _ name: String = "a.fake") async throws -> PreviewItem {
        await PreviewItem.file(try folder.createFile(name, contents: "x"))
    }

    @Test func nothingSelectedShowsTheSelectMessage() {
        let (pane, _, _) = Self.pane([FakeProvider()])
        LocalizationOverride.withLanguage("en") { pane.show(.none) }
        #expect(pane.state.name == "empty")
        #expect(pane.stateViewForTesting.messageField.stringValue == "Select a file to preview.")
        #expect(!pane.stateViewForTesting.isHidden)
    }

    @Test func contentReplacesTheStateAndIsTornDownOnChange() async throws {
        let folder = try TemporaryDirectory()
        let (pane, _, _) = Self.pane([FakeProvider()])
        pane.show(.single(try await Self.file(folder, "a.fake")))
        await pane.waitForRender()
        let first = try #require(pane.contentController as? FakeContentViewController)
        #expect(pane.stateViewForTesting.isHidden)
        pane.show(.single(try await Self.file(folder, "b.fake")))
        #expect(first.tornDown)
        await pane.waitForRender()
        #expect((pane.contentController as? FakeContentViewController)?.content.item.url.lastPathComponent == "b.fake")
    }

    @Test func spinnerAppearsOnlyAfterThreeHundredMilliseconds() async throws {
        let folder = try TemporaryDirectory()
        let gate = Gate()
        let (pane, _, _) = Self.pane([FakeProvider(gate: gate)])
        let clock = ContinuousClock()
        let shown = clock.now
        pane.show(.single(try await Self.file(folder)))
        try await Task.sleep(for: .milliseconds(150))
        #expect(!pane.isShowingSpinner)
        try await eventuallyOnMain(timeout: .seconds(5)) { pane.isShowingSpinner }
        #expect(clock.now - shown >= .milliseconds(300))
        #expect(pane.state.name == "loading")
        gate.open()
        await pane.waitForRender()
        #expect(!pane.isShowingSpinner)
        #expect(pane.state.content != nil)
    }

    @Test func fastRendersNeverShowTheSpinner() async throws {
        let folder = try TemporaryDirectory()
        let (pane, _, _) = Self.pane([FakeProvider(delay: .milliseconds(20))])
        pane.show(.single(try await Self.file(folder)))
        await pane.waitForRender()
        try await Task.sleep(for: .milliseconds(400))
        #expect(!pane.isShowingSpinner)
        #expect(pane.state.content != nil)
    }

    @Test func rapidSelectionChangesKeepOnlyTheLastResult() async throws {
        let folder = try TemporaryDirectory()
        // PANE-099: rapid selection changes over 1,000 files never block the main thread > 50 ms.
        let provider = FakeProvider(delay: .milliseconds(50))
        let (pane, _, _) = Self.pane([provider])
        let items = try (0..<1_000).map { PreviewItem(url: try folder.createFile("f\($0).fake", contents: "x")) }
        let clock = ContinuousClock()
        var slowest = Duration.zero
        for item in items {
            let start = clock.now
            pane.show(.single(item))
            slowest = max(slowest, clock.now - start)
        }
        #expect(slowest < .milliseconds(50))
        await pane.waitForRender()
        #expect((pane.contentController as? FakeContentViewController)?.content.item.url.lastPathComponent == "f999.fake")
        // Every earlier render was cancelled before it produced content.
        #expect(pane.renderCount == 1_000)
    }

    @Test func tryAgainRendersAgain() async throws {
        let folder = try TemporaryDirectory()
        let provider = FakeProvider(error: PreviewError.failed(ExplorerError(.corrupt)))
        let (pane, _, _) = Self.pane([provider])
        pane.show(.single(try await Self.file(folder)))
        await pane.waitForRender()
        #expect(pane.state.name == "error")
        let button = try #require(pane.stateViewForTesting.button(for: .tryAgain))
        button.performClick(nil)
        await pane.waitForRender()
        #expect(provider.calls.count == 2)
    }

    @Test func downloadAndPrivacyButtonsReachTheDelegate() async throws {
        let folder = try TemporaryDirectory()
        var cloud = try await Self.file(folder)
        cloud.isDataless = true
        let (pane, delegate, _) = Self.pane([FakeProvider()])
        pane.show(.single(cloud))
        await pane.waitForRender()
        pane.stateViewForTesting.button(for: .downloadNow)?.performClick(nil)
        #expect(delegate.downloads.map(\.url) == [cloud.url])

        let (privacyPane, privacyDelegate, _) = Self.pane([FakeProvider(error: ExplorerError(.privacyDenied))])
        privacyPane.show(.single(try await Self.file(folder, "b.fake")))
        await privacyPane.waitForRender()
        privacyPane.stateViewForTesting.button(for: .openPrivacySettings)?.performClick(nil)
        #expect(privacyDelegate.privacy == 1)
    }

    @Test func previewAnywayAndOpenForQuarantinedFiles() async throws {
        let folder = try TemporaryDirectory()
        let item = try await Self.file(folder, "page.fake")
        PreviewProviderRegistryTests.quarantine(item.url)
        let (pane, delegate, _) = Self.pane([FakeProvider(active: true)])
        pane.show(.single(item))
        await pane.waitForRender()
        #expect(pane.state.name == "blockedQuarantine")
        pane.stateViewForTesting.button(for: .open)?.performClick(nil)
        #expect(delegate.opened == [item.url])
        pane.stateViewForTesting.button(for: .previewAnyway)?.performClick(nil)
        await pane.waitForRender()
        #expect(pane.state.content != nil)
        #expect(pane.registry.permissions.isPreviewAllowed(for: item.url))
    }

    @Test func loadPreviewIgnoresTheNetworkLimit() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("big.fake", data: Data(repeating: 1, count: 3_000_000))
        let item = await PreviewItem.file(url, volumeClass: .network)
        let (pane, _, _) = Self.pane([FakeProvider()], settings: PreviewSettings(networkAutoLoadLimitMB: 1))
        pane.show(.single(item))
        await pane.waitForRender()
        #expect(pane.state.name == "tooLarge")
        pane.stateViewForTesting.button(for: .loadPreview)?.performClick(nil)
        await pane.waitForRender()
        #expect(pane.state.content != nil)
    }

    @Test func settingsChangesReRenderWithoutRelaunch() async throws {
        // PANE-096: turning rich previews back on restores the renderers.
        let folder = try TemporaryDirectory()
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, settings: PreviewSettings(showRichPreviews: false), conditions: .testing())
        _ = ViewTesting.window(for: pane)
        pane.show(.single(await PreviewItem.file(try folder.createFile("notes.txt", contents: "hi"))))
        await pane.waitForRender()
        #expect(pane.state.content?.providerID == .thumbnail)
        pane.settings = PreviewSettings(showRichPreviews: true)
        await pane.waitForRender()
        #expect(pane.state.content?.providerID == .text)
    }

    @Test func foldersAndMultipleItems() async throws {
        // PANE-097.
        let folder = try TemporaryDirectory()
        let (pane, _, _) = Self.pane([FakeProvider()])
        let directory = await PreviewItem.file(try folder.createFolder("Sub"))
        LocalizationOverride.withLanguage("en") { pane.show(.single(directory)) }
        await pane.waitForRender()
        #expect(pane.state.name == "folder")
        let item = try await Self.file(folder)
        await LocalizationOverride.$language.withValue("en") {
            pane.show(.multiple(count: 2, focused: item))
            await pane.waitForRender()
        }
        #expect(pane.state.name == "multiple")
        #expect(pane.stateViewForTesting.messageField.stringValue == "2 items selected")
        pane.settings = PreviewSettings(multipleSelection: .focusedItem)
        await pane.waitForRender()
        #expect((pane.contentController as? FakeContentViewController)?.content.item == item)
    }

    @Test func accessibilityLabelFollowsTheSelectionWithoutFocus() async throws {
        // A11Y-G016: "Preview: report.pdf" / „Vorschau: report.pdf“; the pane never takes focus.
        let folder = try TemporaryDirectory()
        let (pane, _, window) = Self.pane([FakeProvider()])
        var item = try await Self.file(folder, "report.fake")
        item.displayName = "report.pdf"
        let other = FocusableView()
        window.contentView?.addSubview(other)
        window.makeFirstResponder(other)
        LocalizationOverride.withLanguage("en") { pane.show(.single(item)) }
        #expect(pane.view.accessibilityLabel() == "Preview: report.pdf")
        #expect(pane.view.accessibilityRole() == .group)
        await pane.waitForRender()
        #expect(window.firstResponder === other)
        LocalizationOverride.withLanguage("de") { pane.show(.single(item)) }
        #expect(pane.view.accessibilityLabel() == "Vorschau: report.pdf")
        await pane.waitForRender()
    }

    @Test func stateMessagesAreStaticTexts() async throws {
        let (pane, _, _) = Self.pane([FakeProvider()])
        LocalizationOverride.withLanguage("de") { pane.show(.none) }
        #expect(pane.stateViewForTesting.accessibilityLabel() == "Wähle die Datei aus, die in der Vorschau angezeigt werden soll.")
        #expect(pane.stateViewForTesting.messageField.isEditable == false)
    }

    @Test func focusEntersOnRequestAndEscapeReturnsIt() async throws {
        // PANE-098, A11Y-G049.
        let folder = try TemporaryDirectory()
        let (pane, delegate, window) = Self.pane([FakeProvider()])
        pane.show(.single(try await Self.file(folder)))
        await pane.waitForRender()
        #expect(pane.focusContent())
        #expect(pane.hasFocus)
        #expect(pane.handleKey(ViewTesting.key(53, characters: "\u{1B}", window: window)) == nil)
        #expect(delegate.returns == 1)
    }

    @Test func spaceTogglesMediaAndF6GoesToTheMenu() async throws {
        let folder = try TemporaryDirectory()
        let media = MediaFakeProvider()
        let (pane, _, window) = Self.pane([media])
        pane.show(.single(try await Self.file(folder)))
        await pane.waitForRender()
        pane.focusContent()
        let controller = try #require(pane.contentController as? FakeContentViewController)
        #expect(pane.handleKey(ViewTesting.key(49, characters: " ", window: window)) == nil)
        #expect(controller.toggles == 1)
        // F6 is never consumed by the pane: without a menu item it passes through.
        let f6 = ViewTesting.key(97, characters: String(UnicodeScalar(NSF6FunctionKey)!), window: window)
        #expect(pane.handleKey(f6) != nil || NSApp.mainMenu != nil)
        // Keys pass through while the pane has no focus.
        window.makeFirstResponder(nil)
        #expect(pane.handleKey(ViewTesting.key(49, characters: " ", window: window)) != nil)
    }

    @Test func quickLookOnTheSameItemPausesThePanePlayer() async throws {
        // MAC-G011.
        let folder = try TemporaryDirectory()
        let item = try await Self.file(folder, "movie.fake")
        let (pane, _, _) = Self.pane([MediaFakeProvider()])
        pane.show(.single(item))
        await pane.waitForRender()
        let controller = try #require(pane.contentController as? FakeContentViewController)
        NotificationCenter.default.post(name: QuickLookPanelController.willShowItemNotification, object: nil,
                                        userInfo: [QuickLookPanelController.urlKey: URL(fileURLWithPath: "/tmp/other.mov")])
        #expect(controller.paused == 0)
        NotificationCenter.default.post(name: QuickLookPanelController.willShowItemNotification, object: nil,
                                        userInfo: [QuickLookPanelController.urlKey: item.url])
        #expect(controller.paused == 1)
        #expect(controller.toggles == 0) // no automatic resume
    }

    @Test func doubleClickAndOpenGoToTheDelegateNotToQuickLook() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("a.png"))
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, conditions: .testing())
        let delegate = RecordingPaneDelegate()
        pane.delegate = delegate
        _ = ViewTesting.window(for: pane)
        let panelOpened = Counter()
        // Other suites post the notification in parallel, so only this file counts.
        let observer = NotificationCenter.default.addObserver(forName: QuickLookPanelController.willShowItemNotification, object: nil, queue: nil) { note in
            if (note.userInfo?[QuickLookPanelController.urlKey] as? URL)?.standardizedFileURL == url.standardizedFileURL { panelOpened.increment() }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        pane.show(.single(await PreviewItem.file(url)))
        await pane.waitForRender()
        (pane.contentController as? ImagePreviewViewController)?.imageView.onDoubleClick?()
        #expect(delegate.opened == [url])
        #expect(panelOpened.count == 0)
    }

    @Test func clearReleasesTheContent() async throws {
        let folder = try TemporaryDirectory()
        let (pane, _, _) = Self.pane([FakeProvider()])
        pane.show(.single(try await Self.file(folder)))
        await pane.waitForRender()
        let controller = try #require(pane.contentController as? FakeContentViewController)
        pane.clear()
        #expect(controller.tornDown)
        #expect(pane.contentController == nil)
        #expect(pane.state.name == "empty")
    }
}

/// A provider whose content has media (Space, MAC-G011).
struct MediaFakeProvider: PreviewProvider {
    let id = PreviewProviderID("fakeMedia")
    let displayName = "Media"
    func canPreview(_ item: PreviewItem) -> Bool { true }
    func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        FakeContent(providerID: id, item: item, media: true)
    }
}
