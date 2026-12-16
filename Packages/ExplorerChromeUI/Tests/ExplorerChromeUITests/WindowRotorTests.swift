import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The window's VoiceOver rotors (A11Y-G009): exactly Headings, Selected Items, Cut Items and
/// Tabs; entries carry loading tokens and are realised when chosen.
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct WindowRotorTests {
    private func search(_ provider: WindowRotorProvider, _ rotor: NSAccessibilityCustomRotor, after current: NSAccessibilityCustomRotor.ItemResult?,
                        direction: NSAccessibilityCustomRotor.SearchDirection = .next, filter: String = "") -> NSAccessibilityCustomRotor.ItemResult? {
        let parameters = NSAccessibilityCustomRotor.SearchParameters()
        parameters.searchDirection = direction
        parameters.currentItem = current
        parameters.filterString = filter
        return provider.rotor(rotor, resultFor: parameters)
    }

    private func labels(_ provider: WindowRotorProvider, _ kind: WindowRotorProvider.Kind) -> [String] {
        let rotor = provider.rotor(for: kind)
        var result: [String] = []
        var current: NSAccessibilityCustomRotor.ItemResult?
        while let next = search(provider, rotor, after: current) {
            result.append(next.customLabel ?? "")
            current = next
            if result.count > 50 { break }
        }
        return result
    }

    @Test func theWindowHasExactlyFourRotorsInBothLanguages() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await fixture.paneWindow()
        let english = LocalizationOverride.withLanguage("en") { controller.accessibilityRotors() }
        #expect(english.count == 4)
        #expect(english[0].type == .heading)
        #expect(english.dropFirst().map(\.label) == ["Selected Items", "Cut Items", "Tabs"])
        let german = LocalizationOverride.withLanguage("de") { controller.accessibilityRotors() }
        #expect(german.dropFirst().map(\.label) == ["Ausgewählte Objekte", "Ausgeschnittene Objekte", "Tabs"])
        #expect(english.allSatisfy { $0.itemLoadingDelegate === controller.rotorProvider })
        #expect(controller.rootView.accessibilityCustomRotors().count == 4)
        // VoiceOver keeps the rotor objects: they stay the same for the window's lifetime.
        #expect(zip(controller.accessibilityRotors(), german).allSatisfy { $0 === $1 })
    }

    @Test func choosingATabSelectsIt() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await fixture.paneWindow(tabs: ["Downloads"])
        let provider = controller.rotorProvider
        let rotor = provider.rotor(for: .tabs)
        let first = try #require(search(provider, rotor, after: nil))
        let second = try #require(search(provider, rotor, after: first))
        #expect(search(provider, rotor, after: second) == nil)
        #expect(second.customLabel == "Downloads")
        #expect(search(provider, rotor, after: second, direction: .previous)?.customLabel == first.customLabel)
        let token = try #require(second.itemLoadingToken)
        let element = provider.accessibilityElement(withToken: token)
        #expect((element as? TabView)?.tabID == window.tabs[1].id)
        #expect(window.activeTabID == window.tabs[1].id)
        #expect(search(provider, rotor, after: nil, filter: "down")?.customLabel == "Downloads")
    }

    @Test func selectedItemsIterateTheSelectionInViewOrderAndScrollIntoView() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"])
        let (window, controller) = try await fixture.paneWindow()
        let tab = try #require(window.activeTab)
        let browser = RecordingBrowserViewController()
        tab.browserView = browser
        try fixture.select(["c.txt", "a.txt"], in: tab)
        let provider = controller.rotorProvider
        #expect(labels(provider, .selectedItems) == ["a.txt", "c.txt"])
        let cell = NSView()
        provider.itemElement = { _, id in id == tab.selection.selectedItems.last?.id ? cell : nil }
        let rotor = provider.rotor(for: .selectedItems)
        let first = try #require(search(provider, rotor, after: nil))
        let last = try #require(search(provider, rotor, after: first))
        // Choosing an entry scrolls it into view first; items without an element fall back to the content.
        #expect(provider.accessibilityElement(withToken: try #require(last.itemLoadingToken)) as? NSView === cell)
        #expect(browser.revealed.last?.items == [tab.selection.selectedItems[1].id])
        #expect(browser.revealed.last?.selects == false)
        let fallback = provider.accessibilityElement(withToken: try #require(first.itemLoadingToken)) as? NSView
        #expect(fallback === controller.currentContentViewController.view)
    }

    @Test func cutItemsListWhatPasteWouldMove() async throws {
        let fixture = try await ChromeFixture.make()
        let names = (1...8).map { "file\($0).txt" }
        fixture.files(names)
        let (window, controller) = try await fixture.paneWindow()
        let tab = try #require(window.activeTab)
        #expect(labels(controller.rotorProvider, .cutItems).isEmpty)
        // The rows as shown, in order (`visibleIDs` is an unordered set).
        func shownNames() -> [String] {
            tab.contents.snapshot.itemIDs.compactMap { tab.contents.item(withID: $0)?.name }
        }
        // The listing is the only asynchronous step.
        try await eventuallyOnMain(timeout: .seconds(15), "listed") { Set(shownNames()).isSuperset(of: names) && !tab.isNavigating }
        // Cutting and reading the rotor are synchronous, so both happen in one main-actor turn:
        // the rows cannot change in between (the folder's view may still be re-sorted later; the
        // rotor follows the rows shown when it is read). Six cut items make a listing in any other
        // order than the rows' (a hash order) show.
        let cut: Set<String> = Set(names).subtracting(["file2.txt", "file5.txt"])
        let items = tab.contents.snapshot.items.filter { cut.contains($0.name) }
        try #require(Set(items.map(\.name)) == cut)
        #expect(fixture.app.clipboard.cut(items))
        #expect(fixture.app.clipboard.cutItemIDs == Set(items.map(\.id)))
        // VoiceOver steps through the rotor one search at a time: every cut item once, in the rows' order.
        #expect(labels(controller.rotorProvider, .cutItems) == shownNames().filter(cut.contains))
    }

    @Test func headingsListTheNavigationPaneSections() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationPaneSectionStyle.name: .string("headings")])
        let (_, controller) = try await fixture.paneWindow()
        let pane = controller.panes.navigationPane
        await pane.tree.waitUntilReady()
        try await eventuallyOnMain("heading rows") { !pane.headingEntries.isEmpty }
        let titles = pane.tree.rootNodes.filter { if case .heading = $0.kind { true } else { false } }.map(\.title)
        let provider = controller.rotorProvider
        #expect(labels(provider, .headings) == titles)
        // Content headings (BrowserUI) follow in reading order.
        provider.setHeadings(for: .content) { [RotorEntry(id: "heading:content:recent", label: "Recent") { nil }] }
        #expect(labels(provider, .headings) == titles + ["Recent"])
        let rotor = provider.rotor(for: .headings)
        let first = try #require(search(provider, rotor, after: nil))
        #expect(provider.accessibilityElement(withToken: try #require(first.itemLoadingToken)) is NavigationHeadingView)
        // A hidden navigation pane contributes nothing.
        try await fixture.set(false, for: AppSettings.Keys.uiNavigationPaneVisible)
        controller.panes.visibilityChanged()
        #expect(labels(provider, .headings) == ["Recent"])
    }
}
