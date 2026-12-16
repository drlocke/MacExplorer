import AppKit
import ExplorerCore
import QuartzCore

/// The thumbnail timing shared by the item views, Gallery, the details pane and the preview pane
/// (VIEW-157, A11Y-G094); the item views draw thumbnails with ExplorerDesign's `ItemIconView`.
///
/// Invert Colours (A11Y-G094): thumbnails and previews are never tinted or inverted by the app.
/// There is no "Keep photos in original colours" option, because nothing can exempt a view
/// from the system's inversion on macOS (recorded on macOS 27 by
/// `ThumbnailViewsTests.invertColoursCannotBeIgnoredPerView`): Invert Colours is a display
/// filter of the window server (`CAWindowServerDisplay.invertsColors`) applied to the composited
/// screen; AppKit only reports the state (`NSWorkspace.accessibilityDisplayShouldInvertColors`);
/// and SwiftUI's `.accessibilityIgnoresInvertColors()` leaves no trace in an `NSHostingView`'s
/// views or layers (no layer flag, filter or compositing filter), unlike iOS's Smart Invert.
@MainActor
public enum ThumbnailViews {
    /// The crossfade when a thumbnail replaces the type icon (0.15 s, VIEW-157).
    public static let crossfadeDuration: CFTimeInterval = 0.15
}
