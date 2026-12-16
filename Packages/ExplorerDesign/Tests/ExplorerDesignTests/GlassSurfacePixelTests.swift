import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

/// A view that paints a vivid colour, the "content" behind a surface.
@MainActor
private final class StripedBackdrop: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemRed.setFill() // lint:allow test backdrop
        bounds.fill()
    }
}

/// A11Y-G091: with Reduce Transparency every glass surface (chrome, HUDs such as the drop
/// description, popovers such as the info tips) draws an opaque fill, so nothing behind it bleeds
/// through; it switches live and back.
extension GlassSurfaceTests {
// The gate trait comes from GlassSurfaceTests: a second one on the nested suite would make every
// case take two slots, and cases holding one slot while waiting for a second deadlock the gate.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct PixelChecks {
    /// The colour at the centre of `surface` when it is drawn over a red backdrop.
    private func centreColour(of surface: GlassSurfaceView, appearance: NSAppearance.Name = .aqua) throws -> NSColor {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 80))
        container.appearance = NSAppearance(named: appearance)
        let backdrop = StripedBackdrop(frame: container.bounds)
        container.addSubview(backdrop)
        surface.frame = container.bounds.insetBy(dx: 20, dy: 20)
        container.addSubview(surface)
        container.layoutSubtreeIfNeeded()
        let rep = try #require(container.bitmapImageRepForCachingDisplay(in: container.bounds))
        container.cacheDisplay(in: container.bounds, to: rep)
        let colour = try #require(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        surface.removeFromSuperview()
        return colour
    }

    private func resolved(_ color: NSColor, appearance: NSAppearance.Name = .aqua) -> NSColor? {
        var result: NSColor?
        (NSAppearance(named: appearance) ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            result = color.usingColorSpace(.sRGB)
        }
        return result
    }

    @Test(arguments: GlassSurfaceView.Material.allCases)
    func reduceTransparencyDrawsAnOpaqueFill(material: GlassSurfaceView.Material) async throws {
        let source = FakeAccessibilitySource()
        let environment = AccessibilityEnvironment(source: source)
        let surface = GlassSurfaceView(material: material, environment: environment)
        surface.contentView = NSView()
        #expect(surface.representation != .opaque)

        source.change { $0.reduceTransparency = true }
        await drainMainQueue()
        #expect(surface.representation == .opaque)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let colour = try centreColour(of: surface, appearance: appearance)
            let expected = try #require(resolved(GlassSurfaceView.opaqueColor(for: material), appearance: appearance))
            #expect(colour.alphaComponent > 0.99, "\(material) \(appearance.rawValue)")
            #expect(abs(colour.redComponent - expected.redComponent) < 0.05, "\(material) \(appearance.rawValue): \(colour) vs \(expected)")
            #expect(abs(colour.greenComponent - expected.greenComponent) < 0.05)
            #expect(abs(colour.blueComponent - expected.blueComponent) < 0.05)
            // No red from behind.
            #expect(!(colour.redComponent > 0.8 && colour.greenComponent < 0.4 && colour.blueComponent < 0.4))
        }

        // Increase Contrast makes surfaces solid too; turning both off restores the material.
        source.change {
            $0.reduceTransparency = false
            $0.increaseContrast = true
        }
        await drainMainQueue()
        #expect(surface.representation == .opaque)
        source.change { $0.increaseContrast = false }
        await drainMainQueue()
        #expect(surface.representation == GlassSurfaceView.representation(for: material, usesOpaqueSurfaces: false))
    }

    @Test func theDropDescriptionUsesTheOpaqueHUDWithReduceTransparency() async throws {
        let source = FakeAccessibilitySource()
        source.change { $0.reduceTransparency = true }
        let environment = AccessibilityEnvironment(source: source)
        let panel = DropDescriptionPanel(environment: environment)
        panel.update(DropDescription(operation: .copy, destinationName: "Documents"))
        let surface = try #require(panel.surfaceView)
        #expect(surface.material == .hud)
        #expect(surface.representation == .opaque)
        panel.hide()
    }
}
}
