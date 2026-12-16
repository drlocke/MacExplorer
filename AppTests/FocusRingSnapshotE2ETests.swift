import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Focus rings of the custom focusable elements in a real window (A11Y-G048, A11Y-G133): with
    /// Increase Contrast, a tab, a breadcrumb segment and a breadcrumb chevron focused from the
    /// keyboard draw the 2-pt `labelColor` outline around their shape, in light and dark
    /// appearance, and unfocused they draw none. The renders before and after are the
    /// reference screenshots in `build/snapshots/focus-rings` of the repository.
    ///
    /// The hosted test app is never active, so the system's accent ring (drawn only in the key
    /// window) cannot be captured here; its shape and the keyboard-only rule are covered by
    /// ExplorerDesignTests/FocusRingTests.
    @Suite(.timeLimit(.minutes(2))) struct FocusRingSnapshotE2ETests {
        /// `build/snapshots/focus-rings` of the repository the tests were built from.
        static var outputRoot: URL {
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appending(components: "build", "snapshots", "focus-rings", directoryHint: .isDirectory)
        }

        /// The focusable custom views of a window by class name.
        static func focusViews(in root: NSView, className: String) -> [FocusRingView] {
            descendants(of: root, ofType: FocusRingView.self).filter { String(describing: type(of: $0)) == className && !$0.isHidden && $0.bounds.width > 4 }
        }

        /// The pixels of a view (with a margin for rings drawn outside the bounds) in an
        /// appearance, as RGBA bytes.
        static func render(_ view: NSView, appearance: NSAppearance) throws -> (bitmap: NSBitmapImageRep, bytes: [UInt8]) {
            var rendered: NSBitmapImageRep?
            appearance.performAsCurrentDrawingAppearance {
                view.needsDisplay = true
                view.displayIfNeeded()
                if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    rendered = bitmap
                }
            }
            let bitmap = try #require(rendered, "the view renders")
            let width = bitmap.pixelsWide
            let height = bitmap.pixelsHigh
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            for y in 0..<height {
                for x in 0..<width {
                    let colour = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
                    let index = (y * width + x) * 4
                    bytes[index] = UInt8(clamping: Int(((colour?.redComponent ?? 0) * 255).rounded()))
                    bytes[index + 1] = UInt8(clamping: Int(((colour?.greenComponent ?? 0) * 255).rounded()))
                    bytes[index + 2] = UInt8(clamping: Int(((colour?.blueComponent ?? 0) * 255).rounded()))
                    bytes[index + 3] = UInt8(clamping: Int(((colour?.alphaComponent ?? 0) * 255).rounded()))
                }
            }
            return (bitmap, bytes)
        }

        /// The number of pixels that differ clearly between two renders of the same size.
        static func differingPixels(_ lhs: [UInt8], _ rhs: [UInt8]) -> Int {
            guard lhs.count == rhs.count else { return max(lhs.count, rhs.count) / 4 }
            var count = 0
            for index in stride(from: 0, to: lhs.count, by: 4) {
                let delta = (0..<4).map { abs(Int(lhs[index + $0]) - Int(rhs[index + $0])) }.max() ?? 0
                if delta > 40 { count += 1 }
            }
            return count
        }

        @Test(arguments: ["light", "dark"])
        func keyboardFocusDrawsTheContrastOutlineOnCustomElements(appearanceName: String) async throws {
            var values = AccessibilityEnvironment.Snapshot()
            values.increaseContrast = true
            // Keyboard navigation (Full Keyboard Access) makes the chrome's elements key views.
            values.fullKeyboardAccessEnabled = true
            let accessibility = AccessibilityEnvironment(source: FixedAccessibilitySource(values))
            let fixture = try await AppTestFixture.make { $0.accessibility = accessibility }
            defer { fixture.tearDown() }
            try fixture.file("Documents/Reports/summary.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: try fixture.folder("Documents/Reports"))
            let second = window.openTab(at: .appFolder(try fixture.folder("Music")), activate: false)
            window.select(tab)
            try await fixture.waitUntilLoaded(tab)
            _ = second
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            let appearance = try #require(NSAppearance(named: appearanceName == "dark" ? .darkAqua : .aqua))
            nsWindow.appearance = appearance
            nsWindow.layoutIfNeeded()
            await settle(300)
            let root = try #require(nsWindow.contentView)
            let output = Self.outputRoot
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            var checked: [String] = []
            for className in ["TabView", "BreadcrumbSegmentView", "BreadcrumbChevronView"] {
                let candidates = Self.focusViews(in: root, className: className)
                let element = try #require(candidates.first { $0.acceptsKeyboardFocus }, "the window has a focusable \(className) (\(candidates.count) found)")
                #expect(element.increasesContrast, "\(className) follows Increase Contrast")
                nsWindow.makeFirstResponder(nil)
                await settle(50)
                let unfocused = try Self.render(element, appearance: appearance)
                #expect(!element.showsFocusRing)
                // Focus from the keyboard (no mouse event is being handled).
                #expect(nsWindow.makeFirstResponder(element), "\(className) takes the keyboard focus")
                await settle(50)
                #expect(element.hasFocus && element.focusOrigin == .keyboard, "\(className) has keyboard focus")
                #expect(element.showsFocusRing, "\(className) shows its focus ring")
                let focused = try Self.render(element, appearance: appearance)
                let changed = Self.differingPixels(unfocused.bytes, focused.bytes)
                // A 2-pt outline around even a small element changes well over 40 pixels.
                #expect(changed > 40, "\(className) (\(appearanceName)): the focused render draws the outline (\(changed) pixels changed)")
                for (suffix, rendered) in [("unfocused", unfocused.bitmap), ("focused", focused.bitmap)] {
                    let file = output.appending(component: "\(className)-\(appearanceName)-\(suffix).png")
                    try rendered.representation(using: .png, properties: [:])?.write(to: file)
                    #expect(FileManager.default.fileExists(atPath: file.path))
                }
                checked.append(className)
                nsWindow.makeFirstResponder(nil)
            }
            #expect(checked.count == 3)
        }
    }
}
