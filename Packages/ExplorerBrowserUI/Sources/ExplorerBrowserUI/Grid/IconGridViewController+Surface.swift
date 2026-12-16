import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

// MARK: - ItemSurface (hit testing, frames, rubber band, keyboard neighbours)

extension IconGridViewController {
    /// The frame of a position including the full-name expansion (VIEW-014).
    func frame(atPosition position: GridPosition) -> NSRect? {
        gridLayout.updateGeometryIfNeeded()
        return gridLayout.frame(for: IndexPath(item: position.item, section: position.section))
    }

    /// The frame of a group header.
    func headerFrame(ofSection section: Int) -> NSRect? {
        gridLayout.updateGeometryIfNeeded()
        return gridLayout.geometry.headerFrame(ofSection: section)
    }

    /// The frame of a whole section.
    func sectionFrame(ofSection section: Int) -> NSRect? {
        gridLayout.updateGeometryIfNeeded()
        return gridLayout.geometry.sectionFrame(section)
    }

    func hit(at point: NSPoint) -> ItemHit {
        gridLayout.updateGeometryIfNeeded()
        if let expanded = gridLayout.expandedItem, let frame = gridLayout.frame(for: expanded.indexPath), frame.contains(point) {
            return itemHit(at: point, position: GridPosition(section: expanded.indexPath.section, item: expanded.indexPath.item), frame: frame)
        }
        let geometry = gridLayout.geometry
        if let section = geometry.header(at: point), let groupID = groupID(ofSection: section), let frame = geometry.headerFrame(ofSection: section) {
            let local = NSPoint(x: point.x - frame.minX, y: point.y - frame.minY)
            if let view = headerView(forSection: section) {
                let header = view.header
                if header.chevronFrame.contains(local) { return .groupHeader(groupID, .chevron) }
                if header.labelFrame.insetBy(dx: -2, dy: -2).contains(local) { return .groupHeader(groupID, .label) }
                return .groupHeader(groupID, .background)
            }
            if local.x < Metrics.minimumHitTarget + 2 { return .groupHeader(groupID, .chevron) }
            return .groupHeader(groupID, .label)
        }
        guard let position = geometry.position(at: point), let frame = geometry.frame(of: position) else { return .background }
        return itemHit(at: point, position: position, frame: frame)
    }

    private func headerView(forSection section: Int) -> GridHeaderView? {
        collectionView.supplementaryView(forElementKind: NSCollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section)) as? GridHeaderView
    }

    /// The part of an item under `point` (collection-view coordinates, inside `frame`).
    private func itemHit(at point: NSPoint, position: GridPosition, frame: NSRect) -> ItemHit {
        guard let id = itemID(at: position) else { return .background }
        guard let view = view(at: position) else { return .item(id, .icon) }
        let local = view.convert(point, from: collectionView)
        if let box = view.checkBox, !box.isHidden, box.frame.contains(local) { return .item(id, .checkBox) }
        if let box = view.iconView.checkbox, !box.isHidden, view.iconView.convert(box.frame, to: view).contains(local) { return .item(id, .checkBox) }
        if view.iconFrame.insetBy(dx: -2, dy: -2).contains(local) { return .item(id, .icon) }
        if view.nameTextFrame.insetBy(dx: -1, dy: -1).contains(local) { return .item(id, .name) }
        switch presentation.style {
        case .content:
            // Full-row selection; a drag from the empty part of a row draws a rubber band (VIEW-180).
            return .item(id, .background)
        case .tiles:
            return .item(id, .icon)
        case .icons, .smallIcons, .list:
            // Outside the icon and the label the cell is empty space (VIEW-183).
            return view.highlightFrame.contains(local) ? .item(id, .icon) : .background
        }
    }

    func frame(of stop: ItemStop) -> NSRect? {
        switch stop {
        case .item(let id):
            guard let position = position(of: id) else { return nil }
            if let view = view(at: position) { return collectionView.convert(view.highlightFrame, from: view) }
            return frame(atPosition: position)
        case .groupHeader(let groupID):
            return section(ofGroup: groupID).flatMap { headerFrame(ofSection: $0) }
        }
    }

    func iconFrame(of id: ItemID) -> NSRect? {
        guard let position = position(of: id), let view = view(at: position) else { return nil }
        return collectionView.convert(view.iconFrame, from: view)
    }

    /// The area of an item a rubber band must touch: icon and label area in the icon layouts,
    /// the whole cell elsewhere.
    func selectionArea(of position: GridPosition) -> NSRect? {
        guard let frame = frame(atPosition: position) else { return nil }
        guard presentation.style.hasLabelBelow else { return frame }
        let icon = presentation.iconSize
        let padding = presentation.labelPadding
        let labelHeight = CGFloat(presentation.nameLines) * presentation.nameLineHeight
        let iconRect = NSRect(x: frame.midX - icon / 2, y: frame.minY + padding, width: icon, height: icon)
        let labelRect = NSRect(x: frame.minX + padding, y: iconRect.maxY + 4, width: frame.width - 2 * padding, height: labelHeight)
        return iconRect.union(labelRect)
    }

    func items(intersecting rect: NSRect) -> [ItemID] {
        gridLayout.updateGeometryIfNeeded()
        var seen = Set<ItemID>()
        var result: [ItemID] = []
        for position in gridLayout.geometry.positions(intersecting: rect) {
            guard let area = selectionArea(of: position), area.intersects(rect), let id = itemID(at: position), seen.insert(id).inserted else { continue }
            result.append(id)
        }
        return result
    }

    func stop(from current: ItemStop?, move: ItemMove) -> ItemStop? {
        if presentation.style == .content, move == .left || move == .right { return nil }
        gridLayout.updateGeometryIfNeeded()
        let geometry = gridLayout.geometry
        let start: GridStop?
        switch current {
        case .item(let id)?: start = position(of: id).map(GridStop.item)
        case .groupHeader(let groupID)?: start = section(ofGroup: groupID).map(GridStop.header)
        case nil: start = nil
        }
        let page = geometry.pageSize(visibleRect: collectionView.visibleRect)
        switch geometry.stop(from: start, move: move, pageSize: page) {
        case .item(let position)?: return itemID(at: position).map(ItemStop.item)
        case .header(let section)?: return groupID(ofSection: section).map(ItemStop.groupHeader)
        case nil: return nil
        }
    }

    func scroll(toVisible stop: ItemStop, position: ScrollPosition) {
        switch stop {
        case .item(let id):
            reveal([id], position: position)
        case .groupHeader(let groupID):
            guard let section = section(ofGroup: groupID), let frame = headerFrame(ofSection: section) else { return }
            reveal(frame: frame, position: position)
        }
    }

    // MARK: Accessibility geometry

    /// The rows of a section for VoiceOver (A11Y-G005).
    func accessibilityRowCount(ofSection section: Int) -> Int {
        let geometry = gridLayout.geometry
        switch presentation.style {
        case .list: return geometry.rowsPerColumn(ofSection: section) == 0 ? 0 : min(displayedCount(ofSection: section), geometry.rowsPerColumn(ofSection: section))
        default: return geometry.rowCount(ofSection: section)
        }
    }

    /// The columns of a section for VoiceOver.
    func accessibilityColumnCount(ofSection section: Int) -> Int {
        gridLayout.geometry.columnCount(ofSection: section)
    }

    /// The row and column of a position for VoiceOver.
    func accessibilityRowAndColumn(of position: GridPosition) -> (row: Int, column: Int)? {
        gridLayout.geometry.rowAndColumn(of: position)
    }
}
