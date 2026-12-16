import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

// MARK: - About MacExplorer (D-62)

/// About MacExplorer: the standard macOS About panel with the name, the version and the build.
/// No copyright holder is shown (D-62: `NSHumanReadableCopyright` is omitted and no credits are
/// passed).
public enum AboutPanel {
    /// The panel options of a bundle: name, `CFBundleShortVersionString`, `CFBundleVersion` and
    /// empty credits.
    public static func options(for bundle: Bundle) -> [NSApplication.AboutPanelOptionKey: Any] {
        let info = bundle.infoDictionary ?? [:]
        let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? loc("about.name")
        let version = (info["CFBundleShortVersionString"] as? String) ?? "1.0"
        let build = (info["CFBundleVersion"] as? String) ?? "1"
        return [.applicationName: name, .applicationVersion: version, .version: build, .credits: NSAttributedString(string: "")]
    }

    /// "Version 1.0 (42)" (what the panel shows, for VoiceOver announcements and tests).
    public static func versionLine(for bundle: Bundle) -> String {
        let options = options(for: bundle)
        let version = options[.applicationVersion] as? String ?? ""
        let build = options[.version] as? String ?? ""
        return loc("about.version \(version) \(build)")
    }

    /// Shows the panel (the app's main bundle).
    public static func show(bundle: Bundle = .main) {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: options(for: bundle))
    }
}

// MARK: - Shortcut Diagnostics (MENUS-G3)

/// The rows of Help ▸ Shortcut Diagnostics…: every binding with its effective chord, physical
/// keys and status, filtered by text or to the bindings with a problem, and the key-press report
/// of the "Press a key" field.
@MainActor
public final class ShortcutDiagnosticsModel {
    /// The registry.
    public let registry: KeyBindingRegistry
    /// The filter text.
    public var searchText = ""
    /// Show only bindings that do not work.
    public var showsProblemsOnly = false
    /// The last key press, `nil` before the first.
    public private(set) var lastKeyPress: KeyPressReport?

    /// A model over the app's registry.
    public init(registry: KeyBindingRegistry) {
        self.registry = registry
    }

    /// The rows after the filters.
    public var rows: [ShortcutDiagnosticsRow] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return registry.diagnostics().filter { row in
            if showsProblemsOnly, row.status.isOK { return false }
            guard !query.isEmpty else { return true }
            return row.title.range(of: query, options: options) != nil || row.effectiveDisplay.range(of: query, options: options) != nil
                || row.command.rawValue.range(of: query, options: options) != nil
        }
    }

    /// The status column ("✓" or the problem).
    public static func statusText(_ status: ShortcutStatus) -> String {
        status.isOK ? "✓" : status.text
    }

    /// The physical keys column ("#41 ⌘").
    public static func physicalText(_ chords: [PhysicalChord]) -> String {
        chords.map { chord in chord.modifiers.glyphs + "#\(chord.keyCode)" }.joined(separator: ", ")
    }

    /// Records a key press of the "Press a key" field.
    public func record(keyCode: UInt16, modifiers: KeyChord.Modifiers, characters: String?, charactersIgnoringModifiers: String?) {
        lastKeyPress = registry.keyPressReport(keyCode: keyCode, modifiers: modifiers, characters: characters,
                                               charactersIgnoringModifiers: charactersIgnoringModifiers)
    }

    /// The lines of the key-press report.
    public var keyPressLines: [String] {
        guard let report = lastKeyPress else { return [KeyBindingRegistry.pressKeyPlaceholder] }
        let modifiers = report.modifierGlyphs.isEmpty ? loc("diagnostics.none") : report.modifierGlyphs
        var lines = [
            loc("diagnostics.keyCode \(String(report.physicalChord.keyCode))"),
            loc("diagnostics.characters \(Self.visible(report.characters)) \(Self.visible(report.charactersIgnoringModifiers))"),
            loc("diagnostics.modifiers \(modifiers)"),
        ]
        lines.append(report.matchedCommand.map { loc("diagnostics.command \(CommandCatalog.title(of: $0))") } ?? loc("diagnostics.noCommand"))
        if let owner = report.systemOwner { lines.append(loc("diagnostics.systemOwner \(owner)")) }
        return lines
    }

    /// Characters with control characters written out ("U+001B").
    static func visible(_ text: String?) -> String {
        guard let text, !text.isEmpty else { return "–" }
        return text.unicodeScalars.map { scalar in
            scalar.properties.generalCategory == .control || scalar.value >= 0xF700 ? String(format: "U+%04X", scalar.value) : String(scalar)
        }.joined()
    }

    /// The whole table as text (Copy Report).
    public var reportText: String {
        let header = [loc("diagnostics.column.command"), loc("diagnostics.column.shortcut"), loc("diagnostics.column.physical"),
                      loc("diagnostics.column.status")].joined(separator: "\t")
        let lines = rows.map { row in
            [row.title, row.effectiveDisplay, Self.physicalText(row.physicalChords), Self.statusText(row.status)].joined(separator: "\t")
        }
        return ([loc("diagnostics.layout \(registry.layout.localizedName)"), header] + lines).joined(separator: "\n") + "\n"
    }
}

/// The "Press a key" field: captures every key press, including ⌘ chords.
final class KeyPressField: NSView {
    var onKey: ((NSEvent) -> Void)?
    let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        focusRingType = .default
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 32),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.textField)
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func keyDown(with event: NSEvent) { onKey?(event) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.type == .keyDown else { return false }
        // ⌘W and ⌘. keep closing the window.
        if event.modifierFlags.contains(.command), ["w", "."].contains(event.charactersIgnoringModifiers ?? "") { return false }
        onKey?(event)
        return true
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = NSColor.separatorColor.cgColor
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        }
    }

    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill() }
    override var focusRingMaskBounds: NSRect { bounds }
}

/// Help ▸ Shortcut Diagnostics… (MENUS-G3): a window with the diagnostics table (Command,
/// Shortcut, Physical keys, Status), a search field, "Show only problems", [Copy Report] and the
/// live "Press a key" field.
public final class ShortcutDiagnosticsWindowController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSWindowDelegate {
    /// Announcements (A11Y-G020; set by the coordinator).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: ShortcutDiagnosticsModel
    /// The window.
    public let window: NSPanel
    /// The table.
    public let tableView = NSTableView()
    /// The search field.
    public let searchField = NSSearchField()
    /// Show only problems.
    public let problemsBox: NSButton
    /// The key-press report.
    public let reportLabel: NSTextField
    /// [Copy Report].
    public let copyButton: NSButton
    private let keyField = KeyPressField()
    private let pasteboard: NSPasteboard
    private let presenter: any WindowPresenting
    private var rows: [ShortcutDiagnosticsRow] = []
    private var registryToken: Task<Void, Never>?

    private enum Column: String, CaseIterable {
        case command, shortcut, physical, status
    }

    /// A window over the registry; Copy Report writes to `pasteboard`.
    public init(model: ShortcutDiagnosticsModel, pasteboard: NSPasteboard, presenter: any WindowPresenting = AppKitWindowPresenter()) {
        self.model = model
        self.pasteboard = pasteboard
        self.presenter = presenter
        problemsBox = makeCheckbox(loc("diagnostics.problemsOnly"), identifier: "diagnostics.problemsOnly", target: nil, action: nil)
        copyButton = makeButton(loc("diagnostics.copyReport"), identifier: "diagnostics.copyReport", target: nil, action: nil)
        reportLabel = NSTextField(wrappingLabelWithString: "")
        reportLabel.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        reportLabel.isSelectable = true
        reportLabel.setAccessibilityIdentifier("diagnostics.report")
        for column in Column.allCases {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.title = Self.title(of: column)
            tableColumn.width = column == .command ? 260 : (column == .status ? 200 : 120)
            tableView.addTableColumn(tableColumn)
        }
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.style = .fullWidth
        tableView.setAccessibleName(loc("diagnostics.title"))
        tableView.setAccessibilityIdentifier("diagnostics.table")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true
        searchField.placeholderString = loc("diagnostics.search")
        searchField.setAccessibleName(loc("diagnostics.search"))
        let topRow = FormGridView.row([searchField, problemsBox, copyButton])
        topRow.alignment = .centerY
        keyField.label.stringValue = KeyBindingRegistry.pressKeyPlaceholder
        keyField.setAccessibleName(KeyBindingRegistry.pressKeyPlaceholder)
        keyField.translatesAutoresizingMaskIntoConstraints = false
        let pressHeading = NSTextField(labelWithString: loc("diagnostics.pressKeyHeading"))
        pressHeading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let layoutLine = FormGridView.note(loc("diagnostics.layout \(model.registry.layout.localizedName)"), width: 700)
        let stack = SheetBuilder.content([layoutLine, topRow, scroll, pressHeading, keyField, reportLabel])
        stack.setHuggingPriority(.defaultLow, for: .horizontal)
        for view in [scroll, keyField, topRow] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * DialogMetrics.margin).isActive = true
        }
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 620), styleMask: [.titled, .closable, .resizable, .utilityWindow],
                         backing: .buffered, defer: true)
        window.contentView = stack
        window.title = loc("diagnostics.title")
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.minSize = NSSize(width: 600, height: 480)
        window.setAccessibilityIdentifier("diagnostics.window")
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        searchField.delegate = self
        problemsBox.target = self
        problemsBox.action = #selector(problemsChanged(_:))
        copyButton.target = self
        copyButton.action = #selector(copyPressed(_:))
        window.delegate = self
        keyField.onKey = { [weak self] event in self?.keyPressed(event) }
        reload()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        registryToken?.cancel()
    }

    private static func title(of column: Column) -> String {
        switch column {
        case .command: loc("diagnostics.column.command")
        case .shortcut: loc("diagnostics.column.shortcut")
        case .physical: loc("diagnostics.column.physical")
        case .status: loc("diagnostics.column.status")
        }
    }

    /// Shows the window (brings it forward when open) and runs the probe again.
    public func show() {
        model.registry.reload()
        reload()
        if !presenter.isVisible(window) { window.center() }
        presenter.orderFront(window, makeKey: true)
    }

    /// Whether the window is shown.
    public var isShown: Bool { presenter.isVisible(window) }

    /// Re-reads the rows.
    public func reload() {
        rows = model.rows
        tableView.reloadData()
        reportLabel.stringValue = model.keyPressLines.joined(separator: "\n")
    }

    /// The rows shown (tests).
    public var shownRows: [ShortcutDiagnosticsRow] { rows }

    /// Handles a key press of the "Press a key" field (also the tests' entry point).
    public func keyPressed(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: KeyChord.Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        model.record(keyCode: event.keyCode, modifiers: modifiers, characters: event.characters, charactersIgnoringModifiers: event.charactersIgnoringModifiers)
        let lines = model.keyPressLines
        reportLabel.stringValue = lines.joined(separator: "\n")
        keyField.label.stringValue = (model.lastKeyPress?.modifierGlyphs ?? "") + (event.charactersIgnoringModifiers?.uppercased() ?? "")
        feedback.announce(lines.joined(separator: ", "))
    }

    @objc private func problemsChanged(_ sender: NSButton) {
        model.showsProblemsOnly = sender.state == .on
        reload()
    }

    /// Copy Report: the table as tab-separated text.
    @objc public func copyPressed(_ sender: Any?) {
        pasteboard.clearContents()
        pasteboard.setString(model.reportText, forType: .string)
    }

    public func controlTextDidChange(_ notification: Notification) {
        model.searchText = searchField.stringValue
        reload()
    }

    public func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier.rawValue, let column = Column(rawValue: identifier) else { return nil }
        let entry = rows[row]
        let text: String = switch column {
        case .command: entry.title + (entry.isAppShortcut ? " (" + KeyBindingRegistry.appShortcutBadge + ")" : "")
        case .shortcut: entry.effectiveDisplay + (entry.effectiveDisplay == entry.canonicalDisplay ? "" : "  (" + entry.canonicalDisplay + ")")
        case .physical: ShortcutDiagnosticsModel.physicalText(entry.physicalChords)
        case .status: ShortcutDiagnosticsModel.statusText(entry.status)
        }
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingTail
        if column == .status { field.textColor = entry.status.isOK ? .systemGreen : .systemOrange }
        if column == .shortcut || column == .physical { field.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular) }
        let cell = NSTableCellView()
        cell.textField = field
        field.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            field.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -2),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    public func windowWillClose(_ notification: Notification) {
        presenter.orderOut(window)
    }
}
