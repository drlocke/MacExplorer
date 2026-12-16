import ExplorerCore
import ExplorerModel
import Foundation

/// One section of the Home page as it is shown (PANE-040 … PANE-049, MAC-G025, D-28).
struct HomePageSection: Equatable {
    /// The section.
    var id: AppSettings.HomeSectionID
    /// "Quick access" / „Schnellzugriff“ …
    var title: String
    /// How the entries are shown (fixed per section, PANE-054).
    var style: HomeSectionStyle
    /// The entries shown, in display order (the Filter ▾ kinds applied, PANE-054).
    var entries: [HomeEntry]
    /// Whether the section is collapsed (`ui.home.expandedSections`).
    var isCollapsed: Bool
    /// The hint shown instead of entries (empty sections, PANE-040).
    var hint: String?
    /// The columns of a list section.
    var columns: [PropertyKey]
    /// The sort of a list section chosen by a header click (Mac extra), `nil` = the default
    /// order (newest first).
    var sort: ExplorerCore.SortDescriptor?

    /// The section identity used by the surface (header stops, group identities).
    var key: String { id.rawValue }
}

/// Builds the sections of the Home page from the Home model, the tab's contents (the Filter ▾
/// kinds and hidden items, PANE-054), the collapse state and the list sorts.
@MainActor
enum HomePageContent {
    /// The columns of the Favorites, Recent and Shared lists (D-28, Appendix C §C.2.2).
    static let listColumns: [PropertyKey] = [.name, .dateAccessed, .location]
    /// The columns the list header menu adds (PANE-046, MAC-G025).
    static let optionalListColumns: [PropertyKey] = [.dateModified, .type, .size, .tags]

    /// The style of a section.
    static func style(of id: AppSettings.HomeSectionID) -> HomeSectionStyle {
        switch id {
        case .quickAccess, .recommended: .tiles
        case .tags: .chips
        case .favorites, .recent, .shared: .list
        }
    }

    /// The sections shown.
    ///
    /// - Parameters:
    ///   - home: the Home model.
    ///   - isVisible: whether an entry passes the tab's filters (the snapshot contains it).
    ///   - isFiltered: whether a Filter ▾ kind or column filter is active (empty sections then
    ///     say that nothing matches).
    ///   - sorts: the list sorts by section.
    ///   - extraColumns: the list columns added from the header menu.
    ///   - sorter: sorts entries by a descriptor.
    static func sections(home: HomeModel, isVisible: (ItemID) -> Bool, isFiltered: Bool,
                         sorts: [AppSettings.HomeSectionID: ExplorerCore.SortDescriptor], extraColumns: [PropertyKey],
                         sorter: ([HomeEntry], ExplorerCore.SortDescriptor) -> [HomeEntry]) -> [HomePageSection] {
        home.visibleSections.map { id in
            let style = style(of: id)
            var entries = home.entries(of: id).filter { isVisible($0.id) }
            let sort = style == .list ? sorts[id] : nil
            if let sort { entries = sorter(entries, sort) }
            var hint: String?
            if entries.isEmpty {
                if isFiltered, !home.entries(of: id).isEmpty {
                    hint = loc("home.section.noMatches")
                } else {
                    switch id {
                    case .favorites: hint = HomeModel.favoritesEmptyHint
                    case .recent: hint = HomeModel.recentEmptyHint
                    case .quickAccess: hint = loc("home.quickAccess.empty")
                    case .recommended, .tags, .shared: hint = loc("home.section.empty")
                    }
                }
            }
            return HomePageSection(id: id, title: HomeModel.title(of: id), style: style, entries: entries, isCollapsed: !home.isExpanded(id),
                                   hint: hint, columns: style == .list ? listColumns + extraColumns : [], sort: sort)
        }
    }

    /// The target of a section header's context menu (Appendix A §5.17).
    static func menuKind(of id: AppSettings.HomeSectionID) -> ContextMenuLayout.TargetKind {
        switch id {
        case .quickAccess: .homeQuickAccessHeader
        case .recent: .homeRecentHeader
        case .favorites, .tags, .recommended, .shared: .homeSectionHeader
        }
    }
}
