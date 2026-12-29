import Foundation

/// The order of the navigation pane's sections (PANE-169), as `navigation.pane.sectionOrder` stores it.
///
/// The stored list may name sections of a newer version, and it may lack sections that a newer
/// version added. Unknown names keep their place in the list; a missing section is put behind the
/// section that precedes it in the default order.
public struct NavigationSectionOrder: Hashable, Sendable {
    /// The stored names in order. Each known section occurs exactly once; unknown names are kept.
    public private(set) var names: [String]

    /// The default order.
    public static let standard = NavigationSectionOrder(stored: [])

    /// The order that a stored list describes.
    public init(stored: [String]) {
        var seen: Set<String> = []
        var names = stored.filter { seen.insert($0).inserted }
        var predecessor: Int?
        for section in AppSettings.NavigationPaneSection.allCases {
            if let index = names.firstIndex(of: section.rawValue) {
                predecessor = index
            } else {
                let index = predecessor.map { $0 + 1 } ?? 0
                names.insert(section.rawValue, at: index)
                predecessor = index
            }
        }
        self.names = names
    }

    /// The known sections in order.
    public var sections: [AppSettings.NavigationPaneSection] {
        names.compactMap(AppSettings.NavigationPaneSection.init(rawValue:))
    }

    /// True when the known sections are in the default order.
    public var isStandard: Bool { sections == AppSettings.NavigationPaneSection.allCases }

    /// The order after `section` moved to a gap between the `shown` sections, or nil when it is
    /// there already.
    ///
    /// Gap 0 lies above the first shown section and gap `shown.count` below the last one. The
    /// section lands directly beside the shown section it passed last, so every move has a visible
    /// effect, and the sections that are not shown keep their place among the others.
    public func moving(
        _ section: AppSettings.NavigationPaneSection,
        toGap gap: Int,
        among shown: [AppSettings.NavigationPaneSection]
    ) -> NavigationSectionOrder? {
        guard let current = shown.firstIndex(of: section), (0...shown.count).contains(gap), gap != current, gap != current + 1 else { return nil }
        let isMovingDown = gap > current
        let neighbor = isMovingDown ? shown[gap - 1] : shown[gap]
        var result = self
        result.names.removeAll { $0 == section.rawValue }
        guard let index = result.names.firstIndex(of: neighbor.rawValue) else { return nil }
        result.names.insert(section.rawValue, at: isMovingDown ? index + 1 : index)
        return result
    }
}
