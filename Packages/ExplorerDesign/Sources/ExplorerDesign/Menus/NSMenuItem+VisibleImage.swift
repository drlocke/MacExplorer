import AppKit

extension NSMenuItem {
    /// `NSMenuItem.preferredImageVisibility` (macOS 27 SDK). Set through key-value coding so the
    /// project also builds with the macOS 26 SDK (the release runner), where the property is
    /// unknown at compile time; the raw values are those of `NSMenuItem.ImageVisibility`.
    private static let imageVisibilityKey = "preferredImageVisibility"
    private static let imageVisibilityAutomatic = 0
    private static let imageVisibilityVisible = 1

    /// Whether the running system knows `preferredImageVisibility` (macOS 27 and later).
    private var supportsImageVisibility: Bool {
        responds(to: NSSelectorFromString("setPreferredImageVisibility:"))
    }

    /// Sets an image that stays visible when the menu opens.
    ///
    /// macOS 27 hides menu item images by default (`preferredImageVisibility` `.automatic`); the
    /// context menus, the command bar menus and the menus whose images carry content (tag
    /// colours, locations, apps, symbol choosers) ask for `.visible` (INSIGHTS.md). The menu
    /// bar keeps the system's choice.
    public func setVisibleImage(_ image: NSImage?) {
        self.image = image
        guard supportsImageVisibility else { return }
        let visibility = image == nil ? Self.imageVisibilityAutomatic : Self.imageVisibilityVisible
        setValue(visibility, forKey: Self.imageVisibilityKey)
    }

    /// Whether the image is shown when the menu opens: an image is set and, on macOS 27 and
    /// later, the item asks for it to be visible.
    public var showsImage: Bool {
        guard image != nil else { return false }
        guard supportsImageVisibility else { return true }
        return (value(forKey: Self.imageVisibilityKey) as? Int) == Self.imageVisibilityVisible
    }
}
