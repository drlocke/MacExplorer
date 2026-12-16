import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// Bridges the asynchronous command lists to ExplorerDesign's synchronous context-menu section
/// providers: the provider returns one disabled "Loading…" item; when the entries are computed
/// (off the main actor through the stores and services, CMD-190) they replace it in the open
/// menu. The entries perform their commands in the context menu's own context.
enum AsyncMenuSection {
    /// The identifier of the placeholder item.
    static let placeholderIdentifier = NSUserInterfaceItemIdentifier("menu.loading")

    /// The entries of a dynamic source for a context menu.
    static func entries(source: MenuLayout.DynamicSource, parent: CommandID, context: CommandContext, provider: DynamicMenuProvider) -> [DynamicMenuEntry] {
        let placeholder = NSMenuItem(title: loc("menu.loading"), action: nil, keyEquivalent: "")
        placeholder.isEnabled = false
        placeholder.identifier = placeholderIdentifier
        let menuTarget = FixedContextMenuTarget(context: context)
        Task { [weak placeholder] in
            let contents = await provider.contents(for: source, parent: parent, context: context)
            guard let placeholder else { return }
            replace(placeholder, with: contents, provider: provider, target: menuTarget)
        }
        return [.menuItem(placeholder)]
    }

    /// Replaces the placeholder by the entries' items (nothing when the list is empty).
    static func replace(_ placeholder: NSMenuItem, with contents: [DynamicMenuContent], provider: DynamicMenuProvider, target: FixedContextMenuTarget) {
        guard let menu = placeholder.menu else { return }
        let index = menu.index(of: placeholder)
        guard index >= 0 else { return }
        let items = contents.flatMap { provider.makeItems(for: $0, target: target) }
        for item in items { (item.representedObject as? MenuItemCommand)?.retainedTarget = target }
        menu.removeItem(at: index)
        for (offset, item) in items.enumerated() {
            menu.insertItem(item, at: index + offset)
        }
        if menu.items.isEmpty {
            let empty = NSMenuItem(title: loc("menu.empty"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
    }
}
