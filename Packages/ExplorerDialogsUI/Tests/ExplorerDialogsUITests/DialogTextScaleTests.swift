import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The app text size in the dialogs (A11Y-G081): Properties, File Operations, sheets and the
/// Settings preview follow `accessibility.textSize` live.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DialogTextScaleTests {
    @Test func fontsAndRowsScaleFromTheirDesignSizeAndSmallTextStaysReadable() {
        let label = NSTextField(labelWithString: "Name")
        label.font = .systemFont(ofSize: 13)
        let note = NSTextField(labelWithString: "Note")
        note.font = .systemFont(ofSize: 11)
        let button = NSButton(checkboxWithTitle: "Check", target: nil, action: nil)
        button.font = .systemFont(ofSize: 13)
        let table = NSTableView()
        table.rowHeight = 20
        let link = LinkLabel(text: "Copying 3 items", links: [], font: .systemFont(ofSize: 13), color: .labelColor, width: 300)
        let root = NSStackView(views: [label, note, button, table, link])
        DialogTextScaling.apply(1.5, to: root)
        #expect(label.font?.pointSize == 19.5)
        #expect(note.font?.pointSize == 16.5)
        #expect(button.font?.pointSize == 19.5)
        #expect(table.rowHeight == 30)
        #expect(link.textStorage?.attribute(.font, at: 0, effectiveRange: nil).map { ($0 as? NSFont)?.pointSize } == 19.5)
        DialogTextScaling.apply(2.0, to: root)
        #expect(label.font?.pointSize == 26, "the design size is kept, factors never compound")
        DialogTextScaling.apply(0.85, to: root)
        #expect(note.font?.pointSize == 10, "secondary text never goes below 10 pt")
        #expect(label.font?.pointSize == 13 * 0.85)
        DialogTextScaling.apply(1, to: root)
        #expect(label.font?.pointSize == 13)
        #expect(note.font?.pointSize == 11)
        #expect(table.rowHeight == 20)
    }

    /// A11Y-G081: push buttons, pop-ups, segmented controls and search fields keep a fixed
    /// height per control size, so a scaled title gets the smallest control size that holds one
    /// line of it (a push button taller than every size becomes a flexible push button); at
    /// 100 % every control is back at its design size and bezel.
    @Test func fixedHeightControlsGetAControlSizeThatHoldsTheirScaledTitle() {
        let push = NSButton(title: "Restore to Defaults", target: nil, action: nil)
        push.bezelStyle = .push
        let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
        popUp.addItem(withTitle: "Lesen & Schreiben")
        let segmented = NSSegmentedControl(labels: ["Before", "After"], trackingMode: .selectOne, target: nil, action: nil)
        let search = NSSearchField()
        search.placeholderString = "Search"
        let checkbox = NSButton(checkboxWithTitle: "Hidden", target: nil, action: nil)
        let controls: [NSControl] = [push, popUp, segmented, search]
        for control in controls + [checkbox] { control.font = .systemFont(ofSize: 13) }
        let root = NSStackView(views: controls + [checkbox])
        for factor in [1.25, 1.5, 1.75, 2.0, 2.25] {
            DialogTextScaling.apply(factor, to: root)
            for control in controls {
                let needed = DialogTextScaling.requiredHeight(for: control.font ?? .systemFont(ofSize: 13))
                #expect(control.intrinsicContentSize.height >= needed - 0.5,
                        "\(type(of: control)) at \(factor): \(control.intrinsicContentSize.height) pt for a \(needed)-pt line")
            }
        }
        #expect(push.controlSize != .regular || push.bezelStyle == .flexiblePush, "the push button grew at 225 %")
        #expect(checkbox.controlSize == .regular, "check boxes grow with their font by themselves")
        DialogTextScaling.apply(1, to: root)
        for control in controls {
            #expect(control.controlSize == .regular, "\(type(of: control)) is back at its design size")
            #expect(control.font?.pointSize == 13)
        }
        #expect(push.bezelStyle == .push, "the design bezel comes back")
    }

    /// A11Y-G081, A11Y-G083: a tab view's titles take the app text size, and the views of
    /// every tab are scaled, also of tabs not shown (they are outside the view tree until they
    /// are selected); views that lay themselves out by their fonts are told afterwards.
    @Test func aTabViewScalesItsTitlesAndTheViewsOfEveryTab() {
        let tabView = NSTabView(frame: NSRect(x: 0, y: 0, width: 400, height: 240))
        let label = NSTextField(labelWithString: "Allgemein")
        label.font = .systemFont(ofSize: 13)
        let table = NSTableView()
        table.rowHeight = 22
        var observed: [Double] = []
        let hidden = TextScaleObservingStackView(views: [table])
        hidden.onTextScaleChange = { observed.append($0) }
        for (title, view) in [("Allgemein", label as NSView), ("Sicherheit", hidden)] {
            let item = NSTabViewItem(identifier: title)
            item.label = title
            item.view = view
            tabView.addTabViewItem(item)
        }
        tabView.selectTabViewItem(at: 0)
        let design = tabView.font.pointSize
        #expect(!table.isDescendant(of: tabView), "the second tab is not in the view tree")
        DialogTextScaling.apply(2.25, to: tabView)
        #expect(tabView.font.pointSize == DialogTextScaling.scaledSize(design, factor: 2.25), "the tab titles")
        #expect(label.font?.pointSize == 13 * 2.25)
        #expect(table.rowHeight == (22 * 2.25).rounded(.up), "the hidden tab's rows")
        #expect(observed == [2.25], "the hidden tab's content was told after its fonts")
        #expect(tabView.controlSize != .mini && tabView.controlSize != .small)
        DialogTextScaling.apply(1, to: tabView)
        #expect(tabView.font.pointSize == design)
        #expect(tabView.controlSize == .regular, "the design size comes back")
        #expect(table.rowHeight == 22)
        #expect(observed == [2.25, 1])
    }

    @Test func theEnvironmentFollowsTheSettingAndTheAppsTextScale() async throws {
        let fixture = try await DialogFixture.make()
        let environment = DialogEnvironment(app: fixture.app, accessibility: fixture.accessibility,
                                            imageProvider: nil, systemActions: RecordingDialogSystemActions(), pasteboard: fixture.testPasteboard.pasteboard)
        #expect(environment.textScaling.factor == 1)
        try await fixture.set(1.5, for: AppSettings.Keys.accessibilityTextSize)
        try await eventuallyOnMain("accessibility.textSize reaches the dialogs") { environment.textScaling.factor == 1.5 }
        let scale = TextScale(customFactor: nil, systemFactor: 1.25)
        environment.textScale = scale
        try await eventuallyOnMain("the app's text scale wins") { environment.textScaling.factor == 1.25 }
        scale.customFactor = 2
        try await eventuallyOnMain("a live change follows") { environment.textScaling.factor == 2 }
    }

    @Test func sheetsAppearAtTheAppTextSize() async throws {
        let fixture = try await CoordinatorFixture.make()
        let reference = ManageCollectionSheet(model: ManageCollectionModel(folders: [fixture.base.url("Pictures")], homeDirectory: fixture.base.app.homeDirectory) {
            $0.lastPathComponent
        }, chooser: RecordingFolderChooser())
        let designSize = try #require(reference.addButton.font?.pointSize ?? reference.okButton.font?.pointSize)
        try await fixture.base.set(1.5, for: AppSettings.Keys.accessibilityTextSize)
        try await eventuallyOnMain { fixture.base.environment.textScaling.factor == 1.5 }
        try await eventuallyOnMain { !fixture.base.app.gallery.collection.isEmpty }
        let coordinator = fixture.coordinator
        let task = Task { await coordinator.gallery.manageCollection(placement: .applicationModal) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(coordinator.gallery.currentSheet)
        #expect(sheet.okButton.font?.pointSize == DialogTextScaling.scaledSize(designSize, factor: 1.5))
        sheet.cancelButton.performClick(nil)
        _ = await task.value
    }

    @Test func anOpenPropertiesWindowRelayoutsLive() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.base.url("Documents/report.txt")
        _ = fixture.base.fakes.fileSystem.addFile(url.path(percentEncoded: false), size: 2_048)
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        let design = try #require(tab.sizeValue.font?.pointSize)
        try await fixture.base.set(2.0, for: AppSettings.Keys.accessibilityTextSize)
        try await eventuallyOnMain("the open window follows") { tab.sizeValue.font?.pointSize == DialogTextScaling.scaledSize(design, factor: 2) }
        try await fixture.base.set(nil, for: AppSettings.Keys.accessibilityTextSize)
        try await eventuallyOnMain { tab.sizeValue.font?.pointSize == design }
    }

    /// A11Y-G083: at 225 % in German an open Properties window grows with its texts — every tab,
    /// also those not shown when the size changed (Security's rows), its tab bar and its
    /// buttons — and nothing is cut off or overlaps; at 100 % it is back at its design size.
    @Test func propertiesGrowsWithTheTextSizeOnEveryTabAndComesBack() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/Meeting notes.md", size: 54, typeDescription: "Markdown", tags: [FinderTag(name: "Red", color: .red)])
        try await inLanguage("de") {
            let controller = try await fixture.open([url])
            let window = try #require(controller.window)
            await fixture.base.settle()
            let design = window.frame.size
            let general = try #require(controller.tab(.general) as? GeneralTab)
            let security = try #require(controller.tab(.security) as? SecurityTab)
            let designRowHeight = security.principalTable.rowHeight
            let designValueWidth = general.typeValue.preferredMaxLayoutWidth
            try await fixture.base.set(2.25, for: AppSettings.Keys.accessibilityTextSize)
            try await eventuallyOnMain("the window grows") { window.frame.height > design.height * 1.3 && window.frame.width > design.width }
            for id in controller.tabIDs {
                _ = controller.select(id)
                await fixture.base.settle()
                DialogAccessibilityAudit.prepare(window)
                let clipped = DialogAccessibilityAudit.clippedTexts(in: window)
                let overlaps = DialogAccessibilityAudit.overlaps(in: window)
                #expect(clipped.isEmpty && overlaps.isEmpty, "\(id.rawValue): \(clipped + overlaps)")
            }
            #expect(security.principalTable.rowHeight >= (designRowHeight * 2.25).rounded(.down), "Security's rows grew while the tab was hidden")
            #expect((security.principalTable.tableColumns.first?.width ?? 0) >= SecurityTab.minimumNameWidth * 2.25, "the names keep room")
            #expect(general.typeValue.preferredMaxLayoutWidth == designValueWidth * 2.25, "values wrap at a wider width")
            let field = general.tagEditor.inputField
            #expect(field.frame.height >= DialogAccessibilityAudit.lineHeight(of: field.font), "the tag field holds its line")
            // More Info adds rows: the window takes them at once.
            _ = controller.select(PropertiesTabID.general)
            let collapsed = window.frame.height
            general.moreInfo.isExpanded = true
            #expect(window.frame.height > collapsed, "More Info grows the window")
            general.moreInfo.isExpanded = false
            #expect(abs(window.frame.height - collapsed) < 1)
            try await fixture.base.set(nil, for: AppSettings.Keys.accessibilityTextSize)
            try await eventuallyOnMain("the window is back at its design size") {
                abs(window.frame.width - design.width) < 1 && abs(window.frame.height - design.height) < 1
            }
            #expect(security.principalTable.rowHeight == designRowHeight)
            #expect(general.typeValue.preferredMaxLayoutWidth == designValueWidth)
            controller.cancel()
        }
    }

    /// A11Y-G083: Security's names keep their scaled minimum beside a legacy scroller ("Show
    /// scroll bars: Always", which takes its width from the rows) as well as beside an overlay
    /// scroller, also after a live switch. The style is set on the scroll view, so the test does
    /// not depend on the Mac's setting or on an attached mouse.
    @Test func securityNamesKeepTheirMinimumBesideEitherScrollerStyle() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/Meeting notes.md", size: 54, typeDescription: "Markdown", tags: [])
        try await inLanguage("de") {
            let controller = try await fixture.open([url])
            let window = try #require(controller.window)
            let security = try #require(controller.tab(.security) as? SecurityTab)
            _ = controller.select(PropertiesTabID.security)
            try await fixture.base.set(2.25, for: AppSettings.Keys.accessibilityTextSize)
            try await eventuallyOnMain { fixture.base.environment.textScaling.factor == 2.25 }
            var listWidths: [NSScroller.Style: CGFloat] = [:]
            for style in [NSScroller.Style.legacy, .overlay, .legacy] {
                security.principalScroll.scrollerStyle = style
                await fixture.base.settle()
                window.contentView?.layoutSubtreeIfNeeded()
                let name = security.principalTable.tableColumns.first?.width ?? 0
                #expect(name >= SecurityTab.minimumNameWidth * 2.25,
                        "style \(style.rawValue): name \(name), rows \(security.principalScroll.contentView.frame.width)")
                listWidths[style] = security.principalScroll.frame.width
            }
            #expect((listWidths[.legacy] ?? 0) > (listWidths[.overlay] ?? 0), "the list widens for the legacy scroller")
            controller.cancel()
        }
    }

    @Test func fileOperationRowsTakeTheAppTextSize() async throws {
        let fixture = try await DialogFixture.make()
        let controller = FileOperationsWindowController(center: fixture.center, environment: fixture.environment, host: fixture.host,
                                                        windowPresenter: RecordingWindowPresenter())
        let id = try await fixture.submit(progress(items: 3))
        controller.update()
        try await eventuallyOnMain { controller.rowViews[id] != nil }
        let row = try #require(controller.rowViews[id])
        let design = try #require(row.statusLabel.font?.pointSize)
        try await fixture.set(1.25, for: AppSettings.Keys.accessibilityTextSize)
        try await eventuallyOnMain { fixture.environment.textScaling.factor == 1.25 }
        #expect(row.statusLabel.font?.pointSize == DialogTextScaling.scaledSize(design, factor: 1.25))
        let second = try await fixture.submit(progress(items: 2))
        controller.update()
        try await eventuallyOnMain { controller.rowViews[second] != nil }
        #expect(controller.rowViews[second]?.statusLabel.font?.pointSize == DialogTextScaling.scaledSize(design, factor: 1.25), "new rows too")
        try await fixture.set(nil, for: AppSettings.Keys.accessibilityTextSize)
        try await eventuallyOnMain { fixture.environment.textScaling.factor == 1 }
        #expect(row.statusLabel.font?.pointSize == design)
    }

    @Test func theSettingsPreviewShowsTheChosenSize() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        model.setCustomTextSize(1.75)
        try await eventuallyOnMain { model.customTextSize == 1.75 }
        #expect(model.previewTextScale == 1.75)
        // The value beside the slider and its spoken value name the size, also above 100 %
        // (A11Y-G081: it read "100 %" at 225 %).
        model.setCustomTextSize(2.25)
        try await eventuallyOnMain { model.customTextSize == 2.25 }
        #expect(withLanguage("de") { model.customTextSizeText } == "225\u{00A0}%")
        #expect(withLanguage("de") { loc("settings.textSize.value \(model.customTextSizeText ?? "")") }.contains("225"))
        #expect(withLanguage("en") { model.customTextSizeText } == "225%")
        model.setCustomTextSize(nil)
        try await eventuallyOnMain { model.customTextSize == nil }
        #expect(model.previewTextScale == (model.textScaling?.factor ?? 1), "Follow system shows the app's effective size")
        #expect(model.customTextSizeText == nil)
        let english = withLanguage("en") { model.textSizePreviewParts }
        #expect(english.name == "Quarterly Report.pdf")
        #expect(english.kind == "PDF document")
        #expect(!english.size.isEmpty)
        #expect(withLanguage("de") { model.textSizePreviewParts.kind } == "PDF-Dokument")
        #expect(withLanguage("en") { model.textSizePreviewLabel }.hasPrefix("Preview: Quarterly Report.pdf, PDF document, "))
    }
}
