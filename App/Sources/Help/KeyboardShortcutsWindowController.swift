import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// One row of Help ▸ Keyboard Shortcuts: a bound command of the active preset.
struct KeyboardShortcutRow: Hashable {
    /// The command.
    var command: CommandID
    /// The command's title in the app language.
    var title: String
    /// The command's category ("File", "View" …).
    var category: String
    /// The effective Mac chords on the current keyboard layout ("⌘C", "fn F2").
    var macShortcut: String
    /// The Windows chords of the catalog ("Ctrl+C").
    var windowsShortcut: String
    /// Where the binding acts ("Any window", "Item list" …).
    var scope: String

    /// Whether the row matches a filter text (title, category, Mac or Windows chord).
    func matches(_ filter: String) -> Bool {
        let words = filter.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let haystack = [title, category, macShortcut, windowsShortcut, scope].joined(separator: " ")
        return words.allSatisfy { haystack.range(of: String($0), options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

/// The rows of the Keyboard Shortcuts window (CMD-520): every command of the catalog with a
/// binding in the active preset (after the user's overrides and App Shortcuts), in catalog
/// order, with the chords shown for the current keyboard layout.
enum KeyboardShortcutTable {
    /// The rows for `app`'s bindings.
    static func rows(for app: AppModel) -> [KeyboardShortcutRow] {
        let registry = app.keyBindings
        var rows: [KeyboardShortcutRow] = []
        for descriptor in CommandCatalog.descriptors where descriptor.isProvided {
            let shortcuts = registry.shortcuts(for: descriptor.id)
            guard !shortcuts.isEmpty else { continue }
            let chords = shortcuts.map { registry.effective($0, for: descriptor.id).displayString }
            var scopes: [String] = []
            for shortcut in shortcuts where !scopes.contains(shortcut.scope.title) { scopes.append(shortcut.scope.title) }
            rows.append(KeyboardShortcutRow(
                command: descriptor.id, title: descriptor.title.replacingOccurrences(of: "\u{00A0}…", with: "…"),
                category: descriptor.category?.title ?? "",
                macShortcut: unique(chords).joined(separator: ", "),
                windowsShortcut: unique(descriptor.windowsShortcuts.map(\.displayString)).joined(separator: ", "),
                scope: scopes.joined(separator: ", ")
            ))
        }
        return rows
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}

/// Help ▸ Keyboard Shortcuts (CMD-520, MENUS-G2, MENUS-G12): a searchable table of every bound
/// command of the active preset with its Mac chord, its Windows chord and the scope it acts in.
/// The search field filters as you type; ⌘P prints the table. The rows follow binding changes
/// (preset switch, overrides, input source) while the window is open.
final class KeyboardShortcutsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    /// The columns.
    enum Column: String, CaseIterable {
        case command, mac, windows, scope

        var title: String {
            switch self {
            case .command: loc("shortcuts.column.command")
            case .mac: loc("shortcuts.column.mac")
            case .windows: loc("shortcuts.column.windows")
            case .scope: loc("shortcuts.column.scope")
            }
        }

        var width: CGFloat {
            switch self {
            case .command: 300
            case .mac: 130
            case .windows: 170
            case .scope: 150
            }
        }
    }

    private weak var app: AppModel?
    /// Every row.
    private(set) var allRows: [KeyboardShortcutRow] = []
    /// The rows shown (filtered).
    private(set) var rows: [KeyboardShortcutRow] = []
    /// The search field.
    let searchField = NSSearchField()
    /// The table.
    let tableView = NSTableView()
    /// The Print… button (⌘P while the window is key).
    let printButton = NSButton(title: "", target: nil, action: nil)
    /// "Help: F1 or ⇧⌘ß (German keyboard)" (MENUS-G6): shown while a German layout is active,
    /// where ⌘? cannot be typed.
    let helpHint = NSTextField(labelWithString: "")
    private var tracker: ObservationTracker?
    private var builtRevision = -1

    /// A window over the app's bindings.
    init(app: AppModel) {
        self.app = app
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 560),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.minSize = NSSize(width: 520, height: 320)
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("help.keyboardShortcuts")
        window.tabbingMode = .disallowed
        super.init(window: window)
        buildContent()
        applyTexts()
        reload()
        tracker = ObservationTracker.track { [weak self] in self?.bindingsChanged() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        tracker?.invalidate()
    }

    /// Shows the window with the current bindings.
    func show() {
        applyTexts()
        reload()
        guard let window else { return }
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(searchField)
    }

    private func buildContent() {
        guard let content = window?.contentView else { return }
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.delegate = self
        searchField.sendsSearchStringImmediately = true
        searchField.target = self
        searchField.action = #selector(filterChanged(_:))
        searchField.setAccessibilityIdentifier("shortcuts.search")
        for column in Column.allCases {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.width = column.width
            tableColumn.minWidth = 80
            tableView.addTableColumn(tableColumn)
        }
        tableView.dataSource = self
        tableView.delegate = self
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = true
        tableView.style = .inset
        tableView.setAccessibilityIdentifier("shortcuts.table")
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        printButton.translatesAutoresizingMaskIntoConstraints = false
        printButton.bezelStyle = .push
        printButton.keyEquivalent = "p"
        printButton.keyEquivalentModifierMask = .command
        printButton.target = self
        printButton.action = #selector(printTable(_:))
        helpHint.translatesAutoresizingMaskIntoConstraints = false
        helpHint.textColor = .secondaryLabelColor
        helpHint.font = .preferredFont(forTextStyle: .callout)
        helpHint.setAccessibilityIdentifier("shortcuts.helpHint")
        content.addSubview(searchField)
        content.addSubview(scroll)
        content.addSubview(printButton)
        content.addSubview(helpHint)
        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            searchField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            searchField.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            printButton.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 10),
            printButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            printButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            helpHint.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            helpHint.centerYAnchor.constraint(equalTo: printButton.centerYAnchor),
            helpHint.trailingAnchor.constraint(lessThanOrEqualTo: printButton.leadingAnchor, constant: -12),
        ])
    }

    /// The window's texts in the app language.
    private func applyTexts() {
        window?.title = loc("shortcuts.window.title")
        searchField.placeholderString = loc("shortcuts.search.placeholder")
        searchField.setAccessibilityLabel(loc("shortcuts.search.label"))
        tableView.setAccessibilityLabel(loc("shortcuts.window.title"))
        printButton.title = loc("shortcuts.print")
        helpHint.stringValue = loc("shortcuts.helpHint.german")
        helpHint.isHidden = !Self.showsGermanHelpHint(for: app?.keyBindings.layout)
        for column in Column.allCases {
            tableView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(column.rawValue))?.title = column.title
        }
    }

    /// Whether the German Help hint applies: a German keyboard layout (⌘? is unreachable there;
    /// the Help search key is ⇧⌘ß).
    static func showsGermanHelpHint(for layout: KeyboardLayoutInfo?) -> Bool {
        guard let layout else { return false }
        return layout.languageCode == "de" || layout.identifier.localizedCaseInsensitiveContains("german")
    }

    private func bindingsChanged() {
        guard let app else { return }
        helpHint.isHidden = !Self.showsGermanHelpHint(for: app.keyBindings.layout)
        let revision = app.keyBindings.revision
        _ = app.settings[AppSettings.Keys.keyboardPreset]
        guard revision != builtRevision else { return }
        reload()
    }

    /// Rebuilds the rows from the bindings.
    func reload() {
        guard let app else { return }
        builtRevision = app.keyBindings.revision
        allRows = KeyboardShortcutTable.rows(for: app)
        applyFilter()
    }

    /// Filters the rows by the search text.
    func applyFilter() {
        let filter = searchField.stringValue
        rows = allRows.filter { $0.matches(filter) }
        tableView.reloadData()
    }

    @objc private func filterChanged(_ sender: Any?) {
        applyFilter()
    }

    func controlTextDidChange(_ obj: Notification) {
        applyFilter()
    }

    /// Prints the table (⌘P).
    @objc func printTable(_ sender: Any?) {
        let operation = NSPrintOperation(view: tableView)
        operation.jobTitle = loc("shortcuts.window.title")
        operation.printInfo.horizontalPagination = .fit
        operation.printInfo.isVerticallyCentered = false
        if let window { operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil) } else { operation.run() }
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, rows.indices.contains(row), let column = Column(rawValue: tableColumn.identifier.rawValue) else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("cell." + column.rawValue)
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView ?? makeCell(identifier)
        let entry = rows[row]
        let text = switch column {
        case .command: entry.title
        case .mac: entry.macShortcut
        case .windows: entry.windowsShortcut
        case .scope: entry.scope
        }
        cell.textField?.stringValue = text
        cell.textField?.textColor = column == .scope ? .secondaryLabelColor : .labelColor
        return cell
    }

    private func makeCell(_ identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = identifier
        let field = NSTextField(labelWithString: "")
        field.translatesAutoresizingMaskIntoConstraints = false
        field.lineBreakMode = .byTruncatingTail
        cell.addSubview(field)
        cell.textField = field
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
