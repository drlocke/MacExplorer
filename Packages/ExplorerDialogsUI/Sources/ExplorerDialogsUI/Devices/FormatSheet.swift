import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// The state of the Format sheet (DEV-017): the fields in Windows order with the device
/// defaults (MS-DOS (FAT32) for removable media up to 32 GB, ExFAT above, APFS otherwise).
@MainActor
public final class FormatModel {
    /// What is formatted.
    public let target: FormatTarget
    /// The file system.
    public var fileSystem: FormatFileSystem {
        didSet { if !fileSystem.supportsAllocationUnitSize || !allocationUnitSizes.contains(allocationUnitSize ?? 0) { allocationUnitSize = nil } }
    }
    /// The allocation unit size in bytes; `nil` = "Default allocation size".
    public var allocationUnitSize: Int?
    /// The volume label.
    public var label: String
    /// The partition scheme (whole disks).
    public var scheme: PartitionScheme
    /// [x] Quick Format.
    public var quickFormat: Bool
    /// The password of APFS (Encrypted).
    public var password = ""
    /// The repeated password.
    public var verification = ""

    /// A model with the device defaults.
    public init(target: FormatTarget) {
        self.target = target
        fileSystem = VolumeFormatter.defaultFileSystem(for: target)
        label = target.displayName
        scheme = .guid
        quickFormat = true
    }

    /// [Restore Device Defaults]: file system, allocation size, scheme and Quick Format.
    public func restoreDefaults() {
        fileSystem = VolumeFormatter.defaultFileSystem(for: target)
        allocationUnitSize = nil
        scheme = .guid
        quickFormat = true
    }

    /// The valid allocation unit sizes of the file system (empty: the row is hidden).
    public var allocationUnitSizes: [Int] {
        fileSystem.supportsAllocationUnitSize ? VolumeFormatter.allocationUnitSizes(for: fileSystem, capacity: target.capacity) : []
    }

    /// Whether the scheme row applies (whole disks only).
    public var showsScheme: Bool { target.isWholeDisk }

    /// Whether Quick Format can be unchecked (not on solid-state drives).
    public var allowsFullFormat: Bool { VolumeFormatter.allowsFullFormat(target) }

    /// Whether the password rows apply.
    public var needsPassword: Bool { fileSystem == .apfsEncrypted }

    /// Why [Start] is not possible, `nil` when it is.
    public var problem: String? {
        if target.isProtected { return VolumeFormatter.startupDiskMessage }
        if let message = VolumeFormatter.validatedLabel(label, fileSystem: fileSystem).localizedDescription { return message }
        guard needsPassword else { return nil }
        if password.isEmpty { return loc("formatSheet.problem.password") }
        if password != verification { return loc("newDiskImage.problem.mismatch") }
        return nil
    }

    /// The request of [Start].
    public var request: FormatRequest? {
        guard problem == nil else { return nil }
        return FormatRequest(target: target, fileSystem: fileSystem, label: label, allocationUnitSize: fileSystem.supportsAllocationUnitSize ? allocationUnitSize : nil,
                             scheme: scheme, quickFormat: allowsFullFormat ? quickFormat : true,
                             password: needsPassword ? DiskPassword(password) : nil)
    }

    /// "4096 bytes", "64 KB", "1 MB".
    public nonisolated static func allocationTitle(_ size: Int) -> String {
        if size < 1_024 { return loc("formatSheet.allocation.bytes \(String(size))") }
        if size < 1_048_576 { return loc("formatSheet.allocation.kilobytes \(String(size / 1_024))") }
        return loc("formatSheet.allocation.megabytes \(String(size / 1_048_576))")
    }
}

/// How the Format sheet ended.
public nonisolated enum FormatSheetOutcome: Hashable, Sendable {
    /// The drive was formatted.
    case formatted(FormatRequest)
    /// The user closed the sheet without formatting.
    case cancelled
}

/// The Format sheet (DEV-017, Format…): "Format “NAME”" with Capacity, File system,
/// Allocation unit size (FAT and ExFAT only), [Restore Device Defaults], Volume label, Scheme
/// (whole disks only), [x] Quick Format (disabled on SSDs: "A full format isn't useful on
/// solid-state drives."), Password and Verify for APFS (Encrypted), [Cancel] [Start].
///
/// [Start] asks "Formatting will erase all data on “NAME”." with a destructive [Erase] and
/// [Cancel] as the default; the progress and "Format complete." appear in the sheet, which
/// then offers [Close]. Passwords reach `diskutil` on standard input only.
public final class FormatSheet: NSObject, NSTextFieldDelegate {
    /// Refusals and announcements (set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: FormatModel
    /// The window.
    public let window: DialogWindow
    /// The form.
    public let form: FormGridView
    /// Capacity.
    public let capacityValue: NSTextField
    /// File system.
    public let fileSystemPopUp: NSPopUpButton
    /// Allocation unit size.
    public let allocationPopUp: NSPopUpButton
    /// [Restore Device Defaults].
    public let restoreButton: NSButton
    /// Volume label.
    public let labelField: NSTextField
    /// Scheme.
    public let schemePopUp: NSPopUpButton
    /// Quick Format.
    public let quickFormatBox: NSButton
    /// Password.
    public let passwordField: NSSecureTextField
    /// Verify.
    public let verifyField: NSSecureTextField
    /// The progress while formatting.
    public let progressIndicator = NSProgressIndicator()
    /// "Formatting…", "Format complete." or the error.
    public let statusLabel: NSTextField
    /// [Start].
    public let startButton: DialogButton
    /// [Cancel] / [Close].
    public let cancelButton: DialogButton
    /// Whether formatting runs.
    public private(set) var isFormatting = false
    /// The request that was formatted.
    public private(set) var formatted: FormatRequest?
    private let confirm: (FormatRequest) async -> Bool
    private let perform: (FormatRequest, @escaping @Sendable (Double?) -> Void) async throws -> Void
    private var session: DialogSession<FormatSheetOutcome>?
    private var formatTask: Task<Void, Never>?

    /// The visible rows in order (tests: Windows order).
    public var visibleRows: [String] { form.visibleRowIdentifiers.filter { !$0.hasPrefix("separator") } }

    /// A sheet for `model`; [Start] asks `confirm` and runs `perform` with a progress callback.
    public init(model: FormatModel, capacityText: String, confirm: @escaping (FormatRequest) async -> Bool,
                perform: @escaping (FormatRequest, @escaping @Sendable (Double?) -> Void) async throws -> Void) {
        self.model = model
        self.confirm = confirm
        self.perform = perform
        let fieldWidth: CGFloat = 280
        form = FormGridView(valueWidth: fieldWidth)
        capacityValue = FormGridView.value(capacityText, width: fieldWidth)
        fileSystemPopUp = SheetBuilder.popUp(identifier: "formatSheet.fileSystem", label: loc("formatSheet.fileSystem").trimmingColon, width: fieldWidth)
        allocationPopUp = SheetBuilder.popUp(identifier: "formatSheet.allocation", label: loc("formatSheet.allocation").trimmingColon, width: fieldWidth)
        restoreButton = makeButton(loc("formatSheet.restoreDefaults"), identifier: "formatSheet.restoreDefaults", target: nil, action: nil)
        labelField = SheetBuilder.textField(model.label, policy: .name(.apfs), width: fieldWidth, identifier: "formatSheet.label",
                                            label: loc("formatSheet.label").trimmingColon)
        schemePopUp = SheetBuilder.popUp(identifier: "formatSheet.scheme", label: loc("formatSheet.scheme").trimmingColon, width: fieldWidth)
        quickFormatBox = makeCheckbox(loc("formatSheet.quickFormat"), identifier: "formatSheet.quickFormat", target: nil, action: nil)
        passwordField = SheetBuilder.secureField(width: fieldWidth, identifier: "formatSheet.password", label: loc("newDiskImage.password").trimmingColon)
        verifyField = SheetBuilder.secureField(width: fieldWidth, identifier: "formatSheet.verify", label: loc("newDiskImage.verify").trimmingColon)
        statusLabel = SheetBuilder.note(width: 420, identifier: "formatSheet.status")
        startButton = DialogButton(spec: DialogButtonSpec(id: "start", title: loc("formatSheet.start"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        progressIndicator.style = .bar
        progressIndicator.isIndeterminate = true
        progressIndicator.isDisplayedWhenStopped = false
        progressIndicator.setAccessibleName(loc("formatSheet.formatting"))
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        progressIndicator.widthAnchor.constraint(equalToConstant: 420).isActive = true
        form.addRow("capacity", label: loc("formatSheet.capacity"), value: capacityValue)
        form.addRow("fileSystem", label: loc("formatSheet.fileSystem"), value: fileSystemPopUp)
        form.addRow("allocation", label: loc("formatSheet.allocation"), value: allocationPopUp)
        form.addValueOnlyRow("restoreDefaults", value: restoreButton)
        form.addSeparator("separator.options")
        form.addRow("label", label: loc("formatSheet.label"), value: labelField)
        labelField.setAccessibilityTitleUIElement(form.rows["label"]?.labelField)
        form.addRow("scheme", label: loc("formatSheet.scheme"), value: schemePopUp)
        form.addValueOnlyRow("quickFormat", value: quickFormatBox)
        form.addRow("password", label: loc("newDiskImage.password"), value: passwordField)
        form.addRow("verify", label: loc("newDiskImage.verify"), value: verifyField)
        let title = VolumeFormatter.sheetTitle(model.target.displayName)
        let buttons = SheetBuilder.buttonRow([cancelButton, startButton], width: 440)
        let content = SheetBuilder.content([FormGridView.heading(title), form, progressIndicator, statusLabel, buttons])
        window = SheetBuilder.window(content: content, title: title, cancelButton: cancelButton, initialFirstResponder: fileSystemPopUp)
        super.init()
        for fileSystem in FormatFileSystem.allCases {
            SheetBuilder.addItem(fileSystem.localizedTitle, identifier: fileSystem.rawValue, to: fileSystemPopUp)
        }
        for scheme in PartitionScheme.allCases {
            SheetBuilder.addItem(scheme.localizedTitle, identifier: scheme.rawValue, to: schemePopUp)
        }
        for popUp in [fileSystemPopUp, allocationPopUp, schemePopUp] {
            popUp.target = self
            popUp.action = #selector(controlChanged(_:))
        }
        quickFormatBox.target = self
        quickFormatBox.action = #selector(controlChanged(_:))
        for field in [labelField, passwordField, verifyField] { field.delegate = self }
        restoreButton.target = self
        restoreButton.action = #selector(restorePressed(_:))
        startButton.target = self
        startButton.action = #selector(startPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        if !model.allowsFullFormat {
            quickFormatBox.toolTip = VolumeFormatter.fullFormatSSDTooltip
            quickFormatBox.setAccessibilityHelp(VolumeFormatter.fullFormatSSDTooltip)
        }
        update()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        formatTask?.cancel()
    }

    /// Shows the sheet until it is closed.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> FormatSheetOutcome {
        let session = DialogSession<FormatSheetOutcome>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: formatted.map(FormatSheetOutcome.formatted) ?? .cancelled)
    }

    /// Shows the model's values and the rows that apply.
    public func update() {
        SheetBuilder.select(model.fileSystem.rawValue, in: fileSystemPopUp)
        allocationPopUp.removeAllItems()
        SheetBuilder.addItem(VolumeFormatter.defaultAllocationSizeTitle, identifier: "default", to: allocationPopUp)
        for size in model.allocationUnitSizes {
            SheetBuilder.addItem(FormatModel.allocationTitle(size), identifier: String(size), to: allocationPopUp)
        }
        SheetBuilder.select(model.allocationUnitSize.map(String.init) ?? "default", in: allocationPopUp)
        SheetBuilder.select(model.scheme.rawValue, in: schemePopUp)
        quickFormatBox.state = model.quickFormat || !model.allowsFullFormat ? .on : .off
        form.setHidden(model.allocationUnitSizes.isEmpty, row: "allocation")
        form.setHidden(!model.showsScheme, row: "scheme")
        form.setHidden(!model.needsPassword, row: "password")
        form.setHidden(!model.needsPassword, row: "verify")
        let editable = !isFormatting && formatted == nil
        for control in [fileSystemPopUp, allocationPopUp, schemePopUp, restoreButton, labelField, passwordField, verifyField] as [NSControl] {
            control.isEnabled = editable
        }
        quickFormatBox.isEnabled = editable && model.allowsFullFormat
        let problem = model.problem
        if !isFormatting, formatted == nil {
            let untouched = model.needsPassword && model.password.isEmpty && model.verification.isEmpty
            statusLabel.stringValue = untouched ? "" : (problem ?? "")
            statusLabel.textColor = .systemRed
            statusLabel.isHidden = problem == nil || untouched
        }
        startButton.isEnabled = editable && problem == nil
        SheetBuilder.fitToContent(window)
    }

    public func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let text = field.currentEditor()?.string ?? field.stringValue
        switch field {
        case labelField: model.label = text
        case passwordField: model.password = text
        case verifyField: model.verification = text
        default: break
        }
        update()
    }

    @objc private func controlChanged(_ sender: Any?) {
        if let fileSystem = SheetBuilder.selectedIdentifier(of: fileSystemPopUp).flatMap(FormatFileSystem.init(rawValue:)), fileSystem != model.fileSystem {
            model.fileSystem = fileSystem
        } else {
            model.allocationUnitSize = SheetBuilder.selectedIdentifier(of: allocationPopUp).flatMap(Int.init)
        }
        if let scheme = SheetBuilder.selectedIdentifier(of: schemePopUp).flatMap(PartitionScheme.init(rawValue:)) { model.scheme = scheme }
        model.quickFormat = quickFormatBox.state == .on
        update()
    }

    @objc private func restorePressed(_ sender: Any?) {
        model.restoreDefaults()
        update()
        feedback.announce(loc("formatSheet.defaultsRestored"))
    }

    @objc private func startPressed(_ sender: Any?) {
        formatTask = Task { await start() }
    }

    /// [Start]: the destructive confirmation, then the format with progress in the sheet.
    public func start() async {
        guard !isFormatting, let request = model.request else {
            if let problem = model.problem { feedback.refuse(problem) }
            return
        }
        guard await confirm(request) else { return }
        isFormatting = true
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = loc("formatSheet.formatting")
        statusLabel.isHidden = false
        progressIndicator.isIndeterminate = true
        progressIndicator.startAnimation(nil)
        update()
        feedback.announce(loc("formatSheet.formatting"))
        let indicator = progressIndicator
        let progress: @Sendable (Double?) -> Void = { fraction in
            Task { @MainActor in
                guard let fraction else { return }
                indicator.isIndeterminate = false
                indicator.doubleValue = fraction * 100
            }
        }
        do {
            try await perform(request, progress)
            formatted = request
            isFormatting = false
            progressIndicator.stopAnimation(nil)
            statusLabel.textColor = .labelColor
            statusLabel.stringValue = VolumeFormatter.completeMessage
            cancelButton.apply(DialogButtonSpec(id: "cancel", title: loc("formatSheet.close"), role: .cancel))
            update()
            feedback.announce(VolumeFormatter.completeMessage, priority: .high)
        } catch {
            isFormatting = false
            progressIndicator.stopAnimation(nil)
            let message = (error as? ExplorerError)?.message ?? error.localizedDescription
            statusLabel.textColor = .systemRed
            statusLabel.stringValue = loc("formatSheet.failed \(message)")
            update()
            statusLabel.isHidden = false
            feedback.refuse(statusLabel.stringValue)
        }
    }

    @objc private func cancelPressed(_ sender: Any?) {
        guard !isFormatting else { return }
        session?.finish(formatted.map(FormatSheetOutcome.formatted) ?? .cancelled)
    }
}

extension DeviceDialogs {
    /// Format… (DEV-017): the Format sheet on the anchor's window; formats with `formatter`
    /// after the destructive confirmation. A protected target (the startup disk) is refused
    /// with "You can't format the startup disk." and no sheet.
    public func formatDrive(_ target: FormatTarget, formatter: VolumeFormatter, anchor: DialogAnchor) async -> FormatSheetOutcome {
        guard !target.isProtected else {
            environment.reportRefusal(VolumeFormatter.startupDiskMessage)
            return .cancelled
        }
        let environment = environment
        let host = host
        let model = FormatModel(target: target)
        var sheetWindow: NSWindow?
        let sheet = FormatSheet(model: model, capacityText: environment.formatter.size(target.capacity), confirm: { [weak self] request in
            let content = AlertContent(message: VolumeFormatter.eraseWarning(request.target.displayName), style: .critical,
                                       buttons: [DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .default),
                                                 DialogButtonSpec(id: "erase", title: VolumeFormatter.eraseButtonTitle, role: .destructive)],
                                       escapeResultID: "cancel")
            let placement: DialogPlacement = sheetWindow.map { .sheet(parent: $0) } ?? .applicationModal
            return await AlertRunner.run(content, environment: environment, host: host, placement: placement) { [weak self] alert in
                self?.currentFormatAlert = alert
            }.buttonID == "erase"
        }, perform: { request, progress in
            try await formatter.format(request, progress: progress)
        })
        sheetWindow = sheet.window
        sheet.feedback = DialogFeedback(environment: environment)
        currentFormatSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: resolve(anchor))
    }
}
