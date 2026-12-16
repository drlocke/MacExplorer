import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The filter drop-down of a Details column header (VIEW-060, VIEW-062): a popover with a check
/// box per value of the unfiltered items ("Text Document (12)"), "Computing filters…" while the
/// values load, and for date columns "Select a date or date range:" with a calendar whose range
/// is OR-combined with the checked buckets. Checking filters at once; ⇥ moves between the check
/// boxes and Space toggles them (standard AppKit controls). ⎋ closes the popover and the keyboard
/// focus returns to the control that opened it (the header, A11Y-G049).
@MainActor
final class HeaderFilterPopover: NSObject, NSPopoverDelegate {
    /// The filtered property.
    let key: PropertyKey
    /// The popover.
    let popover = NSPopover()
    /// The options shown (`nil` while computing).
    private(set) var options: [ColumnFilter.Option]?
    /// The check boxes of the options.
    private(set) var checkBoxes: [NSButton] = []
    /// The calendar of date columns.
    private(set) var datePicker: NSDatePicker?
    /// The "Computing filters…" label while loading.
    private(set) var loadingLabel: NSTextField?
    private unowned let context: BrowserContext
    private let stack = FilterPopoverContentView()
    private var loadTask: Task<Void, Never>?
    /// The responder that had the keyboard focus when the popover opened (the header after ⌥↓,
    /// the list after a click on the filter glyph); it gets the focus back when it closes.
    private weak var returnResponder: NSResponder?
    /// The header column that had the keyboard focus (it gets it back).
    private var returnColumn: Int?

    /// The popover's content (⎋ closes it, tests).
    var contentView: NSView { stack }

    /// Whether the column is a date column (calendar + relative buckets).
    var isDateColumn: Bool {
        PropertyCatalog.descriptor(for: key)?.bucketKind == .relativeDate
    }

    init(context: BrowserContext, key: PropertyKey) {
        self.context = context
        self.key = key
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        let controller = NSViewController()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        controller.view = stack
        popover.contentViewController = controller
        let title = PropertyCatalog.descriptor(for: key)?.title(in: context.isInTrash ? .trash : .column) ?? key.rawValue
        stack.setAccessibilityLabel(loc("filter.popover.accessibilityLabel \(title)"))
        stack.onCancel = { [weak self] in self?.close() }
        rebuild()
    }

    /// Shows the popover below a header rectangle and starts computing the options.
    func show(relativeTo rect: NSRect, of view: NSView) {
        if let immediate = ColumnFilterOptions.immediateOptions(for: key, tab: context.tab) {
            options = immediate
            rebuild()
        } else {
            loadOptions()
        }
        returnResponder = view.window?.firstResponder
        returnColumn = (returnResponder as? DetailsHeaderView)?.focusedColumn
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }

    /// Loads the options in the background (extended properties, large folders).
    func loadOptions() {
        options = nil
        rebuild()
        let key = self.key
        let tab = context.tab
        loadTask = Task { [weak self] in
            let loaded = await ColumnFilterOptions.loadOptions(for: key, tab: tab)
            guard let self, !Task.isCancelled else { return }
            self.options = loaded ?? []
            self.rebuild()
        }
    }

    /// Closes the popover; the focus returns to the control that opened it.
    func close() {
        loadTask?.cancel()
        popover.close()
        restoreFocus()
    }

    func popoverDidClose(_ notification: Notification) {
        loadTask?.cancel()
        restoreFocus()
    }

    /// Gives the keyboard focus back to the responder that had it when the popover opened.
    private func restoreFocus() {
        guard let responder = returnResponder else { return }
        returnResponder = nil
        let column = returnColumn
        returnColumn = nil
        let window = (responder as? NSView)?.window ?? (responder as? NSWindow)
        guard let window else { return }
        if window.firstResponder !== responder { window.makeFirstResponder(responder) }
        if let header = responder as? DetailsHeaderView, let column, header.focusedColumn != column { header.setFocusedColumn(column) }
    }

    // MARK: Content

    private func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        checkBoxes = []
        loadingLabel = nil
        datePicker = nil
        let typography = context.environment.typography
        if isDateColumn {
            let prompt = NSTextField(labelWithString: loc("filter.date.prompt"))
            prompt.font = typography.font(.body)
            stack.addArrangedSubview(prompt)
            let picker = NSDatePicker()
            picker.datePickerStyle = .clockAndCalendar
            picker.datePickerElements = .yearMonthDay
            picker.datePickerMode = .range
            picker.target = self
            picker.action = #selector(dateRangeChanged(_:))
            picker.setAccessibilityLabel(loc("filter.date.prompt"))
            if let range = currentDateRange {
                picker.dateValue = range.lowerBound
                picker.timeInterval = range.upperBound.timeIntervalSince(range.lowerBound)
            }
            stack.addArrangedSubview(picker)
            datePicker = picker
        }
        guard let options else {
            let row = NSStackView()
            row.orientation = .horizontal
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.startAnimation(nil)
            let label = NSTextField(labelWithString: loc("filter.computing"))
            label.font = typography.font(.body)
            label.textColor = .secondaryLabelColor
            row.addArrangedSubview(spinner)
            row.addArrangedSubview(label)
            stack.addArrangedSubview(row)
            loadingLabel = label
            stack.setAccessibilityChildren(nil)
            return
        }
        let selected = ColumnFilterOptions.selectedBuckets(of: key, in: context.tab)
        let list = NSStackView()
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 4
        for option in options {
            let box = NSButton(checkboxWithTitle: option.title, target: self, action: #selector(toggleOption(_:)))
            box.font = typography.font(.body)
            box.state = selected.contains(option.id) ? .on : .off
            box.identifier = NSUserInterfaceItemIdentifier(option.id)
            list.addArrangedSubview(box)
            checkBoxes.append(box)
        }
        if options.count > 12 {
            let scroll = NSScrollView()
            scroll.documentView = list
            scroll.hasVerticalScroller = true
            scroll.drawsBackground = false
            scroll.translatesAutoresizingMaskIntoConstraints = false
            list.frame = NSRect(origin: .zero, size: list.fittingSize)
            scroll.heightAnchor.constraint(equalToConstant: 320).isActive = true
            scroll.widthAnchor.constraint(equalToConstant: max(200, list.fittingSize.width + 20)).isActive = true
            stack.addArrangedSubview(scroll)
        } else {
            stack.addArrangedSubview(list)
        }
        if let first = checkBoxes.first { popover.contentViewController?.view.window?.initialFirstResponder = first }
    }

    private var currentDateRange: Range<Date>? {
        let calendar = context.app.arrangementContext().calendar
        return ColumnFilterOptions.selectedBuckets(of: key, in: context.tab).lazy.compactMap { ColumnFilter.dateRange(fromBucketID: $0, calendar: calendar) }.first
    }

    @objc private func toggleOption(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        ColumnFilterOptions.toggle(id, of: key, in: context.tab)
    }

    @objc private func dateRangeChanged(_ sender: NSDatePicker) {
        let calendar = context.app.arrangementContext().calendar
        let start = calendar.startOfDay(for: sender.dateValue)
        let end = calendar.startOfDay(for: sender.dateValue.addingTimeInterval(max(0, sender.timeInterval)))
        ColumnFilterOptions.setDateRange(start...end, of: key, in: context.tab, calendar: calendar)
    }

    /// Toggles an option by bucket identifier (tests and keyboard alternatives).
    func toggle(_ bucketID: String) {
        ColumnFilterOptions.toggle(bucketID, of: key, in: context.tab)
        if let box = checkBoxes.first(where: { $0.identifier?.rawValue == bucketID }) { box.state = box.state == .on ? .off : .on }
    }
}

/// The content of the filter popover: ⎋ (`cancelOperation`, reached from its check boxes and
/// calendar through the responder chain) closes the popover (A11Y-G049).
@MainActor
final class FilterPopoverContentView: NSStackView {
    /// Closes the popover.
    var onCancel: (@MainActor () -> Void)?

    override func cancelOperation(_ sender: Any?) {
        guard let onCancel else { return super.cancelOperation(sender) }
        onCancel()
    }
}
