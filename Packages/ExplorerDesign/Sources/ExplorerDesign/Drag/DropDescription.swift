import AppKit
import ExplorerCore
import Foundation

/// What a drop onto a MacExplorer target will do, as the Windows drop description says it
/// (OPS-024): "Move to “Docs”", "Copy to “Docs”", "Create Alias in “Docs”", "Open with Preview",
/// "Move to Trash".
///
/// The drop policy of the browser (BrowserUI/Model) decides the operation; the label text and
/// the performed operation come from the same value, so they cannot disagree.
public nonisolated struct DropDescription: Hashable, Sendable {
    /// The operation a drop performs.
    public enum Operation: Hashable, Sendable {
        /// Move into the destination folder.
        case move
        /// Copy into the destination folder (also Send To and archive targets).
        case copy
        /// Create aliases in the destination folder.
        case createAlias
        /// Open the dragged items with an application.
        case openWith(applicationName: String)
        /// Move the dragged items to the Trash.
        case moveToTrash
        /// Copy into an archive being browsed (drops into archives always copy).
        case copyIntoArchive
    }

    /// The operation.
    public var operation: Operation
    /// The display name of the destination folder or archive ("Docs"); unused for Open With and Trash.
    public var destinationName: String

    /// A description.
    public init(operation: Operation, destinationName: String = "") {
        self.operation = operation
        self.destinationName = destinationName
    }

    /// The label text in the UI language.
    public var text: String {
        switch operation {
        case .move: loc("design.drop.move \(destinationName)")
        case .copy, .copyIntoArchive: loc("design.drop.copy \(destinationName)")
        case .createAlias: loc("design.drop.alias \(destinationName)")
        case .openWith(let application): loc("design.drop.openWith \(application)")
        case .moveToTrash: loc("design.drop.trash")
        }
    }

    /// The SF Symbol drawn before the text.
    public var symbolName: String {
        switch operation {
        case .move: SymbolCatalog.Glyph.dropMove.name
        case .copy, .copyIntoArchive: SymbolCatalog.Glyph.dropCopy.name
        case .createAlias: SymbolCatalog.Glyph.dropAlias.name
        case .openWith: SymbolCatalog.Glyph.dropOpenWith.name
        case .moveToTrash: SymbolCatalog.Glyph.dropTrash.name
        }
    }

    /// The system drag operation matching the description (for `draggingUpdated` results).
    public var dragOperation: NSDragOperation {
        switch operation {
        case .move, .moveToTrash: .move
        case .copy, .copyIntoArchive: .copy
        case .createAlias: .link
        case .openWith: .generic
        }
    }
}

/// The size and position of the drop-description label and the multi-item count badge with an
/// enlarged pointer (A11Y-G110).
///
/// The factor is the pointer size factor (System Settings ▸ Accessibility ▸ Display ▸ Pointer
/// size, read by ExplorerSystem; 1.0 when unreadable), or 2.5 with
/// `accessibility.dragLabelSize = large`. Font and padding scale by `min(factor, 2.5)`; the label
/// sits `16 × factor + 8` points below and right of the pointer hotspot and moves to the other
/// side of the pointer when it would leave the screen's visible frame.
public nonisolated struct DropDescriptionHUDLayout: Hashable, Sendable {
    /// The largest scale of label and badge.
    public static let maximumScale = 2.5
    /// The base label font size.
    public static let baseFontSize: CGFloat = 12
    /// The base horizontal padding.
    public static let baseHorizontalPadding: CGFloat = 8
    /// The base vertical padding.
    public static let baseVerticalPadding: CGFloat = 4
    /// The base symbol size.
    public static let baseSymbolSize: CGFloat = 12

    /// The effective pointer factor (≥ 1).
    public let factor: Double

    /// The layout for a pointer factor and the `accessibility.dragLabelSize` setting.
    public init(pointerFactor: Double, dragLabelSize: AppSettings.DragLabelSize = .followPointerSize) {
        switch dragLabelSize {
        case .large:
            factor = Self.maximumScale
        case .followPointerSize:
            factor = pointerFactor.isFinite && pointerFactor >= 1 ? pointerFactor : 1
        }
    }

    /// The scale of font, padding and badge: `min(factor, 2.5)`.
    public var scale: CGFloat { CGFloat(min(factor, Self.maximumScale)) }

    /// The distance of the label from the pointer hotspot: `16 × factor + 8`.
    public var offset: CGFloat { CGFloat(16 * factor + 8) }

    /// The label font size.
    public var fontSize: CGFloat { Self.baseFontSize * scale }

    /// The symbol size.
    public var symbolSize: CGFloat { Self.baseSymbolSize * scale }

    /// The padding around the content.
    public var padding: NSEdgeInsets {
        NSEdgeInsets(top: Self.baseVerticalPadding * scale, left: Self.baseHorizontalPadding * scale,
                     bottom: Self.baseVerticalPadding * scale, right: Self.baseHorizontalPadding * scale)
    }

    /// The scale of the multi-item drag count badge (OPS-036).
    public var countBadgeScale: CGFloat { scale }

    /// The label frame in screen coordinates for a label of `size` at `mouseLocation`: below
    /// and right of the pointer, flipped to the left or above where the visible frame ends.
    public func frame(for size: CGSize, mouseLocation: CGPoint, visibleFrame: CGRect) -> CGRect {
        var origin = CGPoint(x: mouseLocation.x + offset, y: mouseLocation.y - offset - size.height)
        if origin.x + size.width > visibleFrame.maxX { origin.x = mouseLocation.x - offset - size.width }
        if origin.y < visibleFrame.minY { origin.y = mouseLocation.y + offset }
        origin.x = min(max(origin.x, visibleFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - size.width))
        origin.y = min(max(origin.y, visibleFrame.minY), max(visibleFrame.minY, visibleFrame.maxY - size.height))
        return CGRect(origin: origin, size: size)
    }
}
