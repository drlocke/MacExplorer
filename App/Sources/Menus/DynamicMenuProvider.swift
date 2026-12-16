import AppKit
import ExplorerChromeUI
import ExplorerCommands
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation
import UniformTypeIdentifiers

/// One entry of a dynamic menu section: a command entry of ExplorerCommands or a ready-made
/// AppKit item (the system share menu).
enum DynamicMenuContent {
    /// A command entry (performs `entry.command` with `entry.payload`).
    case entry(CommandMenuEntry)
    /// An AppKit item used as is.
    case menuItem(NSMenuItem)
}

/// Supplies the entries of the dynamic lists of the menu bar, the Dock menu and the context
/// menus (Appendix A §4 `⟨dynamic⟩`): the lists ExplorerCommands computes (history, recent,
/// frequent and pinned folders, Open With, templates, destinations, columns …) plus the system
/// share menu. Entries are computed when their menu opens; nothing reads the disk synchronously
/// (CMD-190).
final class DynamicMenuProvider {
    private weak var app: AppModel?
    /// The lists of the command handlers.
    let commandMenus: DynamicCommandMenus
    /// Item and folder icons.
    let icons: any LocationIconProviding
    /// The favourite tags' colours of the Tags row.
    var differentiatesWithoutColor: () -> Bool = { false }

    /// The sources the menu bar fills itself (the rest are system content or unavailable).
    static let appSources: Set<MenuLayout.DynamicSource> = [.shareServices]

    /// A provider over the command handlers' lists.
    init(app: AppModel, commandMenus: DynamicCommandMenus, icons: any LocationIconProviding) {
        self.app = app
        self.commandMenus = commandMenus
        self.icons = icons
    }

    /// Whether a source has entries in this build.
    func supports(_ source: MenuLayout.DynamicSource) -> Bool {
        DynamicCommandMenus.supportedSources.contains(source) || Self.appSources.contains(source)
    }

    /// The entries of a source for the command that holds the list.
    func contents(for source: MenuLayout.DynamicSource, parent: CommandID, context: CommandContext) async -> [DynamicMenuContent] {
        if source == .shareServices { return shareItems(in: context) }
        guard DynamicCommandMenus.supportedSources.contains(source) else { return [] }
        return await commandMenus.entries(for: source, parent: parent, in: context).map { .entry($0) }
    }

    /// The system share menu for the selection (`NSSharingServicePicker.standardShareMenuItem`,
    /// D-12 "Teilen"); empty without shareable items.
    private func shareItems(in context: CommandContext) -> [DynamicMenuContent] {
        let urls = context.itemURLs
        guard !urls.isEmpty else { return [] }
        let picker = NSSharingServicePicker(items: urls.map { $0 as NSURL })
        let standard = picker.standardShareMenuItem
        guard let submenu = standard.submenu else { return [.menuItem(standard)] }
        let items = submenu.items
        submenu.removeAllItems()
        return items.map { .menuItem($0) }
    }

    // MARK: Items

    /// The `NSMenuItem`s of an entry (with its ⌥ alternate) targeting `target`.
    func makeItems(for content: DynamicMenuContent, target: MenuCommandTarget) -> [NSMenuItem] {
        switch content {
        case .menuItem(let item):
            item.menu?.removeItem(item)
            return [item]
        case .entry(let entry):
            return makeItems(for: entry, target: target)
        }
    }

    private func makeItems(for entry: CommandMenuEntry, target: MenuCommandTarget) -> [NSMenuItem] {
        switch entry.kind {
        case .separator:
            return [.separator()]
        case .header:
            return [NSMenuItem.sectionHeader(title: entry.title)]
        case .item:
            break
        }
        guard let command = entry.command else { return [] }
        let item = NSMenuItem(title: entry.title, action: #selector(MenuCommandTarget.performCommand(_:)), keyEquivalent: "")
        item.keyEquivalentModifierMask = []
        item.target = target
        item.representedObject = DynamicEntryCommand(entry: entry, command: command)
        item.identifier = NSUserInterfaceItemIdentifier("menu.dynamic.\(command.rawValue)")
        item.toolTip = entry.toolTip
        item.state = Self.controlState(entry.check)
        if entry.isDefault {
            item.attributedTitle = NSAttributedString(string: entry.title, attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.menuFont(ofSize: 0).pointSize)]) // lint:allow size 0 is the system menu size
        }
        applyImage(of: entry, to: item)
        guard let alternate = entry.alternate else { return [item] }
        let alternateItem = NSMenuItem(title: alternate.title, action: #selector(MenuCommandTarget.performCommand(_:)), keyEquivalent: "")
        alternateItem.target = target
        alternateItem.representedObject = DynamicEntryCommand(entry: entry, command: alternate.command, title: alternate.title, role: .alternate)
        alternateItem.keyEquivalentModifierMask = .option
        alternateItem.isAlternate = true
        alternateItem.identifier = NSUserInterfaceItemIdentifier("menu.dynamic.\(alternate.command.rawValue)")
        return [item, alternateItem]
    }

    /// The image of an entry: a tag swatch, an SF Symbol, or the file or app icon (loaded off
    /// the main actor, the generic icon until then).
    private func applyImage(of entry: CommandMenuEntry, to item: NSMenuItem) {
        if let index = entry.tagColorIndex, let color = TagColor(rawValue: index) {
            item.setVisibleImage(TagSwatchImage.image(for: color, differentiatesWithoutColor: differentiatesWithoutColor()))
            return
        }
        if let url = entry.iconURL {
            let isFolder = url.hasDirectoryPath || url.pathExtension.isEmpty
            item.setVisibleImage(Self.placeholderIcon(isFolder: isFolder, url: url))
            let icons = icons
            let appearance = NSApp.effectiveAppearance
            Task { [weak item] in
                guard let image = await icons.itemIcon(for: url, isFolder: isFolder && url.pathExtension != "app", pointSize: 16, appearance: appearance) else { return }
                image.size = NSSize(width: 16, height: 16)
                item?.setVisibleImage(image)
            }
            return
        }
        if let name = entry.symbolName {
            item.image = SymbolCatalog.image(name)
        }
    }

    /// The icon shown before the real one is loaded (no file access).
    static func placeholderIcon(isFolder: Bool, url: URL) -> NSImage {
        let type: UTType = url.pathExtension == "app" ? .application : (isFolder ? .folder : (UTType(filenameExtension: url.pathExtension) ?? .data))
        let image = NSWorkspace.shared.icon(for: type)
        image.size = NSSize(width: 16, height: 16)
        return image
    }

    static func controlState(_ check: CommandCheckState) -> NSControl.StateValue {
        switch check {
        case .off: .off
        case .on: .on
        case .mixed: .mixed
        }
    }
}

/// The represented object of a dynamic entry's item: the entry's command and payload plus its
/// own title, enabled state and check mark.
final class DynamicEntryCommand: MenuItemCommand {
    /// Whether the entry can be chosen.
    let isEntryEnabled: Bool
    /// The entry's check mark.
    let entryCheck: CommandCheckState

    init(entry: CommandMenuEntry, command: CommandID, title: String? = nil, role: Role = .dynamic) {
        isEntryEnabled = entry.isEnabled
        entryCheck = entry.check
        super.init(command: command, payload: entry.payload, role: role, entryTitle: title ?? entry.title)
    }
}

/// The swatch images of tag entries: filled circles, or one shape per colour with Differentiate
/// Without Colour (A11Y-G092).
enum TagSwatchImage {
    /// The swatch size.
    static let size = NSSize(width: 14, height: 14)

    /// The swatch of a colour.
    static func image(for color: TagColor, differentiatesWithoutColor: Bool) -> NSImage {
        let shape: TagDotShape = differentiatesWithoutColor ? TagDotShape(color) : .circle
        let fill = color.systemColor ?? .secondaryLabelColor
        let image = NSImage(size: size, flipped: false) { rect in
            let path = shape.path(in: rect.insetBy(dx: 1, dy: 1))
            fill.setFill()
            path.fill()
            NSColor.labelColor.withAlphaComponent(0.35).setStroke()
            path.lineWidth = 0.5
            path.stroke()
            return true
        }
        image.accessibilityDescription = TagMatcher.colorName(for: color)
        return image
    }
}
