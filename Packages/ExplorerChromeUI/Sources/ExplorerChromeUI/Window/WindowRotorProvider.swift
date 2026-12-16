import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// One entry of a window rotor: the label VoiceOver lists and how the element is realised when
/// the entry is chosen (scrolling it into view first when needed).
@MainActor
public struct RotorEntry {
    /// The identity of the entry within its rotor (the loading token).
    public var id: String
    /// The label VoiceOver lists.
    public var label: String
    /// Realises the element (scrolls it into view, loads it); `nil` when it is gone.
    public var resolve: () -> (any NSAccessibilityElementProtocol)?

    /// An entry.
    public init(id: String, label: String, resolve: @escaping () -> (any NSAccessibilityElementProtocol)?) {
        self.id = id
        self.label = label
        self.resolve = resolve
    }
}

/// The browser window's VoiceOver rotors (A11Y-G009): exactly four, Headings, Selected Items,
/// Cut Items and Tabs, attached to the window's content view.
///
/// - Headings lists, in reading order, the headings every area registers with
///   ``setHeadings(for:_:)`` (the navigation pane's section headers; BrowserUI registers the
///   Home sections and the group headers of the content).
/// - Selected Items and Cut Items iterate the active tab's selected items in view order and the
///   items ⌘V would move (`FileClipboard`), including items that are not realised: choosing one
///   scrolls it into view and asks ``itemElement`` for its accessibility element (the browser
///   view's cell), falling back to the content view.
/// - Tabs lists the tabs by title; choosing one selects that tab.
///
/// Every result carries a loading token (`NSAccessibilityElementLoading`), so off-screen entries
/// are realised only when VoiceOver moves to them.
@MainActor
public final class WindowRotorProvider: NSObject, NSAccessibilityCustomRotorItemSearchDelegate, NSAccessibilityElementLoading {
    /// The rotors of the window.
    public enum Kind: String, CaseIterable, Sendable {
        case headings, selectedItems, cutItems, tabs
    }

    /// The window.
    public let windowModel: WindowModel
    /// The accessibility element of a listed item after it was scrolled into view (the browser
    /// view's cell or row); installed by the app or BrowserUI.
    public var itemElement: ((TabModel, ItemID) -> (any NSAccessibilityElementProtocol)?)?
    /// The element that stands in for items the browser view cannot realise (the content view).
    var fallbackElement: () -> (any NSAccessibilityElementProtocol)? = { nil }
    /// The tab view of a tab (the strip's).
    var tabElement: (UUID) -> (any NSAccessibilityElementProtocol)? = { _ in nil }

    private var headingSources: [ChromeArea: () -> [RotorEntry]] = [:]
    /// The entries of the last search per rotor (the tokens of its results).
    private var entries: [Kind: [RotorEntry]] = [:]
    private var rotorsByKind: [Kind: NSAccessibilityCustomRotor] = [:]

    /// A provider for a window.
    public init(windowModel: WindowModel) {
        self.windowModel = windowModel
        super.init()
    }

    // MARK: Rotors

    /// The four rotors in VoiceOver order (labels resolved now, in the UI language).
    public var rotors: [NSAccessibilityCustomRotor] {
        Kind.allCases.map(rotor(for:))
    }

    /// The rotor of a kind: one object per kind for the window's lifetime (VoiceOver keeps the
    /// objects it was given), its label refreshed in the current UI language.
    public func rotor(for kind: Kind) -> NSAccessibilityCustomRotor {
        if let rotor = rotorsByKind[kind] {
            if kind != .headings { rotor.label = label(of: kind) }
            return rotor
        }
        let rotor: NSAccessibilityCustomRotor = kind == .headings
            ? NSAccessibilityCustomRotor(rotorType: .heading, itemSearchDelegate: self)
            : NSAccessibilityCustomRotor(label: label(of: kind), itemSearchDelegate: self)
        rotor.itemLoadingDelegate = self
        rotorsByKind[kind] = rotor
        return rotor
    }

    private func label(of kind: Kind) -> String {
        switch kind {
        case .headings: ""
        case .selectedItems: loc("navigation.rotor.selectedItems")
        case .cutItems: loc("navigation.rotor.cutItems")
        case .tabs: loc("tabs.rotor.label")
        }
    }

    /// The kind of a rotor this provider made.
    func kind(of rotor: NSAccessibilityCustomRotor) -> Kind? {
        rotorsByKind.first { $0.value === rotor }?.key
    }

    /// Registers the headings of an area (replaces the area's previous source).
    public func setHeadings(for area: ChromeArea, _ source: (() -> [RotorEntry])?) {
        headingSources[area] = source
    }

    // MARK: Entries

    /// The entries of a rotor now.
    public func currentEntries(of kind: Kind) -> [RotorEntry] {
        switch kind {
        case .headings:
            return ChromeArea.allCases.flatMap { headingSources[$0]?() ?? [] }
        case .selectedItems:
            guard let tab = windowModel.activeTab else { return [] }
            return tab.selection.selectedItems.map { itemEntry($0, in: tab, prefix: "selected") }
        case .cutItems:
            guard let tab = windowModel.activeTab else { return [] }
            let clipboard = windowModel.app.clipboard
            guard clipboard.hasPendingCut else { return [] }
            // In the view's row order, each item once (an item can show in several groups).
            // `visibleIDs` is an unordered set: every call iterated it in another order, so the
            // rotor's step-by-step search skipped or repeated cut items.
            let snapshot = tab.contents.snapshot
            var seen = Set<ItemID>()
            var entries: [RotorEntry] = []
            for row in 0..<snapshot.count {
                let id = snapshot.id(atRow: row)
                guard clipboard.isCut(id), seen.insert(id).inserted, let item = snapshot.item(withID: id) else { continue }
                entries.append(itemEntry(item, in: tab, prefix: "cut"))
            }
            return entries
        case .tabs:
            return windowModel.tabs.map { tab in
                let tabID = tab.id
                return RotorEntry(id: "tab:" + tabID.uuidString, label: windowModel.displayedTitle(of: tab).title) { [weak self] in
                    guard let self, let tab = self.windowModel.tab(withID: tabID) else { return nil }
                    // Choosing a tab in the rotor selects it (A11Y-G009).
                    if self.windowModel.activeTabID != tabID { self.windowModel.select(tab) }
                    return self.tabElement(tabID)
                }
            }
        }
    }

    private func itemEntry(_ item: FileItem, in tab: TabModel, prefix: String) -> RotorEntry {
        let id = item.id
        return RotorEntry(id: prefix + ":" + id.rawValue, label: item.displayName) { [weak self, weak tab] in
            guard let self, let tab else { return nil }
            tab.browserView?.reveal([id], selects: false, position: .minimal)
            return self.itemElement?(tab, id) ?? self.fallbackElement()
        }
    }

    // MARK: NSAccessibilityCustomRotorItemSearchDelegate

    public func rotor(_ rotor: NSAccessibilityCustomRotor, resultFor searchParameters: NSAccessibilityCustomRotor.SearchParameters) -> NSAccessibilityCustomRotor.ItemResult? {
        guard let kind = kind(of: rotor) else { return nil }
        var list = currentEntries(of: kind)
        entries[kind] = list
        let filter = searchParameters.filterString.trimmingCharacters(in: .whitespaces)
        if !filter.isEmpty { list = list.filter { $0.label.localizedCaseInsensitiveContains(filter) } }
        guard !list.isEmpty else { return nil }
        let currentID = (searchParameters.currentItem?.itemLoadingToken as? NSString).map { $0 as String }
        let index = currentID.flatMap { id in list.firstIndex { $0.id == id } }
        let next: Int
        switch searchParameters.searchDirection {
        case .previous: next = index.map { $0 - 1 } ?? list.count - 1
        default: next = index.map { $0 + 1 } ?? 0
        }
        guard list.indices.contains(next) else { return nil }
        let entry = list[next]
        return NSAccessibilityCustomRotor.ItemResult(itemLoadingToken: entry.id as NSString, customLabel: entry.label)
    }

    // MARK: NSAccessibilityElementLoading

    public func accessibilityElement(withToken token: any NSAccessibilityLoadingToken) -> (any NSAccessibilityElementProtocol)? {
        guard let id = (token as? NSString).map({ $0 as String }) else { return nil }
        for kind in Kind.allCases {
            if let entry = (entries[kind] ?? []).first(where: { $0.id == id }) ?? currentEntries(of: kind).first(where: { $0.id == id }) {
                return entry.resolve()
            }
        }
        return nil
    }
}
