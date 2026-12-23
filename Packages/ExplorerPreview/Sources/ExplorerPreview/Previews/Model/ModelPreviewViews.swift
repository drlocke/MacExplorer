import AppKit
import ExplorerCore
import RealityKit
import SwiftUI

/// The RealityKit scene of one model: the mesh, a camera on a turntable and lights that move with
/// the camera, so the visible side is always lit.
@MainActor
final class ModelScene {
    let root = Entity()
    private let cameraEntity = PerspectiveCamera()
    /// Whether RealityKit accepted the mesh.
    private(set) var hasModel = false

    /// The view of the model.
    var camera = ModelCamera.initial { didSet { if camera != oldValue { updateCamera() } } }
    /// The width of the view divided by its height.
    var aspectRatio: Float = 1 { didSet { if aspectRatio != oldValue { updateCamera() } } }

    init(mesh: ModelMeshData) {
        do {
            root.addChild(try Self.model(mesh))
            hasModel = true
        } catch {
            Log.preview.error("RealityKit rejected a model mesh: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
        cameraEntity.camera.fieldOfViewInDegrees = ModelCamera.fieldOfView
        cameraEntity.camera.fieldOfViewOrientation = .vertical
        cameraEntity.camera.near = 0.01
        cameraEntity.camera.far = 200
        let main = DirectionalLight()
        main.light.intensity = 2_600
        main.look(at: .zero, from: SIMD3(-0.75, 1.25, 1), relativeTo: nil)
        let fill = DirectionalLight()
        fill.light.intensity = 900
        fill.look(at: .zero, from: SIMD3(1.35, 0, 1), relativeTo: nil)
        cameraEntity.addChild(main)
        cameraEntity.addChild(fill)
        root.addChild(cameraEntity)
        updateCamera()
    }

    /// An even light from everywhere keeps undersides readable. It also replaces the environment
    /// that a RealityView brings along, so the model looks the same on every system.
    func addAmbientLight() async {
        guard let model = root.children.first(where: { $0 is ModelEntity }), !model.components.has(ImageBasedLightReceiverComponent.self) else { return }
        do {
            let light = Entity()
            light.components.set(ImageBasedLightComponent(source: .single(try await Self.ambientEnvironment()), intensityExponent: 0))
            root.addChild(light)
            model.components.set(ImageBasedLightReceiverComponent(imageBasedLight: light))
        } catch {
            Log.preview.error("The ambient light of a model preview failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    private static var cachedEnvironment: EnvironmentResource?

    private static func ambientEnvironment() async throws -> EnvironmentResource {
        if let cachedEnvironment { return cachedEnvironment }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ModelFileError.damaged }
        context.setFillColor(red: 0.42, green: 0.44, blue: 0.47, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 32))
        guard let image = context.makeImage() else { throw ModelFileError.damaged }
        let environment = try await EnvironmentResource(equirectangular: image)
        cachedEnvironment = environment
        return environment
    }

    /// Copies the prepared vertices into a mesh; the expensive work happened off the main actor.
    private static func model(_ mesh: ModelMeshData) throws -> ModelEntity {
        var descriptor = LowLevelMesh.Descriptor()
        descriptor.vertexCapacity = mesh.vertexCount
        descriptor.indexCapacity = mesh.indices.count
        descriptor.indexType = .uint32
        descriptor.vertexAttributes = [
            .init(semantic: .position, format: .float3, offset: 0),
            .init(semantic: .normal, format: .float3, offset: 3 * MemoryLayout<Float>.stride),
        ]
        descriptor.vertexLayouts = [.init(bufferIndex: 0, bufferStride: ModelMeshData.floatsPerVertex * MemoryLayout<Float>.stride)]
        let buffer = try LowLevelMesh(descriptor: descriptor)
        buffer.withUnsafeMutableBytes(bufferIndex: 0) { target in
            mesh.vertices.withUnsafeBytes { target.copyMemory(from: $0) }
        }
        buffer.withUnsafeMutableIndices { target in
            mesh.indices.withUnsafeBytes { target.copyMemory(from: $0) }
        }
        buffer.parts.replaceAll([
            LowLevelMesh.Part(indexOffset: 0, indexCount: mesh.indices.count, topology: .triangle, bounds: BoundingBox(min: SIMD3(repeating: -1), max: SIMD3(repeating: 1))),
        ])
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: NSColor(srgbRed: 0.72, green: 0.75, blue: 0.80, alpha: 1)) // lint:allow rendered model surface, the same in every appearance (PANE-092)
        material.roughness = 0.65
        material.metallic = 0.0
        // Many files contain inverted triangles; without culling they still show.
        material.faceCulling = .none
        return ModelEntity(mesh: try MeshResource(from: buffer), materials: [material])
    }

    private func updateCamera() {
        cameraEntity.transform = Transform(rotation: simd_quatf(camera.basis), translation: camera.position(aspectRatio: aspectRatio))
    }
}

/// Hosts the scene; events are handled by ``ModelInteractionView``.
struct ModelSceneView: View {
    let scene: ModelScene

    var body: some View {
        RealityView { content in
            await scene.addAmbientLight()
            content.add(scene.root)
        } placeholder: {
            // Instead of a spinner that would flash up for a moment.
            Color.clear
        }
        .accessibilityHidden(true)
    }
}

/// The interactive model (PANE-092): drag rotates, right-drag or ⇧-drag moves, pinch and scroll
/// zoom, the arrow keys rotate (⇧: move), + and − zoom, 0 resets. VoiceOver finds one image
/// element with the facts as its value and the same steps as custom actions.
@MainActor
final class ModelInteractionView: NSView {
    /// One step of the keyboard and the VoiceOver actions.
    enum Step: CaseIterable {
        case rotateLeft, rotateRight, rotateUp, rotateDown
        case moveLeft, moveRight, moveUp, moveDown
        case zoomIn, zoomOut, reset
    }

    private static let rotationStep: Float = .pi / 12
    private static let moveStep: Float = 0.1
    private static let zoomStep: Float = 1.25
    /// Radians per point: half a turn takes about 310 points.
    private static let rotationPerPoint: Float = 0.01

    let scene: ModelScene
    private let host: NSHostingView<ModelSceneView>
    private var isPanning = false

    init(scene: ModelScene) {
        self.scene = scene
        host = NSHostingView(rootView: ModelSceneView(scene: scene))
        super.init(frame: .zero)
        // The scene has no size of its own; the pane decides.
        host.sizingOptions = []
        clipsToBounds = true
        addSubview(host)
        host.pin(to: self)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        let names: [(Step, String)] = [
            (.rotateLeft, loc("preview.model.action.rotateLeft")), (.rotateRight, loc("preview.model.action.rotateRight")),
            (.rotateUp, loc("preview.model.action.rotateUp")), (.rotateDown, loc("preview.model.action.rotateDown")),
            (.zoomIn, loc("preview.pdf.zoomIn")), (.zoomOut, loc("preview.pdf.zoomOut")), (.reset, loc("preview.model.resetView")),
        ]
        setAccessibilityCustomActions(names.map { step, name in
            NSAccessibilityCustomAction(name: name) { [weak self] in
                MainActor.assumeIsolated { self?.perform(step) }
                return true
            }
        })
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func perform(_ step: Step) {
        switch step {
        case .rotateLeft: scene.camera.rotate(horizontally: -Self.rotationStep, vertically: 0)
        case .rotateRight: scene.camera.rotate(horizontally: Self.rotationStep, vertically: 0)
        case .rotateUp: scene.camera.rotate(horizontally: 0, vertically: -Self.rotationStep)
        case .rotateDown: scene.camera.rotate(horizontally: 0, vertically: Self.rotationStep)
        case .moveLeft: scene.camera.pan(right: -Self.moveStep, up: 0, aspectRatio: scene.aspectRatio)
        case .moveRight: scene.camera.pan(right: Self.moveStep, up: 0, aspectRatio: scene.aspectRatio)
        case .moveUp: scene.camera.pan(right: 0, up: Self.moveStep, aspectRatio: scene.aspectRatio)
        case .moveDown: scene.camera.pan(right: 0, up: -Self.moveStep, aspectRatio: scene.aspectRatio)
        case .zoomIn: scene.camera.zoom(by: Self.zoomStep)
        case .zoomOut: scene.camera.zoom(by: 1 / Self.zoomStep)
        case .reset: scene.camera = .initial
        }
    }

    override func layout() {
        super.layout()
        if bounds.width > 0, bounds.height > 0 { scene.aspectRatio = Float(bounds.width / bounds.height) }
    }

    // MARK: Mouse and trackpad

    /// The scene never handles events itself.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isPanning = event.modifierFlags.contains(.shift)
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) { drag(event, pans: isPanning) }

    override func mouseUp(with event: NSEvent) { NSCursor.pop() }

    override func rightMouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }

    override func rightMouseDragged(with event: NSEvent) { drag(event, pans: true) }

    override func otherMouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }

    override func otherMouseDragged(with event: NSEvent) { drag(event, pans: true) }

    private func drag(_ event: NSEvent, pans: Bool) { drag(by: CGSize(width: event.deltaX, height: event.deltaY), pans: pans) }

    /// Follows the pointer; `offset` grows to the right and downwards.
    func drag(by offset: CGSize, pans: Bool) {
        let x = Float(offset.width), y = Float(offset.height)
        if pans {
            let height = Float(max(bounds.height, 1))
            scene.camera.pan(right: x / height, up: -y / height, aspectRatio: scene.aspectRatio)
        } else {
            scene.camera.rotate(horizontally: x * Self.rotationPerPoint, vertically: y * Self.rotationPerPoint)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        // No momentum: the zoom stops with the fingers.
        guard event.momentumPhase.isEmpty else { return }
        let delta = Float(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1)
        scene.camera.zoom(by: exp(min(max(delta, -1), 1)))
    }

    override func magnify(with event: NSEvent) { scene.camera.zoom(by: 1 + Float(event.magnification)) }

    override func rotate(with event: NSEvent) { scene.camera.rotate(horizontally: Float(event.rotation) * .pi / 180, vertically: 0) }

    override func smartMagnify(with event: NSEvent) { perform(.reset) }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { true }
    override var focusRingType: NSFocusRingType { get { .exterior } set {} }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: 3, dy: 3) }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: 4, yRadius: 4).fill() }

    override func keyDown(with event: NSEvent) {
        guard let step = Self.step(for: event) else { return super.keyDown(with: event) }
        perform(step)
    }

    /// The step of a key; `nil` leaves the key to the responder chain (shortcuts, Tab).
    static func step(for event: NSEvent) -> Step? {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard modifiers.isSubset(of: .shift) else { return nil }
        let moves = modifiers.contains(.shift)
        switch event.specialKey {
        case .leftArrow: return moves ? .moveLeft : .rotateLeft
        case .rightArrow: return moves ? .moveRight : .rotateRight
        case .upArrow: return moves ? .moveUp : .rotateUp
        case .downArrow: return moves ? .moveDown : .rotateDown
        default: break
        }
        switch event.characters {
        case "+", "=": return .zoomIn
        case "-": return .zoomOut
        case "0": return .reset
        default: return nil
        }
    }
}

@MainActor
final class ModelPreviewViewController: PreviewContentViewController {
    let content: ModelPreviewContent
    private(set) var modelView: ModelInteractionView!
    private(set) var dimensionsLabel: NSTextField?
    private(set) var countsLabel: NSTextField!

    init(content: ModelPreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let model = ModelInteractionView(scene: ModelScene(mesh: content.mesh))
        model.setAccessibilityLabel(loc("preview.model.accessibility.label \(content.item.displayName)"))
        model.setAccessibilityValue(content.facts.spokenText)
        model.setAccessibilityHelp(loc("preview.model.accessibility"))
        model.toolTip = loc("preview.model.help")
        modelView = model

        let counts = PreviewUI.label(content.facts.countsText)
        countsLabel = counts
        var lines = [counts]
        if let dimensions = content.facts.dimensionsText {
            let label = PreviewUI.label(dimensions, color: .labelColor, selectable: true)
            dimensionsLabel = label
            lines.insert(label, at: 0)
        }
        for label in lines {
            label.toolTip = label.stringValue
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let facts = NSStackView(views: lines)
        facts.orientation = .vertical
        facts.alignment = .leading
        facts.spacing = 1
        let zoomOut = ClosureButton(symbol: "minus.magnifyingglass", label: loc("preview.pdf.zoomOut")) { [weak model] in model?.perform(.zoomOut) }
        let zoomIn = ClosureButton(symbol: "plus.magnifyingglass", label: loc("preview.pdf.zoomIn")) { [weak model] in model?.perform(.zoomIn) }
        let reset = ClosureButton(symbol: "arrow.counterclockwise", label: loc("preview.model.resetView")) { [weak model] in model?.perform(.reset) }
        view = PreviewUI.column([PreviewUI.bar([facts, PreviewUI.spacer(), zoomOut, zoomIn, reset])], content: model)
    }

    override var preferredFocusView: NSView? { modelView }
}
