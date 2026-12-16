import AppKit
import ExplorerCore
import Foundation
import QuartzCore
import SwiftUI
import Testing
@testable import ExplorerPreview

/// VIEW-157 (the crossfade timing) and A11Y-G094 (Invert Colours cannot be ignored per view):
/// the shared thumbnail timing. The item views' thumbnails are tested with ExplorerDesign's
/// `ItemIconView` (ItemIconViewTests).
@MainActor
struct ThumbnailViewsTests {
    @Test func theCrossfadeTakesFifteenHundredthsOfASecond() {
        #expect(ThumbnailViews.crossfadeDuration == 0.15)
    }

    @Test func invertColoursCannotBeIgnoredPerView() {
        // A11Y-G094, recorded on macOS 27.0.1 (26A434); the probe runs on every macOS the suite
        // runs on (26 included): SwiftUI's .accessibilityIgnoresInvertColors() leaves no trace in
        // the AppKit view and Core Animation layer trees of an NSHostingView nor in its
        // accessibility attributes, and layers and views have no exemption property; Invert
        // Colours inverts the whole display. So the "Keep photos in original colours" option is
        // not offered. If this test starts failing, the modifier does something on this macOS:
        // re-evaluate the option (ThumbnailViews).
        func tree(ignoringInvertColors: Bool) -> [String] {
            let host = NSHostingView(rootView: Color.red.frame(width: 40, height: 30).accessibilityIgnoresInvertColors(ignoringInvertColors))
            host.frame = NSRect(x: 0, y: 0, width: 40, height: 30)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            host.display()
            var lines: [String] = []
            func walk(_ layer: CALayer, _ depth: Int) {
                lines.append("\(depth) \(type(of: layer)) filters=\(layer.filters?.count ?? 0) compositing=\(layer.compositingFilter != nil) "
                    + "background=\(layer.backgroundFilters?.count ?? 0)")
                for sublayer in layer.sublayers ?? [] { walk(sublayer, depth + 1) }
            }
            func walkViews(_ view: NSView, _ depth: Int) {
                lines.append("\(depth) view \(type(of: view))")
                for subview in view.subviews { walkViews(subview, depth + 1) }
            }
            if let layer = host.layer { walk(layer, 0) }
            walkViews(host, 0)
            // The accessibility attributes the hosting view offers (an exemption would need one).
            let attributes = (host.value(forKey: "accessibilityAttributeNames") as? [String]) ?? []
            lines.append("attributes \(attributes.sorted())")
            for child in host.accessibilityChildren() ?? [] {
                let names = ((child as? NSObject)?.value(forKey: "accessibilityAttributeNames") as? [String]) ?? []
                lines.append("child attributes \(names.sorted())")
            }
            window.contentView = nil
            return lines
        }
        let plain = tree(ignoringInvertColors: false)
        #expect(!plain.isEmpty)
        #expect(plain.contains { $0.hasPrefix("attributes [") && $0.contains("AXRole") })
        #expect(tree(ignoringInvertColors: true) == plain)
        for selector in ["accessibilityIgnoresInvertColors", "setAccessibilityIgnoresInvertColors:", "ignoresInvertColors", "setIgnoresInvertColors:"] {
            #expect(!CALayer.instancesRespond(to: NSSelectorFromString(selector)), "\(selector)")
            #expect(!NSView.instancesRespond(to: NSSelectorFromString(selector)), "\(selector)")
        }
    }
}
