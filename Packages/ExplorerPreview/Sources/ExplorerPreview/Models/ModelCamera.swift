import CoreGraphics
import simd

/// The camera that looks at a normalized model (``ModelGeometry/normalize()``): a turntable
/// around the vertical axis, so the model never tips over sideways. The thumbnail and the
/// preview start with the same view.
struct ModelCamera: Sendable, Hashable {
    /// The angle around the vertical axis in radians; 0 looks at the front.
    private(set) var azimuth: Float = 0.6
    /// The height angle in radians; π/2 looks straight down.
    private(set) var elevation: Float = 0.45
    /// The magnification; 1 shows the whole model.
    private(set) var zoom: Float = 1
    /// The point the camera looks at.
    private(set) var target = SIMD3<Float>.zero

    /// The view a model opens with: from the front right, slightly above.
    static let initial = ModelCamera()

    static let zoomRange: ClosedRange<Float> = 0.4...25
    /// The vertical field of view in degrees.
    static let fieldOfView: Float = 30

    /// The directions to the right, up and towards the camera.
    var basis: simd_float3x3 {
        let right = SIMD3(cos(azimuth), 0, -sin(azimuth))
        let back = SIMD3(sin(azimuth) * cos(elevation), sin(elevation), cos(azimuth) * cos(elevation))
        return simd_float3x3(right, simd_cross(back, right), back)
    }

    /// The distance at which a unit sphere fills a view with this width-to-height ratio.
    func distance(aspectRatio: Float) -> Float {
        let halfAngle = Self.fieldOfView / 2 * .pi / 180
        let narrow = aspectRatio < 1 ? atan(tan(halfAngle) * max(aspectRatio, 0.05)) : halfAngle
        return 1 / sin(narrow) / zoom
    }

    func position(aspectRatio: Float) -> SIMD3<Float> { target + basis.columns.2 * distance(aspectRatio: aspectRatio) }

    /// Turns the model by angles in radians; the height stays between straight down and straight up.
    mutating func rotate(horizontally: Float, vertically: Float) {
        azimuth = (azimuth - horizontally).remainder(dividingBy: 2 * .pi)
        elevation = min(max(elevation + vertically, -.pi / 2), .pi / 2)
    }

    mutating func zoom(by factor: Float) {
        guard factor.isFinite, factor > 0 else { return }
        zoom = min(max(zoom * factor, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
    }

    /// Moves the model by a part of the view's height, so that it follows the pointer.
    mutating func pan(right: Float, up: Float, aspectRatio: Float) {
        let height = 2 * tan(Self.fieldOfView / 2 * .pi / 180) * distance(aspectRatio: aspectRatio)
        let axes = basis
        target -= (axes.columns.0 * right + axes.columns.1 * up) * height
        // The model stays within reach.
        let offset = simd_length(target)
        if offset > 2 { target *= 2 / offset }
    }
}
