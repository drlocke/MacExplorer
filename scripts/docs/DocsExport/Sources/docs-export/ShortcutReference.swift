import ExplorerCore
import Foundation

/// The generated part of docs/KEYBOARD_SHORTCUTS.md: every bound command of both key binding
/// presets, grouped like the menu bar, plus the keys outside the menus and the pointer gestures.
/// The data is ExplorerCore's (``KeyBindingPreset``, ``MenuLayout``, ``CommandCatalog``), so the
/// document cannot differ from the app's defaults.
enum ShortcutReference {
    /// The commands of the "Essentials" table, in this order.
    static let essentials: [String] = [
        "edit.cut", "edit.copy", "edit.paste", "edit.moveItemHere", "edit.copyAsPath", "edit.undo",
        "file.newFolder", "file.rename", "file.moveToTrash", "file.deletePermanently", "file.open", "file.quickLook",
        "file.properties", "tab.new", "tab.close", "tab.reopenClosed", "tab.next", "file.newWindow", "address.edit",
        "go.back", "go.forward", "go.up", "view.refresh", "search.find", "view.layoutDetails", "view.previewPane",
        "view.detailsPane", "select.all", "window.focusNextArea",
    ]

    static func markdown() -> String {
        var out: [String] = []
        let bound = Set(Commands.provided.map(\.id).filter { !KeyBindingPreset.windows.bindings(for: $0).isEmpty || !KeyBindingPreset.finder.bindings(for: $0).isEmpty })

        // Essentials
        out.append("## Essentials\n")
        out.append("The shortcuts you will use most. The full lists follow, grouped like the menu bar.\n")
        var essentialRows: [[String]] = []
        for raw in essentials {
            let id = CommandID(raw)
            guard Commands.isProvided(id) else {
                Console.warn("KEYBOARD_SHORTCUTS: essential command \(raw) is not in the catalog or not provided")
                continue
            }
            essentialRows.append([MD.cell(Commands.title(id)), MD.cell(Commands.menuPaths[id] ?? "—")] + presetCells(id) + [windowsCell(id)])
        }
        out.append(MD.table(["Command", "Menu", "Windows preset", "Finder-compatible preset", "In Windows File Explorer"], essentialRows))

        // Differences between the presets
        out.append("\n## Differences between the presets\n")
        out.append("These commands have different default shortcuts in the two presets. Every other shortcut is the same in both. The Command column shows where the command is in the menu bar.\n")
        let differences = KeyBindingPreset.windows.differences(from: .finder).filter(Commands.isProvided)
        out.append(MD.table(["Command", "Windows preset", "Finder-compatible preset"], differences.map { id in
            [MD.cell(Commands.menuPaths[id] ?? Commands.title(id)), format(KeyBindingPreset.windows.bindings(for: id)), format(KeyBindingPreset.finder.bindings(for: id))]
        }))

        // The menus
        let header = ["Command", "Windows preset", "Finder-compatible preset", "In Windows File Explorer"]
        for menu in MenuLayout.menuBar where !menu.isHiddenByDefault {
            let entries = Commands.menuEntries.filter { $0.menu == menu.id && bound.contains($0.command) }
            guard !entries.isEmpty else { continue }
            out.append("\n## \(menu.title) menu\n")
            out.append(MD.table(header, entries.map { entry in
                [MD.cell(entry.pathInMenu.joined(separator: Commands.separator))] + presetCells(entry.command) + [windowsCell(entry.command)]
            }))
        }

        // Commands outside the menu bar
        let inMenus = Set(Commands.menuEntries.map(\.command))
        let outside = Commands.provided.filter { bound.contains($0.id) && !inMenus.contains($0.id) }
        if !outside.isEmpty {
            out.append("\n## Commands outside the menu bar\n")
            out.append("These commands have a shortcut but no menu-bar item. Most of them are also in context menus or the command bar.\n")
            var byCategory: [(title: String, rows: [[String]])] = []
            for descriptor in outside {
                let category = descriptor.category?.title ?? ""
                let row = [MD.cell(Commands.title(descriptor.id))] + presetCells(descriptor.id) + [windowsCell(descriptor.id)]
                if let index = byCategory.firstIndex(where: { $0.title == category }) {
                    byCategory[index].rows.append(row)
                } else {
                    byCategory.append((category, [row]))
                }
            }
            for group in byCategory {
                out.append("\n### \(group.title)\n")
                out.append(MD.table(header, group.rows))
            }
        }

        // Keys outside the menus
        out.append("\n## Keys in lists, fields and dialogs\n")
        out.append("These keys act on the part of the window that has the keyboard focus. They are listed for the Windows preset; where the Finder-compatible preset differs, the description says so.\n")
        let keys = CommandCatalog.outsideMenuKeys
        let groups: [(String, (CommandCatalog.OutsideMenuKey) -> Bool)] = [
            ("File list, navigation pane, tabs and bars", { !($0.scopes.first?.isTextField ?? false) && !($0.scopes.first?.isSeparateInteraction ?? false) }),
            ("Rename, address and search fields", { $0.scopes.first?.isTextField ?? false }),
            ("Dialogs, Properties, Quick Look and dragging", { $0.scopes.first?.isSeparateInteraction ?? false }),
        ]
        for (title, belongs) in groups {
            let rows = keys.filter(belongs).map { key -> [String] in
                let chords = key.chords.isEmpty ? "Letters and digits" : unique(key.chords.map { MD.kbd($0.displayString()) }).joined(separator: ", ")
                return [chords, MD.cell(unique(key.scopes.map(scopeTitle)).joined(separator: ", ")), MD.cell(key.description)]
            }
            guard !rows.isEmpty else { continue }
            out.append("\n### \(title)\n")
            out.append(MD.table(["Keys", "Where", "What they do"], rows))
        }

        // Pointer gestures
        out.append("\n## Mouse and trackpad\n")
        out.append(MD.table(["Gesture", "Windows preset", "Finder-compatible preset"], KeyBindingPreset.Gesture.allCases.map { gesture in
            let windows = KeyBindingPreset.windows.commands(for: gesture)
            let finder = KeyBindingPreset.finder.commands(for: gesture)
            let windowsText = windows.map { Commands.title($0) }.joined(separator: " / ")
            let finderText = finder == windows ? "Same" : finder.map { Commands.title($0) }.joined(separator: " / ")
            return [MD.cell(gesture.title), MD.cell(windowsText), MD.cell(finderText)]
        }))
        var text = out.joined(separator: "\n")
        while text.contains("\n\n\n") { text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return text
    }

    /// The Windows-preset cell and the Finder-compatible cell ("Same" when equal).
    static func presetCells(_ id: CommandID) -> [String] {
        let windows = KeyBindingPreset.windows.bindings(for: id)
        let finder = KeyBindingPreset.finder.bindings(for: id)
        return [format(windows), finder == windows ? "Same" : format(finder)]
    }

    /// The Windows File Explorer shortcuts of the command.
    static func windowsCell(_ id: CommandID) -> String {
        let list = unique(CommandCatalog.descriptor(for: id)?.windowsShortcuts.map(\.displayString) ?? [])
        return list.isEmpty ? "—" : MD.cell(list.joined(separator: ", "))
    }

    /// The bindings as `<kbd>` chords. A chord that works in the whole window is shown once;
    /// a chord that only works in some parts of the window names them.
    static func format(_ shortcuts: [KeyShortcut]) -> String {
        guard !shortcuts.isEmpty else { return "—" }
        struct Item {
            var chord: String
            var location: String
            var windowWide: Bool
            var scopes: [String]
        }
        var items: [Item] = []
        for shortcut in shortcuts {
            let chord = MD.kbd(shortcut.displayString())
            let location = locationText(shortcut.location)
            let windowWide = shortcut.scope == .window
            let scope = scopeTitle(shortcut.scope)
            if let index = items.firstIndex(where: { $0.chord == chord && $0.location == location }) {
                if windowWide {
                    items[index].windowWide = true
                } else if !items[index].scopes.contains(scope) {
                    items[index].scopes.append(scope)
                }
            } else {
                items.append(Item(chord: chord, location: location, windowWide: windowWide, scopes: windowWide ? [] : [scope]))
            }
        }
        var groups: [(qualifier: String, chords: [String])] = []
        for item in items {
            let parts = (item.windowWide ? [] : item.scopes) + (item.location.isEmpty ? [] : [item.location])
            let qualifier = parts.joined(separator: ", ")
            if let index = groups.firstIndex(where: { $0.qualifier == qualifier }) {
                groups[index].chords.append(item.chord)
            } else {
                groups.append((qualifier, [item.chord]))
            }
        }
        return groups.map { group in
            group.chords.joined(separator: ", ") + (group.qualifier.isEmpty ? "" : " (\(MD.cell(group.qualifier)))")
        }.joined(separator: "; ")
    }

    private static func locationText(_ location: KeyShortcut.Location) -> String {
        switch location {
        case .anywhere: ""
        case .trash: "in the Trash"
        case .outsideTrash: "outside the Trash"
        }
    }

    /// The scope as the app names it; the global scope as "from any app".
    static func scopeTitle(_ scope: KeyShortcut.Scope) -> String {
        scope == .global ? "from any app" : scope.title
    }

    static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
