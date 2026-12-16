import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import Foundation

/// The choice made in "Replace or Skip Files".
public nonisolated enum ReplaceOrSkipChoice: String, Hashable, Sendable {
    /// Replace the files in the destination (⌘R).
    case replace
    /// Skip these files (⌘S).
    case skip
    /// Let me decide for each file / Compare info for both files (⌘L → OPS-060).
    case decide
    /// Stop the job (⎋); items already done stay.
    case stop
}

/// The answer of "Replace or Skip Files".
public nonisolated struct ReplaceOrSkipResult: Hashable, Sendable {
    /// The choice.
    public var choice: ReplaceOrSkipChoice
    /// Whether the choice also applies to later conflicts of the job ("Do this for the next N
    /// conflicts" checked, or no later conflicts known yet: Windows applies a first-level
    /// Replace or Skip to every remaining file).
    public var appliesToLaterConflicts: Bool

    /// A result.
    public init(choice: ReplaceOrSkipChoice, appliesToLaterConflicts: Bool) {
        self.choice = choice
        self.appliesToLaterConflicts = appliesToLaterConflicts
    }
}

/// "Replace or Skip Files" (OPS-059, A11Y-G013, D-41): one batched sheet per job for file
/// conflicts, never Finder's per-file alert.
///
/// - Three large choice buttons (singular or plural texts) with ⌘R / ⌘S / ⌘L; there is **no
///   default button**: ↩ does nothing; ⎋ and ⌘. choose Stop.
/// - Initial keyboard focus is on Skip (non-destructive); Tab visits Replace → Skip → Let me
///   decide → "Do this for the next N conflicts" → Stop.
/// - With one conflict the choices carry the size, date and folder of each file; the help of
///   every choice names file, size, date and source for VoiceOver.
public final class ReplaceOrSkipDialog: NSObject {
    /// The file conflicts of the batch.
    public let conflicts: [FileConflict]
    /// The window.
    public let window: DialogWindow
    /// "Replace the file(s) in the destination".
    public let replaceButton: CommandLinkButton
    /// "Skip this file" / "Skip these files".
    public let skipButton: CommandLinkButton
    /// "Compare info for both files" / "Let me decide for each file".
    public let decideButton: CommandLinkButton
    /// "Do this for the next N conflicts" (only when later conflicts are known).
    public let laterCheckbox: NSButton?
    /// Stop.
    public let stopButton: DialogButton
    /// The instruction ("The destination has 2 files with the same names").
    public let instructionLabel: NSTextField
    /// The job's headline with folder links.
    public let headerLabel: LinkLabel
    private var session: DialogSession<ReplaceOrSkipResult>?
    private var pendingResult: ReplaceOrSkipResult?
    private let environment: DialogEnvironment
    /// "?": the help topic on copying and moving (MAC-G084); `nil` without the app's help.
    public let helpButton: ContextHelpButton?

    /// The number of later conflicts of the same kind known in the job.
    public var laterConflictCount: Int { conflicts.map(\.remainingConflictsOfSameKind).max() ?? 0 }

    /// A sheet for `conflicts` (file conflicts) of `job`.
    public init(conflicts: [FileConflict], job: OperationProgress, environment: DialogEnvironment) {
        self.conflicts = conflicts
        self.environment = environment
        let formatter = environment.formatter
        let texts = Self.texts(for: conflicts, job: job, formatter: formatter)
        let width = DialogMetrics.sheetWidth - 2 * DialogMetrics.margin

        let source = ConflictTexts.sourceFolderName(of: conflicts, job: job)
        let destination = ConflictTexts.destinationFolderName(of: conflicts, job: job)
        let ranges = ConflictTexts.linkRanges(in: job.headline, source: job.sourceName, destination: job.destinationName)
        var links: [(range: NSRange, url: URL)] = []
        if environment.openFolder != nil, let first = conflicts.first {
            if let range = ranges.source, job.sourceName == source { links.append((range, first.source.deletingLastPathComponent())) }
            if let range = ranges.destination, job.destinationName == destination { links.append((range, first.destination.deletingLastPathComponent())) }
        }
        headerLabel = LinkLabel(text: job.headline, links: links, font: .systemFont(ofSize: NSFont.smallSystemFontSize), color: .secondaryLabelColor, width: width)
        headerLabel.onLink = environment.openFolder

        let title = NSTextField(labelWithString: loc("ops.conflict.title"))
        title.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 2)
        instructionLabel = NSTextField(wrappingLabelWithString: texts.instruction)
        instructionLabel.font = .systemFont(ofSize: NSFont.systemFontSize)
        instructionLabel.preferredMaxLayoutWidth = width

        replaceButton = CommandLinkButton(title: texts.replace, detail: texts.replaceDetail, symbolName: "arrow.triangle.2.circlepath",
                                          help: texts.replaceHelp, environment: environment.accessibility, width: width)
        skipButton = CommandLinkButton(title: texts.skip, detail: texts.skipDetail, symbolName: "arrow.uturn.forward",
                                       help: texts.skipHelp, environment: environment.accessibility, width: width)
        decideButton = CommandLinkButton(title: texts.decide, detail: nil, symbolName: "list.bullet.rectangle",
                                         help: texts.decideHelp, environment: environment.accessibility, width: width)
        replaceButton.setAccessibilityIdentifier(AccessibilityIdentifier.conflictChoice(.replace))
        skipButton.setAccessibilityIdentifier(AccessibilityIdentifier.conflictChoice(.skip))
        decideButton.setAccessibilityIdentifier(AccessibilityIdentifier.conflictChoice(.decide))
        DialogKeyEquivalent.command("r").apply(to: replaceButton)
        DialogKeyEquivalent.command("s").apply(to: skipButton)
        DialogKeyEquivalent.command("l").apply(to: decideButton)

        let later = conflicts.map(\.remainingConflictsOfSameKind).max() ?? 0
        if later > 0 {
            let box = NSButton(checkboxWithTitle: loc("ops.conflict.doThisForNext \(later)"), target: nil, action: nil)
            box.state = .on
            box.setAccessibilityIdentifier("conflict.doThisForNext")
            laterCheckbox = box
        } else {
            laterCheckbox = nil
        }
        stopButton = DialogButton(spec: DialogButtonSpec(id: "stop", title: loc("ops.conflict.stop"), role: .cancel), target: nil, action: nil)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        stack.addArrangedSubview(headerLabel)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(instructionLabel)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: instructionLabel)
        for button in [replaceButton, skipButton, decideButton] {
            stack.addArrangedSubview(button)
            button.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        let bottom = NSStackView()
        bottom.orientation = .horizontal
        bottom.spacing = DialogMetrics.buttonSpacing
        helpButton = ContextHelpButton.make(anchor: ContextHelp.fileOperations, environment: environment)
        if let laterCheckbox { bottom.addView(laterCheckbox, in: .leading) }
        bottom.insertHelpButton(helpButton)
        bottom.addView(stopButton, in: .trailing)
        bottom.translatesAutoresizingMaskIntoConstraints = false
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: decideButton)
        stack.addArrangedSubview(bottom)
        // At least as wide as the choices; wider when "Do this for the next … conflicts" and
        // [Stop] need it (German, the app text size: A11Y-G083).
        bottom.widthAnchor.constraint(greaterThanOrEqualToConstant: width).isActive = true
        SheetBuilder.keepInsideEdgeInsets(stack)

        window = DialogWindow(contentView: stack, title: loc("ops.conflict.title"))
        super.init()
        for button in [replaceButton, skipButton, decideButton] as [NSButton] + [stopButton] {
            button.target = self
            button.action = #selector(buttonPressed(_:))
        }
        window.cancelButton = stopButton
        window.keyHandler = { key in
            // No default button: ↩ does nothing (avoids data loss, D-41).
            key == .defaultAction
        }
        window.autorecalculatesKeyViewLoop = true
        window.initialFirstResponder = skipButton
        window.setContentSize(stack.fittingSize)
    }

    /// The texts of the sheet (pure; tested in both languages).
    public struct Texts: Hashable, Sendable {
        public var instruction: String
        public var replace: String
        public var skip: String
        public var decide: String
        public var replaceDetail: String?
        public var skipDetail: String?
        public var replaceHelp: String
        public var skipHelp: String
        public var decideHelp: String
    }

    /// The singular or plural texts for `conflicts`.
    public static func texts(for conflicts: [FileConflict], job: OperationProgress, formatter: DialogFormatter) -> Texts {
        let source = ConflictTexts.sourceFolderName(of: conflicts, job: job)
        let destination = ConflictTexts.destinationFolderName(of: conflicts, job: job)
        if conflicts.count == 1, let conflict = conflicts.first {
            return Texts(
                instruction: loc("ops.conflict.instruction.one \(conflict.sourceName)"),
                replace: loc("ops.conflict.replace.one"),
                skip: loc("ops.conflict.skip.one"),
                decide: loc("ops.conflict.compare"),
                replaceDetail: ConflictTexts.detail(size: conflict.sourceSize, date: conflict.sourceDateModified, folder: source, isIncoming: true, formatter: formatter),
                skipDetail: ConflictTexts.detail(size: conflict.destinationSize, date: conflict.destinationDateModified, folder: destination,
                                                 isIncoming: false, formatter: formatter),
                replaceHelp: ConflictTexts.spokenDetail(name: conflict.sourceName, size: conflict.sourceSize, date: conflict.sourceDateModified,
                                                        folder: source, isIncoming: true, formatter: formatter),
                skipHelp: ConflictTexts.spokenDetail(name: conflict.sourceName, size: conflict.destinationSize, date: conflict.destinationDateModified,
                                                     folder: destination, isIncoming: false, formatter: formatter),
                decideHelp: loc("ops.conflict.compare.help")
            )
        }
        let count = conflicts.count
        return Texts(
            instruction: loc("ops.conflict.instruction.many \(count)"),
            replace: loc("ops.conflict.replace.many"),
            skip: loc("ops.conflict.skip.many"),
            decide: loc("ops.conflict.decide"),
            replaceDetail: nil,
            skipDetail: nil,
            replaceHelp: loc("ops.conflict.replace.help \(count) \(source)"),
            skipHelp: loc("ops.conflict.skip.help \(count) \(destination)"),
            decideHelp: loc("ops.conflict.decide.help")
        )
    }

    /// What VoiceOver hears on appearance: "Replace or Skip Files, The destination …".
    public var announcement: String { loc("ops.conflict.title") + ", " + instructionLabel.stringValue } // lint:allow announcement: the dialog title, then the complete instruction

    /// Presents the sheet; task cancellation answers Stop.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> ReplaceOrSkipResult {
        if let pendingResult { return pendingResult }
        let session = DialogSession<ReplaceOrSkipResult>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.environment.announce(self.announcement, .medium)
        }
        return await session.run(cancelResult: ReplaceOrSkipResult(choice: .stop, appliesToLaterConflicts: false))
    }

    /// Chooses as the user would.
    public func choose(_ choice: ReplaceOrSkipChoice) {
        let applies = laterCheckbox.map { $0.state == .on } ?? true
        let result = ReplaceOrSkipResult(choice: choice, appliesToLaterConflicts: (choice == .replace || choice == .skip) && applies)
        if let session {
            session.finish(result)
        } else {
            pendingResult = result
        }
    }

    @objc private func buttonPressed(_ sender: NSButton) {
        switch sender {
        case replaceButton: choose(.replace)
        case skipButton: choose(.skip)
        case decideButton: choose(.decide)
        default: choose(.stop)
        }
    }
}
