import AppKit
import ExplorerDesignTestSupport
import Foundation
import Testing
@testable import ExplorerDesign

/// Plan §9 snapshots: rendering views and windows into images for visual review.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ViewSnapshotTests {
    /// A flipped view that fills its top half with a colour.
    final class TopHalfView: NSView {
        var color: NSColor = .systemRed
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) {
            color.setFill()
            NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height / 2).fill()
        }
    }

    /// The RGBA of a pixel (origin top-left).
    static func pixel(_ image: CGImage, x: Int, y: Int) -> (red: Int, green: Int, blue: Int) {
        var data = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: -x, y: -(image.height - y - 1), width: image.width, height: image.height))
        return (Int(data[0]), Int(data[1]), Int(data[2]))
    }

    @Test func aViewRendersAtTheRequestedScaleWithFlippedContentTopDown() throws {
        let view = TopHalfView(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
        view.appearance = NSAppearance(named: .aqua)
        let image = try #require(ViewSnapshot.image(of: view, scale: 2))
        #expect(image.width == 80 && image.height == 40)
        // The top half is red, the bottom half the (light) window background.
        let top = Self.pixel(image, x: 40, y: 5)
        #expect(top.red > 200 && top.green < 100)
        let bottom = Self.pixel(image, x: 40, y: 35)
        #expect(bottom.red > 200 && bottom.green > 200 && bottom.blue > 200)
    }

    @Test func layerBackedSubviewsAndDarkAppearanceAreRendered() throws {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        root.appearance = NSAppearance(named: .darkAqua)
        let child = NSView(frame: NSRect(x: 0, y: 0, width: 20, height: 40))
        child.wantsLayer = true
        child.layer?.backgroundColor = NSColor.systemBlue.cgColor
        root.addSubview(child)
        let image = try #require(ViewSnapshot.image(of: root, scale: 1))
        let left = Self.pixel(image, x: 5, y: 20)
        #expect(left.blue > 150 && left.red < 100)
        // The rest is the dark window background.
        let right = Self.pixel(image, x: 35, y: 20)
        #expect(right.red < 80 && right.green < 80 && right.blue < 80)
    }

    @Test func materialsAreLeftOutButTheirSubviewsAreRendered() throws {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        root.appearance = NSAppearance(named: .aqua)
        let material = NSVisualEffectView(frame: root.bounds)
        let label = TopHalfView(frame: material.bounds)
        label.color = .systemGreen
        material.addSubview(label)
        root.addSubview(material)
        #expect(ViewSnapshot.isMaterial(material))
        #expect(!ViewSnapshot.isMaterial(label))
        let image = try #require(ViewSnapshot.image(of: root, scale: 1))
        let top = Self.pixel(image, x: 20, y: 5)
        #expect(top.green > 120 && top.red < 120)
    }

    @Test func aWindowRendersItsContentAndPNGDataKeepsThePointSize() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 60, height: 30), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        let content = TopHalfView(frame: NSRect(x: 0, y: 0, width: 60, height: 30))
        window.contentView = content
        let data = try #require(ViewSnapshot.pngData(of: window))
        let bitmap = try #require(NSBitmapImageRep(data: data))
        #expect(bitmap.size == window.frame.size)
        #expect(ViewSnapshot.pngData(of: NSView(frame: .zero)) == nil)
    }
}
