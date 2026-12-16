import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import ExplorerSearch
import Foundation

/// One row of Properties ▸ Details: a heading or a property with its value.
struct DetailsRow: Hashable {
    enum Kind: Hashable {
        case heading(PropertiesDetailsSection)
        case property(PropertyKey)
        /// A raw Spotlight attribute of More (Spotlight) (PANE-127).
        case spotlight(String)
        /// The "Custom" heading of an Office document's custom properties (PANE-134).
        case customHeading
        /// A custom property of an Office document, read-only (PANE-134).
        case custom(String)
    }

    var kind: Kind
    var title: String
    /// The formatted value ("" when empty; the pending edit when there is one).
    var value: String
    /// Several items with different values ("Multiple values").
    var isMixed: Bool
    /// The writer field, when the value can be edited for every item.
    var field: PropertyField?
    /// The stars of a rating row.
    var rating: Int?
    /// A GPS row's coordinates (Show in Maps).
    var coordinates: (latitude: Double, longitude: Double)?

    static func == (lhs: DetailsRow, rhs: DetailsRow) -> Bool {
        lhs.kind == rhs.kind && lhs.value == rhs.value && lhs.isMixed == rhs.isMixed && lhs.field == rhs.field && lhs.rating == rhs.rating
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(value)
    }

    var isHeading: Bool {
        switch kind {
        case .heading, .customHeading: true
        case .property, .spotlight, .custom: false
        }
    }

    var key: PropertyKey? {
        if case .property(let key) = kind { return key }
        return nil
    }
}

/// Builds the Details rows of items (PANE-127, PANE-143): every property of the Properties ▸
/// Details sections (Appendix C §C.0.4) that has a value on some item or can be edited, grouped
/// under the headings in section order; several items show "Multiple values" where they differ.
@MainActor
enum DetailsRowBuilder {
    /// The properties with a Properties ▸ Details section, in catalog order.
    static var keys: [PropertyKey] { PropertyCatalog.all.filter { !$0.propertiesSections.isEmpty }.map(\.key) }

    static func rows(items: [FileItem], writable: Set<PropertyField>, pending: [PropertyField: PropertyChange], formatter: ValueFormatter,
                     context: PropertyValueContext) -> [DetailsRow] {
        let fieldsByKey = Dictionary(PropertyField.allCases.compactMap { field in field.propertyKey.map { ($0, field) } }, uniquingKeysWith: { first, _ in first })
        var grouped: [PropertiesDetailsSection: [DetailsRow]] = [:]
        for descriptor in PropertyCatalog.all {
            guard let section = descriptor.propertiesSections.first else { continue }
            let key = descriptor.key
            // Keys the General tab owns stay there (name, sizes, dates, attributes).
            let field = fieldsByKey[key].flatMap { writable.contains($0) && !$0.isAttribute && $0 != .tags ? $0 : nil }
            let values = items.map { formatter.string(for: $0, key: key, surface: .text, context: context) }
            let distinct = Set(values)
            var value = distinct.count == 1 ? (values.first ?? "") : ""
            let isMixed = distinct.count > 1
            var rating: Int?
            if key == .rating {
                let stars = items.map { item -> Int in
                    if case .rating(let stars) = item.propertyValue(for: .rating) { return stars }
                    return 0
                }
                rating = Set(stars).count == 1 ? stars.first : nil
            }
            if let field, let change = pending[field] {
                value = pendingText(change, formatter: formatter)
                if case .rating(let stars) = change { rating = stars ?? 0 }
            }
            guard !value.isEmpty || isMixed || field != nil else { continue }
            var coordinates: (Double, Double)?
            if key == .latitude || key == .longitude, items.count == 1, let item = items.first,
               case .number(let latitude) = item.propertyValue(for: .latitude), case .number(let longitude) = item.propertyValue(for: .longitude) {
                coordinates = (latitude, longitude)
            }
            let row = DetailsRow(kind: .property(key), title: descriptor.title, value: value, isMixed: isMixed && (field.map { pending[$0] == nil } ?? true),
                                 field: field, rating: rating, coordinates: coordinates)
            grouped[section, default: []].append(row)
        }
        var rows: [DetailsRow] = []
        for section in PropertiesDetailsSection.allCases {
            guard let sectionRows = grouped[section], !sectionRows.isEmpty else { continue }
            rows.append(DetailsRow(kind: .heading(section), title: section.title, value: "", isMixed: false, field: nil))
            rows += sectionRows
        }
        return rows
    }

    /// Custom (PANE-134): the custom properties of an Office document under a "Custom" /
    /// „Benutzerdefiniert“ heading, read-only, in the document's order; nothing without any.
    static func customRows(_ properties: [CustomDocumentProperty], formatter: ValueFormatter) -> [DetailsRow] {
        let rows = properties.compactMap { property -> DetailsRow? in
            let text = customText(property.value, formatter: formatter)
            guard !property.name.isEmpty, !text.isEmpty else { return nil }
            return DetailsRow(kind: .custom(property.name), title: property.name, value: text, isMixed: false, field: nil)
        }
        guard !rows.isEmpty else { return [] }
        return [DetailsRow(kind: .customHeading, title: loc("properties.details.section.custom"), value: "", isMixed: false, field: nil)] + rows
    }

    /// The text of a custom property value in the formatting locale.
    static func customText(_ value: PropertyValue, formatter: ValueFormatter) -> String {
        let locale = formatter.options.locale
        switch value {
        case .string(let text): return text
        case .strings(let list): return formatter.listString(list)
        case .integer(let number): return number.formatted(.number.locale(locale))
        case .number(let number): return number.formatted(.number.precision(.fractionLength(0...4)).locale(locale))
        case .bool(let flag): return flag ? loc("properties.value.yes") : loc("properties.value.no")
        case .date(let date): return DateFormatterStyle.propertiesString(from: date, locale: locale, timeZone: formatter.options.timeZone)
        case .size, .duration, .rating, .dimensions, .none: return formatter.string(for: value, key: .title, surface: .text)
        }
    }

    /// The Spotlight attribute names the catalog already shows under its own titles.
    static let catalogSpotlightAttributes: Set<String> = Set(PropertyCatalog.all.flatMap(\.spotlightAttributes))

    /// More (Spotlight): every other `kMDItem*` attribute of one item, raw and read-only, sorted by
    /// name; private attributes (`_kMDItem…`) are left out (PANE-127).
    static func spotlightRows(_ attributes: [SpotlightAttribute], formatter: ValueFormatter) -> [DetailsRow] {
        let extra = attributes.filter { $0.name.hasPrefix("kMDItem") && !catalogSpotlightAttributes.contains($0.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let rows = extra.compactMap { attribute -> DetailsRow? in
            let text = spotlightText(attribute.value, formatter: formatter)
            guard !text.isEmpty else { return nil }
            return DetailsRow(kind: .spotlight(attribute.name), title: attribute.name, value: text, isMixed: false, field: nil)
        }
        guard !rows.isEmpty else { return [] }
        return [DetailsRow(kind: .heading(.spotlight), title: PropertiesDetailsSection.spotlight.title, value: "", isMixed: false, field: nil)] + rows
    }

    /// The text of a raw Spotlight value: numbers and dates in the formatting locale, lists
    /// joined with "; ".
    static func spotlightText(_ value: SpotlightRawValue, formatter: ValueFormatter) -> String {
        switch value {
        case .text(let text):
            return text
        case .number(let number):
            return number.formatted(.number.precision(.fractionLength(0...4)).locale(formatter.options.locale))
        case .date(let date):
            return DateFormatterStyle.propertiesString(from: date, locale: formatter.options.locale, timeZone: formatter.options.timeZone)
        case .flag(let flag):
            return flag ? loc("properties.value.yes") : loc("properties.value.no")
        case .list(let values):
            return formatter.listString(values.map { spotlightText($0, formatter: formatter) }.filter { !$0.isEmpty })
        }
    }

    /// The text of a pending edit.
    static func pendingText(_ change: PropertyChange, formatter: ValueFormatter) -> String {
        switch change {
        case .title(let text), .subject(let text), .album(let text), .albumArtist(let text), .genre(let text), .cameraMaker(let text),
             .cameraModel(let text), .cameraSerialNumber(let text), .finderComment(let text):
            return text ?? ""
        case .authors(let values), .keywords(let values), .categories(let values), .artist(let values), .composer(let values):
            return formatter.listString(values)
        case .year(let year): return year.map(String.init) ?? ""
        case .track(let track): return track?.description ?? ""
        case .rating(let stars): return formatter.ratingString(stars ?? 0)
        case .dateTaken(let date): return date.map { DateFormatterStyle.propertiesString(from: $0, locale: formatter.options.locale, timeZone: formatter.options.timeZone) } ?? ""
        default: return ""
        }
    }

    /// The change for typed text, or the validation message (PANE-128: Year up to four digits,
    /// # as "n" or "n/m", dates must parse).
    static func change(for field: PropertyField, text: String, locale: Locale, timeZone: TimeZone) -> Result<PropertyChange, DetailsValidationError> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let optional: String? = trimmed.isEmpty ? nil : trimmed
        let list = trimmed.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        switch field {
        case .title: return .success(.title(optional))
        case .subject: return .success(.subject(optional))
        case .album: return .success(.album(optional))
        case .albumArtist: return .success(.albumArtist(optional))
        case .genre: return .success(.genre(optional))
        case .cameraMaker: return .success(.cameraMaker(optional))
        case .cameraModel: return .success(.cameraModel(optional))
        case .cameraSerialNumber: return .success(.cameraSerialNumber(optional))
        case .finderComment: return .success(.finderComment(optional))
        case .authors: return .success(.authors(list))
        case .keywords: return .success(.keywords(list))
        case .categories: return .success(.categories(list))
        case .artist: return .success(.artist(list))
        case .composer: return .success(.composer(list))
        case .year:
            guard let optional else { return .success(.year(nil)) }
            guard optional.count <= 4, let year = PropertyValueValidation.year(optional) else { return .failure(.year) }
            return .success(.year(year))
        case .track:
            guard let optional else { return .success(.track(nil)) }
            guard let track = PropertyValueValidation.track(optional) else { return .failure(.track) }
            return .success(.track(track))
        case .dateTaken:
            guard let optional else { return .success(.dateTaken(nil)) }
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            for (date, time) in [(DateFormatter.Style.short, DateFormatter.Style.short), (.short, .none), (.medium, .short), (.medium, .none), (.long, .none)] {
                formatter.dateStyle = date
                formatter.timeStyle = time
                if let parsed = formatter.date(from: optional) { return .success(.dateTaken(parsed)) }
            }
            if let parsed = try? Date(optional, strategy: .iso8601) { return .success(.dateTaken(parsed)) }
            return .failure(.date)
        default:
            return .failure(.unsupported)
        }
    }
}

/// Why a typed value was refused.
enum DetailsValidationError: Error, Hashable {
    case year, track, date, unsupported

    var message: String {
        switch self {
        case .year: loc("properties.details.invalidYear")
        case .track: loc("properties.details.invalidTrack")
        case .date: loc("properties.details.invalidDate")
        case .unsupported: loc("properties.details.readOnly")
        }
    }
}

/// A 0–5 star rating control (PANE-128, PANE-167): click a star, ←/→ or ↑/↓ change it; VoiceOver
/// adjusts it and reads "3 stars" / „3 Sterne“.
final class RatingControl: NSControl {
    var stars = 0 {
        didSet {
            needsDisplay = true
            setAccessibilityValue(ValueFormatter(options: .init(locale: LocalizationOverride.formattingLocale)).ratingString(stars))
        }
    }
    var onChange: ((Int) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 5 * 16, height: 16))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 5 * 16).isActive = true
        heightAnchor.constraint(equalToConstant: 16).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibleName(loc("properties.details.rating"))
        setAccessibilityValue(ValueFormatter(options: .init(locale: LocalizationOverride.formattingLocale)).ratingString(0))
        focusRingType = .default
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { isEnabled }

    override func draw(_ dirtyRect: NSRect) {
        for index in 0..<5 {
            let name = index < stars ? "star.fill" : "star"
            let image = SymbolCatalog.image(name, accessibilityDescription: nil, pointSize: 12)
            let tinted = image.copy() as? NSImage ?? image
            tinted.isTemplate = true
            let rect = NSRect(x: CGFloat(index) * 16 + 1, y: 1, width: 14, height: 14)
            NSGraphicsContext.saveGraphicsState()
            (index < stars ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).set()
            tinted.draw(in: rect)
            rect.fill(using: .sourceIn)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    override func drawFocusRingMask() { bounds.fill() }

    override var focusRingMaskBounds: NSRect { bounds }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        let point = convert(event.locationInWindow, from: nil)
        let star = min(5, max(0, Int(point.x / 16) + 1))
        set(star == stars ? 0 : star)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123, 125: set(stars - 1)
        case 124, 126: set(stars + 1)
        default: super.keyDown(with: event)
        }
    }

    func set(_ value: Int) {
        let clamped = min(5, max(0, value))
        guard clamped != stars else { return }
        stars = clamped
        onChange?(clamped)
    }

    override func accessibilityPerformIncrement() -> Bool {
        set(stars + 1)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        set(stars - 1)
        return true
    }
}

/// Properties ▸ Details (PANE-127, PANE-128, PANE-143): the "Property | Value" table grouped
/// under the Appendix C headings; editable values turn into a text field (Rating into stars);
/// changes are written on Apply/OK as one PropertyWriter job; ⌘C copies "Property: Value" lines
/// of the selected rows; GPS rows offer Show in Maps; the link "Remove Properties and Personal
/// Information" opens PANE-129's sheet.
final class DetailsTab: NSObject, PropertiesTabContent, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    let tabID = PropertiesTabID.details
    var title: String { loc("properties.tab.details") }
    let contentView: NSView
    var preferredFirstResponder: NSView? { tableView }
    let context: PropertiesContext
    var model: PropertiesModel { context.model }

    let tableView = DetailsTableView()
    let messageLabel = NSTextField(labelWithString: "")
    let removeLink: NSButton
    private(set) var rows: [DetailsRow] = []
    private var items: [FileItem] = []
    /// The raw Spotlight attributes of a single item (More (Spotlight)).
    private(set) var spotlightAttributes: [SpotlightAttribute] = []
    /// The custom properties of a single Office document (PANE-134).
    private(set) var customProperties: [CustomDocumentProperty] = []
    private var writable: Set<PropertyField> = []
    private var loadTask: Task<Void, Never>?

    init(context: PropertiesContext) {
        self.context = context
        // A link (role link, Tab reaches it, at least 20 pt high, A11Y-G066) like Windows'
        // "Remove Properties and Personal Information".
        removeLink = LinkButton(title: loc("personalData.removeLink"), identifier: "properties.details.removeProperties", help: nil,
                                target: nil, action: nil)
        let property = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("property"))
        property.title = loc("properties.details.column.property")
        property.width = 150
        let value = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("value"))
        value.title = loc("properties.details.column.value")
        value.width = 220
        tableView.addTableColumn(property)
        tableView.addTableColumn(value)
        tableView.rowHeight = 20
        tableView.allowsMultipleSelection = true
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.setAccessibleName(loc("properties.details.tableLabel"))
        tableView.setAccessibilityIdentifier("properties.details.table")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 400).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 330).isActive = true
        messageLabel.textColor = .systemRed
        messageLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        messageLabel.isHidden = true
        messageLabel.setAccessibilityIdentifier("properties.details.message")
        let stack = NSStackView(views: [scroll, messageLabel, removeLink])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        contentView = stack
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(doubleClicked(_:))
        tableView.onCopy = { [weak self] in self?.copySelection() }
        removeLink.target = self
        removeLink.action = #selector(removePropertiesPressed(_:))
        load()
    }

    isolated deinit {
        loadTask?.cancel()
    }

    // MARK: Loading

    private func load() {
        loadTask?.cancel()
        let entries = model.entries.filter(\.exists)
        let metadata = model.app.services.metadata
        let dataSource = context.dataSource
        let keys = Set(DetailsRowBuilder.keys)
        loadTask = Task { [weak self] in
            var loaded: [FileItem] = []
            var fields: Set<PropertyField>?
            for entry in entries {
                guard var item = entry.item else { continue }
                let values = await metadata.values(for: item, keys: keys, allowsSpotlight: true)
                for (key, value) in values { item.extra[key] = value }
                for (key, value) in entry.metadata where item.extra[key] == nil { item.extra[key] = value }
                loaded.append(item)
                let writable = entry.writableFields.isEmpty ? await dataSource.writableFields(for: entry.url) : entry.writableFields
                fields = fields.map { $0.intersection(writable) } ?? writable
            }
            let spotlight = entries.count == 1 ? await dataSource.spotlightAttributes(of: entries[0].url) : []
            let custom = entries.count == 1 ? await dataSource.customDocumentProperties(of: entries[0].url) : []
            guard !Task.isCancelled, let self else { return }
            self.items = loaded
            self.spotlightAttributes = spotlight
            self.customProperties = custom
            self.writable = fields ?? []
            self.rebuild()
        }
    }

    /// The load in flight (tests await it).
    var pendingLoad: Task<Void, Never>? { loadTask }

    /// The items with their loaded metadata.
    var loadedItems: [FileItem] { items }

    private func rebuild() {
        let options = ValueFormatter.Options(sizeUnits: model.app.settings[AppSettings.Keys.viewSizeUnits], dateFormat: model.app.settings[AppSettings.Keys.viewDateFormat],
                                             locale: context.environment.formatter.locale, timeZone: context.environment.formatter.timeZone)
        let formatter = ValueFormatter(options: options)
        rows = DetailsRowBuilder.rows(items: items, writable: model.canApply ? writable : [], pending: model.changes.details,
                                      formatter: formatter, context: PropertyValueContext(homeDirectory: model.app.homeDirectory))
            + DetailsRowBuilder.customRows(customProperties, formatter: formatter)
            + DetailsRowBuilder.spotlightRows(spotlightAttributes, formatter: formatter)
        tableView.reloadData()
        removeLink.isEnabled = model.canApply && !items.isEmpty
    }

    func modelDidChange(_ change: PropertiesModel.Change) {
        switch change {
        case .entries, .identity: load()
        case .changes, .applying: rebuild()
        case .sizes: break
        }
    }

    func commitEditing() {
        guard let editor = tableView.window?.firstResponder as? NSTextView, let field = editor.delegate as? NSTextField else { return }
        commit(field)
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { rows[row].isHeading }

    /// New rows take the app text size (A11Y-G081).
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        context.environment.textScaling.prepare(rowView)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
        let row = rows[index]
        if row.isHeading {
            let heading = HeadingLabel(labelWithString: row.title)
            heading.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
            heading.textColor = .secondaryLabelColor
            return heading
        }
        if tableColumn?.identifier.rawValue == "property" {
            let label = NSTextField(labelWithString: row.title)
            label.textColor = .secondaryLabelColor
            // A name longer than the column (German, the app text size) ends with "…" and shows
            // whole as tooltip (A11Y-G083, MAC-G088).
            label.lineBreakMode = .byTruncatingTail
            label.toolTip = row.title
            label.hideFromAccessibility()
            return label
        }
        if row.key == .rating, row.field != nil || row.rating != nil {
            let control = RatingControl(frame: .zero)
            control.stars = row.rating ?? 0
            control.isEnabled = row.field != nil
            control.onChange = { [weak self] stars in self?.model.changes.details[.rating] = .rating(stars == 0 ? nil : stars) }
            control.setAccessibilityIdentifier("properties.details.rating")
            let container = NSStackView(views: [control])
            container.alignment = .centerY
            return container
        }
        let field = NSTextField(string: row.value)
        field.isBordered = false
        field.drawsBackground = false
        field.isEditable = row.field != nil
        field.isSelectable = true
        if field.isEditable {
            // An editable value scrolls while it is edited.
            field.lineBreakMode = .byTruncatingTail
            field.cell?.isScrollable = true
        } else {
            // A read-only value that is too long for the column (a long MIME type at a large text
            // size) ends with "…" and shows its whole text as tooltip instead of being cut off
            // (A11Y-G083); a scrollable cell would clip it.
            field.cell?.isScrollable = false
            field.lineBreakMode = .byTruncatingTail
            field.toolTip = row.value.isEmpty ? nil : row.value
        }
        field.delegate = self
        field.tag = index
        field.setAccessibleName(row.title)
        field.setAccessibilityIdentifier("properties.details.value.\(row.key?.rawValue ?? "")")
        if row.isMixed {
            field.stringValue = ""
            field.placeholderString = loc("properties.details.multipleValues")
            if row.field == nil { field.textColor = .tertiaryLabelColor }
        } else if row.value.isEmpty, let field_ = row.field {
            field.placeholderString = PropertyWriter.placeholder(for: field_) ?? loc("properties.details.addValue")
        }
        if let coordinates = row.coordinates, row.key == .latitude {
            let maps = makeButton(loc("properties.details.showInMaps"), identifier: "properties.details.maps", target: self, action: #selector(showInMaps(_:)))
            maps.bezelStyle = .inline
            maps.tag = index
            let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...6)).locale(context.environment.formatter.locale)
            maps.toolTip = loc("properties.details.coordinates \(coordinates.latitude.formatted(style)) \(coordinates.longitude.formatted(style))")
            let stack = FormGridView.row([field, maps], spacing: 4)
            stack.alignment = .centerY
            return stack
        }
        return field
    }

    @objc private func doubleClicked(_ sender: Any?) {
        let index = tableView.clickedRow
        guard rows.indices.contains(index), rows[index].field != nil, let column = tableView.tableColumns.firstIndex(where: { $0.identifier.rawValue == "value" }) else { return }
        tableView.editColumn(column, row: index, with: nil, select: true)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        commit(field)
    }

    /// Validates and records a typed value (PANE-128); an invalid value shows the message.
    private func commit(_ field: NSTextField) {
        guard rows.indices.contains(field.tag), let writerField = rows[field.tag].field else { return }
        let row = rows[field.tag]
        let text = field.currentEditor()?.string ?? field.stringValue
        if row.isMixed, text.isEmpty { return }
        if text == row.value, model.changes.details[writerField] == nil { return }
        let formatter = context.environment.formatter
        switch DetailsRowBuilder.change(for: writerField, text: text, locale: formatter.locale, timeZone: formatter.timeZone) {
        case .success(let change):
            messageLabel.isHidden = true
            model.changes.details[writerField] = change
        case .failure(let error):
            messageLabel.stringValue = error.message
            messageLabel.isHidden = false
            context.environment.announce(error.message, .high)
        }
    }

    /// Records a typed value for a property (tests and the field).
    func enter(_ text: String, for key: PropertyKey) {
        guard let index = rows.firstIndex(where: { $0.key == key }) else { return }
        let field = NSTextField(string: text)
        field.tag = index
        commit(field)
    }

    /// ⌘C: "Property: Value" lines of the selected rows (PANE-127).
    func copySelection() {
        let lines = tableView.selectedRowIndexes.compactMap { index -> String? in
            guard rows.indices.contains(index), !rows[index].isHeading else { return nil }
            let row = rows[index]
            return "\(row.title): \(row.isMixed ? loc("properties.details.multipleValues") : row.value)"
        }
        guard !lines.isEmpty else { return }
        let pasteboard = context.environment.pasteboard
        pasteboard.clearContents()
        pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
    }

    @objc private func showInMaps(_ sender: NSButton) {
        guard rows.indices.contains(sender.tag), let coordinates = rows[sender.tag].coordinates,
              let url = URL(string: "maps://?ll=\(coordinates.latitude),\(coordinates.longitude)") else { return }
        context.openURL(url)
    }

    @objc private func removePropertiesPressed(_ sender: Any?) {
        Task { await RemovePropertiesSheet(context: context, items: items).run() }
    }
}

/// The Details table: ⌘C copies the selected rows.
final class DetailsTableView: NSTableView {
    var onCopy: (() -> Void)?

    @objc func copy(_ sender: Any?) { onCopy?() }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) { return selectedRowIndexes.count > 0 }
        return super.validateUserInterfaceItem(item)
    }
}

/// "Remove Properties" (PANE-129): create a copy with all possible properties removed (named
/// with the duplicate naming style), or remove the checked properties; one job, one undo step.
final class RemovePropertiesSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let context: PropertiesContext
    let window: DialogWindow
    let copyRadio: NSButton
    let removeRadio: NSButton
    let tableView = NSTableView()
    let selectAllButton: NSButton
    let okButton: DialogButton
    let cancelButton: DialogButton
    private let items: [FileItem]
    private(set) var fields: [PropertyField] = []
    private(set) var checked: Set<PropertyField> = []
    private var session: DialogSession<Bool>?
    private var loadTask: Task<Void, Never>?

    init(context: PropertiesContext, items: [FileItem]) {
        self.context = context
        self.items = items
        copyRadio = NSButton(radioButtonWithTitle: loc("properties.remove.copy"), target: nil, action: nil)
        removeRadio = NSButton(radioButtonWithTitle: loc("properties.remove.remove"), target: nil, action: nil)
        selectAllButton = makeButton(loc("properties.remove.selectAll"), identifier: "properties.remove.selectAll", target: nil, action: nil)
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        copyRadio.setAccessibilityIdentifier("properties.remove.copyRadio")
        removeRadio.setAccessibilityIdentifier("properties.remove.removeRadio")
        removeRadio.state = .on
        let check = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("check"))
        check.width = 170
        check.title = loc("properties.details.column.property")
        let value = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("value"))
        value.width = 200
        value.title = loc("properties.details.column.value")
        tableView.addTableColumn(check)
        tableView.addTableColumn(value)
        tableView.rowHeight = 20
        tableView.setAccessibleName(loc("properties.remove.listLabel"))
        tableView.setAccessibilityIdentifier("properties.remove.list")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 400).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 200).isActive = true
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: 400).isActive = true
        buttons.addView(selectAllButton, in: .leading)
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(okButton, in: .trailing)
        let title = loc("properties.remove.title")
        let stack = NSStackView(views: [FormGridView.heading(title), copyRadio, removeRadio, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing + 2
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        window = DialogWindow(contentView: stack, title: title)
        window.cancelButton = cancelButton
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        for (button, action) in [(copyRadio, #selector(modeChanged(_:))), (removeRadio, #selector(modeChanged(_:))),
                                 (selectAllButton, #selector(selectAll(_:))), (okButton, #selector(okPressed(_:))), (cancelButton, #selector(cancelPressed(_:)))] {
            button.target = self
            button.action = action
        }
        window.setContentSize(stack.fittingSize)
        let dataSource = context.dataSource
        let urls = items.map(\.url)
        loadTask = Task { [weak self] in
            var removable: Set<PropertyField>?
            for url in urls {
                let fields = await dataSource.removableFields(for: url)
                removable = removable.map { $0.intersection(fields) } ?? fields
            }
            guard let self else { return }
            self.fields = PropertyField.allCases.filter { removable?.contains($0) == true }
            self.tableView.reloadData()
            self.updateButtons()
        }
    }

    /// The load in flight (tests).
    var pendingLoad: Task<Void, Never>? { loadTask }

    @discardableResult
    func run() async -> Bool {
        let session = DialogSession<Bool>(window: window, host: context.host, placement: context.sheetPlacement)
        self.session = session
        return await session.run(cancelResult: false)
    }

    private var isCopyMode: Bool { copyRadio.state == .on }

    @objc private func modeChanged(_ sender: NSButton) {
        copyRadio.state = sender === copyRadio ? .on : .off
        removeRadio.state = sender === removeRadio ? .on : .off
        tableView.isEnabled = !isCopyMode
        updateButtons()
    }

    @objc private func selectAll(_ sender: Any?) {
        checked = Set(fields)
        tableView.reloadData()
        updateButtons()
    }

    /// Checks or unchecks a field.
    func setChecked(_ isChecked: Bool, field: PropertyField) {
        if isChecked { checked.insert(field) } else { checked.remove(field) }
        tableView.reloadData()
        updateButtons()
    }

    private func updateButtons() {
        okButton.isEnabled = isCopyMode || !checked.isEmpty
        selectAllButton.isEnabled = !isCopyMode && !fields.isEmpty
    }

    func numberOfRows(in tableView: NSTableView) -> Int { fields.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let field = fields[row]
        let title = field.propertyKey.flatMap { PropertyCatalog.descriptor(for: $0)?.title } ?? loc("properties.remove.quarantine")
        if tableColumn?.identifier.rawValue == "check" {
            let box = NSButton(checkboxWithTitle: title, target: self, action: #selector(boxToggled(_:)))
            box.state = checked.contains(field) ? .on : .off
            box.tag = row
            box.setAccessibilityIdentifier("properties.remove.field.\(field.rawValue)")
            return box
        }
        let formatter = ValueFormatter(options: .init(locale: context.environment.formatter.locale))
        let text = items.count == 1 ? field.propertyKey.map { formatter.string(for: items[0], key: $0, surface: .text) } ?? "" : ""
        return NSTextField(labelWithString: text)
    }

    @objc private func boxToggled(_ sender: NSButton) {
        guard fields.indices.contains(sender.tag) else { return }
        setChecked(sender.state == .on, field: fields[sender.tag])
    }

    @objc private func okPressed(_ sender: Any?) {
        let mode: RemovePropertiesJob.Mode = isCopyMode ? .copyWithAllRemoved : .remove(checked)
        let job = RemovePropertiesJob(targets: items.map(\.url), mode: mode, namingStyle: context.model.app.settings[AppSettings.Keys.filesCopyNaming])
        // The task holds the app model while the job is submitted (the center refers to it unowned).
        let app = context.model.app
        session?.finish(true)
        Task { await app.operations.submit(.job(job), origin: OperationOrigin(selectsResults: false), checksDestination: false) }
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(false)
    }
}
