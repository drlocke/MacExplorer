import AppKit
import ExplorerCore
import Foundation
import ModelIO
import RealityKit
import SwiftUI

/// Triangle geometry of a 3D model, normalized to fit a unit sphere at the origin.
public struct ModelMeshData: Sendable, Hashable {
    public var positions: [SIMD3<Float>]
    public var normals: [SIMD3<Float>]
    public var indices: [UInt32]

    /// The number of triangles.
    public var triangleCount: Int { indices.count / 3 }
}

/// A 3D model for the orbitable view (PANE-092).
public struct ModelPreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .model
    public var item: PreviewItem
    public var mesh: ModelMeshData

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        ModelPreviewViewController(content: self, context: context)
    }
}

/// 3D models (PANE-092): USD and Reality files through Quick Look; STL, OBJ, PLY, Alembic and
/// (when the system loads them) glTF through Model I/O into an orbitable RealityKit view.
public struct ModelPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .model
    public init() {}
    public var displayName: String { loc("preview.previewer.model") }

    static let quickLookExtensions: Set<String> = ["usdz", "usda", "usdc", "usd", "reality"]
    static let meshExtensions: Set<String> = ["stl", "obj", "ply", "abc"]
    static let optionalExtensions: Set<String> = ["gltf", "glb"]
    /// The most triangles loaded (larger models are decimated by skipping).
    static let triangleLimit = 2_000_000

    public func canPreview(_ item: PreviewItem) -> Bool {
        let ext = item.fileExtension
        return Self.quickLookExtensions.contains(ext) || Self.meshExtensions.contains(ext) || Self.optionalExtensions.contains(ext)
            || item.conforms(to: .threeDContent)
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let ext = item.fileExtension
        if Self.quickLookExtensions.contains(ext) || (item.conforms(to: .usd) || item.conforms(to: .usdz)) {
            return QuickLookPreviewContent(item: item, accessibilityText: nil)
        }
        guard MDLAsset.canImportFileExtension(ext) else { throw PreviewError.unsupported(.unsupportedModelFormat) }
        let url = item.url
        let mesh = try await PreviewWork.shared.run { flag -> ModelMeshData in
            try Self.loadMesh(url: url, flag: flag)
        }
        return ModelPreviewContent(item: item, mesh: mesh)
    }

    /// Loads every mesh of a file with its transforms baked in. Synchronous.
    static func loadMesh(url: URL, flag: BlockingWorkQueue.CancellationFlag? = nil) throws -> ModelMeshData {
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
                let count = submesh.indexCount
                for index in 0..<count where indices.count < triangleLimit * 3 {
                    let value: UInt32
                    switch submesh.indexType {
                    case .uInt8: value = UInt32(map.bytes.advanced(by: index).assumingMemoryBound(to: UInt8.self).pointee)
                    case .uInt16: value = UInt32(map.bytes.advanced(by: index * 2).assumingMemoryBound(to: UInt16.self).pointee)
                    default: value = map.bytes.advanced(by: index * 4).assumingMemoryBound(to: UInt32.self).pointee
                    }
                    indices.append(base + value)
                }
            }
        }
        guard !positions.isEmpty, !indices.isEmpty else { throw PreviewError.unsupported(.unsupportedModelFormat) }
        // Normalize: centre at the origin, fit into a unit sphere.
        var minimum = positions[0], maximum = positions[0]
        for position in positions {
            minimum = simd_min(minimum, position)
            maximum = simd_max(maximum, position)
        }
        let center = (minimum + maximum) / 2
        let radius = max(Float.ulpOfOne, simd_length(maximum - minimum) / 2)
        positions = positions.map { ($0 - center) / radius }
        return ModelMeshData(positions: positions, normals: normals, indices: indices)
    }
}

/// The orbitable view: drag rotates, pinch or scroll zooms, [Reset View] restores the camera.
struct ModelSceneView: View {
    let mesh: ModelMeshData
    let resetToken: Int

    var body: some View {
        RealityView { content in
            var descriptor = MeshDescriptor(name: "model")
            descriptor.positions = MeshBuffer(mesh.positions)
            descriptor.normals = MeshBuffer(mesh.normals)
            descriptor.primitives = .triangles(mesh.indices)
            guard let resource = try? MeshResource.generate(from: [descriptor]) else { return }
            let model = ModelEntity(mesh: resource, materials: [SimpleMaterial(color: .init(white: 0.75, alpha: 1), roughness: 0.6, isMetallic: false)])
            content.add(model)
            let light = DirectionalLight()
            light.light.intensity = 3000
            light.look(at: .zero, from: SIMD3(1, 2, 2), relativeTo: nil)
            content.add(light)
        }
        .realityViewCameraControls(.orbit)
        .id(resetToken)
        .accessibilityLabel(Text(verbatim: loc("preview.model.accessibility")))
    }
}

@MainActor
final class ModelPreviewViewController: PreviewContentViewController {
    let content: ModelPreviewContent
    private(set) var resetToken = 0
    private(set) var hostingView: NSHostingView<ModelSceneView>!

    init(content: ModelPreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let host = NSHostingView(rootView: ModelSceneView(mesh: content.mesh, resetToken: resetToken))
        hostingView = host
        let reset = PreviewUI.button(loc("preview.model.resetView")) { [weak self] in self?.resetView() }
        reset.controlSize = .small
        let summary = PreviewUI.label(loc("preview.model.triangles \(content.mesh.triangleCount)"))
        view = PreviewUI.column([PreviewUI.bar([summary, PreviewUI.spacer(), reset])], content: host)
    }

    /// Restores the initial camera.
    func resetView() {
        resetToken += 1
        hostingView.rootView = ModelSceneView(mesh: content.mesh, resetToken: resetToken)
    }

    override var preferredFocusView: NSView? { hostingView }
}
