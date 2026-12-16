import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import ExplorerChromeUI

/// The details pane's header as drawn (PANE-070, PANE-080): at every pane width and text size the
/// name and the type/size line sit below the thumbnail, and neither the thumbnail nor its badges
/// (the default application's icon on a document thumbnail) reach them.
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct DetailsPaneHeaderLayoutTests {
    /// Thumbnails and icons of one grey, and an application icon for every type, so the header
    /// shows a thumbnail with the application badge.
    private final class SolidImageProvider: ItemImageProviding, @unchecked Sendable {
        // @unchecked: immutable after init.
        let image: CGImage

        init(image: CGImage) {
            self.image = image
        }

        /// A 64 × 64 grey bitmap.
        static func solidImage() -> CGImage? {
            let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.setFillColor(CGColor(gray: 0.4, alpha: 1))
            context?.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            return context?.makeImage()
        }

        func placeholderIcon(for request: IconRequest) -> IconImage? { IconImage(cgImage: image, pointSize: request.pointSize, scale: request.scale) }
        func icon(for request: IconRequest) async -> IconImage? { IconImage(cgImage: image, pointSize: request.pointSize, scale: request.scale) }
        func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? { ThumbnailImage(cgImage: image, scale: request.scale, source: .quickLook) }
        func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome { .thumbnail(ThumbnailImage(cgImage: image, scale: request.scale, source: .quickLook)) }
        func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? { nil }
        func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? {
            IconImage(cgImage: image, pointSize: pointSize, scale: scale)
        }
    }

    private static func iconView(in view: NSView) -> ItemIconView? {
        if let icon = view as? ItemIconView { return icon }
        for subview in view.subviews { if let icon = iconView(in: subview) { return icon } }
        return nil
    }

    @Test(arguments: [1.0, 2.25])
    func theNameAndTypeLinesNeverOverlapTheThumbnailOrItsBadge(textScale factor: Double) async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        fixture.folders(["Documents"])
        // A Markdown document: its thumbnail carries the default application's icon.
        var document = FileItem(url: fixture.url("Documents/Meeting notes with a long name that wraps.md"), kind: .file, typeDescription: "Markdown", size: 54)
        document.contentType = UTType(filenameExtension: "md") ?? .plainText
        fixture.fileSystem.add(document)
        let window = try await fixture.openWindow(at: "Documents")
        let model = DetailsPaneModel(windowModel: window, dependencies: fixture.dependencies)
        model.setActive(true)
        defer { model.setActive(false) }
        try fixture.select(["Meeting notes with a long name that wraps.md"], in: window.activeTab)
        model.refreshNow()
        await model.waitForLoads()
        model.rebuild()
        let header = model.content.header
        _ = try #require(header.subtitle, "the document has a type/size line")
        let provider = SolidImageProvider(image: try #require(SolidImageProvider.solidImage()))
        let scale = TextScale(customFactor: factor)
        for width in [CGFloat(140), 200, 260, 320, 480] {
            let layout = DetailsHeaderLayout()
            let hosting = NSHostingView(rootView: DetailsPaneView(model: model, imageProvider: provider, environment: fixture.dependencies.environment,
                                                                  pasteboard: fixture.testPasteboard.pasteboard, textScale: scale, headerLayout: layout,
                                                                  anchor: { _ in nil }))
            let host = fixture.host(hosting, size: NSSize(width: width, height: 900))
            hosting.layoutSubtreeIfNeeded()
            // The thumbnail and its application badge load.
            try await eventuallyOnMain("the thumbnail shows its badge at \(width) pt") {
                hosting.layoutSubtreeIfNeeded()
                return Self.iconView(in: hosting)?.badgePlan.badges.contains { $0.kind == .applicationIcon } == true
                    && layout.thumbnailArea.height > 0 && layout.name.height > 0 && layout.subtitle.height > 0
            }
            let icon = try #require(Self.iconView(in: hosting))
            let area = layout.thumbnailArea
            // The badges sit on the thumbnail, and the thumbnail inside its (clipped) area.
            for badge in icon.badgePlan.badges {
                #expect(icon.bounds.insetBy(dx: -0.5, dy: -0.5).contains(badge.frame), "\(badge.kind) stays on the thumbnail at \(width) pt: \(badge.frame) in \(icon.bounds)")
            }
            var drawn = icon.convert(icon.bounds, to: hosting)
            if !hosting.isFlipped { drawn.origin.y = hosting.bounds.height - drawn.maxY }
            #expect(area.insetBy(dx: -1, dy: -1).contains(drawn), "the thumbnail is drawn in its area at \(width) pt: \(drawn) in \(area)")
            #expect(area.minX >= -0.5 && area.maxX <= width + 0.5, "the area fits the pane at \(width) pt: \(area)")
            for (label, frame) in [("name", layout.name), ("type line", layout.subtitle)] {
                #expect(!frame.insetBy(dx: 0.5, dy: 0.5).intersects(area), "the \(label) overlaps the thumbnail at \(width) pt, \(factor)×: \(frame) vs \(area)")
                #expect(frame.minY >= area.maxY - 0.5, "the \(label) is below the thumbnail at \(width) pt, \(factor)×: \(frame) vs \(area)")
                #expect(frame.minX >= -0.5 && frame.maxX <= width + 0.5, "the \(label) fits the pane at \(width) pt: \(frame)")
            }
            #expect(!layout.name.insetBy(dx: 0.5, dy: 0.5).intersects(layout.subtitle), "the name and the type line do not overlap at \(width) pt")
            #expect(layout.subtitle.minY >= layout.name.maxY - 0.5, "the type line follows the name")
            host.orderOut(nil)
            hosting.removeFromSuperview()
        }
    }
    // MARK: Action buttons at the app's text size (A11Y-G081)

    /// The control size grows with the scaled title at every text-size step: small at 100 %, and
    /// always tall enough for the title's line (bordered push buttons keep the height of their
    /// control size whatever their font).
    @Test func theButtonMetricsFitTheScaledTitleAtEveryStep() {
        #expect(ScaledButtonMetrics.fontSize(textScale: 1) == NSFont.smallSystemFontSize)
        #expect(ScaledButtonMetrics.controlSize(fontSize: ScaledButtonMetrics.fontSize(textScale: 1)) == .small, "unchanged at 100 %")
        var previous: CGFloat = 0
        for step in [0.85, 1, 1.25, 1.5, 1.75, 2, 2.25] {
            let size = ScaledButtonMetrics.fontSize(textScale: step)
            let expected = (NSFont.smallSystemFontSize * CGFloat(step)).rounded()
            #expect(abs(size - expected) < 0.001, "\(step)×: \(size) pt")
            let control = ScaledButtonMetrics.controlSize(fontSize: size)
            let height = ScaledButtonMetrics.height(of: control)
            #expect(height >= ScaledButtonMetrics.neededHeight(fontSize: size), "\(step)×: \(size) pt in a \(height)-pt control")
            #expect(height >= previous, "the control never shrinks as the text grows")
            previous = height
        }
        #expect(ScaledButtonMetrics.controlSize(fontSize: ScaledButtonMetrics.fontSize(textScale: 2.25)) == .extraLarge)
    }

    /// Open, Share…, Quick Look and Properties… take the app's text size: the titles are drawn at
    /// the scaled size, never clipped, and the buttons grow with them (the 225 % render showed
    /// them at 100 %).
    @Test func theActionButtonsFollowTheAppTextSize() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        fixture.folders(["Documents"])
        var document = FileItem(url: fixture.url("Documents/Budget.md"), kind: .file, typeDescription: "Markdown", size: 54)
        document.contentType = UTType(filenameExtension: "md") ?? .plainText
        fixture.fileSystem.add(document)
        let window = try await fixture.openWindow(at: "Documents")
        let model = DetailsPaneModel(windowModel: window, dependencies: fixture.dependencies)
        model.setActive(true)
        defer { model.setActive(false) }
        try fixture.select(["Budget.md"], in: window.activeTab)
        model.refreshNow()
        await model.waitForLoads()
        model.rebuild()
        let actions = model.content.actions
        try #require(actions.count >= 2, "a file has action buttons: \(actions.map(\.command))")
        var heights: [Double: CGFloat] = [:]
        for factor in [1.0, 2.25] {
            let layout = DetailsHeaderLayout()
            let hosting = NSHostingView(rootView: DetailsPaneView(model: model, imageProvider: nil, environment: fixture.dependencies.environment,
                                                                  pasteboard: fixture.testPasteboard.pasteboard, textScale: TextScale(customFactor: factor),
                                                                  headerLayout: layout, anchor: { _ in nil }))
            let host = fixture.host(hosting, size: NSSize(width: 600, height: 1_200))
            try await eventuallyOnMain("the buttons are laid out at \(factor)×") {
                hosting.layoutSubtreeIfNeeded()
                return actions.allSatisfy { (layout.actionButtons[$0.command]?.height ?? 0) > 0 }
            }
            let fontSize = ScaledButtonMetrics.fontSize(textScale: factor)
            let font = NSFont.systemFont(ofSize: fontSize)
            for action in actions {
                let frame = try #require(layout.actionButtons[action.command])
                let title = (action.title as NSString).size(withAttributes: [.font: font])
                #expect(frame.height >= ScaledButtonMetrics.neededHeight(fontSize: fontSize) - 0.5,
                        "\(action.command) at \(factor)×: \(frame.height) pt for a \(fontSize)-pt title")
                #expect(frame.width >= ceil(title.width), "\(action.command) at \(factor)×: the title (\(title.width) pt) fits \(frame.width) pt")
                #expect(frame.minX >= -0.5 && frame.maxX <= 600.5, "\(action.command) stays in the pane")
            }
            heights[factor] = actions.compactMap { layout.actionButtons[$0.command]?.height }.max()
            host.orderOut(nil)
            hosting.removeFromSuperview()
        }
        let small = try #require(heights[1.0])
        let large = try #require(heights[2.25])
        #expect(large > small + 8, "the buttons grow with the text: \(small) → \(large) pt")

        // The narrowest pane (220 pt) at 225 %: a title wider than the pane shrinks to fit; no
        // button reaches beyond the pane's padding or loses its height.
        let width: CGFloat = 220
        let layout = DetailsHeaderLayout()
        let hosting = NSHostingView(rootView: DetailsPaneView(model: model, imageProvider: nil, environment: fixture.dependencies.environment,
                                                              pasteboard: fixture.testPasteboard.pasteboard, textScale: TextScale(customFactor: 2.25),
                                                              headerLayout: layout, anchor: { _ in nil }))
        let host = fixture.host(hosting, size: NSSize(width: width, height: 1_200))
        defer {
            host.orderOut(nil)
            hosting.removeFromSuperview()
        }
        try await eventuallyOnMain("the buttons are laid out in a narrow pane") {
            hosting.layoutSubtreeIfNeeded()
            return actions.allSatisfy { (layout.actionButtons[$0.command]?.height ?? 0) > 0 }
        }
        for action in actions {
            let frame = try #require(layout.actionButtons[action.command])
            #expect(frame.minX >= 13.5 && frame.maxX <= width - 13.5, "\(action.command) stays inside the 220-pt pane: \(frame)")
            #expect(frame.height >= large - 0.5, "\(action.command) keeps the height of its control size: \(frame.height) pt")
        }
    }
}
