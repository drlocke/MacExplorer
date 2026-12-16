import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Accessibility semantics of the command bar, the status bar and the panes (A11Y-G011,
/// PANE-167) and their keyboard participation (A11Y-G047, MENUS-G20).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct ChromeAccessibilityTests {
    private func window(_ fixture: ChromeFixture) async throws -> (WindowModel, ExplorerWindowController) {
        fixture.installPaneHandlers()
        return try await fixture.paneWindow()
    }

    @Test func commandBarButtonsAreLabelledWithTheirTitleAndShortcut() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt"])
        let (window, controller) = try await window(fixture)
        try fixture.select(["a.txt"], in: window.activeTab)
        let bar = controller.panes.commandBar
        LocalizationOverride.withLanguage("en") { bar.update() }
        bar.layoutSubtreeIfNeeded()
        #expect(bar.accessibilityRole() == .toolbar)
        #expect(bar.accessibilityLabel() != nil)
        let cut = try #require(bar.buttons[.editCut])
        #expect(cut.accessibilityLabel() == "Cut")
        #expect(cut.accessibilityHelp() == "⌘X")
        #expect(cut.toolTip == "Cut (⌘X)")
        // Buttons with a visible label are labelled with it (label in name, A11Y-G060).
        for button in bar.visibleButtons where button.presentation == .iconAndLabel {
            #expect(button.accessibilityLabel() == AccessibleControlLabel.removingEllipsis(button.labelText), "\(button.command.rawValue)")
        }
        #expect(bar.buttons[.viewLayoutMenu]?.accessibilityRole() == .menuButton)
        #expect(bar.buttons[.viewDetailsPane]?.accessibilityRole() == .checkBox)
        // The bar's children are in bar order.
        let order = (bar.accessibilityChildren() ?? []).compactMap { ($0 as? CommandBarButton)?.command }
        #expect(order.filter { bar.visibleButtons.map(\.command).contains($0) } == bar.visibleButtons.map(\.command))
    }

    /// The visible controls of a view tree (a hidden ancestor hides its subtree).
    private static func controls(in view: NSView) -> [NSView] {
        guard !view.isHidden, view.alphaValue > 0.01 else { return [] }
        if view is NSControl { return [view] }
        return view.subviews.flatMap { controls(in: $0) }
    }

    @Test(arguments: ["en", "de"]) func everyVisibleChromeControlHasAVoiceOverLabel(language: String) async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt", "b.txt"])
        let (window, controller) = try await window(fixture)
        try fixture.select(["a.txt"], in: window.activeTab)
        let content = try #require(controller.window?.contentView)
        LocalizationOverride.$language.withValue(language) {
            controller.panes.commandBar.update()
            controller.layoutChrome()
        }
        content.layoutSubtreeIfNeeded()
        let controls = Self.controls(in: content)
        #expect(controls.count > 15)
        for control in controls {
            // Static labels are text VoiceOver reads as such.
            if let field = control as? NSTextField, !field.isEditable, !(field is NSSearchField) { continue }
            // Decorative images inside labelled elements (the tab icon) are not elements.
            if !control.isAccessibilityElement() { continue }
            let label = control.accessibilityLabel() ?? ""
            let title = (control as? NSButton)?.title ?? ""
            let placeholder = (control as? NSTextField)?.placeholderString ?? ""
            let titled = control.accessibilityTitleUIElement() != nil
            #expect(!label.isEmpty || !title.isEmpty || !placeholder.isEmpty || titled,
                    "\(type(of: control)) \(control.accessibilityIdentifier()) has no VoiceOver label")
            #expect(control.accessibilityRole() != nil && control.accessibilityRole() != .unknown,
                    "\(type(of: control)) \(control.accessibilityIdentifier()) has no role")
        }
    }

    @Test func statusBarIsAGroupWithALayoutRadioGroup() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await window(fixture)
        let bar = controller.panes.statusBar
        bar.update()
        #expect(bar.accessibilityRole() == .group)
        #expect(LocalizationOverride.withLanguage("de") { loc("statusBar.accessibility.label") } == "Statusleiste")
        let layout = bar.viewButtons
        #expect(layout.accessibilityLabel() != nil)
        #expect(layout.accessibilityRole() == .radioGroup)
        window.activeTab?.updateView { $0.setLayout(.details) }
        bar.update()
        #expect(layout.isSelected(forSegment: StatusBarView.detailsSegment))
        #expect(!layout.isSelected(forSegment: StatusBarView.largeIconsSegment))
    }

    @Test func panesAreLabelledGroupsInBothLanguages() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await window(fixture)
        try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
        controller.panes.visibilityChanged()
        // The labels are resolved when the views are built, in the UI language.
        #expect(controller.panes.navigationPane.view.accessibilityLabel() == loc("navigationPane.accessibility.label"))
        #expect(controller.panes.rightPane.view.accessibilityLabel() == AccessibleControlLabel.detailsPane.label)
        #expect(LocalizationOverride.withLanguage("en") { loc("navigationPane.accessibility.label") } == "Navigation pane")
        #expect(LocalizationOverride.withLanguage("en") { AccessibleControlLabel.detailsPane.label } == "Details Pane")
        #expect(controller.panes.navigationPane.view.accessibilityRole() == .group)
        #expect(LocalizationOverride.withLanguage("de") { loc("navigationPane.accessibility.label") } == "Navigationsbereich")
        #expect(LocalizationOverride.withLanguage("de") { loc("detailsPane.accessibility.label") } == "Detailbereich")
    }

    @Test func tabStopsOnBarControlsOnlyWithKeyboardNavigation() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt"])
        let (window, controller) = try await window(fixture)
        try fixture.select(["a.txt"], in: window.activeTab)
        try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
        controller.panes.visibilityChanged()
        let cut = try #require(controller.panes.commandBar.buttons[.editCut])
        controller.panes.commandBar.update()
        let layout = controller.panes.statusBar.viewButtons
        let details = try #require(controller.panes.rightPane.details?.view)
        // Keyboard navigation off: ⇥ skips the buttons, F6 still reaches every area.
        fixture.accessibility.change { $0.fullKeyboardAccessEnabled = false }
        #expect(!cut.canBecomeKeyView)
        #expect(!layout.canBecomeKeyView)
        #expect(!details.canBecomeKeyView)
        #expect(controller.panes.navigationPane.outline.canBecomeKeyView)
        controller.focus(stop: .statusBar)
        #expect(controller.currentFocusStop == .statusBar)
        controller.focus(stop: .commandBar)
        #expect(controller.currentFocusStop == .commandBar)
        // Keyboard navigation on: ⇥ stops on them.
        fixture.accessibility.change { $0.fullKeyboardAccessEnabled = true }
        #expect(cut.canBecomeKeyView)
        #expect(layout.canBecomeKeyView)
        #expect(details.canBecomeKeyView)
    }

    @Test func barsGrowWithTheAppTextSize() async throws {
        let fixture = try await ChromeFixture.make()
        let scale = TextScale(customFactor: 1.5)
        fixture.dependencies.textScale = scale
        let (_, controller) = try await window(fixture)
        let bar = controller.panes.commandBar
        let status = controller.panes.statusBar
        #expect(bar.textScale == 1.5)
        #expect(bar.preferredHeight > CommandBarView.height)
        #expect(controller.layout?.commandBar.height == bar.preferredHeight)
        #expect(status.preferredHeight > StatusBarView.height)
        #expect(controller.layout?.statusBar.height == status.preferredHeight)
        let cut = try #require(bar.buttons[.editCut])
        #expect(cut.font?.pointSize == Typography(scale: 1.5).pointSize(.body))
        #expect(status.itemCountLabel.font?.pointSize == Typography(scale: 1.5).pointSize(.statusBar))
        // A live change relayouts the chrome.
        scale.customFactor = 1
        controller.panes.visibilityChanged()
        controller.layoutChrome()
        #expect(controller.layout?.commandBar.height == CommandBarView.height)
        #expect(controller.layout?.statusBar.height == StatusBarView.height)
        #expect(cut.font?.pointSize == Typography().pointSize(.body))
    }
}
