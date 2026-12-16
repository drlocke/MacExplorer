import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The rows of This Mac's Properties (PANE-162) as text: pure, so the window and Copy share it.
public struct AboutThisMacContent: Hashable, Sendable {
    /// One labelled value.
    public struct Row: Hashable, Sendable {
        /// The row identifier.
        public var id: String
        /// The label ("Chip").
        public var label: String
        /// The value.
        public var value: String
    }

    /// "Device specifications".
    public var device: [Row]
    /// "macOS specifications".
    public var system: [Row]

    /// The content of `facts`.
    public init(facts: MacSystemFacts, startupDisk: String?, formatter: DialogFormatter) {
        var device: [Row] = []
        func add(_ id: String, _ label: String, _ value: String?) {
            guard let value, !value.isEmpty else { return }
            device.append(Row(id: id, label: label, value: value))
        }
        add("name", loc("aboutMac.computerName"), facts.computerName)
        let model = [facts.modelName, facts.modelIdentifier.map { facts.modelName == nil ? $0 : "(\($0))" }].compactMap { $0 }.joined(separator: " ")
        add("model", loc("aboutMac.model"), model)
        add("chip", loc("aboutMac.chip"), facts.chip)
        let memory = ByteCountFormatter.string(fromByteCount: Int64(clamping: facts.memory), countStyle: .memory)
        add("memory", loc("aboutMac.memory"), memory)
        add("serial", loc("aboutMac.serialNumber"), facts.serialNumber)
        add("startupDisk", loc("aboutMac.startupDisk"), startupDisk ?? facts.startupDisk)
        add("uptime", loc("aboutMac.uptime"), Self.uptimeText(facts.uptime, locale: formatter.locale))
        self.device = device
        var system: [Row] = [Row(id: "version", label: loc("aboutMac.version"), value: loc("aboutMac.versionValue \(facts.systemVersion)"))]
        if let build = facts.systemBuild { system.append(Row(id: "build", label: loc("aboutMac.build"), value: build)) }
        self.system = system
    }

    /// "3 days, 4 hours, 12 minutes".
    static func uptimeText(_ seconds: TimeInterval, locale: Locale) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = seconds >= 86_400 ? [.day, .hour, .minute] : [.hour, .minute]
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        formatter.calendar = calendar
        return formatter.string(from: max(60, seconds)) ?? ""
    }

    /// The Copy text: every shown value; the serial number only when it was revealed.
    public func copyText(includesSerialNumber: Bool) -> String {
        var lines = [loc("aboutMac.deviceHeading")]
        lines += device.filter { $0.id != "serial" || includesSerialNumber }.map { "\($0.label): \($0.value)" }
        lines.append("")
        lines.append(loc("aboutMac.systemHeading"))
        lines += system.map { "\($0.label): \($0.value)" }
        return lines.joined(separator: "\n")
    }
}

/// This Mac's Properties (PANE-162, `tools.aboutThisMac`): "Device specifications" (computer
/// name, model, chip, memory, the serial number hidden until clicked, startup disk, uptime) and
/// "macOS specifications" (version, build), with [Copy], [More Info…] (System Settings ▸
/// About) and [System Report…] (System Information).
public final class AboutThisMacWindowController: NSWindowController, NSWindowDelegate {
    /// The facts shown.
    public private(set) var content: AboutThisMacContent?
    /// Whether the serial number was revealed.
    public private(set) var revealsSerialNumber = false
    /// [Copy].
    public let copyButton: NSButton
    /// [More Info…].
    public let moreInfoButton: NSButton
    /// [System Report…].
    public let systemReportButton: NSButton
    /// The serial number button ("Show").
    public let serialButton: NSButton
    private let app: AppModel
    private let environment: DialogEnvironment
    private let dataSource: any PropertiesDataSource
    private let host: any DialogPresentationHost
    private let openURL: (URL) -> Void
    private var form = FormGridView(valueWidth: 300)
    private let formContainer = NSStackView()
    private var loadTask: Task<Void, Never>?
    private var closed = false

    /// System Settings ▸ General ▸ About.
    static let aboutSettingsURL = URL(string: "x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension")
    /// System Settings ▸ General ▸ Sharing (renaming the computer).
    static let sharingSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Sharing-Settings.extension")
    /// System Information.
    static let systemInformationURL = URL(filePath: "/System/Applications/Utilities/System Information.app", directoryHint: .isDirectory)

    /// A window over the data source's system facts.
    public init(app: AppModel, environment: DialogEnvironment, dataSource: any PropertiesDataSource, host: any DialogPresentationHost,
                openURL: @escaping (URL) -> Void) {
        self.app = app
        self.environment = environment
        self.dataSource = dataSource
        self.host = host
        self.openURL = openURL
        copyButton = makeButton(loc("aboutMac.copy"), identifier: "aboutMac.copy", target: nil, action: nil)
        moreInfoButton = makeButton(loc("aboutMac.moreInfo"), identifier: "aboutMac.moreInfo", target: nil, action: nil)
        systemReportButton = makeButton(loc("aboutMac.systemReport"), identifier: "aboutMac.systemReport", target: nil, action: nil)
        serialButton = makeButton(loc("aboutMac.showSerial"), identifier: "aboutMac.showSerial", target: nil, action: nil)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 360), styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.title = loc("aboutMac.title")
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self
        for (button, action) in [(copyButton, #selector(copyPressed(_:))), (moreInfoButton, #selector(moreInfoPressed(_:))),
                                 (systemReportButton, #selector(systemReportPressed(_:))), (serialButton, #selector(revealSerial(_:)))] {
            button.target = self
            button.action = action
        }
        let icon = NSImageView(image: NSImage(named: NSImage.computerName) ?? NSImage())
        icon.hideFromAccessibility()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let rename = FormGridView.note(loc("aboutMac.renameHint"), width: 400)
        let renameButton = makeButton(loc("aboutMac.openSharing"), identifier: "aboutMac.openSharing", target: self, action: #selector(openSharing(_:)))
        renameButton.bezelStyle = .inline
        let buttons = FormGridView.row([copyButton, moreInfoButton, systemReportButton])
        formContainer.orientation = .vertical
        formContainer.alignment = .leading
        formContainer.addArrangedSubview(form)
        let stack = NSStackView(views: [icon, formContainer, FormGridView.row([rename, renameButton], spacing: 4), buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.groupSpacing
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        window.contentView = stack
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        loadTask?.cancel()
    }

    /// Loads the facts and shows the window.
    public func present() {
        guard let window else { return }
        host.present(window, placement: .window)
        loadTask = Task { [weak self] in await self?.load() }
    }

    /// The load in flight (tests).
    public var pendingLoad: Task<Void, Never>? { loadTask }

    /// Loads the facts.
    public func load() async {
        let facts = await dataSource.systemFacts()
        let content = AboutThisMacContent(facts: facts, startupDisk: app.volumes.startupVolume?.name, formatter: environment.formatter)
        self.content = content
        rebuild()
    }

    private func rebuild() {
        guard let content else { return }
        let form = FormGridView(valueWidth: 300)
        form.addFullWidthRow("deviceHeading", view: FormGridView.heading(loc("aboutMac.deviceHeading")))
        for row in content.device {
            if row.id == "serial", !revealsSerialNumber {
                form.addRow("serial", label: row.label + ":", value: serialButton)
            } else {
                let value = FormGridView.value(row.value, width: 300)
                value.setAccessibilityIdentifier("aboutMac.\(row.id)")
                form.addRow(row.id, label: row.label + ":", value: value)
            }
        }
        form.addSeparator("separator")
        form.addFullWidthRow("systemHeading", view: FormGridView.heading(loc("aboutMac.systemHeading")))
        for row in content.system {
            form.addRow(row.id, label: row.label + ":", value: FormGridView.value(row.value, width: 300))
        }
        self.form.removeFromSuperview()
        self.form = form
        formContainer.addArrangedSubview(form)
        if let window, let view = window.contentView { window.setContentSize(view.fittingSize) }
    }

    /// The labels and values shown (tests).
    public var shownTexts: [String] {
        form.visibleRowIdentifiers.compactMap { form.rows[$0] }.flatMap { row -> [String] in
            [row.labelField?.stringValue, (row.value as? NSTextField)?.stringValue].compactMap { $0 }.filter { !$0.isEmpty }
        }
    }

    @objc private func revealSerial(_ sender: Any?) {
        revealsSerialNumber = true
        rebuild()
    }

    /// [Copy]: every shown value as text on the pasteboard.
    @objc public func copyPressed(_ sender: Any?) {
        guard let content else { return }
        environment.pasteboard.clearContents()
        environment.pasteboard.setString(content.copyText(includesSerialNumber: revealsSerialNumber), forType: .string)
        environment.announce(loc("accessibility.aboutMac.copied"), .medium)
    }

    @objc private func moreInfoPressed(_ sender: Any?) {
        if let url = Self.aboutSettingsURL { openURL(url) }
    }

    @objc private func systemReportPressed(_ sender: Any?) {
        openURL(Self.systemInformationURL)
    }

    @objc private func openSharing(_ sender: Any?) {
        if let url = Self.sharingSettingsURL { openURL(url) }
    }

    /// Whether the window was closed.
    public var isClosed: Bool { closed }

    public func windowWillClose(_ notification: Notification) {
        closed = true
        if let window { host.dismiss(window) }
    }
}
