import CoreGraphics
import ExplorerCore
import Foundation
import simd

/// Draws a still picture of a model on the CPU (VIEW-159).
///
/// Thumbnails are drawn on background queues while the user scrolls, dozens at a time. A small
/// depth-buffered rasterizer needs no GPU, no main thread and no scene per picture, can be
/// cancelled between triangles and gives the same pixels on every Mac.
enum ModelThumbnailRenderer {
    /// Samples per pixel edge; the picture is averaged down for smooth edges.
    private static let oversampling = 2
    /// The transparent margin on every side, as a part of the edge.
    private static let margin: Float = 0.04
    /// The distance of the camera from the model's centre, in model radii.
    private static let distance: Float = 4.5

    /// Renders a square, transparent picture with an edge of `pixelSize` pixels.
    static func render(_ geometry: ModelGeometry, pixelSize: Int, camera: ModelCamera = .initial,
                       flag: BlockingWorkQueue.CancellationFlag? = nil) throws -> CGImage {
        var geometry = geometry
        geometry.normalize()
        guard !geometry.indices.isEmpty else { throw ModelFileError.empty }
        let edge = min(max(16, pixelSize), 1024)
        let size = edge * oversampling

        // Perspective projection; the third component is the inverse distance, which is linear on screen.
        let axes = camera.basis.transpose
        var projected = geometry.positions
        for index in projected.indices {
            let view = axes * projected[index]
            let inverse = 1 / (distance - view.z)
            projected[index] = SIMD3(view.x * inverse, -view.y * inverse, inverse)
        }
        try flag?.check()
        fit(&projected, indices: geometry.indices, size: Float(size))

        var depth = [Float](repeating: 0, count: size * size)
        var shade = [UInt8](repeating: 0, count: size * size)
        let positions = geometry.positions
        try depth.withUnsafeMutableBufferPointer { depth in
            try shade.withUnsafeMutableBufferPointer { shade in
                for start in stride(from: 0, to: geometry.indices.count, by: 3) {
                    if start % 24_576 == 0 { try flag?.check() }
                    let ia = Int(geometry.indices[start]), ib = Int(geometry.indices[start + 1]), ic = Int(geometry.indices[start + 2])
                    let normal = simd_cross(positions[ib] - positions[ia], positions[ic] - positions[ia])
                    let length = simd_length(normal)
                    guard length > 0 else { continue }
                    let value = brightness(axes * (normal / length))
                    fill(projected[ia], projected[ib], projected[ic], value: value, size: size, depth: depth, shade: shade)
                }
            }
        }
        try flag?.check()
        return try image(shade: shade, edge: edge)
    }

    /// Scales and centres the projected model so that it fills the picture up to the margin.
    private static func fit(_ projected: inout [SIMD3<Float>], indices: [UInt32], size: Float) {
        var minimum = projected[Int(indices[0])], maximum = minimum
        for index in indices {
            minimum = simd_min(minimum, projected[Int(index)])
            maximum = simd_max(maximum, projected[Int(index)])
        }
        let extent = max(maximum.x - minimum.x, maximum.y - minimum.y)
        let scale = extent > 0 ? size * (1 - 2 * margin) / extent : 1
        let center = (minimum + maximum) / 2
        for index in projected.indices {
            let point = projected[index]
            projected[index] = SIMD3((point.x - center.x) * scale + size / 2, (point.y - center.y) * scale + size / 2, point.z)
        }
    }

    /// The brightness (1…255) of a surface in view space: a main light from the upper left, a weak
    /// one from the right. Both sides are lit, because many files have inverted triangles.
    private static func brightness(_ normal: SIMD3<Float>) -> UInt8 {
        let facing = normal.z < 0 ? -normal : normal
        let main = max(0, simd_dot(facing, SIMD3(-0.424, 0.707, 0.566)))
        let fill = max(0, simd_dot(facing, SIMD3(0.802, 0.0, 0.597)))
        return UInt8(min(255, max(1, (0.30 + 0.56 * main + 0.20 * fill) * 255)))
    }

    /// Fills one triangle with a depth test.
    private static func fill(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, value: UInt8, size: Int,
                             depth: UnsafeMutableBufferPointer<Float>, shade: UnsafeMutableBufferPointer<UInt8>) {
        let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        guard abs(area) > 1e-9 else { return }
        let limit = Float(size - 1)
        let minX = Int(min(max(min(a.x, b.x, c.x) - 0.5, 0), limit).rounded(.up)), maxX = Int(min(max(max(a.x, b.x, c.x) - 0.5, 0), limit))
        let minY = Int(min(max(min(a.y, b.y, c.y) - 0.5, 0), limit).rounded(.up)), maxY = Int(min(max(max(a.y, b.y, c.y) - 0.5, 0), limit))
        guard minX <= maxX, minY <= maxY else { return }
        let inverseArea = 1 / area
        // Barycentric weights of b and c and the depth change by a constant per column.
        let stepB = (c.y - a.y) * inverseArea, stepC = -(b.y - a.y) * inverseArea
        for y in minY...maxY {
            let py = Float(y) + 0.5 - a.y
            let px = Float(minX) + 0.5 - a.x
            var weightB = (px * (c.y - a.y) - py * (c.x - a.x)) * inverseArea
            var weightC = (py * (b.x - a.x) - px * (b.y - a.y)) * inverseArea
            var index = y * size + minX
            for _ in minX...maxX {
                if weightB >= 0, weightC >= 0, weightB + weightC <= 1 {
                    let z = a.z + (b.z - a.z) * weightB + (c.z - a.z) * weightC
                    if z > depth[index] {
                        depth[index] = z
                        shade[index] = value
                    }
                }
                weightB += stepB
                weightC += stepC
                index += 1
            }
        }
    }

    /// Averages the samples into a premultiplied RGBA picture in a light, slightly cool grey that
    /// stands out on light and dark backgrounds.
    private static func image(shade: [UInt8], edge: Int) throws -> CGImage {
        let size = edge * oversampling
        let samples = Float(oversampling * oversampling)
        let tint = SIMD3<Float>(0.90, 0.94, 1.0)
        var pixels = [UInt8](repeating: 0, count: edge * edge * 4)
        for y in 0..<edge {
            for x in 0..<edge {
                var sum: Float = 0, covered: Float = 0
                for dy in 0..<oversampling {
                    for dx in 0..<oversampling {
                        let value = shade[(y * oversampling + dy) * size + x * oversampling + dx]
                        if value > 0 {
                            sum += Float(value)
                            covered += 1
                        }
                    }
                }
                guard covered > 0 else { continue }
                let color = tint * (sum / samples)
                let offset = (y * edge + x) * 4
                pixels[offset] = UInt8(color.x)
                pixels[offset + 1] = UInt8(color.y)
                pixels[offset + 2] = UInt8(color.z)
                pixels[offset + 3] = UInt8(covered / samples * 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: edge, height: edge, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: edge * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            throw ThumbnailGenerationError.noThumbnail
        }
        return image
    }
}
