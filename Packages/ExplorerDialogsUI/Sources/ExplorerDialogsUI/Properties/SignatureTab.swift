import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation
import Security
import SecurityInterface

/// Properties ▸ Signature for app bundles, Mach-O executables, installer packages and disk
/// images (PANE-132, DEV-170): signer, team identifier, identifier, timestamp, the hardened
/// runtime and ad hoc flags, validity, notarization and the Gatekeeper assessment, and
/// [Show Certificate…] (disabled for installer packages, whose chain is only text).
final class SignatureTab: NSObject, PropertiesTabContent {
    let tabID = PropertiesTabID.signature
    var title: String { loc("properties.tab.signature") }
    let contentView: NSView
    var preferredFirstResponder: NSView? { certificateButton.isEnabled ? certificateButton : nil }
    let context: PropertiesContext
    var model: PropertiesModel { context.model }
    let form: FormGridView
    static let valueWidth: CGFloat = 300

    let signerValue = FormGridView.value(width: valueWidth)
    let teamValue = FormGridView.value(width: valueWidth)
    let identifierValue = FormGridView.value(width: valueWidth)
    let timestampValue = FormGridView.value(width: valueWidth)
    let flagsValue = FormGridView.value(width: valueWidth)
    let validityValue = FormGridView.value(width: valueWidth)
    let notarizationValue = FormGridView.value(width: valueWidth)
    let gatekeeperValue = FormGridView.value(width: valueWidth)
    let chainValue = FormGridView.value(width: valueWidth)
    let certificateButton: NSButton
    let spinner = NSProgressIndicator()
    private(set) var details: CodeSignatureDetails?
    private var loadTask: Task<Void, Never>?

    init(context: PropertiesContext) {
        self.context = context
        form = FormGridView(valueWidth: Self.valueWidth)
        certificateButton = makeButton(loc("properties.signature.showCertificate"), identifier: "properties.signature.showCertificate", target: nil, action: nil)
        contentView = form
        super.init()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibleName(loc("properties.signature.checking"))
        form.addValueOnlyRow("spinner", value: spinner)
        form.addRow("signer", label: loc("properties.signature.signer"), value: signerValue)
        form.addRow("team", label: loc("properties.signature.team"), value: teamValue)
        form.addRow("identifier", label: loc("properties.signature.identifier"), value: identifierValue)
        form.addRow("timestamp", label: loc("properties.signature.timestamp"), value: timestampValue)
        form.addRow("flags", label: loc("properties.signature.flags"), value: flagsValue)
        form.addSeparator("separator.validity")
        form.addRow("validity", label: loc("properties.signature.validity"), value: validityValue)
        form.addRow("notarization", label: loc("properties.signature.notarization"), value: notarizationValue)
        form.addRow("gatekeeper", label: loc("properties.signature.gatekeeper"), value: gatekeeperValue)
        form.addRow("chain", label: loc("properties.signature.chain"), value: chainValue)
        form.addValueOnlyRow("certificate", value: certificateButton)
        certificateButton.target = self
        certificateButton.action = #selector(showCertificate(_:))
        certificateButton.isEnabled = false
        load()
    }

    isolated deinit {
        loadTask?.cancel()
    }

    private func load() {
        guard let url = model.entry?.url else { return }
        let dataSource = context.dataSource
        spinner.startAnimation(nil)
        loadTask = Task { [weak self] in
            let details = await dataSource.signatureDetails(of: url)
            guard !Task.isCancelled, let self else { return }
            self.spinner.stopAnimation(nil)
            self.details = details
            self.show(details)
            self.context.contentDidLoad()
        }
    }

    /// The load in flight (tests).
    var pendingLoad: Task<Void, Never>? { loadTask }

    func show(_ details: CodeSignatureDetails) {
        let formatter = context.environment.formatter
        switch details.signature {
        case .signed(let signer, _, _, _): signerValue.stringValue = signer
        case .adHoc: signerValue.stringValue = loc("properties.signature.adHoc")
        case .unsigned: signerValue.stringValue = loc("properties.signature.unsigned")
        case .invalid(let reason): signerValue.stringValue = reason
        }
        teamValue.stringValue = details.teamIdentifier ?? ""
        identifierValue.stringValue = details.identifier ?? ""
        if let timestamp = details.timestamp {
            let date = DateFormatterStyle.propertiesString(from: timestamp, locale: formatter.locale, timeZone: formatter.timeZone)
            timestampValue.stringValue = details.isTimestampTrusted ? date : loc("properties.signature.claimedTime \(date)")
        } else {
            timestampValue.stringValue = ""
        }
        var flags: [String] = []
        if details.isHardenedRuntime { flags.append(loc("properties.signature.hardenedRuntime")) }
        if details.isAdHoc { flags.append(loc("properties.signature.adHocFlag")) }
        flagsValue.stringValue = flags.joined(separator: ", ")
        validityValue.stringValue = details.validityText
        switch details.isNotarized {
        case true?: notarizationValue.stringValue = loc("properties.signature.notarized")
        case false?: notarizationValue.stringValue = loc("properties.signature.notNotarized")
        case nil: notarizationValue.stringValue = ""
        }
        switch details.gatekeeper {
        case .accepted(let source): gatekeeperValue.stringValue = source.map { loc("properties.signature.acceptedSource \($0)") } ?? loc("properties.signature.accepted")
        case .rejected(let reason): gatekeeperValue.stringValue = loc("properties.signature.rejected \(reason)")
        case .notAssessed: gatekeeperValue.stringValue = loc("properties.signature.notAssessed")
        }
        chainValue.stringValue = details.certificateSummaries.joined(separator: "\n")
        for (row, value) in [("team", teamValue), ("identifier", identifierValue), ("timestamp", timestampValue), ("flags", flagsValue),
                             ("notarization", notarizationValue), ("chain", chainValue)] {
            form.setHidden(value.stringValue.isEmpty, row: row)
        }
        certificateButton.isEnabled = !details.certificateData.isEmpty
    }

    func modelDidChange(_ change: PropertiesModel.Change) {
        if change == .identity { load() }
    }

    func commitEditing() {}

    /// [Show Certificate…]: the system certificate sheet with the chain.
    @objc private func showCertificate(_ sender: Any?) {
        guard let details, let window = model.window else { return }
        let certificates = details.certificateData.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        guard !certificates.isEmpty, let panel = SFCertificatePanel.shared() else { return }
        panel.beginSheet(for: window, modalDelegate: nil, didEnd: nil, contextInfo: nil, certificates: certificates, showGroup: true)
    }
}
