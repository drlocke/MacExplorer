import AppKit
import Foundation

/// The `NSCollectionViewLayout` of every collection layout (VIEW-002 … VIEW-009, VIEW-057): it
/// asks a ``GridGeometry`` for the frames of the items and group headers in a rectangle, so only
/// visible items get attributes (VIEW-205, 100 000 items), and recomputes the geometry when the
/// width (rows flow) or height (columns flow) of the visible area changes.
///
/// The only selected item of the icon layouts with the label below shows its full name drawn
/// above its neighbours (VIEW-014): ``expandedItem`` gives that item a taller frame and a higher
/// z-index. Appearing and disappearing items fade unless motion is reduced (VIEW-204).
@MainActor
final class ItemGridLayout: NSCollectionViewLayout {
    /// The sections of the current contents.
    var sections: [GridSectionSpec] = [] {
        didSet { if sections != oldValue { needsGeometry = true } }
    }
    /// The metrics (the Content row height follows the width through ``metricsForWidth``).
    var metricsForWidth: (CGFloat) -> GridMetrics = { _ in GridMetrics(itemSize: CGSize(width: 80, height: 80)) } {
        didSet { needsGeometry = true }
    }
    /// Columns flow: the width each item of a section needs (List).
    var itemWidths: ((Int) -> [CGFloat]?)? {
        didSet { needsGeometry = true }
    }
    /// The item whose full name is shown and its height (VIEW-014).
    var expandedItem: (indexPath: IndexPath, height: CGFloat)? {
        didSet {
            guard expandedItem?.indexPath != oldValue?.indexPath || expandedItem?.height != oldValue?.height else { return }
            invalidateLayout()
        }
    }
    /// Whether appearing and disappearing items fade (motion allowed).
    var fadesInsertions = true

    /// The scroll direction NSCollectionView sizes its frame by (it asks layouts that answer
    /// `scrollDirection`, like its flow layout): horizontal for List's columns (VIEW-006).
    @objc var scrollDirection: NSCollectionView.ScrollDirection {
        geometry.metrics.flow == .columns ? .horizontal : .vertical
    }

    /// The geometry of the current viewport.
    private(set) var geometry = GridGeometry(sections: [], metrics: GridMetrics(itemSize: CGSize(width: 80, height: 80)), viewport: CGSize(width: 400, height: 400))
    private var needsGeometry = true
    /// How many times the geometry was rebuilt (tests: scrolling does not rebuild it).
    private(set) var geometryBuildCount = 0

    /// The visible size the geometry is computed for: the clip view of the scroll view.
    var viewportSize: CGSize {
        if let clip = collectionView?.enclosingScrollView?.contentView { return clip.bounds.size }
        return collectionView?.bounds.size ?? CGSize(width: 400, height: 400)
    }

    /// Rebuilds the geometry now (sections, metrics or the viewport changed).
    func updateGeometryIfNeeded() {
        let viewport = viewportSize
        let metrics = metricsForWidth(viewport.width)
        let viewportChanged: Bool = switch metrics.flow {
        case .rows: abs(geometry.viewport.width - max(1, viewport.width)) > 0.5
        case .columns: abs(geometry.viewport.height - max(1, viewport.height)) > 0.5
        }
        guard needsGeometry || viewportChanged || metrics != geometry.metrics else { return }
        needsGeometry = false
        geometryBuildCount += 1
        geometry = GridGeometry(sections: sections, metrics: metrics, viewport: viewport, itemWidths: itemWidths)
    }

    /// Marks the geometry stale and invalidates the layout.
    func invalidateGeometry() {
        needsGeometry = true
        invalidateLayout()
    }

    override func prepare() {
        super.prepare()
        updateGeometryIfNeeded()
    }

    override var collectionViewContentSize: NSSize {
        updateGeometryIfNeeded()
        var size = geometry.contentSize
        if let expanded = expandedItem, let frame = expandedFrame(for: expanded.indexPath) {
            size.height = max(size.height, frame.maxY + geometry.metrics.insets.bottom)
        }
        return size
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        // Scrolling changes the origin only; the geometry depends on the viewport's size.
        let viewport = viewportSize
        switch geometry.metrics.flow {
        case .rows: return abs(geometry.viewport.width - max(1, viewport.width)) > 0.5
        case .columns: return abs(geometry.viewport.height - max(1, viewport.height)) > 0.5
        }
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        updateGeometryIfNeeded()
        var attributes: [NSCollectionViewLayoutAttributes] = []
        var includesExpanded = false
        for position in geometry.positions(intersecting: rect) {
            let indexPath = IndexPath(item: position.item, section: position.section)
            if let item = itemAttributes(at: indexPath) {
                if indexPath == expandedItem?.indexPath { includesExpanded = true }
                attributes.append(item)
            }
        }
        if !includesExpanded, let expanded = expandedItem, let frame = expandedFrame(for: expanded.indexPath), frame.intersects(rect),
           let item = itemAttributes(at: expanded.indexPath) {
            attributes.append(item)
        }
        for section in geometry.headers(intersecting: rect) {
            if let header = headerAttributes(section: section) { attributes.append(header) }
        }
        return attributes
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        updateGeometryIfNeeded()
        return itemAttributes(at: indexPath)
    }

    override func layoutAttributesForSupplementaryView(ofKind elementKind: NSCollectionView.SupplementaryElementKind,
                                                       at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard elementKind == NSCollectionView.elementKindSectionHeader else { return nil }
        updateGeometryIfNeeded()
        return headerAttributes(section: indexPath.section)
    }

    override func initialLayoutAttributesForAppearingItem(at itemIndexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard let attributes = itemAttributes(at: itemIndexPath) else { return nil }
        if fadesInsertions { attributes.alpha = 0 }
        return attributes
    }

    override func finalLayoutAttributesForDisappearingItem(at itemIndexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard let attributes = super.finalLayoutAttributesForDisappearingItem(at: itemIndexPath) else { return nil }
        if fadesInsertions { attributes.alpha = 0 }
        return attributes
    }

    // MARK: Attributes

    /// The frame of an item including the expansion of the only selected item.
    func frame(for indexPath: IndexPath) -> NSRect? {
        if indexPath == expandedItem?.indexPath { return expandedFrame(for: indexPath) }
        return geometry.frame(of: GridPosition(section: indexPath.section, item: indexPath.item))
    }

    private func expandedFrame(for indexPath: IndexPath) -> NSRect? {
        guard let expanded = expandedItem, expanded.indexPath == indexPath,
              var frame = geometry.frame(of: GridPosition(section: indexPath.section, item: indexPath.item)) else { return nil }
        frame.size.height = max(frame.height, expanded.height)
        return frame
    }

    private func itemAttributes(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard let frame = frame(for: indexPath) else { return nil }
        let attributes = NSCollectionViewLayoutAttributes(forItemWith: indexPath)
        attributes.frame = frame
        attributes.zIndex = indexPath == expandedItem?.indexPath ? 10 : 0
        return attributes
    }

    private func headerAttributes(section: Int) -> NSCollectionViewLayoutAttributes? {
        guard let frame = geometry.headerFrame(ofSection: section) else { return nil }
        let attributes = NSCollectionViewLayoutAttributes(forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
                                                          with: IndexPath(item: 0, section: section))
        attributes.frame = frame
        attributes.zIndex = 1
        return attributes
    }
}
