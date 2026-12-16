import ExplorerCore
import ExplorerModel
import Foundation

extension ChromeArea {
    /// The chrome areas whose own context menu `ChromeControlling.showContextMenuForFocusedElement()`
    /// opens (⇧⌘M, MENUS-G20); the content shows the browser view's menu.
    static let chromeMenuAreas: Set<ChromeArea> = [.tabStrip, .navigationPane, .commandBar, .statusBar]
}
