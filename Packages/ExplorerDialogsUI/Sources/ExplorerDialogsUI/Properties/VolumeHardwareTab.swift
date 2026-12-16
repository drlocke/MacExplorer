import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// Properties ▸ Hardware of a local volume (PANE-149, DEV-022): the disks that hold the volume
/// (Name, Type) and the selected disk's properties — Vendor, Model, Connection, Bus, Media name,
/// Media size, Removable, Internal, Solid state, S.M.A.R.T. status and Partition scheme — with
/// [System Information…]. The data comes from DiskArbitration and `diskutil info`, never from
/// device I/O.
///
/// The list grows with the app text size (A11Y-G083): the Type column is as wide as its longest
/// media type at the current size ("Solid-State-Laufwerk (SSD)"), the Name column keeps at least
/// its minimum width times the text scale (also beside a legacy scroller, "Show scroll bars:
/// Always") and a name that still does not fit is truncated with its full text as tooltip; the
/// rows and the list's height grow with their text.
final class VolumeHardwareTab: NSObject, PropertiesTabContent, NSTableViewDataSource, NSTableViewDelegate {
    let tabID = PropertiesTabID.hardware
    var title: String { loc("properties.tab.hardware") }
    let contentView: NSView
    var preferredFirstResponder: NSView? { tableView }
    let context: PropertiesContext
    var model: PropertiesModel { context.model }
    static let valueWidth: CGFloat = 250

    let tableView = NSTableView()
    let form = FormGridView(valueWidth: valueWidth)
    let vendorValue = FormGridView.value(width: valueWidth)
    let modelValue = FormGridView.value(width: valueWidth)
    let connectionValue = FormGridView.value(width: valueWidth)
    let busValue = FormGridView.value(width: valueWidth)
    let mediaNameValue = FormGridView.value(width: valueWidth)
    let mediaSizeValue = FormGridView.value(width: valueWidth)
    let removableValue = FormGridView.value(width: valueWidth)
    let internalValue = FormGridView.value(width: valueWidth)
    let solidStateValue = FormGridView.value(width: valueWidth)
    let smartValue = FormGridView.value(width: valueWidth)
    let schemeValue = FormGridView.value(width: valueWidth)
    let emptyNote = FormGridView.note(loc("properties.hardware.noDisks"), width: 380)
    let systemInformationButton: NSButton
    let spinner = NSProgressIndicator()
    /// Name | Type of the disk list.
    let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
    let typeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("type"))
    /// The disks, `nil` while loading.
    private(set) var disks: [VolumeDiskFacts]?
    private var loadTask: Task<Void, Never>?
    let scroll = ListScrollView()
    /// The list's size; both grow with the app text size.
    private let listWidthConstraint: NSLayoutConstraint
    private let listHeightConstraint: NSLayoutConstraint

    /// The design width of the list.
    static let listWidth: CGFloat = 380
    /// The design height of the list (its header and about three rows).
    static let listHeight: CGFloat = 84
    /// The design width of the Type column.
    static let typeColumnWidth: CGFloat = 130
    /// The narrowest Name column at 100 % (longer names truncate with a tooltip).
    static let minimumNameWidth: CGFloat = 120

    init(context: PropertiesContext) {
        self.context = context
        systemInformationButton = makeButton(loc("properties.hardware.systemInformation"), identifier: "properties.hardware.systemInformation",
                                             target: nil, action: nil, help: loc("properties.hardware.systemInformationHelp"))
        let listLabel = NSTextField(labelWithString: loc("properties.hardware.disks"))
        nameColumn.title = loc("properties.hardware.column.name")
        nameColumn.width = Self.listWidth - Self.listChrome - Self.typeColumnWidth
        typeColumn.title = loc("properties.hardware.column.type")
        typeColumn.width = Self.typeColumnWidth
        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(typeColumn)
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.rowHeight = 22
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsEmptySelection = false
        tableView.setAccessibleName(loc("properties.hardware.disksSpoken"))
        tableView.setAccessibilityIdentifier("properties.hardware.disks")
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        listWidthConstraint = scroll.widthAnchor.constraint(equalToConstant: Self.listWidth)
        listHeightConstraint = scroll.heightAnchor.constraint(equalToConstant: Self.listHeight)
        NSLayoutConstraint.activate([listWidthConstraint, listHeightConstraint])
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibleName(loc("properties.tools.loading"))
        let heading = FormGridView.heading(loc("properties.hardware.deviceProperties"))
        form.addRow("vendor", label: loc("properties.hardware.vendor"), value: vendorValue)
        form.addRow("model", label: loc("properties.hardware.model"), value: modelValue)
        form.addRow("connection", label: loc("properties.hardware.connection"), value: connectionValue)
        form.addRow("bus", label: loc("properties.hardware.bus"), value: busValue)
        form.addRow("mediaName", label: loc("properties.hardware.mediaName"), value: mediaNameValue)
        form.addRow("mediaSize", label: loc("properties.hardware.mediaSize"), value: mediaSizeValue)
        form.addRow("removable", label: loc("properties.hardware.removable"), value: removableValue)
        form.addRow("internal", label: loc("properties.hardware.internal"), value: internalValue)
        form.addRow("solidState", label: loc("properties.hardware.solidState"), value: solidStateValue)
        form.addRow("smart", label: loc("properties.hardware.smart"), value: smartValue)
        form.addRow("scheme", label: loc("properties.hardware.partitionScheme"), value: schemeValue)
        let stack = TextScaleObservingStackView(views: [FormGridView.row([listLabel, spinner], spacing: 6), scroll, emptyNote, heading, form,
                                                        systemInformationButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: emptyNote)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: form)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView = stack
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        systemInformationButton.target = self
        systemInformationButton.action = #selector(openSystemInformation(_:))
        stack.onTextScaleChange = { [weak self] _ in self?.fitColumns() }
        scroll.onScrollerStyleChange = { [weak self] in
            self?.fitColumns()
            self?.context.contentSizeDidChange()
        }
        fitColumns()
        refresh()
        load()
    }

    isolated deinit {
        loadTask?.cancel()
    }

    /// The load in flight (tests).
    var pendingLoad: Task<Void, Never>? { loadTask }

    private func load() {
        loadTask?.cancel()
        spinner.startAnimation(nil)
        loadTask = Task { [weak self] in
            guard let context = self?.context else { return }
            let disks = await context.volumeDisks()
            guard !Task.isCancelled, let self else { return }
            self.disks = disks
            self.spinner.stopAnimation(nil)
            self.tableView.reloadData()
            if !disks.isEmpty { self.tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
            self.refresh()
            self.context.contentDidLoad()
        }
    }

    func modelDidChange(_ change: PropertiesModel.Change) {}

    func commitEditing() {}

    /// The selected disk.
    var selectedDisk: VolumeDiskFacts? {
        guard let disks, disks.indices.contains(tableView.selectedRow) else { return disks?.first }
        return disks[tableView.selectedRow]
    }

    func refresh() {
        let loaded = disks != nil
        let isEmpty = disks?.isEmpty ?? false
        emptyNote.isHidden = !isEmpty
        scroll.isHidden = isEmpty
        form.isHidden = !loaded || isEmpty
        guard let disk = selectedDisk else { return }
        let sizes = context.environment.formatter.sizes
        let yes = loc("properties.value.yes")
        let no = loc("properties.value.no")
        func set(_ field: NSTextField, _ row: String, _ text: String?) {
            field.stringValue = text ?? ""
            form.setHidden(text?.isEmpty ?? true, row: row)
        }
        set(vendorValue, "vendor", disk.vendor)
        set(modelValue, "model", disk.model)
        set(connectionValue, "connection", disk.connection.map(Self.connectionTitle(_:)))
        set(busValue, "bus", disk.bus)
        set(mediaNameValue, "mediaName", disk.mediaName)
        set(mediaSizeValue, "mediaSize", disk.mediaSize.map { sizes.detailedString(fromByteCount: $0) })
        set(removableValue, "removable", disk.isRemovable ? yes : no)
        set(internalValue, "internal", disk.isInternal ? yes : no)
        let solid: String? = switch disk.mediaType {
        case .solidState: yes
        case .hardDisk: no
        case .diskImage, .optical, .unknown: nil
        }
        set(solidStateValue, "solidState", solid)
        set(smartValue, "smart", disk.smartStatus.map(Self.smartTitle(_:)))
        set(schemeValue, "scheme", disk.partitionScheme.map(Self.schemeTitle(_:)))
        if disk.smartStatus == .failing {
            smartValue.textColor = .systemRed
        } else {
            smartValue.textColor = .labelColor
        }
    }

    // MARK: Texts

    /// The connection ("Disk Image" is localized, bus protocols are shown as reported).
    static func connectionTitle(_ raw: String) -> String {
        raw.caseInsensitiveCompare("Disk Image") == .orderedSame ? loc("properties.disk.type.diskImageConnection") : raw
    }

    /// "Verified", "Failing", "Not supported".
    static func smartTitle(_ status: VolumeDiskFacts.SMARTStatus) -> String {
        switch status {
        case .verified: loc("properties.hardware.smart.verified")
        case .failing: loc("properties.hardware.smart.failing")
        case .notSupported: loc("properties.hardware.smart.notSupported")
        case .other(let text): text
        }
    }

    /// "GUID Partition Map", "Master Boot Record", "Apple Partition Map".
    static func schemeTitle(_ raw: String) -> String {
        switch raw {
        case "GUID_partition_scheme": loc("properties.hardware.scheme.guid")
        case "FDisk_partition_scheme": loc("properties.hardware.scheme.mbr")
        case "Apple_partition_scheme": loc("properties.hardware.scheme.apple")
        default: raw
        }
    }

    // MARK: Layout (A11Y-G083)

    /// Sizes the columns and the list for the current app text size: the Type column holds the
    /// longest media type, the Name column keeps its minimum, the list widens for both and its
    /// height grows with the rows.
    func fitColumns() {
        let factor = TextScale.clamped(context.environment.textScaling.factor)
        let font = NSFont.systemFont(ofSize: DialogTextScaling.scaledSize(NSFont.systemFontSize, factor: factor))
        let widestType = VolumeDiskFacts.MediaType.allCases.map { ($0.localizedTitle as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        // A label cell needs its text plus the cell padding.
        typeColumn.width = max(Self.typeColumnWidth, ceil(widestType + Self.cellPadding))
        let spacing = 2 * tableView.intercellSpacing.width
        let minimumName = ceil(Self.minimumNameWidth * CGFloat(factor))
        // With "Show scroll bars: Always" the legacy scroller takes more than the design allows for.
        let chrome = max(Self.listChrome, scroll.contentChrome)
        let listWidth = max(Self.listWidth, typeColumn.width + minimumName + spacing + chrome)
        listWidthConstraint.constant = listWidth
        nameColumn.width = max(minimumName, listWidth - chrome - spacing - typeColumn.width)
        listHeightConstraint.constant = max(Self.listHeight, ceil(Self.listHeight * CGFloat(factor)))
    }

    /// The padding a label cell adds to its text.
    private static let cellPadding: CGFloat = 8
    /// The border and the room an overlay scroller may take (a legacy scroller takes more,
    /// `ListScrollView.contentChrome`).
    private static let listChrome: CGFloat = 10

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { disks?.count ?? 0 }

    /// New rows take the app text size (A11Y-G081).
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        context.environment.textScaling.prepare(rowView)
    }

    func tableViewSelectionDidChange(_ notification: Notification) { refresh() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let disk = disks?[row] else { return nil }
        if tableColumn?.identifier.rawValue == "type" {
            let type = NSTextField(labelWithString: disk.mediaType.localizedTitle)
            type.lineBreakMode = .byTruncatingTail
            type.toolTip = type.stringValue
            return type
        }
        let symbol = switch disk.mediaType {
        case .diskImage: "externaldrive.badge.plus"
        case .optical: "opticaldisc"
        case .solidState, .hardDisk, .unknown: disk.isInternal ? "internaldrive" : "externaldrive"
        }
        let image = NSImageView(image: SymbolCatalog.image(symbol, accessibilityDescription: nil))
        image.hideFromAccessibility()
        let text = NSTextField(labelWithString: disk.displayName)
        text.lineBreakMode = .byTruncatingTail
        text.toolTip = disk.displayName
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let cell = FormGridView.row([image, text], spacing: 6)
        cell.alignment = .centerY
        return cell
    }

    // MARK: Actions

    @objc private func openSystemInformation(_ sender: Any?) {
        context.openURL(AboutThisMacWindowController.systemInformationURL)
    }
}
