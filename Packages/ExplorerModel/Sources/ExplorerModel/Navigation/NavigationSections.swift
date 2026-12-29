import ExplorerCore
import ExplorerStores
import Foundation

/// A section of the navigation pane (PANE-169). Home and Gallery stay on top and are not one.
public typealias NavigationSection = AppSettings.NavigationPaneSection

nonisolated extension AppSettings.NavigationPaneSection {
    /// "Cloud", "Quick access", "Locations" … / „Cloud“, „Schnellzugriff“, „Orte“ …
    public var title: String {
        switch self {
        case .cloud: loc("navigationPane.section.cloud")
        case .workspaces: loc("navigationPane.section.workspaces")
        case .quickAccess: loc("navigationPane.section.quickAccess")
        case .servers: loc("navigationPane.section.servers")
        case .locations: loc("navigationPane.section.locations")
        case .tags: loc("navigationPane.section.tags")
        }
    }
}

/// The root rows of one section as the pane lists them now.
public nonisolated struct NavigationSectionSpan: Hashable, Sendable {
    /// The section.
    public var section: NavigationSection
    /// The root rows of the section, without the separator above it.
    public var rows: Range<Int>
    /// Whether a separator stands above the section.
    public var hasSeparator: Bool
    /// Whether the section shows a heading; only a heading can be dragged.
    public var hasHeading: Bool

    /// The root index at which a line between this section and the one above it is drawn.
    public var insertionIndex: Int { hasSeparator ? rows.lowerBound - 1 : rows.lowerBound }
}

// The settings store has a new value at once, `AppModel.settings` only when the change arrives:
// the pane reads the store, so a row never jumps back to its old state in between.
extension AppModel {
    /// The order of the navigation pane's sections, the same in every window.
    public var navigationSectionOrder: NavigationSectionOrder {
        NavigationSectionOrder(stored: stores.settings.settings.navigation.paneSectionOrder)
    }

    /// Whether the user can change that order (an administrator may have set it).
    public var canOrderNavigationSections: Bool { !stores.settings.isManaged(AppSettings.Keys.navigationPaneSectionOrder.name) }

    /// Whether the user left a section of the navigation pane unfolded.
    public func isNavigationSectionExpanded(_ section: NavigationSection) -> Bool {
        stores.settings.settings.ui.navigationPaneExpandedSections[section.rawValue] ?? section.isExpandedByDefault
    }

    /// Folds or unfolds a section in every window and saves it.
    public func setNavigationSection(_ section: NavigationSection, expanded: Bool) {
        guard isNavigationSectionExpanded(section) != expanded else { return }
        var state = stores.settings.settings.ui.navigationPaneExpandedSections
        state[section.rawValue] = expanded
        stores.settings.set(state, for: AppSettings.Keys.uiNavigationPaneExpandedSections)
    }
}
