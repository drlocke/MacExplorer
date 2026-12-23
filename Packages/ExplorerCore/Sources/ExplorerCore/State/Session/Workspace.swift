import Foundation

/// A named set of tabs (TAB-085): the folders, the second folders of split tabs, and the view of
/// each folder. Choosing it shows exactly these tabs in the window.
public struct Workspace: Hashable, Codable, Sendable, Identifiable {
    /// The view a folder had when the workspace was saved.
    public struct FolderView: Hashable, Codable, Sendable {
        /// The folder.
        public var location: Location
        /// Its layout, sort order, grouping, columns and sizes.
        public var settings: ViewSettings

        public init(location: Location, settings: ViewSettings) {
            self.location = location
            self.settings = settings
        }
    }

    /// The symbols offered for workspaces; the first one is the default.
    public static let symbolNames = [
        "rectangle.stack", "folder", "briefcase", "house", "doc.text", "cube", "printer", "hammer", "paintbrush", "photo", "film", "music.note",
        "globe", "chevron.left.forwardslash.chevron.right", "percent", "graduationcap", "airplane", "heart", "star",
    ]

    /// The identity.
    public var id: UUID
    /// The name the user gave it.
    public var name: String
    /// The SF Symbol of its row.
    public var symbolName: String
    /// The tabs in strip order.
    public var tabs: [TabState]
    /// The index of the active tab.
    public var selectedIndex: Int
    /// The views of the folders.
    public var views: [FolderView]

    /// A workspace.
    public init(id: UUID = UUID(), name: String, symbolName: String = Workspace.symbolNames[0], tabs: [TabState], selectedIndex: Int = 0,
                views: [FolderView] = []) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.tabs = tabs
        self.selectedIndex = tabs.isEmpty ? 0 : min(max(selectedIndex, 0), tabs.count - 1)
        self.views = views
    }

    /// The saved view of a location.
    public func view(for location: Location) -> FolderView? {
        views.first { $0.location.isSameLocation(as: location) }
    }

    /// Whether tabs show the same folders in the same order (so replacing them loses nothing).
    public func showsSameFolders(as other: [TabState]) -> Bool {
        let own = tabs.flatMap(Self.locations(of:)), others = other.flatMap(Self.locations(of:))
        return tabs.count == other.count && own.count == others.count && zip(own, others).allSatisfy { $0.isSameLocation(as: $1) }
    }

    private static func locations(of tab: TabState) -> [Location] {
        [tab.history.current.location] + (tab.split.map { [$0.companion.history.current.location] } ?? [])
    }

    private enum CodingKeys: String, CodingKey { case id, name, symbolName, tabs, selectedIndex, views }

    /// Decodes tolerantly: a tab or view that cannot be read is dropped.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name),
            symbolName: try c.decodeIfPresent(String.self, forKey: .symbolName) ?? Self.symbolNames[0],
            tabs: try c.decodeIfPresent(SessionState.LossyList<TabState>.self, forKey: .tabs)?.elements ?? [],
            selectedIndex: try c.decodeIfPresent(Int.self, forKey: .selectedIndex) ?? 0,
            views: (try? c.decodeIfPresent(SessionState.LossyList<FolderView>.self, forKey: .views))?.elements ?? []
        )
    }
}
