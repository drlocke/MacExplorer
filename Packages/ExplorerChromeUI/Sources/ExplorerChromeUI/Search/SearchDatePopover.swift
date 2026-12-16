import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// The value popover of date keywords in the search field (SRCH-064): after `datemodified:`,
/// `datecreated:`, `datetaken:` … a graphical calendar with range selection
/// (`NSDatePicker`, `.clockAndCalendar`, `.range`) and the period choices Today … A long time
/// ago open at the caret. Clicking a day inserts it, dragging across days inserts the range in
/// the locale's short date with a four-digit year; a period choice inserts its keyword and runs
/// the search. The popover never takes the keyboard focus from the field on its own: ↓ moves
/// into it, ⎋ or ↩ inside it return to the field.
@MainActor
final class SearchDatePopover: NSObject, NSPopoverDelegate {
    /// The popover (application-defined: the search field closes it).
    let popover = NSPopover()
    /// The calendar.
    let picker = NSDatePicker()
    /// The period buttons in ``SearchValueCompletion/dateChoices`` order.
    private(set) var choiceButtons: [NSButton] = []
    /// The heading (the property's title, "Date modified").
    let titleField = NSTextField(labelWithString: "")
    /// The hint below the calendar.
    let hintField = NSTextField(wrappingLabelWithString: "")
    /// A day or a range was picked (start ≤ end, whole days).
    var onRange: ((Date, Date) -> Void)?
    /// A period was chosen.
    var onChoice: ((DatePeriodResolver.Period) -> Void)?
    /// ⎋ or ↩ inside the popover: back to the field.
    var onDismiss: (() -> Void)?
    /// The calendar of the picker and the day boundaries.
    var calendar: Calendar = .autoupdatingCurrent {
        didSet { picker.calendar = calendar }
    }
    /// Whether the popover is presented (also for windows that are not on screen, where AppKit
    /// cannot show it).
    private(set) var isPresented = false
    /// The property the popover completes.
    private(set) var key: PropertyKey?
    /// The app's text scale the heading, the period choices and the hint are drawn at (A11Y-G081).
    private(set) var textScale: Double = 1
    /// The calendar and the choices side by side (the hint wraps within their width).
    private let row = NSStackView()

    override init() {
        super.init()
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = makeContent()
    }

    private func makeContent() -> NSViewController {
        let controller = NSViewController()
        let root = SearchDatePopoverView()
        root.onCancel = { [weak self] in self?.dismissToField() }
        titleField.textColor = .labelColor
        picker.datePickerStyle = .clockAndCalendar
        picker.datePickerElements = .yearMonthDay
        picker.datePickerMode = .range
        picker.isBezeled = false
        picker.drawsBackground = false
        picker.calendar = calendar
        picker.target = self
        picker.action = #selector(pickerChanged(_:))
        picker.setAccessibilityLabel(loc("search.ui.date.calendar"))
        let choices = NSStackView()
        choices.orientation = .vertical
        choices.alignment = .leading
        choices.spacing = 2
        for (index, period) in SearchValueCompletion.dateChoices.enumerated() {
            let button = NSButton(title: SearchValueCompletion.title(of: period), target: self, action: #selector(choiceClicked(_:)))
            button.isBordered = false
            button.alignment = .natural
            button.tag = index
            button.setButtonType(.momentaryChange)
            button.contentTintColor = .controlAccentColor
            choiceButtons.append(button)
            choices.addArrangedSubview(button)
        }
        row.setViews([picker, choices], in: .leading)
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = 16
        hintField.textColor = .secondaryLabelColor
        hintField.stringValue = loc("search.ui.date.hint")
        applyFonts()
        hintField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [titleField, row, hintField])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            hintField.widthAnchor.constraint(equalTo: row.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        root.setAccessibilityIdentifier("searchField.datePopover")
        controller.view = root
        return controller
    }

    /// Draws the popover at the app's text size (A11Y-G081); applied before it is shown.
    func applyTextScale(_ scale: Double) {
        let scale = TextScale.clamped(scale)
        guard scale != textScale else { return }
        textScale = scale
        applyFonts()
    }

    private func applyFonts() {
        let typography = Typography(scale: textScale)
        titleField.font = typography.font(.headline)
        for button in choiceButtons { button.font = typography.font(.body) }
        hintField.font = typography.font(.secondary)
        // The hint wraps within the width of the calendar and the choices.
        hintField.preferredMaxLayoutWidth = ceil(row.fittingSize.width)
    }

    /// Shows the popover for a date property at a rect of `view` (the caret).
    func show(for key: PropertyKey, relativeTo rect: NSRect, of view: NSView, now: Date = Date()) {
        self.key = key
        let title = PropertyCatalog.descriptor(for: key)?.title ?? key.rawValue
        titleField.stringValue = title
        popover.contentViewController?.view.setAccessibilityLabel(title)
        picker.dateValue = calendar.startOfDay(for: now)
        picker.timeInterval = 0
        isPresented = true
        // AppKit can only place a popover next to a view on screen.
        guard let window = view.window, window.isVisible else { return }
        let edge: NSRectEdge = view.isFlipped ? .maxY : .minY
        popover.show(relativeTo: rect, of: view, preferredEdge: edge)
    }

    /// Closes the popover.
    func close() {
        guard isPresented else { return }
        isPresented = false
        key = nil
        if popover.isShown { popover.performClose(nil) }
    }

    /// Moves the keyboard focus into the popover (↓ in the field): the first period choice.
    @discardableResult
    func focusContent() -> Bool {
        guard isPresented, let window = popover.contentViewController?.view.window else { return false }
        window.makeKey()
        return window.makeFirstResponder(choiceButtons.first ?? picker)
    }

    /// Picks a day or a range as the calendar does (tests and keyboard users).
    func pick(from start: Date, to end: Date) {
        let first = calendar.startOfDay(for: min(start, end))
        let last = calendar.startOfDay(for: max(start, end))
        picker.dateValue = first
        picker.timeInterval = last.timeIntervalSince(first)
        pickerChanged(picker)
    }

    /// Chooses a period as its button does (tests).
    func choose(_ period: DatePeriodResolver.Period) {
        onChoice?(period)
    }

    @objc private func pickerChanged(_ sender: Any?) {
        let start = calendar.startOfDay(for: picker.dateValue)
        let end = calendar.startOfDay(for: picker.dateValue.addingTimeInterval(max(picker.timeInterval, 0)))
        onRange?(start, end)
    }

    @objc private func choiceClicked(_ sender: NSButton) {
        guard SearchValueCompletion.dateChoices.indices.contains(sender.tag) else { return }
        onChoice?(SearchValueCompletion.dateChoices[sender.tag])
    }

    private func dismissToField() {
        onDismiss?()
    }

    func popoverDidClose(_ notification: Notification) {
        isPresented = false
        key = nil
    }
}

/// The content view of the date popover: ⎋ and ↩ return to the search field.
@MainActor
final class SearchDatePopoverView: NSView {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == ChromeKeyCode.returnKey || event.keyCode == ChromeKeyCode.enter {
            onCancel?()
            return
        }
        super.keyDown(with: event)
    }
}
