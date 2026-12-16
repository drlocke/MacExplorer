import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import ModelIO
import Testing
@testable import ExplorerPreview

/// PANE-092: 3D models.
@Suite(.timeLimit(.minutes(3)))
struct ModelPreviewTests {
    static let tetrahedron = """
    solid tetra
    facet normal 0 0 -1
     outer loop
      vertex 0 0 0
      vertex 1 0 0
      vertex 0 1 0
     endloop
    endfacet
    facet normal 0 -1 0
     outer loop
      vertex 0 0 0
      vertex 0 0 1
      vertex 1 0 0
     endloop
    endfacet
    facet normal -1 0 0
     outer loop
      vertex 0 0 0
      vertex 0 1 0
      vertex 0 0 1
     endloop
    endfacet
    facet normal 1 1 1
     outer loop
      vertex 1 0 0
      vertex 0 0 1
      vertex 0 1 0
     endloop
    endfacet
    endsolid tetra
    """

    @Test func stlLoadsIntoANormalizedMesh() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("tetra.stl", contents: Self.tetrahedron)
        let item = await PreviewItem.file(url)
        #expect(ModelPreviewProvider().canPreview(item))
        let content = try #require(try await ModelPreviewProvider().prepare(item, context: PreviewContext()) as? ModelPreviewContent)
        #expect(content.mesh.triangleCount == 4)
        #expect(content.mesh.positions.allSatisfy { simd_length($0) <= 1.0001 })
        #expect(content.mesh.normals.count == content.mesh.positions.count)
    }

    @Test func objLoads() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("quad.obj", contents: "v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nf 1 2 3\nf 1 3 4\n")
        let content = try #require(try await ModelPreviewProvider().prepare(await PreviewItem.file(url), context: PreviewContext()) as? ModelPreviewContent)
        #expect(content.mesh.triangleCount == 2)
    }

    @Test func usdFilesUseQuickLook() async throws {
        let content = try await ModelPreviewProvider().prepare(PreviewItem(url: URL(fileURLWithPath: "/tmp/scene.usdz")), context: PreviewContext())
        #expect(content.providerID == .quickLook)
    }

    @Test func formatsTheSystemCannotLoadAreUnsupported() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("model.gltf", contents: "{}")
        let item = await PreviewItem.file(url)
        if MDLAsset.canImportFileExtension("gltf") {
            _ = try? await ModelPreviewProvider().prepare(item, context: PreviewContext())
        } else {
            await #expect(throws: PreviewError.unsupported(.unsupportedModelFormat)) {
                _ = try await ModelPreviewProvider().prepare(item, context: PreviewContext())
            }
        }
        let empty = try folder.createFile("empty.stl", contents: "solid x\nendsolid x\n")
        await #expect(throws: PreviewError.self) { _ = try await ModelPreviewProvider().prepare(await PreviewItem.file(empty), context: PreviewContext()) }
    }
}

@Suite(.timeLimit(.minutes(3)))
@MainActor
struct ModelPreviewViewTests {
    @Test func resetViewRestoresTheInitialCamera() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("tetra.stl", contents: ModelPreviewTests.tetrahedron)
        let item = await PreviewItem.file(url)
        let content = try #require(try await ModelPreviewProvider().prepare(item, context: PreviewContext()) as? ModelPreviewContent)
        let controller = content.makeViewController(context: .standalone(item: item)) as! ModelPreviewViewController
        _ = ViewTesting.window(for: controller)
        #expect(controller.resetToken == 0)
        controller.resetView()
        #expect(controller.resetToken == 1)
        #expect(controller.hostingView.rootView.resetToken == 1)
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.model.resetView") } == "Ansicht zurücksetzen")
    }
}
