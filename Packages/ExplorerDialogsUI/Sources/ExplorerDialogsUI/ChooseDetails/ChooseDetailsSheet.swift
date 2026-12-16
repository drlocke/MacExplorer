import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The Choose Details sheet (VIEW-022, A11Y-G044): "Select the details you want to display for
/// the files in this folder.", a search field, the checkable list, [Move Up] [Move Down] [Show]
/// [Hide], "Width of selected column (in points):" with a stepper (±10 pt with ↑/↓), and
/// [Cancel] [OK]. Space toggles the focused row, rows of checked columns can be dragged,
/// ↩ = OK, ⎋ = Cancel.
///
/// The layout grows with its texts (A11Y-G083, MAC-G088): the four side buttons share the width
/// of the widest title, the list widens with the app text size, a property name that still does
/// not fit is truncated with its full name as tooltip, the width field holds four digits at its
/// font, and the button row ends at the trailing margin however wide the sheet gets.
public final class ChooseDetailsSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSSearchFieldDelegate {
    /// The app text size of the rows (A11Y-G081; set by the dialog owner).
    public var textScaling: DialogTextScaler?
    /// The window.
    public let window: DialogWindow
    /// The state.
    public private(set) var model: ChooseDetailsModel
    /// The list.
    public let tableView = ChooseDetailsTableView()
    /// The search field.
    public let searchField = NSSearchField()
    /// [Move Up].
    public let moveUpButton: NSButton
    /// [Move Down].
    public let moveDownButton: NSButton
    /// [Show].
    public let showButton: NSButton
    /// [Hide].
    public let hideButton: NSButton
    /// The width field.
    public let widthField: NSTextField = ColumnWidthField()
    /// The width stepper (10 pt steps).
    public let widthStepper = DialogStepper()
    /// [OK].
    public let okButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// "?": the help topic on views and columns (MAC-G084), installed by the runner.
    public private(set) var helpButton: ContextHelpButton?
    private var buttonRow: NSStackView?
    /// The width of the list (it grows with the app text size).
    private var listWidthConstraint: NSLayoutConstraint?
    private var session: DialogSession<[ColumnSetting]?>?
    private var visible: [ChooseDetailsModel.Row] = []
    private static let dragType = NSPasteboard.PasteboardType("de.macexplorer.chooseDetails.row")

    /// A sheet for the request. The request's location context adds the cloud columns in
    /// iCloud Drive or a File Provider domain and the Git columns inside a Git repository, like
    /// the column header menu (DEV-125).
    public init(request: ChooseDetailsRequest, locale: Locale = LocalizationOverride.formattingLocale) {
        model = ChooseDetailsModel(location: request.location, columns: request.columns, context: request.locationContext, locale: locale)
        moveUpButton = makeButton(loc("chooseDetails.moveUp"), identifier: "chooseDetails.moveUp", target: nil, action: nil)
        moveDownButton = makeButton(loc("chooseDetails.moveDown"), identifier: "chooseDetails.moveDown", target: nil, action: nil)
        showButton = makeButton(loc("chooseDetails.show"), identifier: "chooseDetails.show", target: nil, action: nil)
        hideButton = makeButton(loc("chooseDetails.hide"), identifier: "chooseDetails.hide", target: nil, action: nil)
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let title = loc("chooseDetails.title")
        let heading = FormGridView.heading(title)
        let text = NSTextField(wrappingLabelWithString: loc("chooseDetails.message"))
        text.preferredMaxLayoutWidth = 440
        let searchCell = FileNameSearchFieldCell(textCell: "")
        searchField.cell = searchCell
        searchField.isBezeled = true
        searchField.bezelStyle = .roundedBezel
        searchField.placeholderString = loc("chooseDetails.searchPlaceholder")
        searchField.setAccessibleName(loc("chooseDetails.searchLabel"))
        searchField.setAccessibilityIdentifier("chooseDetails.search")
        let listLabel = NSTextField(labelWithString: loc("chooseDetails.listLabel"))
        let checkColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("check"))
        checkColumn.width = Self.listWidth - 20
        checkColumn.resizingMask = .autoresizingMask
        tableView.addTableColumn(checkColumn)
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.headerView = nil
        tableView.rowHeight = 20
        tableView.style = .inset
        tableView.allowsEmptySelection = false
        tableView.setAccessibleName(loc("chooseDetails.listSpoken"))
        tableView.setAccessibilityIdentifier("chooseDetails.list")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let listWidth = scroll.widthAnchor.constraint(equalToConstant: Self.listWidth)
        listWidth.isActive = true
        listWidthConstraint = listWidth
        scroll.heightAnchor.constraint(equalToConstant: 280).isActive = true
        let sideButtons = FormGridView.column([moveUpButton, moveDownButton, showButton, hideButton], spacing: DialogMetrics.spacing)
        // At least 110 pt and as wide as the widest title (German, the app text size).
        for button in [moveUpButton, moveDownButton, showButton, hideButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 110).isActive = true
            if button !== moveUpButton { button.widthAnchor.constraint(equalTo: moveUpButton.widthAnchor).isActive = true }
        }
        let listRow = NSStackView(views: [scroll, sideButtons])
        listRow.orientation = .horizontal
        listRow.alignment = .top
        listRow.spacing = DialogMetrics.spacing + 4
        let widthLabel = NSTextField(labelWithString: loc("chooseDetails.widthLabel"))
        let widthCell = NSTextFieldCell(textCell: "")
        widthCell.isEditable = true
        widthCell.isBezeled = true
        widthCell.alignment = .right
        widthField.cell = widthCell
        widthField.bezelStyle = .roundedBezel
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.allowsFloats = false
        formatter.locale = locale
        widthField.formatter = formatter
        widthField.setAccessibleName(loc("chooseDetails.widthSpoken"))
        widthField.setAccessibilityIdentifier("chooseDetails.width")
        widthField.translatesAutoresizingMaskIntoConstraints = false
        widthField.setContentHuggingPriority(.required, for: .horizontal)
        widthField.setContentCompressionResistancePriority(.required, for: .horizontal)
        widthStepper.minValue = ColumnSetting.widthRange.lowerBound
        widthStepper.maxValue = ColumnSetting.widthRange.upperBound
        widthStepper.increment = 10
        widthStepper.valueWraps = false
        widthStepper.setAccessibleName(loc("chooseDetails.widthSpoken"))
        widthStepper.setAccessibilityIdentifier("chooseDetails.widthStepper")
        let widthRow = FormGridView.row([widthLabel, widthField, widthStepper], spacing: 6)
        widthRow.alignment = .centerY
        // The button row ends at the trailing margin (the sheet can be wider than the list).
        let buttons = SheetBuilder.buttonRow([cancelButton, okButton], width: Self.listWidth + 122)
        buttonRow = buttons
        let stack = TextScaleObservingStackView(views: [heading, text, searchField, listLabel, listRow, widthRow, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing + 2
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        SheetBuilder.keepInsideEdgeInsets(stack)
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.widthAnchor.constraint(equalTo: listRow.widthAnchor).isActive = true
        window = DialogWindow(contentView: stack, title: title)
        window.cancelButton = cancelButton
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.registerForDraggedTypes([Self.dragType])
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        tableView.onSpace = { [weak self] in self?.toggleSelected() }
        searchField.delegate = self
        searchField.target = self
        searchField.action = #selector(searchChanged(_:))
        widthField.delegate = self
        widthField.target = self
        widthField.action = #selector(widthCommitted(_:))
        widthStepper.target = self
        widthStepper.action = #selector(stepperChanged(_:))
        for (button, action) in [(moveUpButton, #selector(moveUp(_:))), (moveDownButton, #selector(moveDown(_:))),
                                 (showButton, #selector(showPressed(_:))), (hideButton, #selector(hidePressed(_:)))] {
            button.target = self
            button.action = action
        }
        okButton.target = self
        okButton.action = #selector(okPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        stack.onTextScaleChange = { [weak self] factor in self?.fitList(to: factor) }
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = tableView
        // ⇥ / ⇧⇥ visit the search field, the list, the width field and (with Keyboard
        // navigation) the buttons in reading order (A11Y-G133).
        window.autorecalculatesKeyViewLoop = true
        reload(selecting: model.rows.first?.key)
    }

    /// The list's width at the design size.
    static let listWidth: CGFloat = 320
    /// The widest the list grows with the app text size.
    static let maximumListWidth: CGFloat = 560

    /// Widens the list with the app text size (up to ``maximumListWidth``); names that still do
    /// not fit truncate with a tooltip.
    private func fitList(to factor: Double) {
        listWidthConstraint?.constant = min(Self.maximumListWidth, max(Self.listWidth, (Self.listWidth * CGFloat(factor)).rounded()))
        tableView.sizeLastColumnToFit()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Puts the "?" button at the leading edge of the button row (MAC-G084).
    func installHelpButton(_ button: ContextHelpButton?) {
        guard helpButton == nil, let button else { return }
        helpButton = button
        buttonRow?.insertHelpButton(button)
    }

    /// Shows the sheet; the columns on OK, `nil` on Cancel.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> [ColumnSetting]? {
        let session = DialogSession<[ColumnSetting]?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    // MARK: State

    /// The selected property.
    public var selectedKey: PropertyKey? {
        visible.indices.contains(tableView.selectedRow) ? visible[tableView.selectedRow].key : nil
    }

    /// The titles of the visible rows (tests).
    public var visibleTitles: [String] { visible.map(\.title) }

    /// Selects a property.
    public func select(_ key: PropertyKey) {
        guard let index = visible.firstIndex(where: { $0.key == key }) else { return }
        tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        tableView.scrollRowToVisible(index)
        updateControls()
    }

    private func reload(selecting key: PropertyKey?) {
        visible = model.visibleRows
        tableView.reloadData()
        if let key, visible.contains(where: { $0.key == key }) {
            select(key)
        } else if !visible.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        updateControls()
    }

    private func updateControls() {
        guard let key = selectedKey, let row = model.row(key) else {
            for control in [moveUpButton, moveDownButton, showButton, hideButton, widthField, widthStepper] as [NSControl] { control.isEnabled = false }
            return
        }
        moveUpButton.isEnabled = model.canMove(key, by: -1)
        moveDownButton.isEnabled = model.canMove(key, by: 1)
        showButton.isEnabled = !row.isChecked
        hideButton.isEnabled = row.isChecked && !row.isLocked
        widthField.isEnabled = true
        widthStepper.isEnabled = true
        if widthField.currentEditor() == nil { widthField.integerValue = Int(row.width) }
        widthStepper.doubleValue = row.width
    }

    // MARK: Actions

    /// Space on the focused row, and the row's check box.
    public func toggleSelected() {
        guard let key = selectedKey else { return }
        model.toggle(key)
        reload(selecting: key)
    }

    /// Filters the list.
    public func setSearchText(_ text: String) {
        searchField.stringValue = text
        let selected = selectedKey
        model.searchText = text
        reload(selecting: selected)
    }

    @objc private func searchChanged(_ sender: NSSearchField) { setSearchText(sender.stringValue) }

    @objc private func moveUp(_ sender: Any?) { move(by: -1) }

    @objc private func moveDown(_ sender: Any?) { move(by: 1) }

    /// Move Up (-1) / Move Down (+1).
    public func move(by delta: Int) {
        guard let key = selectedKey else { return }
        model.move(key, by: delta)
        reload(selecting: key)
    }

    @objc private func showPressed(_ sender: Any?) { setSelectedChecked(true) }

    @objc private func hidePressed(_ sender: Any?) { setSelectedChecked(false) }

    /// Show / Hide.
    public func setSelectedChecked(_ checked: Bool) {
        guard let key = selectedKey else { return }
        model.setChecked(checked, for: key)
        reload(selecting: key)
    }

    @objc private func checkboxClicked(_ sender: NSButton) {
        let row = tableView.row(for: sender)
        guard visible.indices.contains(row) else { return }
        let key = visible[row].key
        model.setChecked(sender.state == .on, for: key)
        reload(selecting: key)
    }

    /// Sets the width of the selected column (clamped to 20–2,000 pt).
    public func setWidth(_ width: Double) {
        guard let key = selectedKey else { return }
        model.setWidth(width, for: key)
        widthField.integerValue = Int(model.row(key)?.width ?? width)
        widthStepper.doubleValue = model.row(key)?.width ?? width
    }

    @objc private func widthCommitted(_ sender: NSTextField) {
        setWidth(Double(sender.integerValue))
    }

    public func controlTextDidEndEditing(_ obj: Notification) {
        if (obj.object as? NSTextField) === widthField { setWidth(Double(widthField.integerValue)) }
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === widthField else { return false }
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)):
            setWidth(Double(widthField.integerValue) + widthStepper.increment)
            textView.string = widthField.stringValue
            return true
        case #selector(NSResponder.moveDown(_:)):
            setWidth(Double(widthField.integerValue) - widthStepper.increment)
            textView.string = widthField.stringValue
            return true
        default:
            return false
        }
    }

    @objc private func stepperChanged(_ sender: NSStepper) {
        setWidth(sender.doubleValue)
    }

    @objc private func okPressed(_ sender: Any?) {
        if widthField.currentEditor() != nil { setWidth(Double(widthField.integerValue)) }
        session?.finish(model.columns)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { visible.count }

    public func tableViewSelectionDidChange(_ notification: Notification) { updateControls() }

    /// New rows take the app text size (A11Y-G081).
    public func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        textScaling?.prepare(rowView)
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = visible[row]
        let box = TruncatingCheckbox(checkboxWithTitle: entry.title, target: self, action: #selector(checkboxClicked(_:)))
        box.lineBreakMode = .byTruncatingTail
        box.state = entry.isChecked ? .on : .off
        box.isEnabled = !entry.isLocked
        box.refusesFirstResponder = true
        box.setAccessibilityIdentifier("chooseDetails.row.\(entry.key.rawValue)")
        if entry.isLocked { box.setAccessibilityHelp(loc("chooseDetails.nameLocked")) }
        return box
    }

    public func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard visible.indices.contains(row), visible[row].isChecked, !visible[row].isLocked, model.searchText.isEmpty else { return nil }
        let item = NSPasteboardItem()
        item.setString(visible[row].key.rawValue, forType: Self.dragType)
        return item
    }

    public func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int,
                          proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard dropOperation == .above else { return [] }
        let checkedCount = visible.filter(\.isChecked).count
        return row >= 1 && row <= checkedCount ? .move : []
    }

    public func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let raw = info.draggingPasteboard.string(forType: Self.dragType) else { return false }
        let key = PropertyKey(raw)
        let target = visible.indices.contains(row) && visible[row].isChecked ? visible[row].key : nil
        model.move(key, before: target)
        reload(selecting: key)
        return true
    }
}

/// The width field of Choose Details: as wide as four digits at its font, so "2000" stays whole
/// when the app text size grows (A11Y-G083).
final class ColumnWidthField: NSTextField {
    override var intrinsicContentSize: NSSize {
        let font = font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let digits = ("0000" as NSString).size(withAttributes: [.font: font]).width
        return NSSize(width: max(64, ceil(digits) + 24), height: super.intrinsicContentSize.height)
    }
}

/// The Choose Details list: Space toggles the focused row's check box (CMD-455).
public final class ChooseDetailsTableView: NSTableView {
    var onSpace: (() -> Void)?

    public override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " ", event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            onSpace?()
            return
        }
        super.keyDown(with: event)
    }
}

/// Runs Choose Details for `DialogPresenting.chooseDetails(_:anchor:)`.
public final class ChooseDetailsDialog {
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows, `nil` = app-modal.
    public var placement: DialogPlacementResolver?
    /// The sheet shown last (tests).
    public private(set) var currentSheet: ChooseDetailsSheet?

    /// A runner.
    public init(environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver? = nil) {
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    /// `DialogPresenting.chooseDetails(_:anchor:)`: the columns, `nil` = cancelled.
    public func chooseDetails(_ request: ChooseDetailsRequest, anchor: DialogAnchor) async -> [ColumnSetting]? {
        let placement = placement?.placement(for: DialogAnchor(windowID: anchor.windowID)) ?? .applicationModal
        return await chooseDetails(request, placement: placement)
    }

    /// Choose Details at an explicit placement.
    public func chooseDetails(_ request: ChooseDetailsRequest, placement: DialogPlacement) async -> [ColumnSetting]? {
        let sheet = ChooseDetailsSheet(request: request)
        sheet.textScaling = environment.textScaling
        sheet.installHelpButton(ContextHelpButton.make(anchor: ContextHelp.views, environment: environment))
        currentSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement)
    }
}
