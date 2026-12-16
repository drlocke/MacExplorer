import CoreGraphics
import Foundation

/// How the items of a collection layout flow.
nonisolated enum GridFlow: Hashable, Sendable {
    /// Left to right, then wrapping to the next row; vertical scrolling (icons, Small icons,
    /// Tiles, Content).
    case rows
    /// Top to bottom in columns; horizontal scrolling (List, VIEW-006).
    case columns
}

/// The padding around the items of a collection layout.
nonisolated struct GridInsets: Hashable, Sendable {
    var top: CGFloat
    var left: CGFloat
    var bottom: CGFloat
    var right: CGFloat

    /// Equal padding on every side.
    init(all value: CGFloat) {
        self.init(top: value, left: value, bottom: value, right: value)
    }

    /// Padding per side.
    init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }
}

/// The sizes of a collection layout, computed from the view settings by ``GridPresentation``.
nonisolated struct GridMetrics: Hashable, Sendable {
    /// The flow.
    var flow: GridFlow
    /// The item size. Rows flow: every cell (the width grows to the available width with
    /// ``fillsWidth``). Columns flow: the row height, and the narrowest column.
    var itemSize: CGSize
    /// The gap between items of a row (rows flow) or between columns (columns flow).
    var interitemSpacing: CGFloat
    /// The gap between rows.
    var lineSpacing: CGFloat
    /// The padding around everything.
    var insets: GridInsets
    /// The height of a group header (VIEW-051).
    var headerHeight: CGFloat
    /// The gap between a header and its items.
    var headerSpacing: CGFloat
    /// The gap between two groups.
    var sectionSpacing: CGFloat
    /// Rows flow: the single column spans the available width (Content, VIEW-009).
    var fillsWidth: Bool
    /// Columns flow: the widest column (VIEW-006: 360 pt).
    var maximumColumnWidth: CGFloat
    /// Rows flow: the extra leading and trailing inset of group headers inside ``insets`` (the
    /// full-width Content rows keep their headers aligned with the row contents).
    var headerHorizontalInset: CGFloat

    /// Metrics; the defaults are those of a plain grid.
    init(flow: GridFlow = .rows, itemSize: CGSize, interitemSpacing: CGFloat = 12, lineSpacing: CGFloat = 12, insets: GridInsets = GridInsets(all: 12),
         headerHeight: CGFloat = 26, headerSpacing: CGFloat = 4, sectionSpacing: CGFloat = 12, fillsWidth: Bool = false,
         maximumColumnWidth: CGFloat = 360, headerHorizontalInset: CGFloat = 0) {
        self.flow = flow
        self.itemSize = itemSize
        self.interitemSpacing = interitemSpacing
        self.lineSpacing = lineSpacing
        self.insets = insets
        self.headerHeight = headerHeight
        self.headerSpacing = headerSpacing
        self.sectionSpacing = sectionSpacing
        self.fillsWidth = fillsWidth
        self.maximumColumnWidth = maximumColumnWidth
        self.headerHorizontalInset = headerHorizontalInset
    }
}

/// One section of a collection layout: a group (with its header) or all items (ungrouped).
nonisolated struct GridSectionSpec: Hashable, Sendable {
    /// The section has a group header.
    var hasHeader: Bool
    /// The items shown (0 for a collapsed group).
    var itemCount: Int
    /// Columns flow: the width the header needs (chevron, "Label (count)"); the section is at
    /// least as wide.
    var headerWidth: CGFloat

    /// A section.
    init(hasHeader: Bool, itemCount: Int, headerWidth: CGFloat = 0) {
        self.hasHeader = hasHeader
        self.itemCount = itemCount
        self.headerWidth = headerWidth
    }
}

/// The position of an item: its section and its index in the section.
nonisolated struct GridPosition: Hashable, Sendable, Comparable {
    var section: Int
    var item: Int

    static func < (lhs: GridPosition, rhs: GridPosition) -> Bool {
        (lhs.section, lhs.item) < (rhs.section, rhs.item)
    }
}

/// A keyboard stop of a collection layout: an item or a group header (VIEW-051).
nonisolated enum GridStop: Hashable, Sendable {
    case item(GridPosition)
    case header(Int)
}

/// The geometry of a collection layout for one viewport: frames of items and group headers,
/// hit testing, the items a rectangle intersects and the layout-aware keyboard neighbours
/// (VIEW-184). Pure arithmetic — nothing is precomputed per item, so a 100 000-item folder costs
/// only its visible items (VIEW-205).
///
/// - Rows flow: the items of each section fill rows left to right with the fixed item size;
///   the number of items per row follows the width (at least one). Headers span the width above
///   their items.
/// - Columns flow (List): the items of each section fill columns top to bottom; the number of
///   rows follows the height; each column is as wide as its widest item, between the item width
///   and ``GridMetrics/maximumColumnWidth``; every section starts a new column with its header
///   above its columns (VIEW-057).
nonisolated struct GridGeometry: Sendable {
    /// The metrics.
    let metrics: GridMetrics
    /// The visible size the layout was computed for.
    let viewport: CGSize
    /// The sections.
    let sections: [GridSectionSpec]
    /// The size of all content.
    private(set) var contentSize: CGSize = .zero

    // Rows flow.
    /// The items per row (rows flow).
    private(set) var itemsPerRow = 1
    /// The width of every item (rows flow).
    private(set) var itemWidth: CGFloat = 0
    private var headerTop: [CGFloat] = []
    private var itemsTop: [CGFloat] = []
    private var sectionBottom: [CGFloat] = []

    // Columns flow.
    private var rowsPerColumnBySection: [Int] = []
    private var sectionLeft: [CGFloat] = []
    private var sectionWidth: [CGFloat] = []
    private var columnLeft: [[CGFloat]] = []
    private var columnWidths: [[CGFloat]] = []

    /// A geometry.
    ///
    /// - Parameters:
    ///   - sections: the sections in display order.
    ///   - metrics: the sizes.
    ///   - viewport: the visible size (the width decides the items per row, the height the rows
    ///     per column).
    ///   - itemWidths: columns flow only: the width each item needs, per section (`nil` = the
    ///     item width).
    init(sections: [GridSectionSpec], metrics: GridMetrics, viewport: CGSize, itemWidths: ((Int) -> [CGFloat]?)? = nil) {
        self.sections = sections
        self.metrics = metrics
        self.viewport = CGSize(width: max(1, viewport.width), height: max(1, viewport.height))
        switch metrics.flow {
        case .rows: layOutRows()
        case .columns: layOutColumns(itemWidths: itemWidths)
        }
    }

    // MARK: Rows flow

    private mutating func layOutRows() {
        let insets = metrics.insets
        let available = max(1, viewport.width - insets.left - insets.right)
        if metrics.fillsWidth {
            itemWidth = max(metrics.itemSize.width, available)
            itemsPerRow = 1
        } else {
            itemWidth = metrics.itemSize.width
            itemsPerRow = max(1, Int(((available + metrics.interitemSpacing) / (itemWidth + metrics.interitemSpacing)).rounded(.down)))
        }
        var y = insets.top
        headerTop = []
        itemsTop = []
        sectionBottom = []
        headerTop.reserveCapacity(sections.count)
        for (index, section) in sections.enumerated() {
            headerTop.append(y)
            if section.hasHeader { y += metrics.headerHeight + metrics.headerSpacing }
            itemsTop.append(y)
            let rows = rowCount(ofSection: index)
            if rows > 0 { y += CGFloat(rows) * metrics.itemSize.height + CGFloat(rows - 1) * metrics.lineSpacing }
            sectionBottom.append(y)
            if index < sections.count - 1 { y += metrics.sectionSpacing }
        }
        let width = max(viewport.width, insets.left + itemWidth + insets.right)
        contentSize = CGSize(width: width, height: y + insets.bottom)
    }

    /// The rows of a section (rows flow) or its columns (columns flow).
    func rowCount(ofSection section: Int) -> Int {
        guard sections.indices.contains(section) else { return 0 }
        let count = sections[section].itemCount
        switch metrics.flow {
        case .rows: return count == 0 ? 0 : (count + itemsPerRow - 1) / itemsPerRow
        case .columns: return rowsPerColumn(ofSection: section) == 0 ? 0 : min(count, rowsPerColumn(ofSection: section))
        }
    }

    /// The columns of a section: the items per row (rows flow) or the number of columns (columns flow).
    func columnCount(ofSection section: Int) -> Int {
        guard sections.indices.contains(section) else { return 0 }
        switch metrics.flow {
        case .rows: return min(itemsPerRow, max(sections[section].itemCount, 0))
        case .columns: return columnWidths.indices.contains(section) ? columnWidths[section].count : 0
        }
    }

    // MARK: Columns flow

    private mutating func layOutColumns(itemWidths: ((Int) -> [CGFloat]?)?) {
        let insets = metrics.insets
        let rowPitch = metrics.itemSize.height + metrics.lineSpacing
        var x = insets.left
        rowsPerColumnBySection = []
        sectionLeft = []
        sectionWidth = []
        columnLeft = []
        columnWidths = []
        for (index, section) in sections.enumerated() {
            let top = insets.top + (section.hasHeader ? metrics.headerHeight + metrics.headerSpacing : 0)
            let usable = viewport.height - insets.bottom - top
            let rows = max(1, Int(((usable + metrics.lineSpacing) / rowPitch).rounded(.down)))
            rowsPerColumnBySection.append(rows)
            let count = section.itemCount
            let columns = count == 0 ? 0 : (count + rows - 1) / rows
            let widths = itemWidths?(index)
            var lefts: [CGFloat] = []
            var sizes: [CGFloat] = []
            lefts.reserveCapacity(columns)
            sizes.reserveCapacity(columns)
            var columnX = x
            for column in 0..<columns {
                let start = column * rows
                let end = min(count, start + rows)
                var widest = metrics.itemSize.width
                if let widths, widths.count >= end {
                    for item in start..<end where widths[item] > widest { widest = widths[item] }
                }
                let width = min(max(widest, metrics.itemSize.width), max(metrics.itemSize.width, metrics.maximumColumnWidth)).rounded(.up)
                lefts.append(columnX)
                sizes.append(width)
                columnX += width + metrics.interitemSpacing
            }
            let itemsWidth = columns == 0 ? 0 : columnX - metrics.interitemSpacing - x
            let width = max(itemsWidth, section.hasHeader || columns == 0 ? section.headerWidth : 0)
            sectionLeft.append(x)
            sectionWidth.append(width)
            columnLeft.append(lefts)
            columnWidths.append(sizes)
            x += width
            if index < sections.count - 1 { x += metrics.sectionSpacing }
        }
        contentSize = CGSize(width: max(x + insets.right, viewport.width), height: viewport.height)
    }

    /// The rows of every column of a section (columns flow).
    func rowsPerColumn(ofSection section: Int) -> Int {
        rowsPerColumnBySection.indices.contains(section) ? rowsPerColumnBySection[section] : 0
    }

    private func itemsTopInColumns(_ section: Int) -> CGFloat {
        metrics.insets.top + (sections[section].hasHeader ? metrics.headerHeight + metrics.headerSpacing : 0)
    }

    // MARK: Frames

    /// The frame of an item, `nil` for positions that do not exist.
    func frame(of position: GridPosition) -> CGRect? {
        guard sections.indices.contains(position.section), position.item >= 0, position.item < sections[position.section].itemCount else { return nil }
        switch metrics.flow {
        case .rows:
            let row = position.item / itemsPerRow
            let column = position.item % itemsPerRow
            let x = metrics.insets.left + CGFloat(column) * (itemWidth + metrics.interitemSpacing)
            let y = itemsTop[position.section] + CGFloat(row) * (metrics.itemSize.height + metrics.lineSpacing)
            return CGRect(x: x, y: y, width: itemWidth, height: metrics.itemSize.height)
        case .columns:
            let rows = rowsPerColumn(ofSection: position.section)
            let column = position.item / rows
            let row = position.item % rows
            let y = itemsTopInColumns(position.section) + CGFloat(row) * (metrics.itemSize.height + metrics.lineSpacing)
            return CGRect(x: columnLeft[position.section][column], y: y, width: columnWidths[position.section][column], height: metrics.itemSize.height)
        }
    }

    /// The frame of a section's header, `nil` without a header.
    func headerFrame(ofSection section: Int) -> CGRect? {
        guard sections.indices.contains(section), sections[section].hasHeader else { return nil }
        switch metrics.flow {
        case .rows:
            let inset = metrics.headerHorizontalInset
            let width = max(1, contentSize.width - metrics.insets.left - metrics.insets.right - 2 * inset)
            return CGRect(x: metrics.insets.left + inset, y: headerTop[section], width: width, height: metrics.headerHeight)
        case .columns:
            return CGRect(x: sectionLeft[section], y: metrics.insets.top, width: max(sectionWidth[section], 1), height: metrics.headerHeight)
        }
    }

    /// The bounds of a whole section (header and items).
    func sectionFrame(_ section: Int) -> CGRect? {
        guard sections.indices.contains(section) else { return nil }
        switch metrics.flow {
        case .rows:
            return CGRect(x: 0, y: headerTop[section], width: contentSize.width, height: max(0, sectionBottom[section] - headerTop[section]))
        case .columns:
            return CGRect(x: sectionLeft[section], y: 0, width: sectionWidth[section], height: contentSize.height)
        }
    }

    // MARK: Queries

    /// The sections whose area intersects `rect`.
    func sections(intersecting rect: CGRect) -> Range<Int> {
        guard !sections.isEmpty else { return 0..<0 }
        switch metrics.flow {
        case .rows:
            let first = firstIndex(in: sectionBottom) { $0 >= rect.minY }
            var last = first
            while last < sections.count, headerTop[last] <= rect.maxY { last += 1 }
            return first..<max(first, last)
        case .columns:
            let ends = zip(sectionLeft, sectionWidth).map { $0 + $1 }
            let first = firstIndex(in: ends) { $0 >= rect.minX }
            var last = first
            while last < sections.count, sectionLeft[last] <= rect.maxX { last += 1 }
            return first..<max(first, last)
        }
    }

    /// The items whose frames intersect `rect`, in display order.
    func positions(intersecting rect: CGRect) -> [GridPosition] {
        guard !rect.isNull, !rect.isEmpty || rect.width > 0 || rect.height > 0 else { return [] }
        var result: [GridPosition] = []
        for section in sections(intersecting: rect) {
            let count = sections[section].itemCount
            guard count > 0 else { continue }
            switch metrics.flow {
            case .rows:
                let pitch = metrics.itemSize.height + metrics.lineSpacing
                let top = itemsTop[section]
                let firstRow = max(0, Int(((rect.minY - top) / pitch).rounded(.down)))
                let lastRow = min(rowCount(ofSection: section) - 1, Int(((rect.maxY - top) / pitch).rounded(.down)))
                guard firstRow <= lastRow else { continue }
                let columnPitch = itemWidth + metrics.interitemSpacing
                let firstColumn = max(0, Int(((rect.minX - metrics.insets.left) / columnPitch).rounded(.down)))
                let lastColumn = min(itemsPerRow - 1, Int(((rect.maxX - metrics.insets.left) / columnPitch).rounded(.down)))
                guard firstColumn <= lastColumn else { continue }
                for row in firstRow...lastRow {
                    for column in firstColumn...lastColumn {
                        let item = row * itemsPerRow + column
                        guard item < count else { break }
                        let position = GridPosition(section: section, item: item)
                        if let frame = frame(of: position), frame.intersects(rect) { result.append(position) }
                    }
                }
            case .columns:
                let rows = rowsPerColumn(ofSection: section)
                let lefts = columnLeft[section]
                let widths = columnWidths[section]
                let ends = zip(lefts, widths).map { $0 + $1 }
                var column = firstIndex(in: ends) { $0 >= rect.minX }
                let pitch = metrics.itemSize.height + metrics.lineSpacing
                let top = itemsTopInColumns(section)
                let firstRow = max(0, Int(((rect.minY - top) / pitch).rounded(.down)))
                let lastRow = min(rows - 1, Int(((rect.maxY - top) / pitch).rounded(.down)))
                guard firstRow <= lastRow else { continue }
                while column < lefts.count, lefts[column] <= rect.maxX {
                    for row in firstRow...lastRow {
                        let item = column * rows + row
                        guard item < count else { break }
                        let position = GridPosition(section: section, item: item)
                        if let frame = frame(of: position), frame.intersects(rect) { result.append(position) }
                    }
                    column += 1
                }
            }
        }
        return result
    }

    /// The headers whose frames intersect `rect`.
    func headers(intersecting rect: CGRect) -> [Int] {
        sections(intersecting: rect).filter { section in headerFrame(ofSection: section).map { $0.intersects(rect) } ?? false }
    }

    /// The item whose frame contains `point`, `nil` over spacing and empty space.
    func position(at point: CGPoint) -> GridPosition? {
        let probe = CGRect(x: point.x, y: point.y, width: 0.01, height: 0.01)
        return positions(intersecting: probe).first { frame(of: $0)?.contains(point) ?? false }
    }

    /// The header whose frame contains `point`.
    func header(at point: CGPoint) -> Int? {
        let probe = CGRect(x: point.x, y: point.y, width: 0.01, height: 0.01)
        return headers(intersecting: probe).first { headerFrame(ofSection: $0)?.contains(point) ?? false }
    }

    /// The number of items.
    var itemCount: Int { sections.reduce(0) { $0 + $1.itemCount } }

    /// The row (rows flow) and column of an item in its section.
    func rowAndColumn(of position: GridPosition) -> (row: Int, column: Int)? {
        guard sections.indices.contains(position.section), position.item >= 0, position.item < sections[position.section].itemCount else { return nil }
        switch metrics.flow {
        case .rows: return (position.item / itemsPerRow, position.item % itemsPerRow)
        case .columns:
            let rows = rowsPerColumn(ofSection: position.section)
            return (position.item % rows, position.item / rows)
        }
    }

    /// The page size of PgUp/PgDn for a visible rectangle: the rows that fit (rows flow) or the
    /// columns that are fully visible (columns flow), at least 1.
    func pageSize(visibleRect: CGRect) -> Int {
        switch metrics.flow {
        case .rows:
            let pitch = metrics.itemSize.height + metrics.lineSpacing
            return max(1, Int((visibleRect.height / max(1, pitch)).rounded(.down)))
        case .columns:
            var fully = 0
            for section in sections(intersecting: visibleRect) {
                for (left, width) in zip(columnLeft[section], columnWidths[section]) where left >= visibleRect.minX - 0.5 && left + width <= visibleRect.maxX + 0.5 {
                    fully += 1
                }
            }
            return max(1, fully)
        }
    }

    private func firstIndex(in sorted: [CGFloat], where predicate: (CGFloat) -> Bool) -> Int {
        var low = 0, high = sorted.count
        while low < high {
            let middle = (low + high) / 2
            if predicate(sorted[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }

    // MARK: Keyboard neighbours (VIEW-184, VIEW-051, VIEW-057)

    /// The first item.
    var firstPosition: GridPosition? {
        sections.firstIndex { $0.itemCount > 0 }.map { GridPosition(section: $0, item: 0) }
    }

    /// The last item.
    var lastPosition: GridPosition? {
        sections.lastIndex { $0.itemCount > 0 }.map { GridPosition(section: $0, item: sections[$0].itemCount - 1) }
    }

    private func nextSectionWithItems(after section: Int) -> Int? {
        var index = section + 1
        while index < sections.count {
            if sections[index].itemCount > 0 { return index }
            index += 1
        }
        return nil
    }

    private func previousSectionWithItems(before section: Int) -> Int? {
        var index = section - 1
        while index >= 0 {
            if sections[index].itemCount > 0 { return index }
            index -= 1
        }
        return nil
    }

    /// The stop a keyboard move reaches from `current`.
    ///
    /// Rows flow: ←/→ move in reading order across rows and groups; ↑/↓ move one row in the same
    /// column (to the last item of a shorter row), from a group's last row to the next group's
    /// first row and from its first row up to its header. Columns flow: ↑/↓ stay in the column
    /// (the top row goes up to the header), ←/→ go to the same row of the neighbouring column
    /// (the last item of a shorter column), across groups. Home/End reach the first/last item;
    /// PgUp/PgDn move by `pageSize` rows (rows flow) or columns (columns flow). Headers are
    /// reached with ↑ only; ↓ from a header goes to the group's first item (or the next group's).
    func stop(from current: GridStop?, move: ItemMove, pageSize: Int) -> GridStop? {
        guard let first = firstPosition, let last = lastPosition else {
            // Only collapsed groups: headers are the only stops.
            guard case .header(let section)? = current else { return sections.firstIndex(where: \.hasHeader).map(GridStop.header) }
            switch move {
            case .up, .left, .pageUp: return section > 0 ? .header(section - 1) : nil
            case .down, .right, .pageDown: return section + 1 < sections.count ? .header(section + 1) : nil
            case .home: return sections.firstIndex(where: \.hasHeader).map(GridStop.header)
            case .end: return sections.lastIndex(where: \.hasHeader).map(GridStop.header)
            }
        }
        switch move {
        case .home: return .item(first)
        case .end: return .item(last)
        default: break
        }
        switch current {
        case nil:
            return .item(first)
        case .header(let section)?:
            return stop(fromHeader: section, move: move, pageSize: pageSize)
        case .item(let position)?:
            guard sections.indices.contains(position.section), position.item < sections[position.section].itemCount else { return .item(first) }
            switch metrics.flow {
            case .rows: return rowsStop(from: position, move: move, pageSize: pageSize, last: last)
            case .columns: return columnsStop(from: position, move: move, pageSize: pageSize, first: first, last: last)
            }
        }
    }

    private func stop(fromHeader section: Int, move: ItemMove, pageSize: Int) -> GridStop? {
        switch move {
        case .down, .pageDown:
            if sections.indices.contains(section), sections[section].itemCount > 0 { return .item(GridPosition(section: section, item: 0)) }
            return nextSectionWithItems(after: section).map { .item(GridPosition(section: $0, item: 0)) }
        case .up, .pageUp:
            guard metrics.flow == .rows, section > 0 else { return nil }
            let previous = section - 1
            if sections[previous].itemCount > 0 { return .item(GridPosition(section: previous, item: sections[previous].itemCount - 1)) }
            return sections[previous].hasHeader ? .header(previous) : nil
        case .left, .right, .home, .end:
            return nil
        }
    }

    private func rowsStop(from position: GridPosition, move: ItemMove, pageSize: Int, last: GridPosition) -> GridStop? {
        let section = position.section
        let count = sections[section].itemCount
        let perRow = itemsPerRow
        let column = position.item % perRow
        let row = position.item / perRow
        switch move {
        case .right:
            if position.item + 1 < count { return .item(GridPosition(section: section, item: position.item + 1)) }
            return nextSectionWithItems(after: section).map { .item(GridPosition(section: $0, item: 0)) }
        case .left:
            if position.item > 0 { return .item(GridPosition(section: section, item: position.item - 1)) }
            return previousSectionWithItems(before: section).map { .item(GridPosition(section: $0, item: sections[$0].itemCount - 1)) }
        case .down:
            if position.item + perRow < count { return .item(GridPosition(section: section, item: position.item + perRow)) }
            if row < rowCount(ofSection: section) - 1 { return .item(GridPosition(section: section, item: count - 1)) }
            guard let next = nextSectionWithItems(after: section) else { return nil }
            return .item(GridPosition(section: next, item: min(column, sections[next].itemCount - 1)))
        case .up:
            if row > 0 { return .item(GridPosition(section: section, item: position.item - perRow)) }
            if sections[section].hasHeader { return .header(section) }
            guard let previous = previousSectionWithItems(before: section) else { return nil }
            let previousCount = sections[previous].itemCount
            let lastRowStart = ((previousCount - 1) / perRow) * perRow
            return .item(GridPosition(section: previous, item: min(lastRowStart + column, previousCount - 1)))
        case .pageDown, .pageUp:
            let rowsBefore = (0..<section).reduce(0) { $0 + rowCount(ofSection: $1) }
            let target = rowsBefore + row + (move == .pageDown ? max(1, pageSize) : -max(1, pageSize))
            if target < 0 { return firstPosition.map(GridStop.item) }
            var remaining = target
            for index in sections.indices {
                let rows = rowCount(ofSection: index)
                if remaining < rows {
                    let item = min(remaining * perRow + column, sections[index].itemCount - 1)
                    return .item(GridPosition(section: index, item: item))
                }
                remaining -= rows
            }
            return .item(last)
        case .home, .end:
            return nil
        }
    }

    private func columnsStop(from position: GridPosition, move: ItemMove, pageSize: Int, first: GridPosition, last: GridPosition) -> GridStop? {
        let section = position.section
        let count = sections[section].itemCount
        let rows = rowsPerColumn(ofSection: section)
        let row = position.item % rows
        let column = position.item / rows
        switch move {
        case .down:
            guard row < rows - 1, position.item + 1 < count else { return nil }
            return .item(GridPosition(section: section, item: position.item + 1))
        case .up:
            if row > 0 { return .item(GridPosition(section: section, item: position.item - 1)) }
            return sections[section].hasHeader ? .header(section) : nil
        case .right:
            if position.item + rows < count { return .item(GridPosition(section: section, item: position.item + rows)) }
            if column + 1 < columnCount(ofSection: section) { return .item(GridPosition(section: section, item: count - 1)) }
            guard let next = nextSectionWithItems(after: section) else { return nil }
            let nextRows = rowsPerColumn(ofSection: next)
            return .item(GridPosition(section: next, item: min(row, min(nextRows, sections[next].itemCount) - 1)))
        case .left:
            if position.item - rows >= 0 { return .item(GridPosition(section: section, item: position.item - rows)) }
            guard let previous = previousSectionWithItems(before: section) else { return nil }
            let previousRows = rowsPerColumn(ofSection: previous)
            let previousCount = sections[previous].itemCount
            let lastColumnStart = ((previousCount - 1) / previousRows) * previousRows
            return .item(GridPosition(section: previous, item: min(lastColumnStart + row, previousCount - 1)))
        case .pageDown, .pageUp:
            var stop: GridStop = .item(position)
            var moved = false
            for _ in 0..<max(1, pageSize) {
                guard case .item(let current) = stop,
                      let next = columnsStop(from: current, move: move == .pageDown ? .right : .left, pageSize: 1, first: first, last: last) else { break }
                stop = next
                moved = true
            }
            if !moved { return .item(move == .pageDown ? last : first) }
            return stop
        case .home, .end:
            return nil
        }
    }
}
