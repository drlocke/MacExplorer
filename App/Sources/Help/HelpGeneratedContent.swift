import ExplorerCore
import ExplorerModel
import Foundation

/// The parts of the help pages that come from the command catalog, so that no hand-written
/// shortcut or menu path can differ from what the app does (CMD-175, A11Y-G141, MENUS-G2):
///
/// - `<kbd data-mx-command="edit.copy">⌘C</kbd>`: the effective chord of the command on the
///   current keyboard layout (the text in the page is the US chord of the Windows preset, shown
///   when the page is read without the app).
/// - `<td data-mx-feature="CMD-061">…</td>`: the menu paths and chords of every menu-bar command
///   that implements a research feature (the ribbon mapping of *Coming from Windows*).
/// - `<td data-mx-keys="K1">…</td>`: the commands of a row of the keyboard alternative matrix
///   (A11Y-G040) with their menu paths and chords.
/// - `<div id="mx-shortcut-reference" data-mx-headers="Command|Menu|Mac|Windows">`: every bound
///   command of the active preset, grouped by category.
///
/// The help window fills these elements after each page load (``fillScript(_:)``); menu titles
/// follow the app's language, chords the keyboard layout and the user's bindings.
nonisolated struct HelpGeneratedContent: Encodable, Hashable, Sendable {
    /// A command as the help shows it: its menu path and its effective chord.
    struct MenuEntry: Encodable, Hashable, Sendable {
        /// "Edit ▸ Copy".
        var path: String
        /// "⌘C" (`nil` = no binding).
        var shortcut: String?
    }

    /// One row of the shortcut reference.
    struct ReferenceRow: Encodable, Hashable, Sendable {
        /// The category title ("File", "Edit" …).
        var category: String
        /// The command title.
        var title: String
        /// The menu path (empty for commands outside the menu bar).
        var path: String
        /// The effective Mac chords.
        var mac: String
        /// The Windows chords.
        var windows: String
    }

    /// The most entries one feature cell lists (the rest is summarized by "…").
    static let entryLimit = 6

    /// Command ID → effective chord.
    var commands: [String: String]
    /// Research feature ID → menu entries.
    var features: [String: [MenuEntry]]
    /// Keyboard alternative row ("K1") → menu entries.
    var keys: [String: [MenuEntry]]
    /// The shortcut reference.
    var reference: [ReferenceRow]
}

extension HelpGeneratedContent {
    /// The content for the bindings, layout and language of `app`.
    @MainActor
    static func make(for app: AppModel) -> HelpGeneratedContent {
        let registry = app.keyBindings
        let paths = HelpMenuPaths.current()
        var commands: [String: String] = [:]
        for descriptor in CommandCatalog.descriptors where descriptor.isProvided {
            if let display = registry.displayString(for: descriptor.id) { commands[descriptor.id.rawValue] = display }
        }
        func entry(_ id: CommandID) -> MenuEntry? {
            let canonical = CommandCatalog.canonicalID(for: id)
            guard let path = paths[canonical] else { return nil }
            return MenuEntry(path: path, shortcut: registry.displayString(for: canonical))
        }
        var features: [String: [MenuEntry]] = [:]
        for descriptor in CommandCatalog.descriptors where descriptor.isProvided && MenuLayout.menuBarContains(descriptor.id) {
            guard let menuEntry = entry(descriptor.id) else { continue }
            for feature in descriptor.featureIDs where !(features[feature]?.contains(menuEntry) ?? false) {
                features[feature, default: []].append(menuEntry)
            }
        }
        for (feature, list) in features where list.count > entryLimit {
            features[feature] = Array(list.prefix(entryLimit)) + [MenuEntry(path: "…", shortcut: nil)]
        }
        var keys: [String: [MenuEntry]] = [:]
        for row in CommandCatalog.keyboardAlternatives {
            keys[row.id] = row.commands.compactMap(entry)
        }
        let reference = KeyboardShortcutTable.rows(for: app).map { row in
            ReferenceRow(category: row.category, title: row.title, path: paths[row.command] ?? "", mac: row.macShortcut, windows: row.windowsShortcut)
        }
        return HelpGeneratedContent(commands: commands, features: features, keys: keys, reference: reference)
    }

    /// The JavaScript that fills a loaded help page with the content (`nil` when it cannot be
    /// encoded).
    static func fillScript(_ content: HelpGeneratedContent) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(content), let json = String(data: data, encoding: .utf8) else { return nil }
        return "(" + fillFunction + ")(" + json + ");"
    }

    /// Fills the page's generated elements with text nodes only (no markup from the data).
    static let fillFunction = """
    function (data) {
      function entries(element, list) {
        if (!list || !list.length) { return; }
        element.textContent = '';
        list.forEach(function (entry, index) {
          if (index > 0) { element.appendChild(document.createElement('br')); }
          element.appendChild(document.createTextNode(entry.path));
          if (entry.shortcut) {
            element.appendChild(document.createTextNode(' '));
            var key = document.createElement('kbd');
            key.textContent = entry.shortcut;
            element.appendChild(key);
          }
        });
      }
      document.querySelectorAll('[data-mx-command]').forEach(function (element) {
        var value = data.commands[element.getAttribute('data-mx-command')];
        if (value) { element.textContent = value; }
      });
      document.querySelectorAll('[data-mx-feature]').forEach(function (element) {
        entries(element, data.features[element.getAttribute('data-mx-feature')]);
      });
      document.querySelectorAll('[data-mx-keys]').forEach(function (element) {
        entries(element, data.keys[element.getAttribute('data-mx-keys')]);
      });
      var reference = document.getElementById('mx-shortcut-reference');
      if (reference && data.reference.length) {
        var headers = (reference.getAttribute('data-mx-headers') || 'Command|Menu|Mac|Windows').split('|');
        var table = document.createElement('table');
        var head = document.createElement('tr');
        headers.forEach(function (title) {
          var cell = document.createElement('th');
          cell.setAttribute('scope', 'col');
          cell.textContent = title;
          head.appendChild(cell);
        });
        table.appendChild(head);
        var category = null;
        data.reference.forEach(function (row) {
          if (row.category !== category) {
            category = row.category;
            var group = document.createElement('tr');
            var title = document.createElement('th');
            title.setAttribute('colspan', String(headers.length));
            title.setAttribute('scope', 'colgroup');
            title.textContent = category;
            group.appendChild(title);
            table.appendChild(group);
          }
          var line = document.createElement('tr');
          [row.title, row.path, row.mac, row.windows].forEach(function (text, index) {
            var cell = document.createElement('td');
            if (index === 2 && text) {
              var key = document.createElement('kbd');
              key.textContent = text;
              cell.appendChild(key);
            } else {
              cell.textContent = text;
            }
            line.appendChild(cell);
          });
          table.appendChild(line);
        });
        reference.textContent = '';
        reference.appendChild(table);
      }
      document.documentElement.setAttribute('data-mx-filled', String(data.reference.length));
    }
    """
}

/// The menu-bar paths of the commands ("Edit ▸ Copy", "View ▸ Sort By ▸ Name"), from the
/// menu-bar layout of Appendix A §4 in the app's language. The hidden Debug menu is left out.
nonisolated enum HelpMenuPaths {
    /// The separator between the levels of a path.
    static let separator = " ▸ "

    /// Command → path of its first appearance in the menu bar.
    static func current() -> [CommandID: String] {
        var result: [CommandID: String] = [:]
        for menu in MenuLayout.menuBar where !menu.isHiddenByDefault {
            walk(menu.elements, prefix: [menu.title], into: &result)
        }
        return result
    }

    private static func walk(_ elements: [MenuLayout.Element], prefix: [String], into result: inout [CommandID: String]) {
        for element in elements {
            guard case .item(let item) = element else { continue }
            let path = prefix + [title(of: item.command, selection: item.title)]
            if result[item.command] == nil { result[item.command] = path.joined(separator: separator) }
            if let alternate = item.alternate, result[alternate.command] == nil {
                result[alternate.command] = (prefix + [title(of: alternate.command, selection: nil)]).joined(separator: separator)
            }
            if !item.children.isEmpty { walk(item.children, prefix: path, into: &result) }
        }
    }

    private static func title(of command: CommandID, selection: CommandDescriptor.TitleSelection?) -> String {
        guard let descriptor = CommandCatalog.descriptor(for: command) else { return CommandCatalog.title(of: command) }
        let title = selection.map { descriptor.title(for: $0) } ?? descriptor.title
        return title.replacingOccurrences(of: "\u{00A0}…", with: "…")
    }
}
