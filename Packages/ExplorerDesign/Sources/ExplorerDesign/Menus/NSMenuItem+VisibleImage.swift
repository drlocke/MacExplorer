import AppKit

extension NSMenuItem {
    /// Sets an image that stays visible when the menu opens.
    ///
    /// macOS 27 hides menu item images by default (`preferredImageVisibility` `.automatic`); the
    /// context menus, the command bar menus and the menus whose images carry content (tag
    /// colours, locations, apps, symbol choosers) ask for `.visible` (INSIGHTS.md). The menu
    /// bar keeps the system's choice.
    public func setVisibleImage(_ image: NSImage?) {
        self.image = image
        if #available(macOS 27.0, *) {
            preferredImageVisibility = image == nil ? .automatic : .visible
        }
    }

    /// Whether the image is shown when the menu opens: an image is set and, on macOS 27 and
    /// later, the item asks for it to be visible.
    public var showsImage: Bool {
        guard image != nil else { return false }
        if #available(macOS 27.0, *) { return preferredImageVisibility == .visible }
        return true
    }
}
