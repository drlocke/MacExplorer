import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// The used/free donut of Properties ▸ General of a volume (PANE-144, PANE-167): used space in
/// the accent colour, purgeable space striped, free space in the secondary fill. It is an
/// accessible image whose label reads "Used 114 gigabytes of 465 gigabytes, 25 percent" /
/// „114 Gigabyte von 465 Gigabyte belegt, 25 Prozent“ (A11Y-G015).
public final class CapacityDonutView: NSView {
    /// The shares.
    public private(set) var used: Int64 = 0
    public private(set) var purgeable: Int64 = 0
    public private(set) var total: Int64 = 0
    private let accessibility: AccessibilityEnvironment?

    /// A donut of `size` points.
    public init(size: CGFloat = 96, accessibility: AccessibilityEnvironment?) {
        self.accessibility = accessibility
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: size).isActive = true
        heightAnchor.constraint(equalToConstant: size).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityIdentifier("properties.volume.donut")
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows a capacity with its spoken description.
    public func show(used: Int64, purgeable: Int64, total: Int64, description: String) {
        self.used = max(0, used)
        self.purgeable = max(0, purgeable)
        self.total = max(0, total)
        setAccessibleName(description)
        toolTip = description
        needsDisplay = true
    }

    /// The fractions (used, purgeable, free) for drawing and tests.
    public var fractions: (used: Double, purgeable: Double, free: Double) {
        guard total > 0 else { return (0, 0, 1) }
        let usedFraction = min(1, Double(used) / Double(total))
        let purgeableFraction = min(1 - usedFraction, Double(purgeable) / Double(total))
        return (usedFraction, purgeableFraction, max(0, 1 - usedFraction - purgeableFraction))
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 2, dy: 2)
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * 0.6
        let parts = fractions
        var start: CGFloat = 90
        func sector(_ fraction: Double, fill: () -> Void) {
            guard fraction > 0 else { return }
            let end = start - CGFloat(fraction * 360)
            let path = NSBezierPath()
            path.appendArc(withCenter: center, radius: outer, startAngle: start, endAngle: end, clockwise: true)
            path.appendArc(withCenter: center, radius: inner, startAngle: end, endAngle: start, clockwise: false)
            path.close()
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            fill()
            NSGraphicsContext.restoreGraphicsState()
            if accessibility?.increasesContrast == true || accessibility?.showsButtonBorders == true {
                NSColor.labelColor.setStroke()
                path.lineWidth = 1
                path.stroke()
            }
            start = end
        }
        sector(parts.used) {
            Theme.capacityFill.setFill()
            bounds.fill()
        }
        sector(parts.purgeable) {
            Theme.capacityFill.withAlphaComponent(0.35).setFill()
            bounds.fill()
            Theme.capacityFill.setStroke()
            let stripes = NSBezierPath()
            var x = bounds.minX - bounds.height
            while x < bounds.maxX {
                stripes.move(to: NSPoint(x: x, y: bounds.minY))
                stripes.line(to: NSPoint(x: x + bounds.height, y: bounds.maxY))
                x += 5
            }
            stripes.lineWidth = 1.5
            stripes.stroke()
        }
        sector(parts.free) {
            Theme.capacityTrack.setFill()
            bounds.fill()
        }
    }
}

/// A colour swatch of the capacity legend.
final class CapacitySwatch: NSView {
    enum Style { case used, purgeable, free }
    let style: Style

    init(style: Style) {
        self.style = style
        super.init(frame: NSRect(x: 0, y: 0, width: 12, height: 12))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 12).isActive = true
        heightAnchor.constraint(equalToConstant: 12).isActive = true
        hideFromAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 2, yRadius: 2)
        switch style {
        case .used: Theme.capacityFill.setFill()
        case .purgeable: Theme.capacityFill.withAlphaComponent(0.35).setFill()
        case .free: Theme.capacityTrack.setFill()
        }
        path.fill()
        Theme.capacityTrackBorder.setStroke()
        path.stroke()
    }
}

/// Properties ▸ General of a volume (PANE-144, PANE-145, PANE-146, PANE-153, DEV-018): the
/// editable label, Type, File system, Used / Free / Purgeable / Capacity with exact bytes and
/// adaptive values, the donut, [Details…] (Storage settings) and [Clean Up…] (`drive.cleanUp`),
/// the Mac facts mount point, device, connection, encryption, journaling, case sensitivity,
/// UUID, created, the Spotlight indexing state with "Allow Spotlight to index this volume", and
/// for network volumes the server, the account, the protocol and [Disconnect]. There is no
/// compression check box (APFS compresses per file).
final class VolumeGeneralTab: NSObject, PropertiesTabContent, NSTextFieldDelegate {
    let tabID = PropertiesTabID.general
    var title: String { loc("properties.tab.general") }
    let contentView: NSView
    var preferredFirstResponder: NSView? { nameField.isEditable ? nameField : nil }
    let context: PropertiesContext
    var model: PropertiesModel { context.model }
    let form: FormGridView
    static let valueWidth: CGFloat = 300

    let iconView = EditableIconView()
    let nameField = NSTextField()
    let typeValue = FormGridView.value(width: valueWidth)
    let fileSystemValue = FormGridView.value(width: valueWidth)
    let usedValue = FormGridView.value(width: valueWidth - 20)
    let freeValue = FormGridView.value(width: valueWidth - 20)
    let purgeableValue = FormGridView.value(width: valueWidth - 20)
    let capacityValue = FormGridView.value(width: valueWidth)
    /// "Volume quota: 50 GB · Reserve: 10 GB" (PANE-150, DEV-023), shown only when set.
    let quotaValue = FormGridView.value(width: valueWidth)
    let donut: CapacityDonutView
    let caption = NSTextField(labelWithString: "")
    let detailsButton: NSButton
    let mountPointValue = FormGridView.value(width: valueWidth)
    let deviceValue = FormGridView.value(width: valueWidth)
    let connectionValue = FormGridView.value(width: valueWidth)
    let encryptedValue = FormGridView.value(width: valueWidth)
    let journaledValue = FormGridView.value(width: valueWidth)
    let caseSensitiveValue = FormGridView.value(width: valueWidth)
    let ownershipValue = FormGridView.value(width: valueWidth)
    let uuidValue = FormGridView.value(width: valueWidth)
    let createdValue = FormGridView.value(width: valueWidth)
    let serverValue = FormGridView.value(width: valueWidth)
    let userValue = FormGridView.value(width: valueWidth)
    let protocolValue = FormGridView.value(width: valueWidth)
    let cleanUpButton: NSButton
    let disconnectButton: NSButton
    let indexingValue = FormGridView.value(width: valueWidth)
    let indexingBox: NSButton
    let indexingNote = FormGridView.note(loc("properties.volume.indexingNextMount"), width: valueWidth)
    /// "FileVault: On" of the startup volume (DEV-024).
    let fileVaultValue = FormGridView.value(width: valueWidth)
    /// [FileVault Settings…] (Privacy & Security ▸ FileVault, DEV-024).
    let fileVaultButton: NSButton
    /// "Disk image: /path/file.dmg" of a mounted disk image (DEV-036).
    let diskImageValue = FormGridView.value(width: valueWidth)
    /// [Show Disk Image] reveals and selects the image file (DEV-036).
    let showDiskImageButton: NSButton
    /// The FileVault state, `nil` until read, when unknown or for other volumes.
    private(set) var fileVaultStatus: FileVaultStatus?
    /// The image file of a disk-image volume, `nil` until read and for other volumes.
    private(set) var diskImageSource: URL?
    private var volumeFactsTask: Task<Void, Never>?
    /// The Spotlight state (`mdutil -s`), `nil` until read or when unknown.
    private(set) var indexingStatus: SpotlightIndexingStatus?
    private var indexingTask: Task<Void, Never>?
    /// The APFS quota and reserve, `nil` until read or when neither is set.
    private(set) var quotaReserve: VolumeQuotaReserve?
    private var quotaTask: Task<Void, Never>?

    init(context: PropertiesContext) {
        self.context = context
        form = FormGridView(valueWidth: Self.valueWidth)
        donut = CapacityDonutView(accessibility: context.environment.accessibility)
        detailsButton = makeButton(loc("properties.volume.details"), identifier: "properties.volume.details", target: nil, action: nil,
                                   help: loc("properties.volume.detailsHelp"))
        cleanUpButton = makeButton(loc("properties.volume.cleanUp"), identifier: "properties.volume.cleanUp", target: nil, action: nil,
                                   help: loc("properties.volume.cleanUpHelp"))
        disconnectButton = makeButton(loc("properties.volume.disconnect"), identifier: "properties.volume.disconnect", target: nil, action: nil)
        indexingBox = makeCheckbox(loc("properties.volume.allowIndexing"), identifier: "properties.volume.indexing", target: nil, action: nil,
                                   help: loc("properties.volume.allowIndexingHelp"))
        fileVaultButton = makeButton(loc("properties.volume.fileVaultSettings"), identifier: "properties.volume.fileVaultSettings", target: nil,
                                     action: nil, help: loc("properties.volume.fileVaultSettingsHelp"))
        showDiskImageButton = makeButton(DiskImageService.showDiskImageTitle, identifier: "properties.volume.showDiskImage", target: nil,
                                         action: nil)
        contentView = form
        super.init()
        build()
        reload()
        loadIndexingStatus()
        loadQuota()
        loadVolumeFacts()
    }

    isolated deinit {
        indexingTask?.cancel()
        quotaTask?.cancel()
        volumeFactsTask?.cancel()
    }

    /// The FileVault and disk-image reads in flight (tests).
    var pendingVolumeFactsLoad: Task<Void, Never>? { volumeFactsTask }

    /// Reads the FileVault state of the startup volume (DEV-024) and the image file of a disk
    /// image (DEV-036).
    private func loadVolumeFacts() {
        guard let volume = model.entry?.volume, volume.isStartupVolume || volume.isDiskImage else { return }
        let dataSource = context.dataSource
        volumeFactsTask = Task { [weak self] in
            let fileVault = volume.isStartupVolume ? await dataSource.fileVaultStatus() : nil
            let image = volume.isDiskImage ? await dataSource.diskImageSource(of: volume) : nil
            guard !Task.isCancelled, let self else { return }
            self.fileVaultStatus = fileVault
            self.diskImageSource = image
            self.reload()
            self.context.contentDidLoad()
        }
    }

    /// The quota read in flight (tests).
    var pendingQuotaLoad: Task<Void, Never>? { quotaTask }

    private func loadQuota() {
        guard let volume = model.entry?.volume, !volume.isNetworkVolume else { return }
        let dataSource = context.dataSource
        quotaTask = Task { [weak self] in
            let quota = await dataSource.quotaAndReserve(of: volume)
            guard !Task.isCancelled, let self else { return }
            self.quotaReserve = quota
            self.reload()
            self.context.contentDidLoad()
        }
    }

    /// "Volume quota: 50 GB · Reserve: 10 GB"; a part that is not set reads "None".
    static func quotaText(_ quota: VolumeQuotaReserve, sizes: SizeFormatter) -> String {
        let none = loc("properties.volume.quotaNone")
        return loc("properties.volume.quota \(quota.quota.map { sizes.string(fromByteCount: $0) } ?? none) \(quota.reserve.map { sizes.string(fromByteCount: $0) } ?? none)")
    }

    /// The `mdutil` read in flight (tests).
    var pendingIndexingLoad: Task<Void, Never>? { indexingTask }

    private func loadIndexingStatus() {
        guard let volume = model.entry?.volume, !volume.isNetworkVolume else { return }
        let dataSource = context.dataSource
        indexingTask = Task { [weak self] in
            let status = await dataSource.indexingStatus(of: volume)
            guard !Task.isCancelled, let self else { return }
            self.indexingStatus = status
            self.reload()
            self.context.contentDidLoad()
        }
    }

    private func build() {
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.pasteboard = context.environment.pasteboard
        iconView.onSetIcon = { [weak self] data in self?.model.changes.customIcon = .set(data) }
        iconView.onRemoveIcon = { [weak self] in
            guard let self else { return }
            self.model.changes.customIcon = (self.model.entry?.hasCustomIcon ?? false) ? .remove : nil
        }
        iconView.onRefuse = { [weak self] message in self?.context.environment.reportRefusal(message) }
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: PropertiesIcons.headerSize).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: PropertiesIcons.headerSize).isActive = true
        let cell = FileNameTextFieldCell(textCell: "")
        cell.isEditable = true
        cell.isBezeled = true
        cell.isScrollable = true
        cell.wraps = false
        nameField.cell = cell
        nameField.bezelStyle = .roundedBezel
        nameField.setAccessibleName(loc("properties.volume.labelSpoken"))
        nameField.setAccessibilityIdentifier("properties.name")
        nameField.delegate = self
        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.widthAnchor.constraint(equalToConstant: Self.valueWidth).isActive = true
        // The field keeps the height of its line next to the 32-pt icon when the app text size
        // grows (A11Y-G083).
        nameField.setContentCompressionResistancePriority(.required, for: .vertical)
        let header = FormGridView.row([iconView, nameField], spacing: DialogMetrics.spacing)
        header.alignment = .centerY
        form.addFullWidthRow("header", view: header)
        form.addSeparator("separator.type")
        form.addRow("type", label: loc("properties.general.type"), value: typeValue)
        form.addRow("fileSystem", label: loc("properties.volume.fileSystem"), value: fileSystemValue)
        form.addSeparator("separator.capacity")
        form.addRow("used", label: loc("properties.volume.used"), value: legend(.used, usedValue))
        pair("used", usedValue)
        form.addRow("free", label: loc("properties.volume.free"), value: legend(.free, freeValue))
        pair("free", freeValue)
        form.addRow("purgeable", label: loc("properties.volume.purgeable"), value: legend(.purgeable, purgeableValue))
        pair("purgeable", purgeableValue)
        form.addSeparator("separator.total")
        form.addRow("capacity", label: loc("properties.volume.capacity"), value: capacityValue)
        quotaValue.setAccessibilityIdentifier("properties.volume.quota")
        form.addValueOnlyRow("quota", value: quotaValue)
        caption.font = .systemFont(ofSize: NSFont.systemFontSize)
        caption.alignment = .center
        caption.hideFromAccessibility()
        detailsButton.target = self
        detailsButton.action = #selector(detailsPressed(_:))
        cleanUpButton.target = self
        cleanUpButton.action = #selector(cleanUpPressed(_:))
        disconnectButton.target = self
        disconnectButton.action = #selector(disconnectPressed(_:))
        indexingBox.target = self
        indexingBox.action = #selector(indexingToggled(_:))
        let chart = FormGridView.column([donut, caption], spacing: 4)
        chart.alignment = .centerX
        let chartButtons = FormGridView.column([detailsButton, cleanUpButton], spacing: DialogMetrics.spacing)
        let chartRow = FormGridView.row([chart, chartButtons], spacing: DialogMetrics.groupSpacing)
        chartRow.alignment = .centerY
        form.addFullWidthRow("chart", view: chartRow, indented: true)
        form.addSeparator("separator.facts")
        form.addRow("mountPoint", label: loc("properties.volume.mountPoint"), value: mountPointValue)
        form.addRow("device", label: loc("properties.volume.device"), value: deviceValue)
        form.addRow("connection", label: loc("properties.volume.connection"), value: connectionValue)
        form.addRow("encrypted", label: loc("properties.volume.encrypted"), value: encryptedValue)
        form.addRow("journaled", label: loc("properties.volume.journaled"), value: journaledValue)
        form.addRow("caseSensitive", label: loc("properties.volume.caseSensitive"), value: caseSensitiveValue)
        form.addRow("ownership", label: loc("properties.volume.ownership"), value: ownershipValue)
        fileVaultValue.setAccessibilityIdentifier("properties.volume.fileVault")
        fileVaultButton.target = self
        fileVaultButton.action = #selector(fileVaultSettingsPressed(_:))
        form.addValueOnlyRow("fileVault", value: fileVaultValue)
        form.addValueOnlyRow("fileVaultSettings", value: fileVaultButton)
        diskImageValue.setAccessibilityIdentifier("properties.volume.diskImage")
        diskImageValue.lineBreakMode = .byTruncatingMiddle
        showDiskImageButton.target = self
        showDiskImageButton.action = #selector(showDiskImagePressed(_:))
        form.addValueOnlyRow("diskImage", value: diskImageValue)
        form.addValueOnlyRow("showDiskImage", value: showDiskImageButton)
        form.addRow("uuid", label: loc("properties.volume.uuid"), value: uuidValue)
        form.addRow("created", label: loc("properties.general.created"), value: createdValue)
        form.addRow("server", label: loc("properties.volume.server"), value: serverValue)
        form.addRow("user", label: loc("properties.volume.connectedAs"), value: userValue)
        form.addRow("protocol", label: loc("properties.volume.protocol"), value: protocolValue)
        form.addValueOnlyRow("disconnect", value: disconnectButton)
        form.addSeparator("separator.indexing")
        form.addRow("indexing", label: loc("properties.volume.indexing"), value: indexingValue)
        form.addValueOnlyRow("indexingBox", value: indexingBox)
        form.addValueOnlyRow("indexingNote", value: indexingNote)
    }

    /// A capacity value behind its colour swatch. The row fills its width with the value (its
    /// edges are required), so the value keeps the width of its line and never loses its last
    /// line to a narrower column (A11Y-G083).
    private func legend(_ style: CapacitySwatch.Style, _ value: NSTextField) -> NSView {
        let row = FormGridView.row([CapacitySwatch(style: style), value], spacing: 6)
        row.alignment = .firstBaseline
        row.distribution = .fill
        return row
    }

    private func pair(_ row: String, _ value: NSView) {
        guard let label = form.rows[row]?.labelField else { return }
        value.setAccessibilityTitleUIElement(label)
        value.setAccessibleName(form.rows[row]?.spokenLabel)
    }

    func modelDidChange(_ change: PropertiesModel.Change) {
        switch change {
        case .entries, .identity, .changes, .applying: reload()
        case .sizes: break
        }
    }

    func commitEditing() {
        if let editor = nameField.currentEditor() { nameField.stringValue = editor.string }
        model.setName(nameField.stringValue)
    }

    func controlTextDidChange(_ notification: Notification) {
        model.setName(nameField.stringValue)
    }

    func reload() {
        guard let entry = model.entry, let volume = entry.volume else { return }
        let formatter = context.environment.formatter
        let sizes = formatter.sizes
        iconView.allowsIconChanges = model.canApply && volume.isWritable
        iconView.image = PropertiesIcons.typeIcon(for: entry, pointSize: PropertiesIcons.headerSize)
        if case .set(let data) = model.changes.customIcon, let pending = NSImage(data: data) {
            iconView.image = pending
        } else if let icon = SymbolCatalog.isAvailable(VolumeNaming.symbolName(for: volume)) ? SymbolCatalog.image(VolumeNaming.symbolName(for: volume),
                                                                                                                  accessibilityDescription: nil,
                                                                                                                  pointSize: 26) : nil {
            iconView.image = icon
        }
        if nameField.currentEditor() == nil { nameField.stringValue = model.changes.name ?? volume.name }
        nameField.isEditable = volume.capabilities.isRenamable
        nameField.isEnabled = model.canApply && volume.capabilities.isRenamable
        (nameField.cell as? FileNameTextFieldCell)?.inputPolicy = .search
        typeValue.stringValue = VolumeNaming.propertiesType(for: volume)
        var fileSystem = VolumeNaming.formatName(of: volume) ?? volume.formatDescription ?? volume.fileSystemType
        if volume.isEncrypted, !fileSystem.localizedCaseInsensitiveContains(loc("properties.volume.encryptedSuffix")) {
            fileSystem = loc("properties.volume.fileSystemEncrypted \(fileSystem)")
        }
        fileSystemValue.stringValue = fileSystem
        if let capacity = volume.capacity, capacity.total > 0 {
            let purgeable = capacity.purgeable ?? 0
            let free = capacity.available
            let used = max(0, capacity.total - free - purgeable)
            func both(_ bytes: Int64) -> String { loc("properties.volume.bytesAndSize \(sizes.byteCountString(bytes)) \(sizes.string(fromByteCount: bytes))") }
            usedValue.stringValue = both(used)
            freeValue.stringValue = both(free)
            purgeableValue.stringValue = both(purgeable)
            capacityValue.stringValue = both(capacity.total)
            form.setHidden(purgeable == 0, row: "purgeable")
            let spoken = Self.spokenUsage(used: used + purgeable, total: capacity.total, sizes: sizes)
            donut.show(used: used, purgeable: purgeable, total: capacity.total, description: spoken)
            for row in ["used", "free", "capacity", "chart", "separator.total"] { form.setHidden(false, row: row) }
        } else {
            for row in ["used", "free", "purgeable", "capacity", "chart", "separator.total"] { form.setHidden(true, row: row) }
        }
        if let quotaReserve {
            quotaValue.stringValue = Self.quotaText(quotaReserve, sizes: sizes)
            form.setHidden(false, row: "quota")
        } else {
            quotaValue.stringValue = ""
            form.setHidden(true, row: "quota")
        }
        caption.stringValue = VolumeNaming.displayName(for: volume)
        detailsButton.isHidden = volume.isNetworkVolume
        mountPointValue.stringValue = volume.mountPoint.dialogPath
        deviceValue.stringValue = volume.bsdName ?? ""
        connectionValue.stringValue = volume.deviceProtocol ?? ""
        let yes = loc("properties.value.yes")
        let no = loc("properties.value.no")
        encryptedValue.stringValue = volume.isEncrypted ? yes : no
        journaledValue.stringValue = volume.isJournaled ? yes : no
        caseSensitiveValue.stringValue = volume.isCaseSensitive ? yes : no
        ownershipValue.stringValue = volume.ignoresOwnership ? loc("properties.volume.ownershipIgnored") : loc("properties.volume.ownershipRespected")
        uuidValue.stringValue = volume.uuid ?? ""
        createdValue.stringValue = volume.creationDate.map { DateFormatterStyle.propertiesString(from: $0, locale: formatter.locale, timeZone: formatter.timeZone) } ?? ""
        serverValue.stringValue = volume.remountURL?.absoluteString ?? ""
        userValue.stringValue = volume.sessionUser ?? ""
        protocolValue.stringValue = VolumeNaming.protocolName(of: volume) ?? ""
        let network = volume.isNetworkVolume
        form.setHidden(deviceValue.stringValue.isEmpty, row: "device")
        form.setHidden(connectionValue.stringValue.isEmpty || network, row: "connection")
        form.setHidden(network, row: "journaled")
        form.setHidden(!(volume.capabilities.canIgnoreOwnership || volume.ignoresOwnership), row: "ownership")
        form.setHidden(uuidValue.stringValue.isEmpty, row: "uuid")
        form.setHidden(createdValue.stringValue.isEmpty, row: "created")
        form.setHidden(!network || serverValue.stringValue.isEmpty, row: "server")
        form.setHidden(!network || userValue.stringValue.isEmpty, row: "user")
        form.setHidden(!network || protocolValue.stringValue.isEmpty, row: "protocol")
        if let item = entry.item {
            let kind = PropertiesContext.targetKind(of: volume)
            cleanUpButton.isHidden = network
            cleanUpButton.isEnabled = context.cleanUp != nil ? !network && volume.isWritable
                : context.canPerform(.driveCleanUp, on: item, targetKind: kind)
            disconnectButton.isEnabled = model.canApply && context.canPerform(.networkDisconnect, on: item, targetKind: kind)
        } else {
            cleanUpButton.isEnabled = false
            disconnectButton.isEnabled = false
        }
        form.setHidden(!network, row: "disconnect")
        // FileVault of the startup volume (DEV-024) and the source of a disk image (DEV-036).
        fileVaultValue.stringValue = fileVaultStatus?.localizedDescription ?? ""
        fileVaultValue.toolTip = fileVaultValue.stringValue
        form.setHidden(!volume.isStartupVolume || fileVaultStatus == nil, row: "fileVault")
        form.setHidden(!volume.isStartupVolume, row: "fileVaultSettings")
        if let diskImageSource {
            let path = diskImageSource.path(percentEncoded: false)
            diskImageValue.stringValue = DiskImageService.sourceLine(path)
            diskImageValue.toolTip = path
        } else {
            diskImageValue.stringValue = ""
            diskImageValue.toolTip = nil
        }
        form.setHidden(diskImageSource == nil, row: "diskImage")
        form.setHidden(diskImageSource == nil, row: "showDiskImage")
        updateIndexing(volume)
    }

    /// [FileVault Settings…]: Privacy & Security ▸ FileVault (DEV-024).
    @objc func fileVaultSettingsPressed(_ sender: Any?) {
        context.openURL(SystemSettingsPane.fileVault.url)
    }

    /// [Show Disk Image]: reveals and selects the image file in a browser tab (DEV-036), else
    /// Show Disk Image of the volume (`file.openFileLocation`).
    @objc func showDiskImagePressed(_ sender: Any?) {
        guard let diskImageSource else { return }
        if let revealItem = context.revealItem {
            revealItem(diskImageSource)
            return
        }
        guard let item = model.entry?.item, let volume = model.entry?.volume else { return }
        Task { await context.perform(.fileOpenFileLocation, on: item, targetKind: PropertiesContext.targetKind(of: volume)) }
    }

    /// The spoken label of the usage chart (A11Y-G015): sizes with the unit spelled out and
    /// the percentage as a word, "Used 114 gigabytes of 494 gigabytes, 23 percent" /
    /// „114 Gigabyte von 494 Gigabyte belegt, 23 Prozent“.
    static func spokenUsage(used: Int64, total: Int64, sizes: SizeFormatter) -> String {
        let percent = total > 0 ? Int((Double(used) / Double(total) * 100).rounded()) : 0
        let percentText = loc("accessibility.properties.percentSpoken \(String(percent))")
        return loc("accessibility.properties.donut \(sizes.spokenString(fromByteCount: used)) \(sizes.spokenString(fromByteCount: total)) \(percentText)")
    }

    /// The Spotlight row (PANE-146): the `mdutil` state and, where MacExplorer can change it
    /// without the administrator (not the startup volume, writable, not a network volume), the
    /// check box that writes or removes `.metadata_never_index` at the root on Apply/OK.
    private func updateIndexing(_ volume: VolumeRecord) {
        let network = volume.isNetworkVolume
        indexingValue.stringValue = indexingStatus?.localizedDescription ?? ""
        form.setHidden(network || indexingStatus == nil, row: "indexing")
        let changeable = !network && !volume.isStartupVolume && volume.isWritable && indexingStatus != .unavailable
        form.setHidden(!changeable || indexingStatus == nil, row: "indexingBox")
        form.setHidden(network || indexingStatus == nil && !changeable, row: "separator.indexing")
        let current = indexingStatus == .enabled
        indexingBox.state = (model.changes.spotlightIndexing ?? current) ? .on : .off
        indexingBox.isEnabled = model.canApply
        form.setHidden(model.changes.spotlightIndexing == nil, row: "indexingNote")
    }

    @objc private func indexingToggled(_ sender: NSButton) {
        let current = indexingStatus == .enabled
        let value = sender.state == .on
        model.changes.spotlightIndexing = value == current ? nil : value
    }

    /// Clean Up…: the volume's cleanup sheet on this window (DEV-021, PANE-145), otherwise the
    /// `drive.cleanUp` command.
    @objc private func cleanUpPressed(_ sender: Any?) {
        guard let item = model.entry?.item, let volume = model.entry?.volume else { return }
        if let cleanUp = context.cleanUp {
            let placement = context.sheetPlacement
            Task { await cleanUp(volume, placement) }
            return
        }
        Task { await context.perform(.driveCleanUp, on: item, targetKind: PropertiesContext.targetKind(of: volume)) }
    }

    /// Disconnect: unmounts the network volume (`network.disconnect`) and closes the window
    /// (PANE-153).
    @objc private func disconnectPressed(_ sender: Any?) {
        guard let item = model.entry?.item, let volume = model.entry?.volume else { return }
        Task {
            let result = await context.perform(.networkDisconnect, on: item, targetKind: PropertiesContext.targetKind(of: volume))
            if result == .performed { (model.window?.windowController as? PropertiesWindowController)?.cancel() }
        }
    }

    @objc private func detailsPressed(_ sender: Any?) {
        context.environment.systemActions.openStorageSettings()
    }
}
