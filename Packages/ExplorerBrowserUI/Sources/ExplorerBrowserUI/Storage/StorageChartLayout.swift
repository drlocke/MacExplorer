import AppKit
import ExplorerDesign
import ExplorerModel
import Foundation

/// One segment of the disk space chart.
struct StorageChartSegment: Equatable {
    /// The item.
    var node: StorageChart
    /// The ring, 0 is the innermost.
    var ring: Int
    /// Where the segment starts and ends, as parts of a full turn clockwise from the top.
    var start: Double
    var end: Double
    /// The hue (`nil`: the neutral grey).
    var slot: Int?
}

/// The geometry of the disk space chart (DEV-206): a ring per folder level, clockwise from the top,
/// every segment as wide as its share of the folder shown.
enum StorageChartLayout {
    /// The outer edge of the hole and of every ring, as parts of the radius.
    static let ringEdges: [Double] = [0.42, 0.62, 0.78, 0.90, 1.0]

    /// The segments of `root`, inner rings first.
    static func segments(of root: StorageChart, slots: [String: Int]) -> [StorageChartSegment] {
        let total = Double(root.entry.allocatedSize)
        guard total > 0 else { return [] }
        var segments: [StorageChartSegment] = []
        func add(_ children: [StorageChart], ring: Int, from start: Double, slot: Int?) {
            guard ring < StorageChartPalette.ringCount else { return }
            var position = start
            for child in children where child.entry.allocatedSize > 0 {
                let end = min(1, position + Double(child.entry.allocatedSize) / total)
                let isRest = child.entry.kind == .rest
                let childSlot = isRest ? nil : (ring == 0 ? slots[child.entry.path] : slot)
                segments.append(StorageChartSegment(node: child, ring: ring, start: position, end: end, slot: childSlot))
                add(child.children, ring: ring + 1, from: position, slot: childSlot)
                position = end
            }
        }
        add(root.children, ring: 0, from: 0, slot: nil)
        return segments
    }

    /// What a point hits, relative to the centre (y up).
    enum Hit: Equatable {
        case center
        case segment(Int)
        case nothing
    }

    static func hit(_ offset: CGPoint, radius: Double, in segments: [StorageChartSegment]) -> Hit {
        guard radius > 0 else { return .nothing }
        let distance = hypot(Double(offset.x), Double(offset.y)) / radius
        if distance <= ringEdges[0] { return .center }
        guard let ring = ringEdges.dropFirst().firstIndex(where: { distance <= $0 }).map({ $0 - 1 }) else { return .nothing }
        var turn = atan2(Double(offset.x), Double(offset.y)) / (2 * .pi)
        if turn < 0 { turn += 1 }
        return segments.firstIndex { $0.ring == ring && turn >= $0.start && turn < $0.end }.map(Hit.segment) ?? .nothing
    }
}

/// Which hue the items of the folder shown have: the largest get one, in order. An item keeps its
/// hue while it stays among them, so the colours do not jump while the sizes still grow.
struct StorageColorAssignment: Equatable {
    private(set) var slots: [String: Int] = [:]
    private var folder = ""

    /// Assigns the hues of the items of `folder`, largest first.
    mutating func update(_ items: [String], of folder: String) {
        if folder != self.folder {
            self.folder = folder
            slots = [:]
        }
        let shown = items.prefix(StorageChartPalette.slotCount)
        slots = slots.filter { shown.contains($0.key) }
        var free = Set(0..<StorageChartPalette.slotCount).subtracting(slots.values).sorted()[...]
        for item in shown where slots[item] == nil {
            if let slot = free.popFirst() { slots[item] = slot }
        }
    }
}
