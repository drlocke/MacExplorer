import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// How Resolve Conflicts… ended (DEV-068).
public nonisolated enum ResolveConflictsOutcome: Hashable, Sendable {
    /// Keep This Version: the chosen version is the item, the conflicts are resolved.
    case keptVersion(String)
    /// Keep Both: the other version was saved as this copy.
    case keptBoth(URL)
    /// Keep All: every conflict version was saved as a copy.
    case keptAll([URL])
    /// Cancel.
    case cancelled
}

/// The Resolve Conflicts… sheet (DEV-068, `cloud.resolveConflicts`): the current version and
/// each conflicting version with its modification date and saving computer, [Keep This Version]
/// (the selected one), [Keep Both] (a conflicting version is saved as a copy named with the
/// duplicate style), [Keep All], [Cancel]. Afterwards the conflicts are marked resolved.
public final class ResolveConflictsSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// Announcements and refusals (set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The item with conflicts.
    public let item: URL
    /// The versions: the current one first, then the conflicts, newest first.
    public private(set) var versions: [CloudFileVersion] = []
    /// The window.
    public let window: DialogWindow
    /// The explanation.
    public let explanation: NSTextField
    /// The versions.
    public let tableView = NSTableView()
    /// Errors of an action.
    public let problemLabel: NSTextField
    /// [Keep This Version].
    public let keepThisButton: DialogButton
    /// [Keep Both].
    public let keepBothButton: DialogButton
    /// [Keep All].
    public let keepAllButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private let resolver: CloudConflictResolver
    private let namingStyle: NameGenerator.Style
    private let formatter: DialogFormatter
    private var session: DialogSession<ResolveConflictsOutcome>?
    private var isWorking = false

    /// A sheet for `item`; the actions run through `resolver`.
    public init(item: URL, resolver: CloudConflictResolver, namingStyle: NameGenerator.Style, formatter: DialogFormatter) {
        self.item = item
        self.resolver = resolver
        self.namingStyle = namingStyle
        self.formatter = formatter
        let width: CGFloat = 520
        let name = FileNameCodec.displayName(of: item)
        explanation = FormGridView.note(loc("cloudConflicts.explanation \(name)"), width: width)
        explanation.textColor = .labelColor
        problemLabel = SheetBuilder.note(width: width, identifier: "cloudConflicts.problem")
        problemLabel.textColor = .systemRed
        keepThisButton = DialogButton(spec: DialogButtonSpec(id: "keepThis", title: CloudConflictResolver.keepThisVersionTitle, role: .default),
                                      target: nil, action: nil)
        keepBothButton = DialogButton(spec: DialogButtonSpec(id: "keepBoth", title: CloudConflictResolver.keepBothTitle, role: .normal),
                                      target: nil, action: nil)
        keepAllButton = DialogButton(spec: DialogButtonSpec(id: "keepAll", title: CloudConflictResolver.keepAllTitle, role: .normal),
                                     target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        for (identifier, title, columnWidth) in [("version", loc("cloudConflicts.column.version"), CGFloat(160)),
                                                 ("date", loc("cloudConflicts.column.date"), CGFloat(170)),
                                                 ("computer", loc("cloudConflicts.column.computer"), width - 350)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = columnWidth
            tableView.addTableColumn(column)
        }
        tableView.rowHeight = 22
        tableView.style = .inset
        tableView.setAccessibleName(loc("cloudConflicts.listLabel"))
        tableView.setAccessibilityIdentifier("cloudConflicts.list")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 150).isActive = true
        let title = loc("cloudConflicts.title \(name)")
        let buttons = SheetBuilder.buttonRow([cancelButton, keepAllButton, keepBothButton, keepThisButton], width: width)
        let content = SheetBuilder.content([FormGridView.heading(title), explanation, scroll, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: title, cancelButton: cancelButton, initialFirstResponder: tableView)
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        for button in [keepThisButton, keepBothButton, keepAllButton, cancelButton] {
            button.target = self
            button.action = #selector(buttonPressed(_:))
        }
        updateButtons()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Reads the versions (before the sheet appears).
    public func load() async throws {
        versions = try await resolver.versions(of: item)
        tableView.reloadData()
        if !versions.isEmpty { tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
        updateButtons()
    }

    /// Shows the sheet until an action finished or the user cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> ResolveConflictsOutcome {
        let session = DialogSession<ResolveConflictsOutcome>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.tableView)
        }
        return await session.run(cancelResult: .cancelled)
    }

    /// The selected version.
    public var selectedVersion: CloudFileVersion? {
        versions.indices.contains(tableView.selectedRow) ? versions[tableView.selectedRow] : nil
    }

    /// Selects the version with `id`.
    public func select(_ id: String) {
        guard let index = versions.firstIndex(where: { $0.id == id }) else { return }
        tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
    }

    private func updateButtons() {
        let conflicts = versions.contains { !$0.isCurrent }
        keepThisButton.isEnabled = !isWorking && selectedVersion != nil
        keepBothButton.isEnabled = !isWorking && selectedVersion.map { !$0.isCurrent } == true
        keepAllButton.isEnabled = !isWorking && conflicts
        keepBothButton.toolTip = loc("cloudConflicts.keepBoth.help")
        keepBothButton.setAccessibilityHelp(loc("cloudConflicts.keepBoth.help"))
    }

    /// The texts of a version row: kind, date, computer.
    public func texts(of version: CloudFileVersion) -> (kind: String, date: String, computer: String) {
        (version.isCurrent ? loc("cloudConflicts.current") : loc("cloudConflicts.conflicting"),
         version.modificationDate.map { formatter.date($0) } ?? "",
         version.savingComputer.map(CloudConflictResolver.savedOnText) ?? "")
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { versions.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard versions.indices.contains(row) else { return nil }
        let texts = texts(of: versions[row])
        let text: String = switch tableColumn?.identifier.rawValue {
        case "date": texts.date
        case "computer": texts.computer
        default: texts.kind
        }
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: text)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        cell.textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        cell.setAccessibleName([texts.kind, texts.date, texts.computer].filter { !$0.isEmpty }.joined(separator: ", "))
        return cell
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    // MARK: Actions

    @objc private func buttonPressed(_ sender: DialogButton) {
        Task { await perform(sender.spec.id) }
    }

    /// Runs an action ("keepThis", "keepBoth", "keepAll", "cancel") and ends the sheet.
    public func perform(_ action: String) async {
        guard !isWorking else { return }
        if action == "cancel" {
            session?.finish(.cancelled)
            return
        }
        guard let outcome = await run(action) else { return }
        feedback.announce(loc("cloudConflicts.resolved"))
        session?.finish(outcome)
    }

    private func run(_ action: String) async -> ResolveConflictsOutcome? {
        isWorking = true
        updateButtons()
        defer {
            isWorking = false
            updateButtons()
        }
        do {
            switch action {
            case "keepThis":
                guard let version = selectedVersion else { return nil }
                try await resolver.keepVersion(version.id, of: item)
                return .keptVersion(version.id)
            case "keepBoth":
                guard let version = selectedVersion, !version.isCurrent else { return nil }
                return .keptBoth(try await resolver.keepBoth(version.id, of: item, namingStyle: namingStyle))
            case "keepAll":
                return .keptAll(try await resolver.keepAll(of: item, namingStyle: namingStyle))
            default:
                return nil
            }
        } catch {
            let message = (error as? ExplorerError)?.message ?? error.localizedDescription
            problemLabel.stringValue = loc("cloudConflicts.failed \(message)")
            problemLabel.isHidden = false
            SheetBuilder.fitToContent(window)
            feedback.refuse(problemLabel.stringValue)
            return nil
        }
    }
}

/// Runs Resolve Conflicts… (DEV-068) for the cloud commands.
public final class CloudDialogs {
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows.
    public let placement: DialogPlacementResolver
    /// The sheet shown last (tests).
    public private(set) var currentConflictsSheet: ResolveConflictsSheet?

    /// A runner.
    public init(environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver) {
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    /// Resolve Conflicts… of `item` on the anchor's window. An item whose versions cannot be
    /// read reports the error and shows no sheet.
    public func resolveConflicts(of item: URL, resolver: CloudConflictResolver = CloudConflictResolver(), namingStyle: NameGenerator.Style,
                                 anchor: DialogAnchor) async -> ResolveConflictsOutcome {
        let sheet = ResolveConflictsSheet(item: item, resolver: resolver, namingStyle: namingStyle, formatter: environment.formatter)
        sheet.feedback = DialogFeedback(environment: environment)
        do {
            try await sheet.load()
        } catch {
            let message = (error as? ExplorerError)?.message ?? error.localizedDescription
            environment.reportRefusal(loc("cloudConflicts.failed \(message)"))
            return .cancelled
        }
        currentConflictsSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
    }
}
