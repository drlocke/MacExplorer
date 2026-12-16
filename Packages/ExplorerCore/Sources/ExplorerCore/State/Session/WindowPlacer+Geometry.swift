import Foundation

// Plain geometry values for window placement. ExplorerCore does not import CoreGraphics, so the
// placer works on its own `Sendable`, `Codable` types in AppKit's global coordinate space
// (points, origin at the bottom left of the primary display); the app converts `NSRect` values
// at the boundary.

extension WindowPlacer {
    /// A point in global screen coordinates.
    public struct Point: Hashable, Codable, Sendable {
        /// The horizontal coordinate in points.
        public var x: Double
        /// The vertical coordinate in points (upwards).
        public var y: Double

        /// A point.
        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }

        /// The origin.
        public static let zero = Point(x: 0, y: 0)
    }

    /// A size in points.
    public struct Size: Hashable, Codable, Sendable {
        /// The width in points.
        public var width: Double
        /// The height in points.
        public var height: Double

        /// A size.
        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }

        /// The empty size.
        public static let zero = Size(width: 0, height: 0)
    }

    /// A rectangle in global screen coordinates.
    public struct Rect: Hashable, Codable, Sendable {
        /// The bottom-left corner.
        public var origin: Point
        /// The size.
        public var size: Size

        /// A rectangle from origin and size.
        public init(origin: Point, size: Size) {
            self.origin = origin
            self.size = size
        }

        /// A rectangle from coordinates.
        public init(x: Double, y: Double, width: Double, height: Double) {
            self.init(origin: Point(x: x, y: y), size: Size(width: width, height: height))
        }

        /// The empty rectangle at the origin.
        public static let zero = Rect(x: 0, y: 0, width: 0, height: 0)

        /// The width.
        public var width: Double { size.width }
        /// The height.
        public var height: Double { size.height }
        /// The left edge.
        public var minX: Double { origin.x }
        /// The bottom edge.
        public var minY: Double { origin.y }
        /// The right edge.
        public var maxX: Double { origin.x + size.width }
        /// The top edge.
        public var maxY: Double { origin.y + size.height }
        /// The horizontal centre.
        public var midX: Double { origin.x + size.width / 2 }
        /// The vertical centre.
        public var midY: Double { origin.y + size.height / 2 }

        /// Whether the point lies inside (half-open on the maximum edges).
        public func contains(_ point: Point) -> Bool {
            point.x >= minX && point.x < maxX && point.y >= minY && point.y < maxY
        }

        /// The overlap with `other`, or `nil` when they do not overlap.
        public func intersection(_ other: Rect) -> Rect? {
            let x0 = max(minX, other.minX), x1 = min(maxX, other.maxX)
            let y0 = max(minY, other.minY), y1 = min(maxY, other.maxY)
            guard x1 > x0, y1 > y0 else { return nil }
            return Rect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }

        /// Whether every value is finite.
        public var isFinite: Bool {
            origin.x.isFinite && origin.y.isFinite && size.width.isFinite && size.height.isFinite
        }
    }
}
