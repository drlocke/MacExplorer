import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import Foundation

/// The answer of "File Conflicts".
public nonisolated enum FileConflictsResult: Hashable, Sendable {
    /// Continue with the rows' resolutions.
    case `continue`(ConflictAnswer)
    /// Cancel: the job stops (items already done stay).
    case cancel
}

/// The detailed "File Conflicts" dialog (OPS-060, A11Y-G014, D-41): a resizable sheet
/// (minimum 560 × 420 pt) with one row per conflict — name, and per side a check box, a
/// thumbnail, date and size, the newer date and the larger size in bold — tri-state column
/// headers, "Skip N files with the same date and size", a live summary and Continue (↩, always
/// enabled) / Cancel (⎋).
///
/// The list is an `NSTableView` with reused cells, so 10 000 conflicts open at once and only
/// visible rows request thumbnails. Keyboard: ↑/↓ choose the row, ←/→ the side, Space toggles
/// the focused box; each box is also reachable directly with VoiceOver and its label is
/// self-contained ("Keep report.docx from “Documents”, 14 kilobytes, modified …, newer").
public final class FileConflictsDialog: NSObject {
    /// The state.
    public let model: FileConflictsModel
    /// The window.
    public let window: DialogWindow
    /// The list.
    public let tableView: ConflictTableView
    /// "Files from …" (tri-state).
    public let incomingHeaderBox: NSButton
    /// "Files already in …" (tri-state).
    public let existingHeaderBox: NSButton
    /// "Skip N files with the same date and size" (only when such rows exist).
    public let skipIdenticalBox: NSButton?
    /// The live summary.
    public let summaryLabel: NSTextField
    /// Continue.
    public let continueButton: DialogButton
    /// Cancel.
    public let cancelButton: DialogButton
    /// The thumbnails.
    public let thumbnails: ConflictThumbnailLoader
    /// The minimum content size.
    public static let minimumSize = NSSize(width: 560, height: 420)
    /// The height of one row.
    public static let rowHeight: CGFloat = 84
    private var session: DialogSession<FileConflictsResult>?
    private var pendingResult: FileConflictsResult?
    private let environment: DialogEnvironment
    /// "?": the help topic on copying and moving (MAC-G084); `nil` without the app's help.
    public let helpButton: ContextHelpButton?

    /// A dialog for the conflicts of a batch.
    public init(conflicts: [FileConflict], job: OperationProgress, environment: DialogEnvironment) {
        let model = FileConflictsModel(conflicts: conflicts, job: job)
        self.model = model
        self.environment = environment
        thumbnails = ConflictThumbnailLoader(provider: environment.imageProvider)

        let title = NSTextField(labelWithString: model.title)
        title.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 2)
        let question = NSTextField(labelWithString: loc("ops.conflicts.question"))
        question.font = .systemFont(ofSize: NSFont.systemFontSize)
        let hint = NSTextField(wrappingLabelWithString: loc("ops.conflicts.hint"))
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor

        // The headers share the width and truncate in the middle, with their text as tooltip then
        // (German, the app text size: A11Y-G083).
        incomingHeaderBox = TruncatingCheckbox(checkboxWithTitle: model.incomingHeader, target: nil, action: nil)
        existingHeaderBox = TruncatingCheckbox(checkboxWithTitle: model.existingHeader, target: nil, action: nil)
        for box in [incomingHeaderBox, existingHeaderBox] {
            box.allowsMixedState = true
            box.lineBreakMode = .byTruncatingMiddle
            box.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        incomingHeaderBox.setAccessibilityIdentifier("conflicts.header.incoming")
        existingHeaderBox.setAccessibilityIdentifier("conflicts.header.existing")
        let header = NSStackView(views: [incomingHeaderBox, existingHeaderBox])
        header.orientation = .horizontal
        header.distribution = .fillEqually
        header.spacing = 0

        tableView = ConflictTableView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("conflict"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = Self.rowHeight
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.style = .plain
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.gridStyleMask = [.solidHorizontalGridLineMask]
        tableView.selectionHighlightStyle = .regular
        tableView.allowsEmptySelection = false
        tableView.setAccessibleName(model.title)
        tableView.setAccessibilityIdentifier("conflicts.list")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        if model.identicalCount > 0 {
            let box = NSButton(checkboxWithTitle: model.skipIdenticalTitle, target: nil, action: nil)
            box.setAccessibilityIdentifier("conflicts.skipIdentical")
            skipIdenticalBox = box
        } else {
            skipIdenticalBox = nil
        }
        summaryLabel = NSTextField(wrappingLabelWithString: model.summaryText)
        summaryLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        summaryLabel.setAccessibilityIdentifier("conflicts.summary")
        continueButton = DialogButton(spec: DialogButtonSpec(id: "continue", title: loc("ops.conflicts.continue"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)

        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.spacing = DialogMetrics.buttonSpacing
        footer.addView(summaryLabel, in: .leading)
        helpButton = ContextHelpButton.make(anchor: ContextHelp.fileOperations, environment: environment)
        footer.insertHelpButton(helpButton)
        footer.addView(cancelButton, in: .trailing)
        footer.addView(continueButton, in: .trailing)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(question)
        stack.addArrangedSubview(hint)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: hint)
        stack.addArrangedSubview(header)
        stack.addArrangedSubview(scroll)
        if let skipIdenticalBox { stack.addArrangedSubview(skipIdenticalBox) }
        stack.addArrangedSubview(footer)
        for view in [header, scroll, footer, hint] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: DialogMetrics.margin).isActive = true
            view.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -DialogMetrics.margin).isActive = true
        }
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.rowHeight * 2).isActive = true
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        stack.frame = NSRect(origin: .zero, size: NSSize(width: 640, height: 480))

        window = DialogWindow(contentView: stack, title: model.title, resizable: true)
        super.init()
        window.contentMinSize = Self.minimumSize
        window.setContentSize(NSSize(width: 640, height: min(640, 300 + CGFloat(min(model.rows.count, 4)) * Self.rowHeight)))
        tableView.dataSource = self
        tableView.delegate = self
        tableView.conflictDialog = self
        for control in [incomingHeaderBox, existingHeaderBox, continueButton, cancelButton] as [NSButton] {
            control.target = self
        }
        incomingHeaderBox.action = #selector(toggleIncomingColumn(_:))
        existingHeaderBox.action = #selector(toggleExistingColumn(_:))
        continueButton.action = #selector(continuePressed(_:))
        cancelButton.action = #selector(cancelPressed(_:))
        skipIdenticalBox?.target = self
        skipIdenticalBox?.action = #selector(toggleSkipIdentical(_:))
        window.cancelButton = cancelButton
        window.autorecalculatesKeyViewLoop = true
        window.initialFirstResponder = tableView
        tableView.reloadData()
        if !model.rows.isEmpty { tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
        refresh()
    }

    // MARK: Running

    /// Presents the sheet; task cancellation answers Cancel.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> FileConflictsResult {
        if let pendingResult { return pendingResult }
        let session = DialogSession<FileConflictsResult>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.environment.announce(self.model.title + ", " + loc("ops.conflicts.question"), .medium) // lint:allow announcement: the dialog title, then the complete question
        }
        return await session.run(cancelResult: .cancel)
    }

    private func finish(_ result: FileConflictsResult) {
        if let session {
            session.finish(result)
        } else {
            pendingResult = result
        }
    }

    @objc private func continuePressed(_ sender: Any?) { finish(.continue(model.answer)) }
    @objc private func cancelPressed(_ sender: Any?) { finish(.cancel) }

    // MARK: Editing

    @objc private func toggleIncomingColumn(_ sender: NSButton) {
        model.toggleColumn(.incoming)
        reloadVisibleRows()
    }

    @objc private func toggleExistingColumn(_ sender: NSButton) {
        model.toggleColumn(.existing)
        reloadVisibleRows()
    }

    @objc private func toggleSkipIdentical(_ sender: NSButton) {
        model.skipsIdenticalFiles = sender.state == .on
        reloadVisibleRows()
    }

    /// Toggles a box (clicks, Space) and updates headers and summary.
    public func toggle(_ side: FileConflictsModel.Side, of row: Int) {
        model.toggle(side, of: row)
        reload(row: row)
    }

    /// Sets a box.
    public func set(_ side: FileConflictsModel.Side, of row: Int, to on: Bool) {
        guard model.isEditable(row) else { return }
        model.set(side, of: row, to: on)
        reload(row: row)
    }

    /// Opens a file (double-click on a thumbnail).
    public func open(_ side: FileConflictsModel.Side, of row: Int) {
        environment.openItem?(model.url(side, of: row))
    }

    private func reload(row: Int) {
        if let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? ConflictCellView {
            configure(cell, row: row)
        }
        refresh()
    }

    private func reloadVisibleRows() {
        let visible = tableView.rows(in: tableView.visibleRect)
        for row in visible.location..<NSMaxRange(visible) {
            if let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? ConflictCellView { configure(cell, row: row) }
        }
        refresh()
    }

    /// Updates the header states and the summary (Continue's help, A11Y-G014).
    public func refresh() {
        incomingHeaderBox.state = model.headerState(.incoming)
        existingHeaderBox.state = model.headerState(.existing)
        summaryLabel.stringValue = model.summaryText
        continueButton.toolTip = model.summaryText
        continueButton.setAccessibilityHelp(model.summaryText)
        tableView.needsDisplay = true
    }

    // MARK: Cells

    func configure(_ cell: ConflictCellView, row: Int) {
        let formatter = environment.formatter
        let marks = environment.accessibility.showsNonColorBadges
        let item = model.rows[row]
        cell.row = row
        cell.nameLabel.stringValue = item.conflict.sourceName
        cell.nameLabel.toolTip = item.conflict.destination.path(percentEncoded: false)
        let editable = model.isEditable(row)
        for side in [FileConflictsModel.Side.incoming, .existing] {
            let view = side == .incoming ? cell.incomingSide : cell.existingSide
            view.side = side
            view.checkbox.state = model.isChecked(side, of: row) ? .on : .off
            view.checkbox.isEnabled = editable
            view.checkbox.setAccessibleName(model.accessibilityLabel(side, of: row, formatter: formatter))
            view.dateLabel.stringValue = model.dateText(side, of: row, formatter: formatter, marksComparisons: marks)
            view.sizeLabel.stringValue = model.sizeText(side, of: row, formatter: formatter, marksComparisons: marks)
            let small = NSFont.smallSystemFontSize
            view.dateLabel.font = model.isNewer(side, of: row) ? .boldSystemFont(ofSize: small) : .systemFont(ofSize: small)
            view.sizeLabel.font = model.isLarger(side, of: row) ? .boldSystemFont(ofSize: small) : .systemFont(ofSize: small)
            let url = model.url(side, of: row)
            view.toolTip = url.path(percentEncoded: false)
            view.alphaValue = editable ? 1 : 0.5
            let conflict = item.conflict
            let date = side == .incoming ? conflict.sourceDateModified : conflict.destinationDateModified
            let size = side == .incoming ? conflict.sourceSize : conflict.destinationSize
            let isFolder = conflict.kind == .typeMismatch ? (side == .incoming ? conflict.sourceSize == nil : conflict.destinationSize == nil) : false
            view.thumbnailView.image = thumbnails.placeholder(for: url, date: date, size: size, isFolder: isFolder)
            view.loadTask?.cancel()
            if !thumbnails.hasCachedThumbnail(for: url, date: date, size: size) {
                let scale = window.backingScaleFactor
                let appearance = view.effectiveAppearance
                view.loadTask = Task { [weak view, thumbnails] in
                    guard let image = await thumbnails.thumbnail(for: url, date: date, size: size, isFolder: isFolder, scale: scale, appearance: appearance),
                          !Task.isCancelled, let view, view.side == side, cell.row == row else { return }
                    view.thumbnailView.image = image
                }
            }
        }
        cell.focusedSide = tableView.focusedSide
        cell.showsFocus = tableView.selectedRow == row && tableView.window?.firstResponder === tableView
    }
}

extension FileConflictsDialog: NSTableViewDataSource, NSTableViewDelegate {
    public func numberOfRows(in tableView: NSTableView) -> Int { model.rows.count }

    /// New rows take the app text size (A11Y-G081).
    public func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        environment.textScaling.prepare(rowView)
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = ConflictCellView.reuseIdentifier
        let cell = (tableView.makeView(withIdentifier: identifier, owner: self) as? ConflictCellView) ?? ConflictCellView(dialog: self)
        cell.identifier = identifier
        configure(cell, row: row)
        return cell
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        reloadVisibleRows()
    }
}

/// The list of "File Conflicts": ←/→ move between the two boxes of the selected row and Space
/// toggles the focused box (CMD-455, A11Y-G014).
public final class ConflictTableView: NSTableView {
    /// The side of the selected row that Space toggles.
    public var focusedSide: FileConflictsModel.Side = .incoming {
        didSet { if oldValue != focusedSide { conflictDialog?.refreshFocus() } }
    }
    weak var conflictDialog: FileConflictsDialog?

    public override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { DispatchQueue.main.async { [weak self] in self?.conflictDialog?.refreshFocus() } }
        return accepted
    }

    public override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { DispatchQueue.main.async { [weak self] in self?.conflictDialog?.refreshFocus() } }
        return resigned
    }

    public override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 49: // Space
            guard selectedRow >= 0 else { return }
            conflictDialog?.toggle(focusedSide, of: selectedRow)
        case 123: // ←
            focusedSide = .incoming
        case 124: // →
            focusedSide = .existing
        default:
            super.keyDown(with: event)
        }
    }
}

extension FileConflictsDialog {
    func refreshFocus() {
        reloadVisibleRows()
    }
}

/// One conflict row: the name and the two sides.
public final class ConflictCellView: NSTableCellView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("ConflictCell")
    /// The file name.
    public let nameLabel = NSTextField(labelWithString: "")
    /// The incoming side.
    public let incomingSide: ConflictSideView
    /// The existing side.
    public let existingSide: ConflictSideView
    /// The row shown.
    public var row = -1
    /// The side that shows the keyboard focus.
    public var focusedSide: FileConflictsModel.Side = .incoming {
        didSet { updateFocus() }
    }
    /// Whether the row shows the keyboard focus.
    public var showsFocus = false {
        didSet { updateFocus() }
    }

    init(dialog: FileConflictsDialog) {
        incomingSide = ConflictSideView(dialog: dialog)
        existingSide = ConflictSideView(dialog: dialog)
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: FileConflictsDialog.rowHeight))
        nameLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        let sides = NSStackView(views: [incomingSide, existingSide])
        sides.orientation = .horizontal
        sides.distribution = .fillEqually
        sides.spacing = 0
        sides.translatesAutoresizingMaskIntoConstraints = false
        addSubview(nameLabel)
        addSubview(sides)
        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            sides.leadingAnchor.constraint(equalTo: leadingAnchor),
            sides.trailingAnchor.constraint(equalTo: trailingAnchor),
            sides.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            sides.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
        textField = nameLabel
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override func prepareForReuse() {
        super.prepareForReuse()
        incomingSide.loadTask?.cancel()
        existingSide.loadTask?.cancel()
        row = -1
    }

    private func updateFocus() {
        incomingSide.showsFocus = showsFocus && focusedSide == .incoming
        existingSide.showsFocus = showsFocus && focusedSide == .existing
    }
}

/// One side of a conflict row: check box, thumbnail, date and size. The whole side is the click
/// target; double-clicking the thumbnail opens the file (OPS-060). The thumbnail is decorative
/// for VoiceOver (A11Y-G014).
public final class ConflictSideView: NSView {
    /// The check box (its label is the self-contained VoiceOver label).
    public let checkbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    /// The thumbnail.
    public let thumbnailView = NSImageView()
    /// The modification date.
    public let dateLabel = NSTextField(labelWithString: "")
    /// The size.
    public let sizeLabel = NSTextField(labelWithString: "")
    /// Which side this is.
    public var side: FileConflictsModel.Side = .incoming
    /// The thumbnail load in flight.
    public var loadTask: Task<Void, Never>?
    /// Whether the side shows the keyboard focus of the list.
    public var showsFocus = false {
        didSet { needsDisplay = true }
    }
    private weak var dialog: FileConflictsDialog?

    init(dialog: FileConflictsDialog) {
        self.dialog = dialog
        super.init(frame: .zero)
        checkbox.target = self
        checkbox.action = #selector(checkboxChanged(_:))
        thumbnailView.imageScaling = .scaleProportionallyUpOrDown
        thumbnailView.hideFromAccessibility()
        thumbnailView.translatesAutoresizingMaskIntoConstraints = false
        for label in [dateLabel, sizeLabel] {
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            label.hideFromAccessibility()
        }
        dateLabel.textColor = .labelColor
        let text = NSStackView(views: [dateLabel, sizeLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let row = NSStackView(views: [checkbox, thumbnailView, text])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            thumbnailView.widthAnchor.constraint(equalToConstant: ConflictThumbnailLoader.pointSize),
            thumbnailView.heightAnchor.constraint(equalToConstant: ConflictThumbnailLoader.pointSize),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The row of the enclosing cell.
    private var rowIndex: Int { (superview?.superview as? ConflictCellView)?.row ?? -1 }

    @objc private func checkboxChanged(_ sender: NSButton) {
        dialog?.set(side, of: rowIndex, to: sender.state == .on)
    }

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2, thumbnailView.frame.contains(convert(point, to: thumbnailView.superview)) {
            dialog?.open(side, of: rowIndex)
            return
        }
        if event.clickCount == 1 { dialog?.toggle(side, of: rowIndex) }
    }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard showsFocus else { return }
        NSColor.keyboardFocusIndicatorColor.setStroke()
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6)
        path.lineWidth = 2
        path.stroke()
    }
}
