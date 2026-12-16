import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

extension PropertiesContext {
    /// A command context for the window's item (Check…, Clean Up…, Disconnect): the item is the
    /// clicked item of the browser tab the command runs in.
    func commandContext(for item: FileItem, targetKind: ContextMenuLayout.TargetKind) -> CommandContext {
        let tab = commandTab
        return CommandContext(app: model.app, window: tab?.window, tab: tab, surface: .dialog, targetKind: targetKind, clickedItem: item, items: [item])
    }

    /// The target kind of a volume's commands.
    static func targetKind(of volume: VolumeRecord) -> ContextMenuLayout.TargetKind {
        if volume.isNetworkVolume { return .networkVolume }
        if volume.isDiskImage { return .diskImage }
        return volume.isInternal ? .internalVolume : .removableVolume
    }

    /// Whether a command can run for an item right now (a handler exists and enables it).
    func canPerform(_ command: CommandID, on item: FileItem, targetKind: ContextMenuLayout.TargetKind) -> Bool {
        model.app.dispatcher.isEnabled(command, in: commandContext(for: item, targetKind: targetKind))
    }

    /// Performs a command for an item; a command that cannot run is reported with its message
    /// (A11Y-G121).
    @discardableResult
    func perform(_ command: CommandID, on item: FileItem, targetKind: ContextMenuLayout.TargetKind) async -> CommandResult {
        let result = await model.app.dispatcher.perform(command, in: commandContext(for: item, targetKind: targetKind))
        reportIfRefused(result)
        return result
    }

    /// Reports a command result that did not run.
    func reportIfRefused(_ result: CommandResult) {
        if let message = DialogFeedback.message(for: result) { environment.reportRefusal(message) }
    }
}

/// Properties ▸ Tools of a local volume (PANE-147, PANE-148, DEV-019, DEV-020): "Error checking"
/// with [Check…] (`drive.firstAid`: First Aid verifies the volume and offers Repair) and [Open
/// Disk Utility], and in place of Windows' Optimize and defragment the note "macOS optimizes
/// drives automatically." with the disk's media type and TRIM support.
final class VolumeToolsTab: NSObject, PropertiesTabContent {
    let tabID = PropertiesTabID.tools
    var title: String { loc("properties.tab.tools") }
    let contentView: NSView
    var preferredFirstResponder: NSView? { checkButton.isEnabled ? checkButton : diskUtilityButton }
    let context: PropertiesContext
    var model: PropertiesModel { context.model }

    let checkButton: NSButton
    let diskUtilityButton: NSButton
    let startupNote = FormGridView.note(loc("properties.tools.startupNote"), width: 380)
    let form = FormGridView(valueWidth: 240)
    let mediaTypeValue = FormGridView.value(width: 240)
    let trimValue = FormGridView.value(width: 240)
    /// The disks, `nil` while loading.
    private(set) var disks: [VolumeDiskFacts]?
    private var loadTask: Task<Void, Never>?

    init(context: PropertiesContext) {
        self.context = context
        checkButton = makeButton(loc("properties.tools.check"), identifier: "properties.tools.check", target: nil, action: nil,
                                 help: loc("properties.tools.checkHelp"))
        diskUtilityButton = makeButton(loc("properties.tools.openDiskUtility"), identifier: "properties.tools.diskUtility", target: nil, action: nil)
        let checkHeading = FormGridView.heading(loc("properties.tools.errorChecking"))
        let checkText = FormGridView.note(loc("properties.tools.errorCheckingText"), width: 380)
        let checkButtons = FormGridView.row([checkButton, diskUtilityButton])
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.widthAnchor.constraint(equalToConstant: 380).isActive = true
        let optimizeHeading = FormGridView.heading(loc("properties.tools.optimize"))
        let optimizeText = FormGridView.note(loc("properties.tools.optimizeText"), width: 380)
        form.addRow("mediaType", label: loc("properties.tools.mediaType"), value: mediaTypeValue)
        form.addRow("trim", label: loc("properties.tools.trim"), value: trimValue)
        let stack = NSStackView(views: [checkHeading, checkText, checkButtons, startupNote, separator, optimizeHeading, optimizeText, form])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: startupNote)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: separator)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView = stack
        super.init()
        checkButton.target = self
        checkButton.action = #selector(checkPressed(_:))
        diskUtilityButton.target = self
        diskUtilityButton.action = #selector(openDiskUtility(_:))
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
        loadTask = Task { [weak self] in
            guard let context = self?.context else { return }
            let disks = await context.volumeDisks()
            guard !Task.isCancelled, let self else { return }
            self.disks = disks
            self.refresh()
            self.context.contentDidLoad()
        }
    }

    func modelDidChange(_ change: PropertiesModel.Change) {
        switch change {
        case .entries, .identity, .applying: refresh()
        case .changes, .sizes: break
        }
    }

    func commitEditing() {}

    func refresh() {
        let volume = model.entry?.volume
        startupNote.isHidden = volume?.isStartupVolume != true
        if let item = model.entry?.item, let volume {
            checkButton.isEnabled = model.canApply && context.canPerform(.driveFirstAid, on: item, targetKind: PropertiesContext.targetKind(of: volume))
        } else {
            checkButton.isEnabled = false
        }
        guard let disks else {
            mediaTypeValue.stringValue = loc("properties.tools.loading")
            form.setHidden(true, row: "trim")
            return
        }
        let disk = disks.first
        mediaTypeValue.stringValue = (disk?.mediaType ?? .unknown).localizedTitle
        if let trim = disk?.supportsTRIM {
            trimValue.stringValue = trim ? loc("properties.value.yes") : loc("properties.value.no")
            form.setHidden(false, row: "trim")
        } else {
            form.setHidden(true, row: "trim")
        }
    }

    /// Check…: First Aid for the volume (`drive.firstAid`).
    @objc func checkPressed(_ sender: Any?) {
        guard let item = model.entry?.item, let volume = model.entry?.volume else { return }
        Task { await context.perform(.driveFirstAid, on: item, targetKind: PropertiesContext.targetKind(of: volume)) }
    }

    @objc private func openDiskUtility(_ sender: Any?) {
        context.environment.systemActions.openDiskUtility()
    }
}

extension VolumeDiskFacts.MediaType {
    /// "Solid-state drive (SSD)", "Hard disk drive (HDD)", "Disk image" …
    var localizedTitle: String {
        switch self {
        case .solidState: loc("properties.disk.type.solidState")
        case .hardDisk: loc("properties.disk.type.hardDisk")
        case .diskImage: loc("properties.disk.type.diskImage")
        case .optical: loc("properties.disk.type.optical")
        case .unknown: loc("properties.disk.type.unknown")
        }
    }
}
