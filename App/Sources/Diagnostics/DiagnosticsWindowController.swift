import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The window of Help ▸ Collect Diagnostics… (MAC-G072): check boxes for each part of the
/// bundle with a one-line summary of what it contains, "Include file and folder names" (off by
/// default), [Cancel] and [Create]. Create writes the ZIP to the Desktop and reveals it in
/// MacExplorer; a failure is reported in an alert.
final class DiagnosticsWindowController: NSWindowController {
    /// The collector.
    let collector: DiagnosticsCollector
    /// The check boxes by part, in display order.
    private(set) var checkBoxes: [(part: Part, button: NSButton)] = []
    /// Create.
    let createButton = NSButton(title: "", target: nil, action: nil)
    /// Cancel.
    let cancelButton = NSButton(title: "", target: nil, action: nil)
    private let progress = NSProgressIndicator()
    /// The last ZIP written (tests).
    private(set) var lastArchive: URL?

    /// The parts of the bundle.
    enum Part: String, CaseIterable {
        case systemInfo, settings, crashReports, metricKit, logs, names

        var title: String {
            switch self {
            case .systemInfo: loc("diagnostics.part.systemInfo")
            case .settings: loc("diagnostics.part.settings")
            case .crashReports: loc("diagnostics.part.crashReports")
            case .metricKit: loc("diagnostics.part.metricKit")
            case .logs: loc("diagnostics.part.logs")
            case .names: loc("diagnostics.part.names")
            }
        }

        var isOnByDefault: Bool { self != .names }
    }

    /// A window over a collector.
    init(collector: DiagnosticsCollector) {
        self.collector = collector
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("diagnostics.window")
        window.tabbingMode = .disallowed
        super.init(window: window)
        buildContent()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The options of the check boxes.
    var options: DiagnosticsOptions {
        func isOn(_ part: Part) -> Bool { checkBoxes.first { $0.part == part }?.button.state == .on }
        return DiagnosticsOptions(includesSystemInfo: isOn(.systemInfo), includesSettings: isOn(.settings), includesCrashReports: isOn(.crashReports),
                                  includesMetricKit: isOn(.metricKit), includesLogs: isOn(.logs), includesNames: isOn(.names))
    }

    /// Sets a check box (tests, keyboard users through the buttons themselves).
    func setPart(_ part: Part, included: Bool) {
        checkBoxes.first { $0.part == part }?.button.state = included ? .on : .off
        updateButtons()
    }

    private func buildContent() {
        guard let window, let content = window.contentView else { return }
        window.title = loc("diagnostics.title")
        let summary = NSTextField(wrappingLabelWithString: loc("diagnostics.summary"))
        summary.preferredMaxLayoutWidth = 440
        var rows: [NSView] = [summary]
        for part in Part.allCases {
            let button = NSButton(checkboxWithTitle: part.title, target: self, action: #selector(partChanged(_:)))
            button.state = part.isOnByDefault ? .on : .off
            button.identifier = NSUserInterfaceItemIdentifier("diagnostics.part.\(part.rawValue)")
            checkBoxes.append((part, button))
            if part == .names {
                let separator = NSBox()
                separator.boxType = .separator
                separator.translatesAutoresizingMaskIntoConstraints = false
                separator.widthAnchor.constraint(equalToConstant: 440).isActive = true
                rows.append(separator)
            }
            rows.append(button)
        }
        let namesNote = NSTextField(wrappingLabelWithString: loc("diagnostics.part.names.detail"))
        namesNote.textColor = .secondaryLabelColor
        namesNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        namesNote.preferredMaxLayoutWidth = 420
        rows.append(namesNote)
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(14, after: summary)
        stack.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.title = loc("diagnostics.cancel")
        cancelButton.bezelStyle = .push
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self
        cancelButton.action = #selector(cancel(_:))
        createButton.title = loc("diagnostics.create")
        createButton.bezelStyle = .push
        createButton.keyEquivalent = "\r"
        createButton.target = self
        createButton.action = #selector(create(_:))
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false
        let buttons = NSStackView(views: [progress, cancelButton, createButton])
        buttons.orientation = .horizontal
        buttons.spacing = 12
        buttons.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        content.addSubview(buttons)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20),
            buttons.topAnchor.constraint(greaterThanOrEqualTo: stack.bottomAnchor, constant: 20),
            buttons.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            buttons.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            content.widthAnchor.constraint(equalToConstant: 480),
        ])
        window.initialFirstResponder = createButton
        updateButtons()
    }

    /// Shows the window.
    func show() {
        guard let window else { return }
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func partChanged(_ sender: NSButton) {
        updateButtons()
    }

    private func updateButtons() {
        let parts = checkBoxes.filter { $0.part != .names }
        createButton.isEnabled = progressIsIdle && parts.contains { $0.button.state == .on }
    }

    private var progressIsIdle = true

    @objc private func cancel(_ sender: Any?) {
        close()
    }

    @objc private func create(_ sender: Any?) {
        Task { await createBundle() }
    }

    /// Writes the bundle, reveals it and closes the window; returns the ZIP (`nil` on failure).
    @discardableResult
    func createBundle(reveals: Bool = true) async -> URL? {
        progressIsIdle = false
        progress.startAnimation(nil)
        updateButtons()
        defer {
            progressIsIdle = true
            progress.stopAnimation(nil)
            updateButtons()
        }
        do {
            let archive = try await collector.collect(options)
            lastArchive = archive
            close()
            if reveals, let app = collector.appModel {
                _ = await app.openRouter.route(.reveal([archive]))
            }
            return archive
        } catch {
            Log.error(error, category: .app, context: "Collecting diagnostics")
            if let app = collector.appModel, let dialogs = app.dialogs {
                _ = await dialogs.showAlert(AlertRequest(message: loc("diagnostics.failed"), informativeText: error.localizedDescription,
                                                         buttons: [.ok], style: .warning), anchor: .window(app.keyWindowID))
            }
            return nil
        }
    }
}
