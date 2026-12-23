import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// Import from SSH Configuration… (SRV-009): the hosts of `~/.ssh/config` with check boxes and the
/// group for the new servers. The file itself never changes.
public final class SSHImportSheet: NSObject {
    /// The request.
    public let request: SSHImportRequest
    /// The window.
    public let window: DialogWindow
    /// Checks or unchecks every host.
    public let allBox: NSButton
    /// One check box per host, in the order of the file.
    public let checkboxes: [NSButton]
    /// The group.
    public let groupBox: NSComboBox
    /// [Import].
    public let importButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private var session: DialogSession<SSHImportResult?>?

    /// A sheet for `request`.
    public init(request: SSHImportRequest) {
        self.request = request
        let width: CGFloat = 440
        checkboxes = request.hosts.map { host in
            let box = makeCheckbox(host.alias, identifier: "sshImport.\(host.alias)", target: nil, action: nil)
            box.state = request.existing.contains(host.alias) ? .off : .on
            box.setAccessibilityHelp(Self.detail(of: host, exists: request.existing.contains(host.alias)))
            return box
        }
        allBox = makeCheckbox(loc("sshImport.all"), identifier: "sshImport.all", target: nil, action: nil)
        allBox.allowsMixedState = true
        groupBox = ServerEditorSheet.makeGroupBox(groups: request.groups, value: "", identifier: "sshImport.group")
        importButton = DialogButton(spec: DialogButtonSpec(id: "import", title: loc("sshImport.import"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let rows: [NSView] = zip(request.hosts, checkboxes).map { host, box in
            let detail = FormGridView.note(Self.detail(of: host, exists: request.existing.contains(host.alias)), width: width - 40)
            detail.hideFromAccessibility()
            return FormGridView.column([box, detail], spacing: 1)
        }
        let list = FormGridView.column(rows, spacing: 8)
        list.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        list.translatesAutoresizingMaskIntoConstraints = false
        let clip = FlippedView()
        clip.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(list)
        let scroll = NSScrollView()
        scroll.documentView = clip
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo: clip.leadingAnchor), list.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            list.topAnchor.constraint(equalTo: clip.topAnchor), list.bottomAnchor.constraint(equalTo: clip.bottomAnchor),
            clip.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor), scroll.widthAnchor.constraint(equalToConstant: width),
            scroll.heightAnchor.constraint(equalToConstant: min(CGFloat(request.hosts.count) * 44 + 16, 260)),
        ])
        let group = FormGridView.row([FormGridView.label(loc("serverEditor.group")), groupBox])
        group.alignment = .centerY
        let content = SheetBuilder.content([
            FormGridView.heading(loc("sshImport.title")), FormGridView.note(loc("sshImport.intro"), width: width), allBox, scroll, group,
            SheetBuilder.buttonRow([cancelButton, importButton], width: width),
        ])
        window = SheetBuilder.window(content: content, title: loc("sshImport.title"), cancelButton: cancelButton, initialFirstResponder: checkboxes.first)
        super.init()
        for box in checkboxes {
            box.target = self
            box.action = #selector(checkboxChanged(_:))
        }
        allBox.target = self
        allBox.action = #selector(allChanged(_:))
        importButton.target = self
        importButton.action = #selector(importPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        update()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// "admin@web1.example.com, port 2222 · Already in the list".
    static func detail(of host: SSHConfigHost, exists: Bool) -> String {
        var address = host.hostName ?? host.alias
        if let user = host.user { address = user + "@" + address }
        if let port = host.port, port != 22 { address = loc("sshImport.port \(address) \(String(port))") }
        return exists ? address + " · " + loc("sshImport.exists") : address // lint:allow two complete units
    }

    /// Shows the sheet; `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> SSHImportResult? {
        let session = DialogSession<SSHImportResult?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    /// The checked hosts.
    public var checkedHosts: [SSHConfigHost] { zip(request.hosts, checkboxes).filter { $0.1.state == .on }.map(\.0) }

    private func update() {
        let count = checkedHosts.count
        allBox.state = count == 0 ? .off : count == checkboxes.count ? .on : .mixed
        importButton.isEnabled = count > 0
    }

    @objc private func checkboxChanged(_ sender: NSButton) { update() }

    @objc private func allChanged(_ sender: NSButton) {
        // A click on the mixed state checks everything.
        let state: NSControl.StateValue = sender.state == .off ? .off : .on
        for box in checkboxes { box.state = state }
        update()
    }

    /// [Import].
    @objc public func importPressed(_ sender: Any?) {
        guard !checkedHosts.isEmpty else { return }
        session?.finish(SSHImportResult(hosts: checkedHosts, groupName: groupBox.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    @objc private func cancelPressed(_ sender: Any?) { session?.finish(nil) }
}
