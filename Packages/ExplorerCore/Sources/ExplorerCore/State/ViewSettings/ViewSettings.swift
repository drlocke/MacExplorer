import Foundation

/// One Details column of a folder's view: the property and its width (Appendix B §B.4.1
/// `ColumnState(key, width)`; widths 20–2,000 pt, VIEW-022).
public struct ColumnSetting: Hashable, Codable, Sendable {
    /// The accepted width range in points.
    public static let widthRange: ClosedRange<Double> = 20...2000

    /// The property shown in the column.
    public var key: PropertyKey
    /// The width in points, always inside `widthRange`.
    public var width: Double {
        didSet { width = Self.clampedWidth(width) }
    }

    /// A column; the width is clamped to 20–2,000 pt.
    public init(_ key: PropertyKey, width: Double) {
        self.key = key
        self.width = Self.clampedWidth(width)
    }

    static func clampedWidth(_ width: Double) -> Double {
        guard width.isFinite else { return 100 }
        return min(max(width, widthRange.lowerBound), widthRange.upperBound)
    }

    private enum CodingKeys: String, CodingKey { case key, width }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(PropertyKey.self, forKey: .key)
        width = Self.clampedWidth(try container.decode(Double.self, forKey: .width))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(key, forKey: .key)
        try container.encode(width, forKey: .width)
    }
}

/// The per-folder view record (Appendix B §B.4.1).
///
/// The **preset** fields (`preset`) are the ones copied by Apply to Folders, Use as Defaults and
/// Apply to Sub-folders and restored by Reset Folders (VIEWS-G253); the other fields belong to
/// the folder only. The B.4.1 field names are available directly (`settings.layout`,
/// `settings.sort` …). Column filters, selection and scroll position are never stored here
/// (they belong to the tab's navigation entry, B.3.3).
public struct ViewSettings: Hashable, Codable, Sendable {
    /// Where the folder type came from (B.4.1, B.4.4).
    public enum FolderTypeSource: String, Hashable, Codable, Sendable, CaseIterable {
        /// A known folder (`~/Documents`, `~/Pictures` …, B.4.4 step 3).
        case known
        /// Detected from the contents and stored; not re-evaluated later.
        case detected
        /// No files seen yet; re-detected on the next visit.
        case undetermined
        /// Chosen in Properties ▸ Customize; never overwritten by detection.
        case user
        /// Inherited from an ancestor's "Also apply this template to all subfolders" rule.
        case subtreeRule
        /// The *Optimize for* type of a library.
        case library
        /// A virtual location or another fixed type (Trash, search results …).
        case fixed

        /// Whether detection may run again for a folder with this source.
        public var allowsRedetection: Bool { self == .undetermined }
    }

    /// Label position in the Medium, Large and Extra large icon layouts (VIEWS-G244).
    public enum LabelPosition: String, Hashable, Codable, Sendable, CaseIterable {
        /// Below the icon (Windows) or to the right of it (Finder's "Label position: Right").
        case bottom, right
    }

    /// An RGBA color with components 0…1.
    public struct Color: Hashable, Codable, Sendable {
        /// Red, green, blue and alpha components, 0…1.
        public var red: Double
        /// The green component.
        public var green: Double
        /// The blue component.
        public var blue: Double
        /// The opacity.
        public var alpha: Double

        /// A color; components are clamped to 0…1.
        public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
            self.red = Self.unit(red)
            self.green = Self.unit(green)
            self.blue = Self.unit(blue)
            self.alpha = Self.unit(alpha)
        }

        static func unit(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0 }
    }

    /// The icon-view background (VIEWS-G246). Nothing is ever written into the folder.
    public enum Background: Hashable, Codable, Sendable {
        /// The system background.
        case `default`
        /// A solid color.
        case color(Color)
        /// A picture, referenced by bookmark.
        case picture(StoredBookmark)
    }

    /// A remembered expanded folder of the Details view (≤ 200 per folder, VIEWS-G237).
    public struct ExpandedEntry: Hashable, Codable, Sendable {
        /// The file resource identifier, when the volume has persistent IDs.
        public var fileID: UInt64?
        /// The path relative to the folder ("sub/deeper").
        public var relativePath: String

        /// An expanded folder.
        public init(fileID: UInt64? = nil, relativePath: String) {
            self.fileID = fileID
            self.relativePath = relativePath
        }

        /// The nesting level below the folder (1 = direct child). On network volumes only level-1
        /// folders are restored.
        public var level: Int { relativePath.split(separator: "/").count }
    }

    /// The preset fields of a view (VIEWS-G253).
    public struct Preset: Hashable, Codable, Sendable {
        /// One of the eight Windows layouts.
        public var layout: ViewLayout
        /// 16–256 pt; the View menu checks the icon layout whose band contains it (VIEW-011).
        public var iconSize: Double
        /// 1–3 sort keys; the tie-break (natural Name ascending) is implicit (VIEW-046).
        public var sort: [SortDescriptor]
        /// Whether the header shows the sort indicator. `false` for relevance-ordered search
        /// results until the user clicks a header (SRCH-025).
        public var showsSortIndicator: Bool
        /// The group key; `nil` = (None).
        public var groupBy: PropertyKey?
        /// The bucket kind of the grouping when it is not the group key's own kind: Month or Day
        /// of a Pictures library's Arrange By (DEV-110). `nil` = the property's kind; cleared
        /// while ``groupBy`` is `nil`.
        public var groupBucketKind: BucketKind?
        /// Group order, independent of the item sort (VIEW-050).
        public var groupAscending: Bool
        /// Details columns; Name is always first.
        public var columns: [ColumnSetting]
        /// Show icon preview (thumbnails), vetoed globally by `view.alwaysShowIcons` (VIEWS-G243).
        public var showIconPreview: Bool
        /// Show item info under the name (icon layouts, VIEWS-G242).
        public var showItemInfo: Bool
        /// Label position (VIEWS-G244).
        public var labelPosition: LabelPosition
        /// 0.5–2.0, multiplied with the global compact/normal base spacing (VIEWS-G245).
        public var gridSpacing: Double
        /// The icon-view background (VIEWS-G246).
        public var background: Background
        /// 16 or 32 (VIEWS-G251).
        public var detailsIconSize: Int
        /// `nil` = follow `view.calculateFolderSizes` (VIEWS-G252).
        public var calculateFolderSizes: Bool?

        /// A preset; only the layout, the sort order and the columns are required.
        public init(
            layout: ViewLayout,
            iconSize: Double? = nil,
            sort: [SortDescriptor],
            showsSortIndicator: Bool = true,
            groupBy: PropertyKey? = nil,
            groupBucketKind: BucketKind? = nil,
            groupAscending: Bool = true,
            columns: [ColumnSetting],
            showIconPreview: Bool = true,
            showItemInfo: Bool = false,
            labelPosition: LabelPosition = .bottom,
            gridSpacing: Double = 1.0,
            background: Background = .default,
            detailsIconSize: Int = 16,
            calculateFolderSizes: Bool? = nil
        ) {
            self.layout = layout
            self.iconSize = iconSize ?? ViewSettings.presetIconSize(for: layout)
            self.sort = sort
            self.showsSortIndicator = showsSortIndicator
            self.groupBy = groupBy
            self.groupBucketKind = groupBucketKind
            self.groupAscending = groupAscending
            self.columns = columns
            self.showIconPreview = showIconPreview
            self.showItemInfo = showItemInfo
            self.labelPosition = labelPosition
            self.gridSpacing = gridSpacing
            self.background = background
            self.detailsIconSize = detailsIconSize
            self.calculateFolderSizes = calculateFolderSizes
            normalize()
        }

        /// The column keys in order.
        public var columnKeys: [PropertyKey] { columns.map(\.key) }

        /// Enforces the value ranges of B.4.1: icon size 16–256, grid spacing 0.5–2.0, Details icon
        /// size 16 or 32, 1–3 unique sort keys, Name first among the columns (added with 250 pt when
        /// missing) and no duplicate columns.
        public mutating func normalize() {
            iconSize = ViewSettings.clampedIconSize(iconSize)
            gridSpacing = gridSpacing.isFinite ? min(max(gridSpacing, 0.5), 2.0) : 1.0
            detailsIconSize = detailsIconSize >= 24 ? 32 : 16
            var seenSort = Set<PropertyKey>()
            sort = sort.filter { seenSort.insert($0.key).inserted }
            if sort.count > 3 { sort = Array(sort.prefix(3)) }
            if sort.isEmpty { sort = [SortDescriptor(key: .name, ascending: true)] }
            if groupBy == nil { groupBucketKind = nil }
            var seenColumns = Set<PropertyKey>()
            var cleaned = columns.filter { seenColumns.insert($0.key).inserted }
            if let nameIndex = cleaned.firstIndex(where: { $0.key == .name }) {
                if nameIndex != 0 { cleaned.insert(cleaned.remove(at: nameIndex), at: 0) }
            } else {
                cleaned.insert(ColumnSetting(.name, width: 250), at: 0)
            }
            columns = cleaned
        }

        /// A copy with `normalize()` applied.
        public func normalized() -> Preset {
            var copy = self
            copy.normalize()
            return copy
        }

        private enum CodingKeys: String, CodingKey {
            case layout, iconSize, sort, showsSortIndicator, groupBy, groupBucketKind, groupAscending, columns, showIconPreview,
                 showItemInfo, labelPosition, gridSpacing, background, detailsIconSize, calculateFolderSizes
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let layout = try c.decode(ViewLayout.self, forKey: .layout)
            self.init(
                layout: layout,
                iconSize: try c.decodeIfPresent(Double.self, forKey: .iconSize),
                sort: try c.decodeIfPresent([SortDescriptor].self, forKey: .sort) ?? [],
                showsSortIndicator: try c.decodeIfPresent(Bool.self, forKey: .showsSortIndicator) ?? true,
                groupBy: try c.decodeIfPresent(PropertyKey.self, forKey: .groupBy),
                groupBucketKind: try? c.decodeIfPresent(BucketKind.self, forKey: .groupBucketKind),
                groupAscending: try c.decodeIfPresent(Bool.self, forKey: .groupAscending) ?? true,
                columns: try c.decodeIfPresent([ColumnSetting].self, forKey: .columns) ?? [],
                showIconPreview: try c.decodeIfPresent(Bool.self, forKey: .showIconPreview) ?? true,
                showItemInfo: try c.decodeIfPresent(Bool.self, forKey: .showItemInfo) ?? false,
                labelPosition: try c.decodeIfPresent(LabelPosition.self, forKey: .labelPosition) ?? .bottom,
                gridSpacing: try c.decodeIfPresent(Double.self, forKey: .gridSpacing) ?? 1.0,
                background: try c.decodeIfPresent(Background.self, forKey: .background) ?? .default,
                detailsIconSize: try c.decodeIfPresent(Int.self, forKey: .detailsIconSize) ?? 16,
                calculateFolderSizes: try c.decodeIfPresent(Bool.self, forKey: .calculateFolderSizes)
            )
        }

        public func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(layout, forKey: .layout)
            try c.encode(iconSize, forKey: .iconSize)
            try c.encode(sort, forKey: .sort)
            try c.encode(showsSortIndicator, forKey: .showsSortIndicator)
            try c.encodeIfPresent(groupBy, forKey: .groupBy)
            try c.encodeIfPresent(groupBucketKind, forKey: .groupBucketKind)
            try c.encode(groupAscending, forKey: .groupAscending)
            try c.encode(columns, forKey: .columns)
            try c.encode(showIconPreview, forKey: .showIconPreview)
            try c.encode(showItemInfo, forKey: .showItemInfo)
            try c.encode(labelPosition, forKey: .labelPosition)
            try c.encode(gridSpacing, forKey: .gridSpacing)
            try c.encode(background, forKey: .background)
            try c.encode(detailsIconSize, forKey: .detailsIconSize)
            try c.encodeIfPresent(calculateFolderSizes, forKey: .calculateFolderSizes)
        }
    }

    /// The fields of a preset that differ from a base preset ("only fields that differ from the
    /// resolved template are stored per entry", B.4.6). `nil` = inherit.
    public struct PresetPatch: Hashable, Codable, Sendable {
        /// The layout, or `nil` to inherit.
        public var layout: ViewLayout?
        /// The icon size, or `nil` to inherit.
        public var iconSize: Double?
        /// The sort order, or `nil` to inherit.
        public var sort: [SortDescriptor]?
        /// The sort indicator switch, or `nil` to inherit.
        public var showsSortIndicator: Bool?
        /// `.some(nil)` stores an explicit (None) grouping.
        public var groupBy: PropertyKey??
        /// `.some(nil)` stores an explicit "the group key's own bucket kind" (DEV-110).
        public var groupBucketKind: BucketKind??
        /// The group direction, or `nil` to inherit.
        public var groupAscending: Bool?
        /// The columns, or `nil` to inherit.
        public var columns: [ColumnSetting]?
        /// The icon preview switch, or `nil` to inherit.
        public var showIconPreview: Bool?
        /// The item info switch, or `nil` to inherit.
        public var showItemInfo: Bool?
        /// The label position, or `nil` to inherit.
        public var labelPosition: LabelPosition?
        /// The grid spacing, or `nil` to inherit.
        public var gridSpacing: Double?
        /// The background, or `nil` to inherit.
        public var background: Background?
        /// The Details icon size, or `nil` to inherit.
        public var detailsIconSize: Int?
        /// `.some(nil)` stores an explicit "follow the global setting".
        public var calculateFolderSizes: Bool??

        /// An empty patch (inherits everything).
        public init() {}

        /// The patch that turns `base` into `target`.
        public init(from base: Preset, to target: Preset) {
            if target.layout != base.layout { layout = target.layout }
            if target.iconSize != base.iconSize { iconSize = target.iconSize }
            if target.sort != base.sort { sort = target.sort }
            if target.showsSortIndicator != base.showsSortIndicator { showsSortIndicator = target.showsSortIndicator }
            if target.groupBy != base.groupBy { groupBy = .some(target.groupBy) }
            if target.groupBucketKind != base.groupBucketKind { groupBucketKind = .some(target.groupBucketKind) }
            if target.groupAscending != base.groupAscending { groupAscending = target.groupAscending }
            if target.columns != base.columns { columns = target.columns }
            if target.showIconPreview != base.showIconPreview { showIconPreview = target.showIconPreview }
            if target.showItemInfo != base.showItemInfo { showItemInfo = target.showItemInfo }
            if target.labelPosition != base.labelPosition { labelPosition = target.labelPosition }
            if target.gridSpacing != base.gridSpacing { gridSpacing = target.gridSpacing }
            if target.background != base.background { background = target.background }
            if target.detailsIconSize != base.detailsIconSize { detailsIconSize = target.detailsIconSize }
            if target.calculateFolderSizes != base.calculateFolderSizes { calculateFolderSizes = .some(target.calculateFolderSizes) }
        }

        /// A patch that sets every field (used for pinned folders, whose view must not follow later
        /// template changes, VIEWS-G248).
        public init(complete preset: Preset) {
            layout = preset.layout
            iconSize = preset.iconSize
            sort = preset.sort
            showsSortIndicator = preset.showsSortIndicator
            groupBy = .some(preset.groupBy)
            groupBucketKind = .some(preset.groupBucketKind)
            groupAscending = preset.groupAscending
            columns = preset.columns
            showIconPreview = preset.showIconPreview
            showItemInfo = preset.showItemInfo
            labelPosition = preset.labelPosition
            gridSpacing = preset.gridSpacing
            background = preset.background
            detailsIconSize = preset.detailsIconSize
            calculateFolderSizes = .some(preset.calculateFolderSizes)
        }

        /// Whether the patch changes nothing.
        public var isEmpty: Bool { self == PresetPatch() }

        /// Whether every field is set.
        public var isComplete: Bool {
            layout != nil && iconSize != nil && sort != nil && showsSortIndicator != nil && groupBy != nil
                && groupBucketKind != nil && groupAscending != nil && columns != nil && showIconPreview != nil && showItemInfo != nil
                && labelPosition != nil && gridSpacing != nil && background != nil && detailsIconSize != nil
                && calculateFolderSizes != nil
        }

        /// `base` with the patch applied (and normalized).
        public func applied(to base: Preset) -> Preset {
            var result = base
            if let layout { result.layout = layout }
            if let iconSize { result.iconSize = iconSize }
            if let sort { result.sort = sort }
            if let showsSortIndicator { result.showsSortIndicator = showsSortIndicator }
            if let groupBy {
                result.groupBy = groupBy
                // A new group key starts with its own bucket kind unless the patch sets one.
                if groupBucketKind == nil, groupBy != base.groupBy { result.groupBucketKind = nil }
            }
            if let groupBucketKind { result.groupBucketKind = groupBucketKind }
            if let groupAscending { result.groupAscending = groupAscending }
            if let columns { result.columns = columns }
            if let showIconPreview { result.showIconPreview = showIconPreview }
            if let showItemInfo { result.showItemInfo = showItemInfo }
            if let labelPosition { result.labelPosition = labelPosition }
            if let gridSpacing { result.gridSpacing = gridSpacing }
            if let background { result.background = background }
            if let detailsIconSize { result.detailsIconSize = detailsIconSize }
            if let calculateFolderSizes { result.calculateFolderSizes = calculateFolderSizes }
            result.normalize()
            return result
        }

        private enum CodingKeys: String, CodingKey {
            case layout, iconSize, sort, showsSortIndicator, groupBy, groupByNone, groupBucketKind, groupBucketKindIsDefault,
                 groupAscending, columns, showIconPreview, showItemInfo, labelPosition, gridSpacing, background, detailsIconSize,
                 calculateFolderSizes, calculateFolderSizesFollowsGlobal
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            layout = try c.decodeIfPresent(ViewLayout.self, forKey: .layout)
            iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize).map(ViewSettings.clampedIconSize)
            sort = try c.decodeIfPresent([SortDescriptor].self, forKey: .sort)
            showsSortIndicator = try c.decodeIfPresent(Bool.self, forKey: .showsSortIndicator)
            if let key = try c.decodeIfPresent(PropertyKey.self, forKey: .groupBy) {
                groupBy = .some(key)
            } else if try c.decodeIfPresent(Bool.self, forKey: .groupByNone) == true {
                groupBy = .some(nil)
            }
            if let kind = try? c.decodeIfPresent(BucketKind.self, forKey: .groupBucketKind) {
                groupBucketKind = .some(kind)
            } else if try c.decodeIfPresent(Bool.self, forKey: .groupBucketKindIsDefault) == true {
                groupBucketKind = .some(nil)
            }
            groupAscending = try c.decodeIfPresent(Bool.self, forKey: .groupAscending)
            columns = try c.decodeIfPresent([ColumnSetting].self, forKey: .columns)
            showIconPreview = try c.decodeIfPresent(Bool.self, forKey: .showIconPreview)
            showItemInfo = try c.decodeIfPresent(Bool.self, forKey: .showItemInfo)
            labelPosition = try c.decodeIfPresent(LabelPosition.self, forKey: .labelPosition)
            gridSpacing = try c.decodeIfPresent(Double.self, forKey: .gridSpacing).map { $0.isFinite ? min(max($0, 0.5), 2.0) : 1.0 }
            background = try c.decodeIfPresent(Background.self, forKey: .background)
            detailsIconSize = try c.decodeIfPresent(Int.self, forKey: .detailsIconSize).map { $0 >= 24 ? 32 : 16 }
            if let value = try c.decodeIfPresent(Bool.self, forKey: .calculateFolderSizes) {
                calculateFolderSizes = .some(value)
            } else if try c.decodeIfPresent(Bool.self, forKey: .calculateFolderSizesFollowsGlobal) == true {
                calculateFolderSizes = .some(nil)
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(layout, forKey: .layout)
            try c.encodeIfPresent(iconSize, forKey: .iconSize)
            try c.encodeIfPresent(sort, forKey: .sort)
            try c.encodeIfPresent(showsSortIndicator, forKey: .showsSortIndicator)
            switch groupBy {
            case .some(.some(let key)): try c.encode(key, forKey: .groupBy)
            case .some(.none): try c.encode(true, forKey: .groupByNone)
            case .none: break
            }
            switch groupBucketKind {
            case .some(.some(let kind)): try c.encode(kind, forKey: .groupBucketKind)
            case .some(.none): try c.encode(true, forKey: .groupBucketKindIsDefault)
            case .none: break
            }
            try c.encodeIfPresent(groupAscending, forKey: .groupAscending)
            try c.encodeIfPresent(columns, forKey: .columns)
            try c.encodeIfPresent(showIconPreview, forKey: .showIconPreview)
            try c.encodeIfPresent(showItemInfo, forKey: .showItemInfo)
            try c.encodeIfPresent(labelPosition, forKey: .labelPosition)
            try c.encodeIfPresent(gridSpacing, forKey: .gridSpacing)
            try c.encodeIfPresent(background, forKey: .background)
            try c.encodeIfPresent(detailsIconSize, forKey: .detailsIconSize)
            switch calculateFolderSizes {
            case .some(.some(let value)): try c.encode(value, forKey: .calculateFolderSizes)
            case .some(.none): try c.encode(true, forKey: .calculateFolderSizesFollowsGlobal)
            case .none: break
            }
        }
    }

    /// The most expanded folders remembered per folder (VIEWS-G237).
    public static let maximumExpandedFolders = 200

    /// The template (folder type) of the folder, including the fixed Downloads type.
    public var template: FolderTemplates.TemplateID
    /// Where the folder type came from.
    public var folderTypeSource: FolderTypeSource
    /// The preset fields.
    public var preset: Preset
    /// Collapsed group identifiers (VIEW-052); not part of the preset.
    public var collapsedGroups: Set<String>
    /// "Always open in this view" (VIEWS-G248): exempt from LRU eviction and every preset copy.
    public var pinned: Bool
    /// Remembered expanded folders (≤ 200).
    public var expandedFolders: [ExpandedEntry] {
        didSet {
            if expandedFolders.count > Self.maximumExpandedFolders {
                expandedFolders = Array(expandedFolders.prefix(Self.maximumExpandedFolders))
            }
        }
    }
    /// Properties ▸ Customize ▸ Folder pictures (PANE-139).
    public var folderPicture: StoredBookmark?
    /// The last visit, for LRU eviction.
    public var lastUsed: Date?

    /// A record; only the template, its source and the preset are required.
    public init(
        template: FolderTemplates.TemplateID,
        folderTypeSource: FolderTypeSource,
        preset: Preset,
        collapsedGroups: Set<String> = [],
        pinned: Bool = false,
        expandedFolders: [ExpandedEntry] = [],
        folderPicture: StoredBookmark? = nil,
        lastUsed: Date? = nil
    ) {
        self.template = template
        self.folderTypeSource = folderTypeSource
        self.preset = preset.normalized()
        self.collapsedGroups = collapsedGroups
        self.pinned = pinned
        self.expandedFolders = Array(expandedFolders.prefix(Self.maximumExpandedFolders))
        self.folderPicture = folderPicture
        self.lastUsed = lastUsed
    }

    /// The built-in view of a template (B.4.2), or `nil` for Home and Gallery (fixed pages).
    public init?(builtIn template: FolderTemplates.TemplateID, source: FolderTypeSource = .fixed) {
        guard let preset = FolderTemplates.builtInPreset(for: template) else { return nil }
        self.init(template: template, folderTypeSource: source, preset: preset)
    }

    /// The folder type shown in Properties ▸ Customize (Downloads reports General items).
    public var folderType: FolderType { template.folderType }

    // MARK: B.4.1 field names

    /// The layout (B.4.1 `layout`).
    public var layout: ViewLayout {
        get { preset.layout }
        set { preset.layout = newValue }
    }

    /// The icon size, 16–256 pt (B.4.1 `iconSize`).
    public var iconSize: Double {
        get { preset.iconSize }
        set { preset.iconSize = Self.clampedIconSize(newValue) }
    }

    /// The sort keys, 1–3 (B.4.1 `sort`).
    public var sort: [SortDescriptor] {
        get { preset.sort }
        set { preset.sort = newValue; preset.normalize() }
    }

    /// The group key; `nil` = (None) (B.4.1 `groupBy`). A different key starts with its own
    /// bucket kind (``groupBucketKind`` is reset).
    public var groupBy: PropertyKey? {
        get { preset.groupBy }
        set {
            if newValue != preset.groupBy { preset.groupBucketKind = nil }
            preset.groupBy = newValue
        }
    }

    /// The bucket kind of the grouping when it differs from the group key's own kind (Arrange By
    /// ▸ Month / Day of a Pictures library, DEV-110); `nil` = the key's kind. Ignored (kept
    /// `nil`) while nothing is grouped.
    public var groupBucketKind: BucketKind? {
        get { preset.groupBucketKind }
        set { preset.groupBucketKind = preset.groupBy == nil ? nil : newValue }
    }

    /// Groups by `key` with `bucketKind` (`nil` = the key's own kind) in one step.
    public mutating func setGrouping(by key: PropertyKey?, bucketKind: BucketKind? = nil) {
        preset.groupBy = key
        preset.groupBucketKind = key == nil ? nil : bucketKind
    }

    /// The group order (B.4.1 `groupAscending`).
    public var groupAscending: Bool {
        get { preset.groupAscending }
        set { preset.groupAscending = newValue }
    }

    /// The Details columns, Name first (B.4.1 `columns`).
    public var columns: [ColumnSetting] {
        get { preset.columns }
        set { preset.columns = newValue; preset.normalize() }
    }

    /// B.4.1 `showIconPreview`.
    public var showIconPreview: Bool {
        get { preset.showIconPreview }
        set { preset.showIconPreview = newValue }
    }

    /// B.4.1 `showItemInfo`.
    public var showItemInfo: Bool {
        get { preset.showItemInfo }
        set { preset.showItemInfo = newValue }
    }

    /// B.4.1 `labelPosition`.
    public var labelPosition: LabelPosition {
        get { preset.labelPosition }
        set { preset.labelPosition = newValue }
    }

    /// B.4.1 `gridSpacing` (0.5–2.0).
    public var gridSpacing: Double {
        get { preset.gridSpacing }
        set { preset.gridSpacing = newValue; preset.normalize() }
    }

    /// B.4.1 `background`.
    public var background: Background {
        get { preset.background }
        set { preset.background = newValue }
    }

    /// B.4.1 `detailsIconSize` (16 or 32).
    public var detailsIconSize: Int {
        get { preset.detailsIconSize }
        set { preset.detailsIconSize = newValue; preset.normalize() }
    }

    /// B.4.1 `calculateFolderSizes` (`nil` = the global setting).
    public var calculateFolderSizes: Bool? {
        get { preset.calculateFolderSizes }
        set { preset.calculateFolderSizes = newValue }
    }

    // MARK: Layout changes

    /// Chooses a layout from a menu: icon layouts get their preset size (VIEW-011).
    public mutating func setLayout(_ layout: ViewLayout) {
        preset.layout = layout
        if layout.isIconLayout { preset.iconSize = Self.presetIconSize(for: layout) }
    }

    /// The layout checked in the View menu: for icon layouts the band that contains `iconSize`.
    public var checkedLayout: ViewLayout {
        layout.isIconLayout ? Self.iconLayout(forIconSize: iconSize) : layout
    }

    // MARK: Column editing (VIEW-021, VIEW-024)

    /// Adds a column after the last one (checking it in the header menu), unless present.
    public mutating func addColumn(_ key: PropertyKey, width: Double) {
        guard !preset.columns.contains(where: { $0.key == key }) else { return }
        preset.columns.append(ColumnSetting(key, width: width))
    }

    /// Removes a column; Name can never be removed.
    public mutating func removeColumn(_ key: PropertyKey) {
        guard key != .name else { return }
        preset.columns.removeAll { $0.key == key }
    }

    /// Moves a column by `offset` positions (Move Column Left/Right). Name stays first and no
    /// column can move before it. Returns whether the column moved.
    @discardableResult
    public mutating func moveColumn(_ key: PropertyKey, by offset: Int) -> Bool {
        guard key != .name, let index = preset.columns.firstIndex(where: { $0.key == key }) else { return false }
        let target = min(max(index + offset, 1), preset.columns.count - 1)
        guard target != index else { return false }
        let column = preset.columns.remove(at: index)
        preset.columns.insert(column, at: target)
        return true
    }

    /// Sets a column's width (clamped to 20–2,000 pt).
    public mutating func setWidth(_ width: Double, forColumn key: PropertyKey) {
        guard let index = preset.columns.firstIndex(where: { $0.key == key }) else { return }
        preset.columns[index].width = width
    }

    // MARK: Icon sizes (VIEW-011, B.4.1)

    /// The accepted icon size range.
    public static let iconSizeRange: ClosedRange<Double> = 16...256

    /// The continuous-zoom steps in points.
    public static let zoomSteps: [Double] = [16, 20, 24, 32, 40, 48, 56, 64, 72, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240, 256]

    /// The size a layout gets when it is chosen from a menu: 256 / 96 / 48 / 16 for the icon
    /// layouts; non-icon layouts keep a Medium-sized icon value for when they switch back.
    public static func presetIconSize(for layout: ViewLayout) -> Double {
        switch layout {
        case .extraLargeIcons: 256
        case .largeIcons: 96
        case .mediumIcons: 48
        case .smallIcons: 16
        case .list, .details, .tiles, .content: 48
        }
    }

    /// The icon layout whose band contains `size`: Small < 32, Medium 32–72, Large 80–176 (sizes
    /// between the bands belong to the lower one), Extra large ≥ 192 (B.4.1).
    public static func iconLayout(forIconSize size: Double) -> ViewLayout {
        let size = clampedIconSize(size)
        if size < 32 { return .smallIcons }
        if size < 80 { return .mediumIcons }
        if size < 192 { return .largeIcons }
        return .extraLargeIcons
    }

    static func clampedIconSize(_ size: Double) -> Double {
        guard size.isFinite else { return 48 }
        return min(max(size, iconSizeRange.lowerBound), iconSizeRange.upperBound)
    }

    /// The layouts beyond the zoom ends: zooming out below 16 pt walks List → Details → Tiles →
    /// Content; zooming in from Content walks back to Small icons (VIEW-011).
    public static let zoomOutLayouts: [ViewLayout] = [.list, .details, .tiles, .content]

    /// The result of one zoom step, or `nil` when the step is not possible (zoom in at 256 pt,
    /// zoom out in Content).
    public static func zoom(from layout: ViewLayout, iconSize: Double, zoomIn: Bool) -> (layout: ViewLayout, iconSize: Double)? {
        if layout.isIconLayout {
            let size = clampedIconSize(iconSize)
            if zoomIn {
                guard let next = zoomSteps.first(where: { $0 > size }) else { return nil }
                return (iconLayout(forIconSize: next), next)
            }
            if let previous = zoomSteps.last(where: { $0 < size }) {
                return (iconLayout(forIconSize: previous), previous)
            }
            return (.list, size)
        }
        guard let index = zoomOutLayouts.firstIndex(of: layout) else { return nil }
        if zoomIn {
            if index == 0 { return (.smallIcons, 16) }
            return (zoomOutLayouts[index - 1], iconSize)
        }
        guard index + 1 < zoomOutLayouts.count else { return nil }
        return (zoomOutLayouts[index + 1], iconSize)
    }

    /// ⌘0: the preset size of the checked icon layout; `nil` (disabled) in List, Details, Tiles and
    /// Content (D-65).
    public static func actualSize(for layout: ViewLayout, iconSize: Double) -> Double? {
        guard layout.isIconLayout else { return nil }
        return presetIconSize(for: iconLayout(forIconSize: iconSize))
    }

    // MARK: Codable

    private enum CodingKeys: String, CodingKey {
        case template, folderTypeSource, preset, collapsedGroups, pinned, expandedFolders, folderPicture, lastUsed
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            template: try c.decode(FolderTemplates.TemplateID.self, forKey: .template),
            folderTypeSource: try c.decodeIfPresent(FolderTypeSource.self, forKey: .folderTypeSource) ?? .detected,
            preset: try c.decode(Preset.self, forKey: .preset),
            collapsedGroups: try c.decodeIfPresent(Set<String>.self, forKey: .collapsedGroups) ?? [],
            pinned: try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false,
            expandedFolders: try c.decodeIfPresent([ExpandedEntry].self, forKey: .expandedFolders) ?? [],
            folderPicture: try c.decodeIfPresent(StoredBookmark.self, forKey: .folderPicture),
            lastUsed: try c.decodeIfPresent(Date.self, forKey: .lastUsed)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(template, forKey: .template)
        try c.encode(folderTypeSource, forKey: .folderTypeSource)
        try c.encode(preset, forKey: .preset)
        if !collapsedGroups.isEmpty { try c.encode(collapsedGroups.sorted(), forKey: .collapsedGroups) }
        if pinned { try c.encode(pinned, forKey: .pinned) }
        if !expandedFolders.isEmpty { try c.encode(expandedFolders, forKey: .expandedFolders) }
        try c.encodeIfPresent(folderPicture, forKey: .folderPicture)
        try c.encodeIfPresent(lastUsed, forKey: .lastUsed)
    }
}
