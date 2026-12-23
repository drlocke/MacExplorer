import ExplorerCore
import Foundation
import simd

/// The limits for 3D model files (VIEW-159, PANE-092). Model files are untrusted: everything a
/// file declares (counts, sizes, references) is checked against them before memory is used.
struct ModelLimits: Sendable, Hashable {
    /// The most triangles shown, after 3MF components were placed.
    var triangles = 2_000_000
    /// The most vertices after 3MF components were placed.
    var vertices = 6_000_000
    /// The largest STL file that is read (2 million binary triangles take 100 MB).
    var fileSize = 256 << 20
    /// The most uncompressed XML read from all model parts of one 3MF file.
    var modelXMLSize = 256 << 20
    /// The most object placements followed in a 3MF file (components may refer to components).
    var placements = 100_000
    /// The deepest nesting of 3MF components.
    var componentDepth = 32

    static let standard = ModelLimits()
}

/// Why a model file cannot be shown.
enum ModelFileError: Error, Sendable, Hashable {
    /// The file is no STL or 3MF file, is cut off or contradicts itself.
    case damaged
    /// The file is valid but has no triangles.
    case empty
    /// The model exceeds a ``ModelLimits`` value.
    case tooComplex
}

/// The facts about a model that the preview shows (PANE-092).
struct ModelFacts: Sendable, Hashable {
    /// Width (X), depth (Y) and height (Z) in millimetres; `nil` for formats without a unit (OBJ, PLY).
    var millimeters: SIMD3<Double>?
    var triangleCount: Int
    /// The number of objects; `nil` when the format does not tell.
    var objectCount: Int?
}

/// The triangles of a 3D model in the coordinates of its file.
struct ModelGeometry: Sendable {
    /// The axis that points up in the format's coordinate system.
    enum UpAxis: Sendable, Hashable {
        case y
        /// STL and 3MF: the printer's build direction.
        case z
    }

    var positions: [SIMD3<Float>]
    /// Three valid indices into ``positions`` per triangle.
    var indices: [UInt32]
    var upAxis: UpAxis
    var facts: ModelFacts

    var triangleCount: Int { indices.count / 3 }

    /// Whether a coordinate can be used in calculations: finite and not absurdly large.
    @inline(__always)
    static func isUsable(_ position: SIMD3<Float>) -> Bool {
        // Comparisons with NaN are false.
        abs(position.x) < 1e12 && abs(position.y) < 1e12 && abs(position.z) < 1e12
    }

    /// The smallest box around the vertices that triangles use, `nil` without triangles.
    func boundingBox() -> (minimum: SIMD3<Float>, maximum: SIMD3<Float>)? {
        guard let first = indices.first else { return nil }
        var minimum = positions[Int(first)], maximum = minimum
        for index in indices {
            let position = positions[Int(index)]
            minimum = simd_min(minimum, position)
            maximum = simd_max(maximum, position)
        }
        return (minimum, maximum)
    }

    /// Moves the model's centre to the origin, scales it into the unit sphere and turns it so that
    /// Y points up and the front faces +Z. Both the thumbnail and the preview draw this form.
    mutating func normalize() {
        guard let (minimum, maximum) = boundingBox() else { return }
        let center = minimum + (maximum - minimum) / 2
        let radius = simd_length(maximum - minimum) / 2
        let scale = radius > 0 ? 1 / radius : 1
        let isZUp = upAxis == .z
        for index in positions.indices {
            let position = (positions[index] - center) * scale
            positions[index] = isZUp ? SIMD3(position.x, position.z, -position.y) : position
        }
        upAxis = .y
    }
}
