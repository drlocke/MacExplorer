import AppKit
import ExplorerCore
import Foundation

/// The visual state of one item view (row, icon or tile).
public struct ItemVisualState: Hashable, Sendable {
    /// The item is selected.
    public var isSelected: Bool
    /// The view is first responder in the key window: the selection is emphasized (accent
    /// colour) instead of gray (VIEW-142).
    public var isEmphasized: Bool
    /// The pointer is over the item (VIEW-143).
    public var isHovered: Bool
    /// The item has keyboard focus (the ring of VIEW-144/A11Y-G048).
    public var hasKeyboardFocus: Bool
    /// The item is cut and waits for a paste (VIEW-141).
    public var isCut: Bool
    /// The item is hidden and hidden items are shown (VIEW-140).
    public var isHidden: Bool
    /// The item is transparently compressed (`UF_COMPRESSED`, VIEW-114).
    public var isCompressed: Bool
    /// The item is encrypted (encrypted disk image or PDF, VIEW-114).
    public var isEncrypted: Bool
    /// The item is the current drop target (VIEW-145).
    public var isDropTarget: Bool
    /// The item is shown only because items below it match the filters (an expanded parent row
    /// in Details, VIEWS-G234): its name is drawn in the secondary text colour.
    public var isDimmed: Bool

    /// A state; everything off by default.
    public init(
        isSelected: Bool = false, isEmphasized: Bool = false, isHovered: Bool = false, hasKeyboardFocus: Bool = false,
        isCut: Bool = false, isHidden: Bool = false, isCompressed: Bool = false, isEncrypted: Bool = false, isDropTarget: Bool = false,
        isDimmed: Bool = false
    ) {
        self.isSelected = isSelected
        self.isEmphasized = isEmphasized
        self.isHovered = isHovered
        self.hasKeyboardFocus = hasKeyboardFocus
        self.isCut = isCut
        self.isHidden = isHidden
        self.isCompressed = isCompressed
        self.isEncrypted = isEncrypted
        self.isDropTarget = isDropTarget
        self.isDimmed = isDimmed
    }

    /// The state of an item's own attributes (hidden, compressed); selection, hover and focus
    /// come from the view.
    public init(item: FileItem, isCut: Bool, showsHiddenItems: Bool = true, isEncrypted: Bool = false) {
        self.init(isCut: isCut, isHidden: showsHiddenItems && item.isHiddenByFlagOrName,
                  isCompressed: item.flags.contains(.compressed), isEncrypted: isEncrypted)
    }

    /// Cut and hidden items are ghosted.
    public var isGhosted: Bool { isCut || isHidden }
}

/// How an item is drawn (VIEW-140, VIEW-141, VIEW-142, VIEW-114, A11Y-G090, A11Y-G092, A11Y-G093).
///
/// - **Ghosting**: cut and hidden items draw the icon at 50 % opacity (60 % with Increase
///   Contrast, so the state stays perceivable next to its badge) and the name in
///   ``Theme/ghostedName`` (α 0.595, ≥ 4.5 : 1; supersedes the 50 % name of VIEW-140/141).
/// - **Selection**: the full-row or icon/label highlight in the accent colour while the view is
///   first responder in the key window, gray otherwise; Increase Contrast adds a 1-pt border.
/// - **Hover**: a quaternary fill (not on selected items); Increase Contrast adds a border.
/// - **Colour-only signals** get mini-badges while Differentiate Without Colour or Increase
///   Contrast is on: `scissors` (cut), `eye.slash` (hidden), `archivebox` (compressed), `lock`
///   (encrypted); and a VoiceOver word (``accessibilityStates``).
public struct ItemStyle: Sendable {
    /// The layout family of the item view (which selection shape it draws).
    public enum Shape: String, Hashable, Sendable, CaseIterable {
        /// Details, List and Content rows: a full-row highlight.
        case row
        /// Icon layouts: a rounded rectangle behind the icon and a pill behind the label.
        case icon
        /// Tiles: a rounded rectangle around the tile.
        case tile
    }

    /// The environment and settings the style depends on.
    public struct Environment: Hashable, Sendable {
        /// Increase Contrast.
        public var increasesContrast: Bool
        /// Colour-only signals get their badge (Differentiate Without Colour or Increase Contrast).
        public var showsNonColorBadges: Bool
        /// Secondary text uses the high-contrast token.
        public var increasesTextContrast: Bool
        /// `view.colorCompressedEncrypted` (VIEW-114).
        public var colorsCompressedAndEncrypted: Bool
        /// `view.highlightOnHover` (VIEW-143).
        public var highlightsOnHover: Bool
        /// Glow and shine effects are off (Reduce Highlighting Effects).
        public var reducesHighlightingEffects: Bool

        /// An environment; the defaults are those of a system without accessibility options.
        public init(
            increasesContrast: Bool = false, showsNonColorBadges: Bool = false, increasesTextContrast: Bool = false,
            colorsCompressedAndEncrypted: Bool = false, highlightsOnHover: Bool = true, reducesHighlightingEffects: Bool = false
        ) {
            self.increasesContrast = increasesContrast
            self.showsNonColorBadges = showsNonColorBadges
            self.increasesTextContrast = increasesTextContrast
            self.colorsCompressedAndEncrypted = colorsCompressedAndEncrypted
            self.highlightsOnHover = highlightsOnHover
            self.reducesHighlightingEffects = reducesHighlightingEffects
        }

        /// The environment of the accessibility state and the view settings.
        @MainActor
        public init(_ environment: AccessibilityEnvironment, settings: AppSettings) {
            self.init(
                increasesContrast: environment.increasesContrast,
                showsNonColorBadges: environment.showsNonColorBadges,
                increasesTextContrast: environment.increasesTextContrast,
                colorsCompressedAndEncrypted: settings.view.colorCompressedEncrypted,
                highlightsOnHover: settings.view.highlightOnHover,
                reducesHighlightingEffects: environment.reducesHighlightingEffects
            )
        }
    }

    /// A mini-badge replacing a colour-only signal (A11Y-G092), drawn in `labelColor`.
    public enum MiniBadge: String, Hashable, Sendable, CaseIterable {
        /// Cut item (`scissors`).
        case cut
        /// Hidden item (`eye.slash`).
        case hidden
        /// Compressed name colour (`archivebox`).
        case compressed
        /// Encrypted name colour (`lock`).
        case encrypted

        /// The SF Symbol.
        public var symbolName: String {
            switch self {
            case .cut: SymbolCatalog.Glyph.cut.name
            case .hidden: SymbolCatalog.Glyph.hidden.name
            case .compressed: SymbolCatalog.Glyph.compressed.name
            case .encrypted: SymbolCatalog.Glyph.locked.name
            }
        }

        /// The spoken word.
        public var accessibilityDescription: String {
            switch self {
            case .cut: ItemSpeechFormatter.State.cut.word
            case .hidden: ItemSpeechFormatter.State.hidden.word
            case .compressed: loc("design.item.state.compressed")
            case .encrypted: loc("design.item.state.encrypted")
            }
        }
    }

    /// The icon opacity for ghosting (Windows parity).
    public static let ghostedIconAlpha: CGFloat = 0.5
    /// The icon opacity for ghosting with Increase Contrast.
    public static let ghostedIconAlphaHighContrast: CGFloat = 0.6

    /// The visual state.
    public let state: ItemVisualState
    /// The environment.
    public let environment: Environment
    /// The selection shape.
    public let shape: Shape

    /// The style of an item.
    public init(state: ItemVisualState, environment: Environment = Environment(), shape: Shape = .row) {
        self.state = state
        self.environment = environment
        self.shape = shape
    }

    /// The icon opacity: 50 % for cut and hidden items, 60 % with Increase Contrast.
    public var iconAlpha: CGFloat {
        guard state.isGhosted else { return 1 }
        return environment.increasesContrast ? Self.ghostedIconAlphaHighContrast : Self.ghostedIconAlpha
    }

    /// Whether the selection is drawn in the accent colour (emphasized) or gray.
    public var usesEmphasizedSelection: Bool { state.isSelected && state.isEmphasized }

    /// The name colour.
    public var nameColor: NSColor {
        if usesEmphasizedSelection, shape == .row { return Theme.selectedText }
        if state.isGhosted { return Theme.ghostedName }
        if state.isDimmed {
            return Theme.Palette(increasesTextContrast: environment.increasesTextContrast, increasesContrast: environment.increasesContrast).secondaryText
        }
        if environment.colorsCompressedAndEncrypted {
            if state.isEncrypted { return Theme.encryptedName }
            if state.isCompressed { return Theme.compressedName }
        }
        return Theme.primaryText
    }

    /// The secondary text colour (columns, Tiles and Content lines).
    public var secondaryTextColor: NSColor {
        if usesEmphasizedSelection, shape == .row { return Theme.selectedText }
        if state.isGhosted { return Theme.ghostedName }
        return Theme.Palette(increasesTextContrast: environment.increasesTextContrast, increasesContrast: environment.increasesContrast).secondaryText
    }

    /// The selection fill, `nil` when not selected.
    public var selectionFill: NSColor? {
        guard state.isSelected else { return nil }
        return state.isEmphasized ? Theme.selectionFill : Theme.unemphasizedSelectionFill
    }

    /// The selection border width (1 pt with Increase Contrast, else 0).
    public var selectionBorderWidth: CGFloat {
        state.isSelected && environment.increasesContrast ? Metrics.contrastBorderWidth : 0
    }

    /// The hover fill, `nil` when not hovered, when hover highlighting is off or when selected.
    public var hoverFill: NSColor? {
        guard state.isHovered, environment.highlightsOnHover, !state.isSelected else { return nil }
        return Theme.hoverFill
    }

    /// The hover border width (1 pt with Increase Contrast).
    public var hoverBorderWidth: CGFloat { hoverFill != nil && environment.increasesContrast ? Metrics.contrastBorderWidth : 0 }

    /// The drop-target fill; drop-target glow is off with Reduce Highlighting Effects (only the
    /// border remains).
    public var dropTargetFill: NSColor? {
        guard state.isDropTarget, !environment.reducesHighlightingEffects else { return nil }
        return Theme.dropTargetFill
    }

    /// Whether the drop target draws its border.
    public var drawsDropTargetBorder: Bool { state.isDropTarget }

    /// The mini-badges that replace colour-only signals.
    public var miniBadges: [MiniBadge] {
        guard environment.showsNonColorBadges else { return [] }
        var badges: [MiniBadge] = []
        if state.isCut { badges.append(.cut) }
        if state.isHidden { badges.append(.hidden) }
        // Encrypted items always carry the lock (VIEW-163), which is their non-colour signal;
        // compressed items get a badge only while their name is coloured (VIEW-114).
        if state.isEncrypted { badges.append(.encrypted) }
        if state.isCompressed, environment.colorsCompressedAndEncrypted { badges.append(.compressed) }
        return badges
    }

    /// The words VoiceOver adds for states that Core's `ItemSpeechFormatter` does not know
    /// (compressed and encrypted names while their colour is shown).
    public var accessibilityStates: [String] {
        guard environment.colorsCompressedAndEncrypted else { return [] }
        var words: [String] = []
        if state.isCompressed { words.append(MiniBadge.compressed.accessibilityDescription) }
        if state.isEncrypted { words.append(MiniBadge.encrypted.accessibilityDescription) }
        return words
    }

    // MARK: Geometry

    /// The selection or hover shapes in the item view: the full row, the icon's rounded
    /// rectangle plus the label's pill, or the tile.
    public func highlightPaths(bounds: CGRect, iconRect: CGRect, labelRect: CGRect) -> [NSBezierPath] {
        switch shape {
        case .row:
            return [NSBezierPath(rect: bounds)]
        case .icon:
            let icon = NSBezierPath(roundedRect: iconRect.insetBy(dx: -4, dy: -4), xRadius: Metrics.iconSelectionCornerRadius,
                                    yRadius: Metrics.iconSelectionCornerRadius)
            let pillRect = labelRect.insetBy(dx: -4, dy: -1)
            let radius = min(pillRect.height / 2, Metrics.iconSelectionCornerRadius * 2)
            return [icon, NSBezierPath(roundedRect: pillRect, xRadius: radius, yRadius: radius)]
        case .tile:
            return [NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: Metrics.tileSelectionCornerRadius,
                                 yRadius: Metrics.tileSelectionCornerRadius)]
        }
    }

    /// Draws selection, hover and drop-target backgrounds into the current context.
    @MainActor
    public func drawBackground(bounds: CGRect, iconRect: CGRect, labelRect: CGRect) {
        let paths = highlightPaths(bounds: bounds, iconRect: iconRect, labelRect: labelRect)
        if let fill = selectionFill ?? hoverFill {
            fill.setFill()
            paths.forEach { $0.fill() }
            let border = selectionFill != nil ? selectionBorderWidth : hoverBorderWidth
            if border > 0 {
                (selectionFill != nil ? Theme.selectionBorder : Theme.hoverBorder).setStroke()
                for path in paths {
                    path.lineWidth = border
                    path.stroke()
                }
            }
        }
        if let fill = dropTargetFill {
            fill.setFill()
            paths.forEach { $0.fill() }
        }
        if drawsDropTargetBorder {
            Theme.dropTargetBorder.setStroke()
            for path in paths {
                path.lineWidth = 2
                path.stroke()
            }
        }
    }
}
