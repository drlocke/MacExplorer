import CoreGraphics
import ExplorerCore
import Foundation

/// How a Home section presents its entries (PANE-040, PANE-054: fixed per section).
nonisolated enum HomeSectionStyle: Hashable, Sendable {
    /// A grid of folder tiles (Quick access) or cards (Recommended).
    case tiles
    /// A flow of tag chips (MAC-G025).
    case chips
    /// A details list with a column header (Favorites, Recent, Shared; D-28).
    case list
}

/// The input of one section of the geometry.
nonisolated struct HomeSectionSpec: Hashable, Sendable {
    /// The section.
    var id: String
    /// The style.
    var style: HomeSectionStyle
    /// The entries shown (0 while collapsed).
    var itemCount: Int
    /// Whether the section is collapsed (only its header is shown).
    var isCollapsed: Bool
    /// Whether an empty-section hint is shown instead of items.
    var showsHint: Bool
    /// Chips: the width of every chip.
    var chipWidths: [CGFloat] = []
}

/// The sizes of the Home page (they follow the text size).
nonisolated struct HomePageMetrics: Hashable, Sendable {
    /// The margin at the leading and trailing edges.
    var horizontalMargin: CGFloat = 20
    /// The space above the first section.
    var topMargin: CGFloat = 10
    /// The space below the last section.
    var bottomMargin: CGFloat = 20
    /// The height of a section header.
    var headerHeight: CGFloat = 32
    /// The gap between a header and its contents.
    var headerSpacing: CGFloat = 2
    /// The gap between two sections.
    var sectionSpacing: CGFloat = 14
    /// A tile (Tiles metrics, VIEW-008).
    var tileSize = CGSize(width: 260, height: 56)
    /// The gap between tiles.
    var tileSpacing: CGFloat = 8
    /// A chip's height.
    var chipHeight: CGFloat = 28
    /// The gap between chips.
    var chipSpacing: CGFloat = 8
    /// A list row (Details rows, §5.3).
    var rowHeight: CGFloat = 24
    /// The list's column header.
    var listHeaderHeight: CGFloat = 26
    /// The height of an empty-section hint.
    var hintHeight: CGFloat = 26
}

/// The geometry of the Home page for one width (PANE-040): stacked sections, each a header and
/// its contents — a tile grid, a flow of chips or a list with its column header — or the
/// empty-section hint. Pure arithmetic, so hit testing, keyboard moves and tests share it.
nonisolated struct HomePageLayout: Sendable {
    /// One laid-out section.
    struct Section: Sendable {
        /// The input.
        var spec: HomeSectionSpec
        /// The whole section (header and contents).
        var frame: CGRect
        /// The header.
        var headerFrame: CGRect
        /// The contents area below the header (empty while collapsed).
        var contentFrame: CGRect
        /// The list's column header (list sections).
        var listHeaderFrame: CGRect?
        /// The hint (empty sections).
        var hintFrame: CGRect?
        /// The frame of every entry.
        var itemFrames: [CGRect]
        /// Tiles: the tiles per row.
        var columns: Int
    }

    /// The metrics.
    let metrics: HomePageMetrics
    /// The width laid out for.
    let width: CGFloat
    /// The sections.
    private(set) var sections: [Section] = []
    /// The total height.
    private(set) var contentHeight: CGFloat = 0

    /// Lays out `specs` for `width`.
    init(specs: [HomeSectionSpec], width: CGFloat, metrics: HomePageMetrics) {
        self.metrics = metrics
        self.width = max(1, width)
        var y = metrics.topMargin
        let left = metrics.horizontalMargin
        let available = max(80, self.width - 2 * metrics.horizontalMargin)
        for (index, spec) in specs.enumerated() {
            let top = y
            let header = CGRect(x: left, y: y, width: available, height: metrics.headerHeight)
            y += metrics.headerHeight + metrics.headerSpacing
            var frames: [CGRect] = []
            var listHeader: CGRect?
            var hint: CGRect?
            var columns = 1
            let contentTop = y
            if !spec.isCollapsed {
                if spec.showsHint {
                    if spec.style == .list {
                        listHeader = CGRect(x: left, y: y, width: available, height: metrics.listHeaderHeight)
                        y += metrics.listHeaderHeight
                    }
                    hint = CGRect(x: left, y: y, width: available, height: metrics.hintHeight)
                    y += metrics.hintHeight
                } else {
                    switch spec.style {
                    case .tiles:
                        let tileWidth = min(metrics.tileSize.width, available)
                        columns = max(1, Int(((available + metrics.tileSpacing) / (tileWidth + metrics.tileSpacing)).rounded(.down)))
                        for item in 0..<spec.itemCount {
                            let row = item / columns, column = item % columns
                            frames.append(CGRect(x: left + CGFloat(column) * (tileWidth + metrics.tileSpacing),
                                                 y: y + CGFloat(row) * (metrics.tileSize.height + metrics.tileSpacing),
                                                 width: tileWidth, height: metrics.tileSize.height))
                        }
                        let rows = spec.itemCount == 0 ? 0 : (spec.itemCount + columns - 1) / columns
                        if rows > 0 { y += CGFloat(rows) * metrics.tileSize.height + CGFloat(rows - 1) * metrics.tileSpacing }
                    case .chips:
                        var x = left
                        var rowTop = y
                        for item in 0..<spec.itemCount {
                            let chipWidth = min(item < spec.chipWidths.count ? spec.chipWidths[item] : 120, available)
                            if x > left, x + chipWidth > left + available {
                                x = left
                                rowTop += metrics.chipHeight + metrics.chipSpacing
                            }
                            frames.append(CGRect(x: x, y: rowTop, width: chipWidth, height: metrics.chipHeight))
                            x += chipWidth + metrics.chipSpacing
                        }
                        if spec.itemCount > 0 { y = rowTop + metrics.chipHeight }
                        columns = spec.itemCount
                    case .list:
                        listHeader = CGRect(x: left, y: y, width: available, height: metrics.listHeaderHeight)
                        y += metrics.listHeaderHeight
                        for item in 0..<spec.itemCount {
                            frames.append(CGRect(x: left, y: y + CGFloat(item) * metrics.rowHeight, width: available, height: metrics.rowHeight))
                        }
                        y += CGFloat(spec.itemCount) * metrics.rowHeight
                    }
                }
            }
            let content = CGRect(x: left, y: contentTop, width: available, height: max(0, y - contentTop))
            sections.append(Section(spec: spec, frame: CGRect(x: 0, y: top, width: self.width, height: y - top), headerFrame: header,
                                    contentFrame: content, listHeaderFrame: listHeader, hintFrame: hint, itemFrames: frames, columns: columns))
            if index < specs.count - 1 { y += metrics.sectionSpacing }
        }
        contentHeight = y + metrics.bottomMargin
    }

    // MARK: Queries

    /// A position: section index and entry index.
    struct Position: Hashable, Sendable, Comparable {
        var section: Int
        var item: Int

        static func < (lhs: Position, rhs: Position) -> Bool { (lhs.section, lhs.item) < (rhs.section, rhs.item) }
    }

    /// A keyboard stop: an entry or a section header.
    enum Stop: Hashable, Sendable {
        case item(Position)
        case header(Int)
    }

    /// The entry at a point.
    func position(at point: CGPoint) -> Position? {
        for (index, section) in sections.enumerated() where section.contentFrame.contains(point) || section.frame.contains(point) {
            if let item = section.itemFrames.firstIndex(where: { $0.contains(point) }) { return Position(section: index, item: item) }
        }
        return nil
    }

    /// The section whose header contains a point.
    func header(at point: CGPoint) -> Int? {
        sections.firstIndex { $0.headerFrame.contains(point) }
    }

    /// The section whose area contains a point.
    func section(at point: CGPoint) -> Int? {
        sections.firstIndex { $0.frame.contains(point) }
    }

    /// The frame of an entry.
    func frame(of position: Position) -> CGRect? {
        guard sections.indices.contains(position.section), sections[position.section].itemFrames.indices.contains(position.item) else { return nil }
        return sections[position.section].itemFrames[position.item]
    }

    /// The entries whose frames intersect a rectangle, in display order.
    func positions(intersecting rect: CGRect) -> [Position] {
        var result: [Position] = []
        for (index, section) in sections.enumerated() where section.contentFrame.intersects(rect) {
            for (item, frame) in section.itemFrames.enumerated() where frame.intersects(rect) {
                result.append(Position(section: index, item: item))
            }
        }
        return result
    }

    /// The first entry of a section at or after `section`, else its header.
    private func firstStop(atOrAfter section: Int) -> Stop? {
        guard sections.indices.contains(section) else { return nil }
        return sections[section].itemFrames.isEmpty ? .header(section) : .item(Position(section: section, item: 0))
    }

    /// The stop a move reaches (VIEW-184 on Home): ←/→ in reading order within and across
    /// sections (lists do not move sideways), ↑/↓ by row, the first row goes up to its header,
    /// ↓ from a header goes to its first entry (a collapsed or empty section's header to the next
    /// section), the last row goes down to the next section; Home/End reach the first and last
    /// entry; PgUp/PgDn move by `pageRows` rows.
    func stop(from current: Stop?, move: ItemMove, pageRows: Int) -> Stop? {
        let all = allPositions
        switch move {
        case .home: return all.first.map(Stop.item) ?? sections.indices.first.map(Stop.header)
        case .end: return all.last.map(Stop.item) ?? sections.indices.last.map(Stop.header)
        default: break
        }
        guard let current else { return all.first.map(Stop.item) ?? sections.indices.first.map(Stop.header) }
        switch current {
        case .header(let index):
            switch move {
            case .down, .pageDown:
                if let first = sections[index].itemFrames.indices.first { return .item(Position(section: index, item: first)) }
                return index + 1 < sections.count ? .header(index + 1) : nil
            case .up, .pageUp:
                guard index > 0 else { return nil }
                let previous = sections[index - 1]
                if let last = previous.itemFrames.indices.last { return .item(Position(section: index - 1, item: last)) }
                return .header(index - 1)
            case .left, .right, .home, .end:
                return nil
            }
        case .item(let position):
            guard sections.indices.contains(position.section), sections[position.section].itemFrames.indices.contains(position.item) else {
                return all.first.map(Stop.item)
            }
            let section = sections[position.section]
            let isList = section.spec.style == .list
            switch move {
            case .right, .left:
                guard !isList else { return nil }
                guard let index = all.firstIndex(of: position) else { return nil }
                let next = move == .right ? index + 1 : index - 1
                return all.indices.contains(next) ? .item(all[next]) : nil
            case .down:
                if let below = positionBelow(position) { return .item(below) }
                return position.section + 1 < sections.count ? firstStop(atOrAfter: position.section + 1) : nil
            case .up:
                if let above = positionAbove(position) { return .item(above) }
                return .header(position.section)
            case .pageDown, .pageUp:
                var stop: Stop = .item(position)
                for _ in 0..<max(1, pageRows) {
                    guard let next = self.stop(from: stop, move: move == .pageDown ? .down : .up, pageRows: 1) else { break }
                    stop = next
                }
                return stop
            case .home, .end:
                return nil
            }
        }
    }

    /// Every entry position in display order.
    var allPositions: [Position] {
        sections.enumerated().flatMap { index, section in section.itemFrames.indices.map { Position(section: index, item: $0) } }
    }

    private func positionBelow(_ position: Position) -> Position? {
        let section = sections[position.section]
        guard let frame = frame(of: position) else { return nil }
        let candidates = section.itemFrames.enumerated().filter { $0.element.minY > frame.minY + 0.5 }
        guard let nextRowTop = candidates.map(\.element.minY).min() else { return nil }
        let row = candidates.filter { abs($0.element.minY - nextRowTop) < 0.5 }
        let best = row.min { abs($0.element.midX - frame.midX) < abs($1.element.midX - frame.midX) }
        return best.map { Position(section: position.section, item: $0.offset) }
    }

    private func positionAbove(_ position: Position) -> Position? {
        let section = sections[position.section]
        guard let frame = frame(of: position) else { return nil }
        let candidates = section.itemFrames.enumerated().filter { $0.element.minY < frame.minY - 0.5 }
        guard let previousRowTop = candidates.map(\.element.minY).max() else { return nil }
        let row = candidates.filter { abs($0.element.minY - previousRowTop) < 0.5 }
        let best = row.min { abs($0.element.midX - frame.midX) < abs($1.element.midX - frame.midX) }
        return best.map { Position(section: position.section, item: $0.offset) }
    }

    /// The pin insertion index for a point in a tile section: the index of the tile the point
    /// is before (reading order, the tile's left half) among `pinCount` leading pinned tiles.
    func pinInsertionIndex(at point: CGPoint, section index: Int, pinCount: Int) -> Int? {
        guard sections.indices.contains(index), sections[index].spec.style == .tiles, sections[index].frame.contains(point) else { return nil }
        let frames = Array(sections[index].itemFrames.prefix(pinCount))
        guard !frames.isEmpty else { return 0 }
        for (offset, frame) in frames.enumerated() {
            let rowBand = frame.minY - metrics.tileSpacing / 2...frame.maxY + metrics.tileSpacing / 2
            guard rowBand.contains(point.y) else { continue }
            if point.x < frame.midX { return offset }
            let isLastInRow = offset + 1 == frames.count || abs(frames[offset + 1].minY - frame.minY) > 0.5
            if isLastInRow { return offset + 1 }
        }
        return point.y < frames[0].minY ? 0 : frames.count
    }
}
