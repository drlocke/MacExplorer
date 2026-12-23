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

    static func content(_ url: URL) async throws -> ModelPreviewContent {
        try #require(try await ModelPreviewProvider().prepare(await PreviewItem.file(url), context: PreviewContext()) as? ModelPreviewContent)
    }

    @Test func stlLoadsIntoANormalizedMesh() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("tetra.stl", contents: Self.tetrahedron)
        #expect(ModelPreviewProvider().canPreview(await PreviewItem.file(url)))
        let content = try await Self.content(url)
        #expect(content.mesh.triangleCount == 4)
        #expect(content.mesh.vertexCount == 12, "every triangle has its own corners")
        #expect((0..<12).allSatisfy { simd_length(content.mesh.position($0)) <= 1.0001 })
    }

    @Test func threeMFShowsTheModelWithItsFacts() async throws {
        let folder = try TemporaryDirectory()
        let url = try ModelFixtures.write3MF(to: folder.url("parts.3mf"), in: folder, model: ModelFixtures.model(
            resources: ModelFixtures.boxObject(id: 1, 20, 12.5, 1.25), build: "<item objectid=\"1\"/><item objectid=\"1\"/>"))
        #expect(ModelPreviewProvider().canPreview(await PreviewItem.file(url)))
        let facts = try await Self.content(url).facts
        LocalizationOverride.withLanguage("en") {
            #expect(facts.dimensionsText == "20 × 12.5 × 1.25 mm")
            #expect(facts.countsText == "24 triangles · 2 objects")
            #expect(facts.spokenText == "20 by 12.5 by 1.25 millimeters, 24 triangles, 2 objects")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(facts.dimensionsText == "20 × 12,5 × 1,25 mm")
            #expect(facts.countsText == "24 Dreiecke · 2 Objekte")
        }
    }

    @Test func brokenAndHugeModelsSayWhy() async throws {
        let folder = try TemporaryDirectory()
        func reason(_ url: URL) async -> PreviewUnsupportedReason? {
            do {
                _ = try await ModelPreviewProvider().prepare(await PreviewItem.file(url), context: PreviewContext())
            } catch PreviewError.unsupported(let reason) {
                return reason
            } catch {}
            return nil
        }
        #expect(await reason(try folder.createFile("cut.stl", data: ModelFixtures.binarySTL().prefix(200))) == .damagedModel)
        #expect(await reason(try folder.createFile("text.3mf", contents: "no package")) == .damagedModel)
        #expect(await reason(try folder.createFile("empty.stl", contents: "solid x\nendsolid x\n")) == .emptyModel)
        var huge = ModelFixtures.binarySTL(declared: 2_000_001)
        huge.append(Data(count: 84 + 2_000_001 * 50 - huge.count))
        #expect(await reason(try folder.createFile("huge.stl", data: huge)) == .complexModel)
        LocalizationOverride.withLanguage("en") {
            let presentation = PreviewState.unsupported(.damagedModel).presentation()
            #expect(presentation?.message == "No preview available.")
            #expect(presentation?.detail == "The 3D model is damaged or incomplete.")
        }
    }

    @Test func slicedPlatesWithoutAModelShowTheirPicture() async throws {
        let folder = try TemporaryDirectory()
        let picture = try Data(contentsOf: Fixtures.writeImage(to: folder.url("plate.png"), width: 256, height: 256))
        let url = try ModelFixtures.write3MF(to: folder.url("plate.gcode.3mf"), in: folder, model: ModelFixtures.model(resources: "", build: ""),
                                             parts: ["Metadata/plate_1.png": picture])
        let content = try await ModelPreviewProvider().prepare(await PreviewItem.file(url), context: PreviewContext())
        #expect(content.providerID == .image)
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
    private static func controller() async throws -> (ModelPreviewViewController, NSWindow) {
        let folder = try TemporaryDirectory()
        let url = try ModelFixtures.writeBox3MF(to: folder.url("box.3mf"), in: folder)
        let content = try await ModelPreviewTests.content(url)
        let controller = LocalizationOverride.withLanguage("en") {
            let controller = content.makeViewController(context: .standalone(item: content.item)) as! ModelPreviewViewController
            _ = controller.view
            return controller
        }
        return (controller, ViewTesting.window(for: controller))
    }

    @Test func theSceneAcceptsTheMesh() async throws {
        let (controller, window) = try await Self.controller()
        #expect(controller.modelView.scene.hasModel)
        #expect(controller.modelView.scene.aspectRatio == Float(controller.modelView.bounds.width / controller.modelView.bounds.height))
        withExtendedLifetime(window) {}
        // The ambient light is added once, also when the view appears again.
        let scene = ModelScene(mesh: controller.content.mesh)
        let count = scene.root.children.count
        await scene.addAmbientLight()
        await scene.addAmbientLight()
        #expect(scene.root.children.count == count + 1)
    }

    @Test func theModelFillsThePaneAndTheFactsFitBesideTheButtons() async throws {
        let (controller, window) = try await Self.controller()
        window.setContentSize(NSSize(width: 340, height: 600))
        window.layoutIfNeeded()
        #expect(controller.modelView.frame.height > 520, "one bar above the model")
        #expect(controller.modelView.frame.width == 340)
        #expect(controller.countsLabel.frame.width >= controller.countsLabel.intrinsicContentSize.width - 0.5)
        withExtendedLifetime(window) {}
    }

    @Test func draggingRotatesAndMovesAndResetViewRestoresTheCamera() async throws {
        let (controller, window) = try await Self.controller()
        let view = try #require(controller.modelView)
        view.drag(by: CGSize(width: 40, height: 10), pans: false)
        #expect(view.scene.camera.azimuth < ModelCamera.initial.azimuth, "the front follows the pointer to the right")
        #expect(view.scene.camera.elevation > ModelCamera.initial.elevation)
        view.drag(by: CGSize(width: 0, height: 10_000), pans: false)
        #expect(view.scene.camera.elevation == .pi / 2, "the model never tips over")
        #expect(view.scene.camera.target == .zero)
        view.drag(by: CGSize(width: 30, height: 0), pans: true)
        #expect(view.scene.camera.target != .zero)
        let reset = try #require(ViewTesting.subviews(of: NSButton.self, in: controller.view).first { $0.accessibilityLabel() == "Reset View" })
        reset.performClick(nil)
        #expect(view.scene.camera == .initial)
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.model.resetView") } == "Ansicht zurücksetzen")
        withExtendedLifetime(window) {}
    }

    @Test func theKeyboardReachesEveryStep() async throws {
        let (controller, window) = try await Self.controller()
        let view = try #require(controller.modelView)
        #expect(controller.preferredFocusView === view)
        #expect(window.makeFirstResponder(view))
        func press(_ key: Int, shift: Bool = false) {
            let characters = String(UnicodeScalar(UInt32(key))!)
            view.keyDown(with: ViewTesting.key(0, characters: characters, modifiers: shift ? [.shift, .function] : [], window: window))
        }
        press(NSLeftArrowFunctionKey)
        #expect(view.scene.camera.azimuth > ModelCamera.initial.azimuth)
        press(NSRightArrowFunctionKey)
        press(NSUpArrowFunctionKey)
        #expect(view.scene.camera.elevation < ModelCamera.initial.elevation)
        press(NSLeftArrowFunctionKey, shift: true)
        #expect(view.scene.camera.target != .zero)
        press(Int(UnicodeScalar("+").value))
        #expect(view.scene.camera.zoom > 1)
        press(Int(UnicodeScalar("0").value))
        #expect(view.scene.camera == .initial)
        press(Int(UnicodeScalar("-").value))
        #expect(view.scene.camera.zoom < 1)
        // Shortcuts and other keys are left to the app.
        #expect(ModelInteractionView.step(for: ViewTesting.key(24, characters: "+", modifiers: .command, window: window)) == nil)
        #expect(ModelInteractionView.step(for: ViewTesting.key(48, characters: "\t", window: window)) == nil)
    }

    @Test func voiceOverFindsTheModelItsFactsAndItsActions() async throws {
        let (controller, window) = try await Self.controller()
        let view = try #require(controller.modelView)
        #expect(view.isAccessibilityElement() && view.accessibilityRole() == .image)
        #expect(view.accessibilityLabel() == "3D model box.3mf")
        #expect(view.accessibilityValue() as? String == "20 by 20 by 10 millimeters, 12 triangles, 1 object")
        let actions = try #require(view.accessibilityCustomActions())
        #expect(actions.map(\.name) == ["Rotate left", "Rotate right", "Tilt up", "Tilt down", "Zoom In", "Zoom Out", "Reset View"])
        #expect(actions[4].handler?() == true)
        #expect(view.scene.camera.zoom > 1)
        #expect(controller.dimensionsLabel?.stringValue == "20 × 20 × 10 mm")
        #expect(controller.countsLabel.stringValue == "12 triangles · 1 object")
        withExtendedLifetime(window) {}
    }

    @Test func theCameraStaysWithinItsLimits() {
        var camera = ModelCamera.initial
        for _ in 0..<100 { camera.zoom(by: 2) }
        #expect(camera.zoom == ModelCamera.zoomRange.upperBound)
        for _ in 0..<100 { camera.zoom(by: 0.5) }
        #expect(camera.zoom == ModelCamera.zoomRange.lowerBound)
        camera.zoom(by: .nan)
        #expect(camera.zoom == ModelCamera.zoomRange.lowerBound)
        for _ in 0..<100 { camera.pan(right: 1, up: 1, aspectRatio: 1) }
        #expect(simd_length(camera.target) <= 2.001)
        // The basis is a rotation, also straight from above.
        camera.rotate(horizontally: 1, vertically: 10)
        #expect(abs(simd_determinant(camera.basis) - 1) < 1e-4)
        // A narrow pane needs more distance to show the whole model.
        #expect(ModelCamera.initial.distance(aspectRatio: 0.5) > ModelCamera.initial.distance(aspectRatio: 1))
    }
}
