import CoreGraphics
import ExplorerCore

/// Fills the empty space right of the last Details column (VIEW-025, `view.details.fillEmptySpace`
/// and `view.details.fillWeights`): the columns with a weight share the room the columns leave in
/// the window. A column never gets narrower than its own (stored) width, so columns that are wider
/// than the window together keep their widths and the list scrolls horizontally. The filled widths
/// are for display only; the stored widths stay what the user chose.
nonisolated struct ColumnFill: Equatable, Sendable {
    /// The width the columns fill.
    var availableWidth: CGFloat
    /// The share of each column in the empty space; columns without a weight keep their width.
    var weights: [PropertyKey: Int]

    /// The displayed widths of columns with their own widths. When no column with a weight is
    /// among them, Name (always a column) takes the room.
    func widths(of columns: [(key: PropertyKey, width: CGFloat)]) -> [PropertyKey: CGFloat] {
        var result = Dictionary(columns.map { ($0.key, $0.width) }, uniquingKeysWith: { first, _ in first })
        let empty = (availableWidth - columns.reduce(0) { $0 + $1.width }).rounded(.down)
        guard empty >= 1 else { return result }
        var shares = columns.compactMap { column in weights[column.key].flatMap { $0 > 0 ? (key: column.key, weight: CGFloat($0)) : nil } }
        if shares.isEmpty { shares = columns.filter { $0.key == .name }.map { ($0.key, 1) } }
        let total = shares.reduce(0) { $0 + $1.weight }
        // Whole points that add up to exactly the empty space.
        var weight: CGFloat = 0
        var filled: CGFloat = 0
        for share in shares {
            weight += share.weight
            let end = (empty * weight / total).rounded()
            result[share.key, default: 0] += end - filled
            filled = end
        }
        return result
    }

    /// A column's own width after its divider was dragged from `displayedWidth` to `draggedWidth`.
    /// A filling column is shown wider than its own width; making it narrower without going below
    /// that width changes nothing (the empty space is filled again), so the drag never turns the
    /// filled width into a width that would keep the column from shrinking with the window.
    static func ownWidth(_ ownWidth: CGFloat, displayedWidth: CGFloat, draggedWidth: CGFloat) -> CGFloat {
        if abs(draggedWidth - displayedWidth) < 0.5 { return ownWidth }
        return draggedWidth > displayedWidth || draggedWidth < ownWidth ? draggedWidth : ownWidth
    }
}
