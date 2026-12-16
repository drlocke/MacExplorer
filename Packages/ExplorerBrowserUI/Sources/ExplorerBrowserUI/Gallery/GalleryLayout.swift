import CoreGraphics
import Foundation

/// The input of one month of the Gallery geometry.
nonisolated struct GallerySectionSpec: Hashable, Sendable {
    /// The section identity (`yyyy-MM`, or `all` for the name order).
    var id: String
    /// Whether the section has a header ("September 2026"); the name order has none.
    var hasHeader: Bool
    /// The aspect ratio (width ÷ height, upright after the EXIF orientation) of every item.
    var aspectRatios: [CGFloat]
}

/// The sizes of the Gallery (PANE-057, PANE-061).
nonisolated struct GalleryMetrics: Hashable, Sendable {
    /// The target row height (`ui.gallery.thumbnailSize`, 80–400 pt).
    var rowHeight: CGFloat = 180
    /// The gap between thumbnails and between rows.
    var spacing: CGFloat = 4
    /// The leading margin.
    var leadingMargin: CGFloat = 16
    /// The trailing margin (room for the timeline scrubber while it shows).
    var trailingMargin: CGFloat = 16
    /// The space above the first section.
    var topMargin: CGFloat = 0
    /// The space below the last row.
    var bottomMargin: CGFloat = 16
    /// The height of a month header.
    var headerHeight: CGFloat = 40
    /// The gap between the last row of a month and the next header.
    var sectionSpacing: CGFloat = 12
    /// The narrowest and widest aspect ratio laid out (panoramas and strips are clamped).
    var aspectRange: ClosedRange<CGFloat> = 0.25...4
}

/// The justified geometry of the Gallery for one width (PANE-057): months stacked from top to
/// bottom, each a header and rows of thumbnails that fill the width exactly while keeping each
/// thumbnail's aspect ratio (a row is scaled down from the target height until it fits; the
/// last row of a month stays at the target height and is not stretched). Right-to-left layouts
/// mirror the rows. Pure arithmetic: hit testing, keyboard moves, sticky headers, the scrubber
/// and the tests share it.
nonisolated struct GalleryLayout: Sendable {
    /// One laid-out row.
    struct Row: Hashable, Sendable {
        /// The items of the row (positions in timeline order).
        var items: Range<Int>
        /// The top edge.
        var minY: CGFloat
        /// The height.
        var height: CGFloat
        /// Whether the row fills the width (the last row of a month may not).
        var isJustified: Bool
    }

    /// One laid-out month.
    struct Section: Hashable, Sendable {
        /// The identity.
        var id: String
        /// The header (zero height without a header).
        var headerFrame: CGRect
        /// The whole section: header and rows.
        var frame: CGRect
        /// The items of the section (positions in timeline order).
        var items: Range<Int>
        /// The rows.
        var rows: [Row]
    }

    /// The metrics.
    let metrics: GalleryMetrics
    /// The width laid out for.
    let width: CGFloat
    /// Whether the rows run right to left.
    let isRightToLeft: Bool
    /// The sections.
    private(set) var sections: [Section] = []
    /// The frame of every item in timeline order.
    private(set) var frames: [CGRect] = []
    /// The section of every item.
    private(set) var sectionOfItem: [Int] = []
    /// The row of every item (index into ``allRows``).
    private(set) var rowOfItem: [Int] = []
    /// Every row in order (sections concatenated).
    private(set) var allRows: [Row] = []
    /// The total height.
    private(set) var contentHeight: CGFloat = 0

    /// An empty layout.
    static let empty = GalleryLayout(sections: [], width: 800, metrics: GalleryMetrics(), isRightToLeft: false)

    /// Lays out `specs` for `width`.
    init(sections specs: [GallerySectionSpec], width: CGFloat, metrics: GalleryMetrics, isRightToLeft: Bool) {
        self.metrics = metrics
        self.width = max(1, width)
        self.isRightToLeft = isRightToLeft
        var y = metrics.topMargin
        var index = 0
        frames.reserveCapacity(specs.reduce(0) { $0 + $1.aspectRatios.count })
        for (sectionIndex, spec) in specs.enumerated() {
            let geometry = layOut(spec, firstItem: index, top: y)
            appendRows(of: geometry, sectionIndex: sectionIndex)
            frames.append(contentsOf: geometry.frames)
            sections.append(geometry.section)
            index += spec.aspectRatios.count
            y = geometry.section.frame.maxY
            if sectionIndex < specs.count - 1 { y += metrics.sectionSpacing }
        }
        contentHeight = (y + metrics.bottomMargin).rounded(.up)
    }

    /// One section laid out at a top edge: its header, rows and the frames of its items.
    private struct SectionGeometry {
        var section: Section
        var frames: [CGRect]
    }

    /// The width rows fill.
    private var available: CGFloat { max(40, width - metrics.leadingMargin - metrics.trailingMargin) }

    /// Lays out one section starting at `top`; its items are `firstItem…` in timeline order.
    private func layOut(_ spec: GallerySectionSpec, firstItem first: Int, top: CGFloat) -> SectionGeometry {
        let available = self.available
        let target = max(1, metrics.rowHeight)
        let spacing = metrics.spacing
        var y = top
        let header = CGRect(x: metrics.leadingMargin, y: y, width: available, height: spec.hasHeader ? metrics.headerHeight : 0)
        if spec.hasHeader { y += metrics.headerHeight }
        var rows: [Row] = []
        var rowStart = 0
        var sum: CGFloat = 0
        let ratios = spec.aspectRatios.map { Self.clamp($0, to: metrics.aspectRange) }
        for (offset, ratio) in ratios.enumerated() {
            sum += ratio
            let count = offset - rowStart + 1
            let widthAtTarget = sum * target + CGFloat(count - 1) * spacing
            guard widthAtTarget >= available else { continue }
            // The row is full: scale it to the available width.
            let height = max(1, (available - CGFloat(count - 1) * spacing) / sum)
            rows.append(Row(items: (first + rowStart)..<(first + offset + 1), minY: y, height: height, isJustified: true))
            y += height + spacing
            rowStart = offset + 1
            sum = 0
        }
        if rowStart < ratios.count {
            rows.append(Row(items: (first + rowStart)..<(first + ratios.count), minY: y, height: target, isJustified: false))
            y += target + spacing
        }
        if !rows.isEmpty { y -= spacing }
        var frames: [CGRect] = []
        frames.reserveCapacity(ratios.count)
        for row in rows {
            var cursor: CGFloat = 0
            let rowTop = row.minY.rounded()
            let rowHeight = max(1, (row.minY + row.height).rounded() - rowTop)
            let last = row.items.upperBound - 1
            for item in row.items {
                // Edges are rounded independently, so the widths add up to the row exactly.
                let ratio = ratios[item - first]
                let position = CGFloat(item - row.items.lowerBound)
                let start = cursor
                cursor += ratio * row.height
                let minX = (metrics.leadingMargin + start + position * spacing).rounded()
                var maxX = (metrics.leadingMargin + cursor + position * spacing).rounded()
                if row.isJustified, item == last { maxX = metrics.leadingMargin + available }
                var frame = CGRect(x: minX, y: rowTop, width: max(1, maxX - minX), height: rowHeight)
                if isRightToLeft { frame.origin.x = width - frame.maxX }
                frames.append(frame)
            }
        }
        let section = Section(id: spec.id, headerFrame: header, frame: CGRect(x: 0, y: top, width: width, height: y - top),
                              items: first..<(first + ratios.count), rows: rows)
        return SectionGeometry(section: section, frames: frames)
    }

    /// Appends a laid-out section's rows to ``allRows`` and records its items' section and rows.
    private mutating func appendRows(of geometry: SectionGeometry, sectionIndex: Int) {
        for row in geometry.section.rows {
            let rowIndex = allRows.count
            allRows.append(row)
            for _ in row.items {
                sectionOfItem.append(sectionIndex)
                rowOfItem.append(rowIndex)
            }
        }
    }

    /// Lays out the sections in `changed` again from their new specs (a loaded thumbnail
    /// corrected an aspect ratio while scrolling, PANE-057). The sections above keep their
    /// geometry and the ones below only move by the height difference, so the cost is that of
    /// the changed sections plus moving the later frames: no aspect ratio is read again. Falls
    /// `false` (nothing changed) when the changes do not keep the sections and their item
    /// counts; the caller lays everything out then.
    @discardableResult
    mutating func relayOut(_ changed: [Int: GallerySectionSpec]) -> Bool {
        guard let first = changed.keys.min(), changed.keys.allSatisfy({ sections.indices.contains($0) }),
              changed.allSatisfy({ sections[$0.key].items.count == $0.value.aspectRatios.count && sections[$0.key].id == $0.value.id }) else { return false }
        var y = sections[first].frame.minY
        var rowStart = 0
        for index in 0..<first { rowStart += sections[index].rows.count }
        let firstRow = rowStart
        // The global index of the section's first row, after and before the change.
        var newRowStart = rowStart
        var oldRowStart = rowStart
        var rows: [Row] = []
        for index in first..<sections.count {
            let old = sections[index]
            var section = old
            if let spec = changed[index] {
                let geometry = layOut(spec, firstItem: old.items.lowerBound, top: y)
                section = geometry.section
                frames.replaceSubrange(old.items, with: geometry.frames)
                for (offset, row) in section.rows.enumerated() {
                    for item in row.items { rowOfItem[item] = newRowStart + offset }
                }
            } else {
                let dy = y - old.frame.minY
                if dy != 0 {
                    section.headerFrame.origin.y += dy
                    section.frame.origin.y += dy
                    for (rowIndex, row) in old.rows.enumerated() {
                        let minY = row.minY + dy
                        section.rows[rowIndex].minY = minY
                        let rowTop = minY.rounded()
                        let rowHeight = max(1, (minY + row.height).rounded() - rowTop)
                        for item in row.items {
                            frames[item].origin.y = rowTop
                            frames[item].size.height = rowHeight
                        }
                    }
                }
                if newRowStart != oldRowStart {
                    let shift = newRowStart - oldRowStart
                    for item in old.items { rowOfItem[item] += shift }
                }
            }
            rows.append(contentsOf: section.rows)
            newRowStart += section.rows.count
            oldRowStart += old.rows.count
            sections[index] = section
            y = section.frame.maxY
            if index < sections.count - 1 { y += metrics.sectionSpacing }
        }
        allRows.replaceSubrange(firstRow..<allRows.count, with: rows)
        contentHeight = (y + metrics.bottomMargin).rounded(.up)
        return true
    }

    private static func clamp(_ value: CGFloat, to range: ClosedRange<CGFloat>) -> CGFloat {
        guard value.isFinite, value > 0 else { return 1 }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    /// The number of items.
    var count: Int { frames.count }

    // MARK: Queries

    /// The item at a point.
    func item(at point: CGPoint) -> Int? {
        guard let row = rowIndex(atY: point.y) else { return nil }
        return allRows[row].items.first { frames[$0].contains(point) }
    }

    /// The row whose band contains `y` (binary search).
    private func rowIndex(atY y: CGFloat) -> Int? {
        var low = 0, high = allRows.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let row = allRows[middle]
            if y < row.minY { high = middle - 1 } else if y >= row.minY + row.height { low = middle + 1 } else { return middle }
        }
        return nil
    }

    /// The first row whose bottom is below `y`.
    private func firstRow(endingBelow y: CGFloat) -> Int {
        var low = 0, high = allRows.count
        while low < high {
            let middle = (low + high) / 2
            if allRows[middle].minY + allRows[middle].height <= y { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// The items whose frames intersect a rectangle, in timeline order.
    func items(intersecting rect: CGRect) -> [Int] {
        guard !allRows.isEmpty, !rect.isEmpty else { return [] }
        var result: [Int] = []
        var row = firstRow(endingBelow: rect.minY)
        while row < allRows.count, allRows[row].minY < rect.maxY {
            for item in allRows[row].items where frames[item].intersects(rect) { result.append(item) }
            row += 1
        }
        return result
    }

    /// The section whose header contains a point.
    func header(at point: CGPoint) -> Int? {
        sections.firstIndex { !$0.headerFrame.isEmpty && $0.headerFrame.contains(point) }
    }

    /// The sections that intersect a rectangle.
    func sections(intersecting rect: CGRect) -> [Int] {
        sections.indices.filter { sections[$0].frame.intersects(rect) }
    }

    /// The section shown at the top edge `y` of the viewport (the sticky header's section).
    func section(atY y: CGFloat) -> Int? {
        guard !sections.isEmpty else { return nil }
        return sections.lastIndex { $0.frame.minY <= y } ?? 0
    }

    /// The frame of a sticky header: the header of the section at the viewport's top edge stays
    /// at the top until the next header pushes it out (`nil` while the header is in its place).
    func stickyHeaderFrame(forVisibleTop top: CGFloat) -> (section: Int, frame: CGRect)? {
        guard let index = section(atY: top) else { return nil }
        let section = sections[index]
        guard !section.headerFrame.isEmpty, top > section.headerFrame.minY else { return nil }
        let height = section.headerFrame.height
        let limit = section.frame.maxY - height
        let y = min(top, limit)
        return (index, CGRect(x: section.headerFrame.minX, y: y, width: section.headerFrame.width, height: height))
    }

    // MARK: Keyboard (VIEW-184 in the Gallery, Appendix A §3.1)

    /// The item a move reaches: ←/→ the previous or next item in timeline order (across rows and
    /// months; mirrored in right-to-left layouts), ↑/↓ the nearest item of the row above or
    /// below, Home/End the newest and oldest item, PgUp/PgDn by `pageHeight`.
    func item(from current: Int?, move: ItemMove, pageHeight: CGFloat) -> Int? {
        guard count > 0 else { return nil }
        guard let current, frames.indices.contains(current) else {
            return move == .end ? count - 1 : 0
        }
        switch move {
        case .home: return 0
        case .end: return count - 1
        case .left, .right:
            let forward = (move == .right) != isRightToLeft
            let next = current + (forward ? 1 : -1)
            return frames.indices.contains(next) ? next : nil
        case .up, .down:
            let row = rowOfItem[current] + (move == .down ? 1 : -1)
            guard allRows.indices.contains(row) else { return nil }
            return nearest(toMidX: frames[current].midX, inRow: row)
        case .pageUp, .pageDown:
            let frame = frames[current]
            let targetY = move == .pageDown ? frame.midY + pageHeight : frame.midY - pageHeight
            let clampedY = min(max(targetY, allRows.first?.minY ?? 0), (allRows.last.map { $0.minY + $0.height - 1 }) ?? 0)
            let row = rowIndex(atY: clampedY) ?? min(firstRow(endingBelow: clampedY), allRows.count - 1)
            guard row != rowOfItem[current] else { return move == .pageDown ? allRows[row].items.last : allRows[row].items.first }
            return nearest(toMidX: frame.midX, inRow: row)
        }
    }

    private func nearest(toMidX x: CGFloat, inRow row: Int) -> Int? {
        allRows[row].items.min { abs(frames[$0].midX - x) < abs(frames[$1].midX - x) }
    }

    /// The row and column of an item (A11Y-G005: VoiceOver moves by row in grids).
    func gridPosition(of item: Int) -> (row: Int, column: Int)? {
        guard rowOfItem.indices.contains(item) else { return nil }
        let row = rowOfItem[item]
        return (row, item - allRows[row].items.lowerBound)
    }

    // MARK: Scrubber (PANE-060)

    /// The position 0…1 of a section along the timeline (its top edge over the content height).
    func fraction(ofSection index: Int) -> CGFloat {
        guard sections.indices.contains(index), contentHeight > 0 else { return 0 }
        return min(1, max(0, sections[index].frame.minY / contentHeight))
    }

    /// The section at a scrubber position 0…1.
    func section(atFraction fraction: CGFloat) -> Int? {
        guard !sections.isEmpty else { return nil }
        let y = min(max(fraction, 0), 1) * contentHeight
        return sections.lastIndex { $0.frame.minY <= y + 0.5 } ?? 0
    }
}
