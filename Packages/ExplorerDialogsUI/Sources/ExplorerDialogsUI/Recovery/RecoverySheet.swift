import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import Foundation

/// The "Interrupted Operations" sheet at relaunch (OPS-G010, OPS-G012): "MacExplorer quit while
/// 2 file operations were running.", one line per job ("Copying 120 items from “Downloads” to
/// “Backup”: 80 of 120 copied.") with that job's buttons — [Finish Move] [Undo Move] [Decide
/// Later] for moves, [Resume Copy] [Keep Partial Copy] [Delete Partial Copy] for copies,
/// [Show] [OK] for Trash, delete and rename reports — and [Close].
///
/// A button decides its job (the row then shows the choice); [Close] leaves the undecided jobs
/// for the next launch (Decide Later). The sheet answers the decisions; the caller carries them
/// out with `OperationRecovery` (a resumed copy runs as a normal job).
public final class RecoverySheet: NSObject {
    /// The jobs.
    public let operations: [InterruptedOperation]
    /// The window.
    public let window: DialogWindow
    /// The buttons of each job, by job and action.
    public private(set) var actionButtons: [UUID: [RecoveryAction: NSButton]] = [:]
    /// The line under each decided job ("Resume Copy").
    public private(set) var choiceLabels: [UUID: NSTextField] = [:]
    /// [Close].
    public let closeButton: DialogButton
    /// The decisions so far.
    public private(set) var decisions: [UUID: RecoveryAction] = [:]
    private var session: DialogSession<[UUID: RecoveryAction]>?

    /// A sheet for the interrupted jobs of a launch scan.
    public init(report: RecoveryReport) {
        let operations = report.interrupted
        self.operations = operations
        let width: CGFloat = 520
        closeButton = DialogButton(spec: DialogButtonSpec(id: "close", title: loc("ops.recovery.close"), role: .default), target: nil, action: nil)
        let message = FormGridView.note(report.message, width: width)
        message.textColor = .labelColor
        var views: [NSView] = [FormGridView.heading(RecoveryReport.title), message]
        var buttonsByJob: [UUID: [RecoveryAction: NSButton]] = [:]
        var labels: [UUID: NSTextField] = [:]
        for operation in operations {
            let line = FormGridView.note(operation.summaryLine, width: width)
            line.textColor = .labelColor
            line.setAccessibilityIdentifier("recovery.line.\(operation.id.uuidString)")
            var buttons: [NSButton] = []
            var byAction: [RecoveryAction: NSButton] = [:]
            for action in operation.actions {
                let button = makeButton(action.title, identifier: "recovery.\(action.rawValue).\(operation.id.uuidString)", target: nil, action: nil)
                button.setAccessibilityHelp(operation.summaryLine)
                buttons.append(button)
                byAction[action] = button
            }
            let choice = FormGridView.note("", width: width)
            choice.isHidden = true
            choice.setAccessibilityIdentifier("recovery.choice.\(operation.id.uuidString)")
            buttonsByJob[operation.id] = byAction
            labels[operation.id] = choice
            let group = FormGridView.column([line, FormGridView.row(buttons), choice], spacing: 6)
            group.setAccessibilityElement(true)
            group.setAccessibilityRole(.group)
            group.setAccessibleName(operation.summaryLine)
            views.append(group)
        }
        views.append(SheetBuilder.buttonRow([closeButton], width: width))
        let content = SheetBuilder.content(views)
        window = SheetBuilder.window(content: content, title: RecoveryReport.title, cancelButton: closeButton, initialFirstResponder: nil)
        actionButtons = buttonsByJob
        choiceLabels = labels
        super.init()
        for (id, buttons) in actionButtons {
            for (action, button) in buttons {
                button.target = self
                button.action = #selector(actionPressed(_:))
                button.identifier = NSUserInterfaceItemIdentifier("\(id.uuidString)|\(action.rawValue)")
            }
        }
        closeButton.target = self
        closeButton.action = #selector(closePressed(_:))
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet; the decisions when closed (undecided jobs are left for later).
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> [UUID: RecoveryAction] {
        let session = DialogSession<[UUID: RecoveryAction]>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: decisions)
    }

    /// Decides a job (a button of its row).
    public func decide(_ action: RecoveryAction, for id: UUID) {
        guard operations.contains(where: { $0.id == id && $0.actions.contains(action) }) else { return }
        decisions[id] = action
        for button in actionButtons[id].map({ Array($0.values) }) ?? [] { button.isEnabled = false }
        if let label = choiceLabels[id] {
            label.stringValue = loc("ops.recovery.chosen \(action.title)")
            label.isHidden = false
        }
        SheetBuilder.fitToContent(window)
        if decisions.count == operations.count { session?.finish(decisions) }
    }

    @objc private func actionPressed(_ sender: NSButton) {
        guard let parts = sender.identifier?.rawValue.split(separator: "|"), parts.count == 2, let id = UUID(uuidString: String(parts[0])),
              let action = RecoveryAction(rawValue: String(parts[1])) else { return }
        decide(action, for: id)
    }

    @objc private func closePressed(_ sender: Any?) {
        session?.finish(decisions)
    }
}

/// Runs the recovery sheet for the composition root's launch scan (OPS-G010).
public final class RecoveryDialogs {
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows.
    public let placement: DialogPlacementResolver
    /// The sheet shown last (tests).
    public private(set) var currentSheet: RecoverySheet?

    /// A runner.
    public init(environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver) {
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    /// The "Interrupted Operations" sheet on the frontmost browser window (`anchor`); the
    /// decisions per job. Nothing is shown for a report without interrupted jobs.
    public func showRecovery(_ report: RecoveryReport, anchor: DialogAnchor) async -> [UUID: RecoveryAction] {
        guard !report.interrupted.isEmpty else { return [:] }
        let sheet = RecoverySheet(report: report)
        currentSheet = sheet
        environment.announce(report.message, .high)
        return await sheet.run(host: host, placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
    }
}
