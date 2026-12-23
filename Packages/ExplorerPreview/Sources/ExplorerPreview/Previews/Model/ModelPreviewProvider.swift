import AppKit
import ExplorerCore
import Foundation
import ModelIO
import simd

/// The vertices of a model as the preview draws them: normalized (``ModelGeometry/normalize()``),
/// interleaved and ready to be copied to the GPU.
struct ModelMeshData: Sendable {
    /// Position and normal: six floats per vertex.
    static let floatsPerVertex = 6

    var vertices: [Float]
    var indices: [UInt32]

    var vertexCount: Int { vertices.count / Self.floatsPerVertex }
    var triangleCount: Int { indices.count / 3 }

    func position(_ vertex: Int) -> SIMD3<Float> {
        let start = vertex * Self.floatsPerVertex
        return SIMD3(vertices[start], vertices[start + 1], vertices[start + 2])
    }

    /// Every triangle gets its own three vertices with the normal of its plane, as 3D slicers
    /// show models: edges stay crisp and the surface shows its real resolution.
    static func flatShaded(_ source: ModelGeometry, flag: BlockingWorkQueue.CancellationFlag? = nil) throws -> ModelMeshData {
        var geometry = source
        geometry.normalize()
        var vertices: [Float] = []
        vertices.reserveCapacity(geometry.indices.count * floatsPerVertex)
        for start in stride(from: 0, to: geometry.indices.count, by: 3) {
            if start % 49_152 == 0 { try flag?.check() }
            let a = geometry.positions[Int(geometry.indices[start])]
            let b = geometry.positions[Int(geometry.indices[start + 1])]
            let c = geometry.positions[Int(geometry.indices[start + 2])]
            let cross = simd_cross(b - a, c - a)
            let length = simd_length(cross)
            let normal = length > 0 ? cross / length : SIMD3(0, 1, 0)
            for position in [a, b, c] {
                vertices.append(position.x)
                vertices.append(position.y)
                vertices.append(position.z)
                vertices.append(normal.x)
                vertices.append(normal.y)
                vertices.append(normal.z)
            }
        }
        return ModelMeshData(vertices: vertices, indices: Array(0..<UInt32(geometry.indices.count)))
    }
}

/// A 3D model for the interactive view (PANE-092).
public struct ModelPreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .model
    public var item: PreviewItem
    var mesh: ModelMeshData
    var facts: ModelFacts

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        ModelPreviewViewController(content: self, context: context)
    }
}

extension ModelFacts {
    /// "20 × 20 × 10 mm", `nil` for formats without a unit.
    var dimensionsText: String? {
        guard let millimeters else { return nil }
        let values = [millimeters.x, millimeters.y, millimeters.z].map(Self.format)
        return loc("preview.model.dimensions \(values[0]) \(values[1]) \(values[2])")
    }

    /// "12 triangles · 1 object".
    var countsText: String {
        var parts = [loc("preview.model.triangles \(triangleCount)")]
        if let objectCount { parts.append(loc("preview.model.objects \(objectCount)")) }
        return parts.joined(separator: " · ")
    }

    /// The facts as VoiceOver reads them.
    var spokenText: String {
        var parts: [String] = []
        if let millimeters {
            let values = [millimeters.x, millimeters.y, millimeters.z].map(Self.format)
            parts.append(loc("preview.model.accessibility.dimensions \(values[0]) \(values[1]) \(values[2])"))
        }
        parts.append(loc("preview.model.triangles \(triangleCount)"))
        if let objectCount { parts.append(loc("preview.model.objects \(objectCount)")) }
        return parts.joined(separator: ", ")
    }

    /// Tenths of a millimetre, hundredths for small parts.
    private static func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...(value < 10 ? 2 : 1))).locale(LocalizationOverride.formattingLocale))
    }
}

/// 3D models (PANE-092): USD and Reality files through Quick Look; STL and 3MF through
/// MacExplorer's own readers; OBJ, PLY, Alembic and (when the system loads them) glTF through
/// Model I/O. Everything but USD shows in the interactive RealityKit view.
public struct ModelPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .model
    public init() {}
    public var displayName: String { loc("preview.previewer.model") }

    static let quickLookExtensions: Set<String> = ["usdz", "usda", "usdc", "usd", "reality"]
    static let meshExtensions: Set<String> = ["obj", "ply", "abc"]
    static let optionalExtensions: Set<String> = ["gltf", "glb"]

    /// Its own queue: a large model takes seconds and must not delay other previews.
    private static let queue = BlockingWorkQueue(label: "de.macexplorer.preview.models", width: 2, qos: .userInitiated)

    public func canPreview(_ item: PreviewItem) -> Bool {
        let ext = item.fileExtension
        return ModelFile(fileExtension: ext) != nil || Self.quickLookExtensions.contains(ext) || Self.meshExtensions.contains(ext)
            || Self.optionalExtensions.contains(ext) || item.conforms(to: .threeDContent)
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let ext = item.fileExtension
        let url = item.url
        do {
            if let format = ModelFile(fileExtension: ext) {
                do {
                    let (mesh, facts) = try await Self.queue.run { flag -> (ModelMeshData, ModelFacts) in
                        let geometry = try format.geometry(of: url, flag: flag)
                        return (try ModelMeshData.flatShaded(geometry, flag: flag), geometry.facts)
                    }
                    return ModelPreviewContent(item: item, mesh: mesh, facts: facts)
                } catch ModelFileError.empty where format == .threeMF {
                    // A sliced plate (`.gcode.3mf`) has a picture of the plate but no model.
                    let pixels = context.maximumPixelSize
                    guard let picture = try await Self.queue.run({ flag in try ModelPicture.read(url: url, pixelSize: pixels, flag: flag) }) else {
                        throw ModelFileError.empty
                    }
                    return Self.pictureContent(picture, item: item, pixelSize: pixels)
                }
            }
            if Self.quickLookExtensions.contains(ext) || (item.conforms(to: .usd) || item.conforms(to: .usdz)) {
                return QuickLookPreviewContent(item: item, accessibilityText: nil)
            }
            guard MDLAsset.canImportFileExtension(ext) else { throw PreviewError.unsupported(.unsupportedModelFormat) }
            let mesh = try await Self.queue.run { flag in try Self.loadMesh(url: url, flag: flag) }
            return ModelPreviewContent(item: item, mesh: mesh, facts: ModelFacts(millimeters: nil, triangleCount: mesh.triangleCount, objectCount: nil))
        } catch let error as ModelFileError {
            switch error {
            case .damaged: throw PreviewError.unsupported(.damagedModel)
            case .empty: throw PreviewError.unsupported(.emptyModel)
            case .tooComplex: throw PreviewError.unsupported(.complexModel)
            }
        }
    }

    private static func pictureContent(_ picture: CGImage, item: PreviewItem, pixelSize: Int) -> ImagePreviewContent {
        ImagePreviewContent(item: item, image: picture, pixelSize: CGSize(width: picture.width, height: picture.height), frameDelays: [], pageCount: 1,
                            profileName: nil, hasAlpha: false, isPhoto: false, description: nil, decodedPixelSize: pixelSize, isRaw: false, isQOI: false)
    }

    /// Loads every mesh of a file through Model I/O with its transforms baked in. Synchronous.
    static func loadMesh(url: URL, limits: ModelLimits = .standard, flag: BlockingWorkQueue.CancellationFlag? = nil) throws -> ModelMeshData {
        let asset = MDLAsset(url: url, vertexDescriptor: nil, bufferAllocator: nil)
        var meshes: [MDLMesh] = []
        func collect(_ object: MDLObject) {
            if let mesh = object as? MDLMesh { meshes.append(mesh) }
            for child in object.children.objects { collect(child) }
        }
        for index in 0..<asset.count { collect(asset.object(at: index)) }
        guard !meshes.isEmpty else { throw PreviewError.unsupported(.unsupportedModelFormat) }
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for mesh in meshes {
            try flag?.check()
            guard positions.count + mesh.vertexCount <= limits.vertices else { throw ModelFileError.tooComplex }
            if mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeNormal, as: .float3) == nil {
                mesh.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0.5)
            }
            guard let positionData = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3) else { continue }
            let normalData = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeNormal, as: .float3)
            let transform = MDLTransform.globalTransform(with: mesh, atTime: 0)
            let base = UInt32(positions.count)
            for vertex in 0..<mesh.vertexCount {
                let pointer = positionData.dataStart.advanced(by: vertex * positionData.stride).assumingMemoryBound(to: Float.self)
                let local = SIMD4<Float>(pointer[0], pointer[1], pointer[2], 1)
                let world = transform * local
                positions.append(SIMD3(world.x, world.y, world.z))
                if let normalData {
                    let n = normalData.dataStart.advanced(by: vertex * normalData.stride).assumingMemoryBound(to: Float.self)
                    let rotated = transform * SIMD4<Float>(n[0], n[1], n[2], 0)
                    normals.append(simd_normalize(SIMD3(rotated.x, rotated.y, rotated.z)))
                } else {
                    normals.append(SIMD3(0, 1, 0))
                }
            }
            for case let submesh as MDLSubmesh in mesh.submeshes ?? [] {
                guard submesh.geometryType == .triangles else { continue }
                let buffer = submesh.indexBuffer
                let map = buffer.map()
                let count = submesh.indexCount - submesh.indexCount % 3
                guard (indices.count + count) / 3 <= limits.triangles else { throw ModelFileError.tooComplex }
                for index in 0..<count {
                    let value: UInt32
                    switch submesh.indexType {
                    case .uInt8: value = UInt32(map.bytes.advanced(by: index).assumingMemoryBound(to: UInt8.self).pointee)
                    case .uInt16: value = UInt32(map.bytes.advanced(by: index * 2).assumingMemoryBound(to: UInt16.self).pointee)
                    default: value = map.bytes.advanced(by: index * 4).assumingMemoryBound(to: UInt32.self).pointee
                    }
                    guard Int(value) < mesh.vertexCount else { throw ModelFileError.damaged }
                    indices.append(base + value)
                }
            }
        }
        guard !positions.isEmpty, !indices.isEmpty else { throw PreviewError.unsupported(.unsupportedModelFormat) }
        var geometry = ModelGeometry(positions: positions, indices: indices, upAxis: .y,
                                     facts: ModelFacts(millimeters: nil, triangleCount: indices.count / 3, objectCount: nil))
        geometry.normalize()
        var vertices: [Float] = []
        vertices.reserveCapacity(positions.count * ModelMeshData.floatsPerVertex)
        for (position, normal) in zip(geometry.positions, normals) {
            vertices.append(contentsOf: [position.x, position.y, position.z, normal.x, normal.y, normal.z])
        }
        return ModelMeshData(vertices: vertices, indices: indices)
    }
}
