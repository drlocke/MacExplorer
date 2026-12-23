import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The panel of Find Command or Folder… (PAL-001): borderless and movable with its window. It
/// takes the keyboard without making the browser window look inactive.
@MainActor
final class CommandFinderWindow: NSPanel {
    /// Handles a key with modifiers before the menu bar sees it; `true` = consumed.
    var onKeyEquivalent: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onKeyEquivalent?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// Find Command or Folder… over one browser window (PAL-001, PAL-004, PAL-007): a field, the
/// results in groups and a line that names the keys. The keyboard stays in the field; ↑ and ↓
/// move the mark, ↩ runs, ⎋ closes and gives the focus back to where it was.
@MainActor
final class CommandFinderPanelController: NSObject {
    /// A row of the list.
    enum Row: Hashable {
        /// The heading of a group.
        case header(String)
        /// The line above a group without a heading.
        case divider
        /// A result, by its index in ``CommandFinderModel/results``.
        case result(Int)
    }

    private let windowModel: WindowModel
    private let dependencies: ChromeDependencies
    private weak var parent: NSWindow?
    private var suggestions: AddressSuggestionEngine?

    /// The current session, `nil` while the panel is closed.
    private(set) var model: CommandFinderModel?
    private(set) var panel: CommandFinderWindow?
    private(set) var rows: [Row] = []
    let field = NSTextField()
    let tableView = SuggestionTableView()
    let footer = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let symbolView = NSImageView()
    private let border = CommandFinderBorderView(cornerRadius: cornerRadius)
    private let topLine = CommandFinderSeparator()
    private let bottomLine = CommandFinderSeparator()
    private let content = CommandFinderContentView()
    private var tracker: ObservationTracker?
    private var icons: [CommandFinderEntry.ID: NSImage] = [:]
    private var iconTask: Task<Void, Never>?
    private var announcementTask: Task<Void, Never>?
    private var shownResults: [CommandFinderResult] = []
    private var scale: Double = 1

    init(windowModel: WindowModel, dependencies: ChromeDependencies) {
        self.windowModel = windowModel
        self.dependencies = dependencies
        super.init()
        buildContent()
    }

    private var app: AppModel { windowModel.app }

    /// Whether the panel is shown.
    var isShown: Bool { model != nil }

    // MARK: Opening and closing

    /// Shows the panel over a window with a text in the field.
    func show(over window: NSWindow, text: String = "") {
        guard !isShown, window.attachedSheet == nil else { return }
        // The context is taken before the panel becomes key: commands act on what the user sees.
        let context = app.dispatcher.context(for: windowModel, surface: .menuBar, focus: .window)
        let model = app.makeCommandFinder(for: context, text: text)
        self.model = model
        parent = window
        let suggestions = AddressSuggestionEngine(app: app, tab: windowModel.activeTab)
        suggestions.beginSession()
        self.suggestions = suggestions
        model.addressCompletions = { [weak suggestions] text in
            guard let suggestions else { return [] }
            return await suggestions.suggestions(for: text).filter(\.isSelectable).map(Self.address)
        }
        scale = TextScale.clamped(dependencies.textScale?.factor ?? 1)
        applyFonts()
        field.stringValue = text
        let panel = panel ?? makePanel()
        panel.appearance = window.appearance
        shownResults = []
        reload()
        window.addChildWindow(panel, ordered: .above)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        tracker = ObservationTracker.track { [weak self] in
            guard let self, let model = self.model else { return }
            _ = (model.sections, model.selectedIndex, self.dependencies.textScale?.factor)
            self.modelChanged()
        }
    }

    /// Closes the panel; `returnsFocus` makes the browser window key again, whose first responder
    /// never changed.
    func close(returnsFocus: Bool = true) {
        guard let model else { return }
        self.model = nil
        tracker?.invalidate()
        tracker = nil
        model.end()
        suggestions?.endSession()
        suggestions = nil
        iconTask?.cancel()
        announcementTask?.cancel()
        icons = [:]
        if let panel {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        if returnsFocus, let parent, parent.isVisible { parent.makeKey() }
    }

    private func makePanel() -> CommandFinderWindow {
        let panel = CommandFinderWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 200), styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        // Another app closes the panel through `windowDidResignKey(_:)`.
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.delegate = self
        panel.title = CommandCatalog.title(of: .goFindCommandOrFolder)
        panel.setAccessibilityLabel(loc("commandFinder.accessibility.panel"))
        panel.onKeyEquivalent = { [weak self] event in self?.handleKeyEquivalent(event) ?? false }
        let surface = GlassSurfaceView(material: .popover, environment: dependencies.environment)
        surface.cornerRadius = Self.cornerRadius
        surface.contentView = content
        panel.contentView = surface
        self.panel = panel
        return panel
    }

    // MARK: Content

    static let width: CGFloat = 620
    static let cornerRadius: CGFloat = 14
    private static let fieldHeight: CGFloat = 50
    private static let footerHeight: CGFloat = 30
    private static let maximumListHeight: CGFloat = 440
    private static let margin: CGFloat = 16

    private func buildContent() {
        symbolView.image = SymbolCatalog.image("text.magnifyingglass", pointSize: 17)
        symbolView.contentTintColor = .secondaryLabelColor
        symbolView.setAccessibilityElement(false)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        field.setAccessibilityLabel(loc("commandFinder.accessibility.field"))
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("result"))
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.intercellSpacing = .zero
        tableView.backgroundColor = .clear
        tableView.style = .plain
        tableView.selectionHighlightStyle = .regular
        tableView.allowsTypeSelect = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.setAccessibilityRole(.list)
        tableView.setAccessibilityLabel(loc("commandFinder.accessibility.results"))
        tableView.onRowClick = { [weak self] row, flags in self?.click(row, inNewTab: flags.contains(.command)) }
        tableView.onMiddleClick = { [weak self] row in self?.click(row, inNewTab: true) }
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.contentInsets = NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        scrollView.automaticallyAdjustsContentInsets = false
        footer.lineBreakMode = .byTruncatingTail
        footer.setAccessibilityElement(false)
        for view in [symbolView, field, topLine, scrollView, bottomLine, footer, border] { content.addSubview(view) }
        content.onLayout = { [weak self] in self?.layoutContent() }
    }

    private var typography: Typography { Typography(scale: scale) }

    private func applyFonts() {
        let size = (20 * CGFloat(scale)).rounded()
        field.font = NSFont.systemFont(ofSize: size, weight: .regular)
        field.placeholderAttributedString = NSAttributedString(string: loc("commandFinder.placeholder"),
                                                               attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.placeholderTextColor])
    }

    private func scaled(_ height: CGFloat) -> CGFloat { (height * CGFloat(max(scale, 1))).rounded() }

    private func height(of row: Row) -> CGFloat {
        switch row {
        case .header: scaled(26)
        case .divider: 11
        case .result: scaled(42)
        }
    }

    private var listHeight: CGFloat {
        rows.isEmpty ? 0 : rows.reduce(12) { $0 + height(of: $1) }
    }

    private func layoutContent() {
        let bounds = content.bounds
        let isRightToLeft = content.userInterfaceLayoutDirection == .rightToLeft
        func place(_ view: NSView, _ rect: NSRect) {
            view.frame = isRightToLeft ? NSRect(x: bounds.width - rect.maxX, y: rect.minY, width: rect.width, height: rect.height) : rect
        }
        let top = scaled(Self.fieldHeight)
        let symbolSize = scaled(24)
        place(symbolView, NSRect(x: Self.margin, y: (top - symbolSize) / 2, width: symbolSize, height: symbolSize))
        let fieldHeight = ceil(field.intrinsicContentSize.height)
        let fieldX = Self.margin + symbolSize + 10
        place(field, NSRect(x: fieldX, y: (top - fieldHeight) / 2, width: max(bounds.width - fieldX - Self.margin, 0), height: fieldHeight))
        topLine.frame = NSRect(x: 0, y: top, width: bounds.width, height: 1)
        let bottom = bounds.height - scaled(Self.footerHeight)
        scrollView.frame = NSRect(x: 0, y: top + 1, width: bounds.width, height: max(bottom - top - 1, 0))
        // With scroll bars that are always shown, the rows end before the scroll bar.
        scrollView.tile()
        tableView.tableColumns.first?.width = scrollView.contentView.bounds.width
        border.frame = bounds
        bottomLine.frame = NSRect(x: 0, y: bottom, width: bounds.width, height: 1)
        bottomLine.isHidden = rows.isEmpty
        let footerHeight = ceil(footer.intrinsicContentSize.height)
        place(footer, NSRect(x: Self.margin, y: bottom + (bounds.height - bottom - footerHeight) / 2, width: max(bounds.width - 2 * Self.margin, 0),
                             height: footerHeight))
        updateFooter()
    }

    /// Places the panel: centered, its top edge in the upper third of the window, so that the
    /// field stays where it is while the list grows and shrinks.
    private func position() {
        guard let panel, let parent else { return }
        let window = parent.frame
        let visible = parent.screen?.visibleFrame ?? window
        let width = min(scaled(Self.width), max(window.width - 40, 360))
        let chrome = scaled(Self.fieldHeight) + scaled(Self.footerHeight) + 2
        let top = min(window.maxY - (window.height * 0.16).rounded(), visible.maxY - 20)
        let available = top - max(min(window.minY + 20, top - 360), visible.minY + 10) - chrome
        let height = chrome + min(listHeight, scaled(Self.maximumListHeight), max(available, 120))
        let x = min(max(window.midX - width / 2, visible.minX + 10), max(visible.maxX - width - 10, visible.minX + 10))
        panel.setFrame(NSRect(x: x.rounded(), y: (top - height).rounded(), width: width, height: height), display: true)
    }

    /// Keeps the panel in its place in a window that changes its size.
    func windowDidResize() {
        if isShown { position() }
    }

    // MARK: Rows

    private func modelChanged() {
        guard let model else { return }
        let newScale = TextScale.clamped(dependencies.textScale?.factor ?? 1)
        if newScale != scale {
            scale = newScale
            applyFonts()
            shownResults = []
        }
        if model.results != shownResults || rows.isEmpty {
            reload()
        } else {
            markSelectedRow()
            updateFooter()
        }
    }

    private func reload() {
        guard let model else { return }
        var rows: [Row] = []
        var index = 0
        for section in model.sections {
            if let title = section.title {
                rows.append(.header(title))
            } else if !rows.isEmpty {
                rows.append(.divider)
            }
            for _ in section.results {
                rows.append(.result(index))
                index += 1
            }
        }
        self.rows = rows
        shownResults = model.results
        tableView.reloadData()
        position()
        content.needsLayout = true
        content.layoutSubtreeIfNeeded()
        markSelectedRow()
        loadIcons()
        announceResults()
    }

    private func markSelectedRow() {
        guard let model, let row = rows.firstIndex(where: { $0 == model.selectedIndex.map(Row.result) }) else {
            tableView.deselectAll(nil)
            return
        }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        // The heading of the first group comes into view with its first row.
        tableView.scrollRowToVisible(row == 1 ? 0 : row)
        tableView.scrollRowToVisible(row)
    }

    private func result(at row: Int) -> CommandFinderResult? {
        guard rows.indices.contains(row), case .result(let index) = rows[row] else { return nil }
        return shownResults.indices.contains(index) ? shownResults[index] : nil
    }

    // MARK: Icons

    private static let iconSize: CGFloat = 22
    private static let symbolSize: CGFloat = 15

    private func icon(for entry: CommandFinderEntry) -> NSImage? {
        if let loaded = icons[entry.id] { return loaded }
        switch entry.icon {
        case .symbol(let name): return SymbolCatalog.image(name, pointSize: Self.symbolSize * CGFloat(scale))
        case .location(let location): return dependencies.icons.immediateIcon(for: location, pointSize: Self.locationSize(location) * CGFloat(scale))
        case .file: return SymbolCatalog.image("doc", pointSize: Self.symbolSize * CGFloat(scale))
        }
    }

    /// Symbols are drawn smaller than folder icons, so that both weigh the same.
    private static func locationSize(_ location: Location) -> CGFloat {
        LocationSymbols.usesFolderIcon(location) ? iconSize : symbolSize
    }

    /// Loads the own icons of folders and files off the main actor.
    private func loadIcons() {
        iconTask?.cancel()
        let provider = dependencies.icons
        let appearance = content.effectiveAppearance
        let size = Self.iconSize * CGFloat(scale)
        let wanted: [(CommandFinderEntry.ID, URL, Bool)] = shownResults.compactMap { result in
            guard icons[result.id] == nil else { return nil }
            switch result.entry.icon {
            case .file(let url): return (result.id, url, false)
            case .location(let location) where LocationSymbols.usesFolderIcon(location):
                return LocationSymbols.iconURL(for: location).map { (result.id, $0, true) }
            default: return nil
            }
        }
        guard !wanted.isEmpty else { return }
        iconTask = Task { [weak self] in
            for (id, url, isFolder) in wanted {
                let image = await provider.itemIcon(for: url, isFolder: isFolder, pointSize: size, appearance: appearance)
                guard !Task.isCancelled, let self else { return }
                guard let image else { continue }
                self.icons[id] = image
                for row in self.rows.indices where self.result(at: row)?.id == id {
                    (self.tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? CommandFinderCellView)?.image = image
                }
            }
        }
    }

    /// A suggestion of the address bar as a completion.
    private static func address(_ suggestion: AddressSuggestion) -> CommandFinderAddress {
        let icon: CommandFinderEntry.Icon = suggestion.location.map { .location($0) } ?? suggestion.url.map { .file($0) }
            ?? .symbol(suggestion.kind == .history ? "clock.arrow.circlepath" : suggestion.kind == .host ? "desktopcomputer" : "arrow.right.circle")
        let detail = suggestion.kind == .action ? [suggestion.badge, suggestion.detail].filter { !$0.isEmpty }.joined(separator: " ") : suggestion.detail
        return CommandFinderAddress(title: suggestion.title, detail: detail.isEmpty ? suggestion.badge : detail, text: suggestion.insertionText, icon: icon)
    }

    // MARK: Footer

    /// The keys that do something for the marked result, or why it cannot be chosen.
    private func updateFooter() {
        guard let model else { return }
        let font = typography.font(.caption)
        guard let result = model.selectedResult else {
            footer.attributedStringValue = Self.hint([("⎋", loc("commandFinder.key.close"))], font: font)
            return
        }
        guard result.isAvailable else {
            footer.attributedStringValue = NSAttributedString(string: result.availability.reason ?? loc("commandFinder.unavailable"),
                                                              attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
            return
        }
        var keys = [("↩", Self.verb(for: result.entry.id.kind))]
        if model.opensInNewTab(result) { keys.append(("⌘↩", loc("commandFinder.key.newTab"))) }
        if model.completion != nil { keys.append(("⇥", loc("commandFinder.key.complete"))) }
        keys.append(("⎋", loc("commandFinder.key.close")))
        // A narrow panel or a large text keeps the first keys and the last one.
        let width = footer.frame.width
        while keys.count > 2, width > 0, ceil(Self.hint(keys, font: font).size().width) + 4 > width { keys.remove(at: keys.count - 2) }
        footer.attributedStringValue = Self.hint(keys, font: font)
    }

    private static func verb(for kind: CommandFinderEntry.Kind) -> String {
        switch kind {
        case .command: loc("commandFinder.key.run")
        case .server: loc("commandFinder.key.connect")
        case .folder, .favorite, .savedSearch, .workspace, .address: loc("commandFinder.key.open")
        case .tab, .setting: loc("commandFinder.key.show")
        case .search: loc("commandFinder.key.search")
        }
    }

    private static func hint(_ keys: [(key: String, text: String)], font: NSFont) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for (index, item) in keys.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: "      ", attributes: [.font: font])) }
            text.append(NSAttributedString(string: item.key, attributes: [.font: NSFont.systemFont(ofSize: font.pointSize, weight: .semibold),
                                                                          .foregroundColor: NSColor.labelColor]))
            text.append(NSAttributedString(string: "\u{2002}" + item.text, attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
        }
        return text
    }

    // MARK: Keyboard

    /// ⌘↩, ⌘W, the editing keys and the keys of the text field. Everything else with ⌘ is kept
    /// from the menu bar: ⌘⌫ in this field must never move files to the Trash. Only the app's own
    /// keys (Quit, Hide, Minimize, Settings) and the shortcut that opened the panel pass.
    func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard isShown, event.type == .keyDown, flags.contains(.command) || flags.contains(.control) else { return false }
        if flags == .command, event.keyCode == 36 || event.keyCode == 76 {
            runSelected(inNewTab: true)
            return true
        }
        if let chord = KeyChord(keyEvent: event), let command = app.keyBindings.command(for: chord, focus: .window), Self.passedCommands.contains(command) {
            return false
        }
        guard let editor = field.currentEditor() as? NSTextView else { return true }
        // The keys that move and delete in a text field: the field's own key bindings handle them.
        if let special = event.specialKey, Self.textKeys.contains(special) {
            editor.keyDown(with: event)
            return true
        }
        switch (flags, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "a"): editor.selectAll(nil)
        case (.command, "c"): editor.copy(nil)
        case (.command, "x"): editor.cut(nil)
        case (.command, "v"): editor.pasteAsPlainText(nil)
        case (.command, "z"): editor.undoManager?.undo()
        case ([.command, .shift], "z"): editor.undoManager?.redo()
        case (.command, "w"), (.command, "."): close()
        case let (flags, _) where !flags.contains(.command): return false
        // The browser window behind the panel must not get the others.
        default: break
        }
        return true
    }

    /// The commands whose shortcuts keep working while the panel has the keyboard.
    static let passedCommands: Set<CommandID> = [.goFindCommandOrFolder, .appSettings, .appQuit, .appHide, .appHideOthers, .windowMinimize]

    private static let textKeys: Set<NSEvent.SpecialKey> = [
        .leftArrow, .rightArrow, .upArrow, .downArrow, .home, .end, .pageUp, .pageDown, .delete, .deleteForward, .backspace,
    ]

    /// Runs the marked result: the panel closes first, so that a sheet of the command and the
    /// result of the command have the window.
    func runSelected(inNewTab: Bool) {
        guard let model, let result = model.selectedResult else { return }
        guard result.isAvailable else {
            app.feedback.report(result.availability.reason ?? loc("commandFinder.unavailable"), category: .feedback, kind: .error, windowID: windowModel.id,
                                beep: true, priority: .high)
            return
        }
        close()
        Task { await model.run(result, inNewTab: inNewTab) }
    }

    private func click(_ row: Int, inNewTab: Bool) {
        guard rows.indices.contains(row), case .result(let index) = rows[row] else { return }
        model?.select(index)
        runSelected(inNewTab: inNewTab)
    }

    /// Puts the path of the marked result into the field.
    @discardableResult
    func complete() -> Bool {
        guard let model, let completion = model.completion else { return false }
        field.stringValue = completion
        field.currentEditor()?.selectedRange = NSRange(location: (completion as NSString).length, length: 0)
        model.text = completion
        return true
    }

    // MARK: VoiceOver

    /// The sentence of a result: name, what it is, where it is, its state and its shortcut.
    func spokenText(for result: CommandFinderResult) -> String {
        var parts = [result.title, Self.spokenKind(result.entry.id.kind)]
        if !result.entry.detail.isEmpty { parts.append(result.entry.detail.replacingOccurrences(of: CommandFinderCatalog.pathSeparator, with: ", ")) }
        if result.availability.isOn { parts.append(loc("commandFinder.accessibility.on")) }
        if !result.isAvailable { parts.append(result.availability.reason ?? loc("commandFinder.unavailable")) }
        if let shortcut = model?.shortcut(of: result.entry) { parts.append(loc("commandFinder.accessibility.shortcut \(shortcut)")) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private static func spokenKind(_ kind: CommandFinderEntry.Kind) -> String {
        switch kind {
        case .command: loc("commandFinder.kind.command")
        case .folder: loc("commandFinder.kind.folder")
        case .favorite: loc("commandFinder.kind.favorite")
        case .tab: loc("commandFinder.kind.tab")
        case .workspace: loc("commandFinder.kind.workspace")
        case .server: loc("commandFinder.kind.server")
        case .savedSearch: loc("commandFinder.kind.savedSearch")
        case .setting: loc("commandFinder.kind.setting")
        case .address, .search: ""
        }
    }

    /// Says the number of results and the marked one, once typing pauses.
    private func announceResults() {
        announcementTask?.cancel()
        guard dependencies.environment.snapshot.voiceOverEnabled else { return }
        announcementTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self, let model = self.model else { return }
            let count = loc("commandFinder.accessibility.count \(model.results.count)")
            self.announce([count, model.selectedResult.map(self.spokenText) ?? ""].filter { !$0.isEmpty }.joined(separator: ". "))
        }
    }

    private func announce(_ text: String) {
        app.announcements.announce(text, category: .navigation, key: "commandFinder", priority: .high, scope: .window(windowModel.id))
    }

    private func move(by offset: Int) {
        guard let model else { return }
        model.moveSelection(by: offset)
        announcementTask?.cancel()
        if let result = model.selectedResult { announce(spokenText(for: result)) }
    }
}

// MARK: - Field

extension CommandFinderPanelController: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        model?.text = field.stringValue
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let model else { return false }
        switch selector {
        case #selector(NSResponder.moveDown(_:)): move(by: 1)
        case #selector(NSResponder.moveUp(_:)): move(by: -1)
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): move(by: CommandFinderModel.pageSize)
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): move(by: -CommandFinderModel.pageSize)
        case #selector(NSResponder.moveToEndOfDocument(_:)): move(by: model.results.count)
        case #selector(NSResponder.moveToBeginningOfDocument(_:)): move(by: -model.results.count)
        case #selector(NSResponder.insertNewline(_:)): runSelected(inNewTab: false)
        case #selector(NSResponder.cancelOperation(_:)): close()
        case #selector(NSResponder.insertTab(_:)):
            // Tab never leaves the field; without a folder there is nothing to complete.
            _ = complete()
        case #selector(NSResponder.insertBacktab(_:)):
            break
        case #selector(NSResponder.moveRight(_:)):
            let selection = textView.selectedRange()
            guard selection.length == 0, selection.location == (textView.string as NSString).length, !textView.string.isEmpty else { return false }
            return complete()
        default:
            return false
        }
        return true
    }
}

// MARK: - Window

extension CommandFinderPanelController: NSWindowDelegate {
    /// A click outside, another window or another app closes the panel.
    func windowDidResignKey(_ notification: Notification) {
        close(returnsFocus: false)
    }
}

// MARK: - List

extension CommandFinderPanelController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { height(of: rows[row]) }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { result(at: row) != nil }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = CommandFinderRowView()
        view.isDimmed = result(at: row).map { !$0.isAvailable } ?? false
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .divider:
            return CommandFinderDividerView()
        case .header(let title):
            let cell = CommandFinderHeaderView()
            cell.configure(title, font: SuggestionCellView.headerFont(textScale: scale))
            return cell
        case .result:
            guard let result = result(at: row) else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("CommandFinderCell")
            let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? CommandFinderCellView) ?? CommandFinderCellView()
            cell.identifier = identifier
            cell.configure(result, image: icon(for: result.entry), shortcut: model?.shortcut(of: result.entry), typography: typography)
            cell.setAccessibilityLabel(spokenText(for: result))
            cell.setAccessibilityEnabled(result.isAvailable)
            return cell
        }
    }
}
