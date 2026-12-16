import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerDesignTestSupport
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Renders whole windows (tab strip, navigation bar, command bar, navigation pane, details and
/// preview pane, status bar) into PNG files for visual review (plan §9 snapshots: the panes the
/// snapshot mode cannot show). Runs only when `MX_RENDER_DIR` is set
/// (`TEST_RUNNER_MX_RENDER_DIR=… xcodebuild test -only-testing:…`), never in normal runs; it
/// changes the process-wide appearance and language while it runs.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MX_RENDER_DIR"] != nil), .serialized, .timeLimit(.minutes(20)))
struct ReviewRendering {
    static var directory: URL { URL(filePath: ProcessInfo.processInfo.environment["MX_RENDER_DIR"] ?? NSTemporaryDirectory()) }
    static let appearances: [(name: String, appearance: NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]

    /// A stand-in for the browser view (BrowserUI is not a dependency of the chrome).
    final class ContentStandIn: NSViewController {
        override func loadView() {
            let view = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            let label = NSTextField(labelWithString: "Content")
            label.textColor = .tertiaryLabelColor
            label.frame = NSRect(x: 20, y: 360, width: 200, height: 20)
            label.autoresizingMask = [.minYMargin]
            view.addSubview(label)
            self.view = view
        }

        override func viewDidLayout() {
            super.viewDidLayout()
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                view.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            }
        }
    }

    /// Renders a window controller's window in both appearances.
    static func write(_ controller: ExplorerWindowController, fixture: ChromeFixture, name: String, language: String) async throws {
        guard let window = controller.window else { return }
        for (suffix, appearanceName) in appearances {
            let appearance = NSAppearance(named: appearanceName)
            NSApp.appearance = appearance
            window.appearance = appearance
            await fixture.settle()
            try? await Task.sleep(for: .milliseconds(200))
            controller.layoutChrome()
            window.contentView?.layoutSubtreeIfNeeded()
            if let content = window.contentView { markForDisplay(content) }
            window.displayIfNeeded()
            guard let data = ViewSnapshot.pngData(of: window) else { continue }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appending(component: "chrome-\(name)-\(suffix)-\(language).png"))
        }
        NSApp.appearance = nil
    }

    static func markForDisplay(_ view: NSView) {
        view.needsDisplay = true
        view.needsLayout = true
        for subview in view.subviews { markForDisplay(subview) }
    }

    /// Runs `body` with the process-wide language (views refresh on later main-queue turns).
    static func inLanguage(_ language: String, _ body: () async throws -> Void) async rethrows {
        let previous = LocalizationOverride.globalLanguage
        LocalizationOverride.globalLanguage = language
        defer { LocalizationOverride.globalLanguage = previous }
        try await LocalizationOverride.$language.withValue(language) { try await body() }
    }

    /// A window over Documents with a second tab, a few files and one selected.
    static func window(_ fixture: ChromeFixture, size: NSSize = NSSize(width: 1_180, height: 740), selecting: [String] = ["Meeting notes.md"])
        async throws -> (WindowModel, ExplorerWindowController) {
        fixture.installPaneHandlers()
        fixture.folders(["Documents/Archive", "Documents/Invoices", "Downloads"])
        let reference = Date(timeIntervalSinceReferenceDate: 812_000_000)
        for (name, size) in [("Budget 2026.csv", Int64(39_000)), ("Meeting notes.md", 5_400), ("Quarterly report.pdf", 4_800_000)] {
            let path = fixture.home + "/Documents/" + name
            try? FileManager.default.createDirectory(atPath: fixture.home + "/Documents", withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: path, contents: Data("# Meeting notes\n\n- Review the plan\n- Ship the release\n".utf8))
            fixture.fileSystem.addFile(path, size: size, modified: reference, typeDescription: name.hasSuffix(".md") ? "Markdown document" : nil,
                                       tags: name.hasSuffix(".md") ? [FinderTag(name: "Red", color: .red)] : [])
        }
        let (window, controller) = try await fixture.paneWindow(at: "Documents", tabs: ["Downloads"], size: size)
        controller.contentProvider = { _ in ContentStandIn() }
        try fixture.select(selecting, in: window.activeTab)
        await fixture.settle()
        return (window, controller)
    }

    @Test(arguments: ["en", "de"]) func windowWithPanes(language: String) async throws {
        try await Self.inLanguage(language) {
            let fixture = try await ChromeFixture.make()
            fixture.dependencies.previewPaneFactory = {
                PreviewPaneViewController(registry: PreviewProviderRegistry(providers: [MarkdownPreviewProvider(), TextPreviewProvider()]))
            }
            let (_, controller) = try await Self.window(fixture)
            try await Self.write(controller, fixture: fixture, name: "window", language: language)

            try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
            controller.panes.visibilityChanged()
            try await eventuallyOnMain("the details pane shows the selection") {
                controller.panes.rightPane.details?.model.content.mode == .single
            }
            try await Self.write(controller, fixture: fixture, name: "details-pane", language: language)

            try await fixture.set(AppSettings.RightPane.preview, for: AppSettings.Keys.uiRightPane)
            controller.panes.visibilityChanged()
            try? await Task.sleep(for: .milliseconds(500))
            try await Self.write(controller, fixture: fixture, name: "preview-pane", language: language)
        }
    }

    /// The details pane built in dark mode from the start. Its secondary texts and bordered
    /// buttons are vibrant (the inspector item hosts it on a material): they come out dark and
    /// light in any render, like every vibrant style (a capture limit, not the on-screen look).
    @Test(arguments: ["en", "de"]) func detailsPaneBuiltInDarkMode(language: String) async throws {
        try await Self.inLanguage(language) {
            NSApp.appearance = NSAppearance(named: .darkAqua)
            defer { NSApp.appearance = nil }
            let fixture = try await ChromeFixture.make()
            let (_, controller) = try await Self.window(fixture)
            controller.window?.appearance = NSAppearance(named: .darkAqua)
            try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
            controller.panes.visibilityChanged()
            try await eventuallyOnMain("the details pane shows the selection") {
                controller.panes.rightPane.details?.model.content.mode == .single
            }
            await fixture.settle()
            try? await Task.sleep(for: .milliseconds(400))
            guard let window = controller.window, let data = ViewSnapshot.pngData(of: window) else { return }
            try data.write(to: Self.directory.appending(component: "chrome-details-pane-darkfirst-\(language).png"))
        }
    }

    @Test(arguments: ["en", "de"]) func narrowAndHiddenTabBar(language: String) async throws {
        try await Self.inLanguage(language) {
            let fixture = try await ChromeFixture.make()
            let (window, controller) = try await Self.window(fixture, size: NSSize(width: 760, height: 520))
            try await Self.write(controller, fixture: fixture, name: "narrow", language: language)
            // The smallest window, with the details pane: the command bar collapses its labels.
            try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
            controller.panes.visibilityChanged()
            controller.window?.setContentSize(WindowPlacementController.minimumSize)
            try await Self.write(controller, fixture: fixture, name: "minimum-details", language: language)

            let single = try await ChromeFixture.make(settings: [AppSettings.Keys.generalTabsAlwaysShowTabBar.name: .bool(false)])
            let (_, alone) = try await Self.window(single, size: NSSize(width: 1_000, height: 520), selecting: [])
            if let second = alone.windowModel.tabs.last, alone.windowModel.tabs.count > 1 { alone.windowModel.closeTab(second) }
            await single.settle()
            try await Self.write(alone, fixture: single, name: "hidden-tab-bar", language: language)
            _ = window
        }
    }
}
