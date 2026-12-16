import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// What one row of the File Operations window shows (OPS-041, OPS-042, OPS-044, OPS-047,
/// OPS-052, OPS-G024, OPS-G034, A11Y-G012). Pure value, computed from the model's
/// `OperationJobState` with the current settings.
public nonisolated struct FileOperationRow: Hashable, Sendable, Identifiable {
    /// The colour of the progress bar (OPS-052): accent while running, orange when paused, red
    /// while the job waits for a decision or failed, orange when items it copied into a cloud
    /// folder could not be uploaded (OPS-G025), neutral for waiting and finished rows.
    public enum Tint: String, Hashable, Sendable, CaseIterable {
        case accent
        case paused
        case attention
        /// A finished job whose items could not be uploaded afterwards (OPS-G025).
        case uploadFailed
        case neutral
    }

    /// The job.
    public var id: UUID
    /// The job kind.
    public var kind: FileOperationKind
    /// "Copying 3 items from “A” to “B”".
    public var headline: String
    /// "45% complete", "Discovering items…", "Paused – 45% complete", "Waiting…".
    public var statusText: String
    /// The progress 0…1, `nil` while unknown (indeterminate bar).
    public var fraction: Double?
    /// The bar colour.
    public var tint: Tint
    /// "Name: report.pdf".
    public var currentItemText: String?
    /// "Now copying: report.pdf" (VoiceOver label of the current item).
    public var currentItemAccessibilityText: String?
    /// "Time remaining: About 2 minutes".
    public var timeRemainingText: String?
    /// "Items remaining: 42 (3.20 GB)".
    public var itemsRemainingText: String?
    /// "Speed: 12.3 MB/s".
    public var speedText: String?
    /// The speed graph (percent → bytes per second).
    public var speedSamples: [OperationProgress.SpeedSample]
    /// The current speed (the graph's horizontal line).
    public var bytesPerSecond: Double?
    /// Pause is offered.
    public var canPause: Bool
    /// Resume is offered.
    public var canResume: Bool
    /// Cancel is offered.
    public var canCancel: Bool
    /// Start Now is offered (waiting for admission, OPS-047).
    public var canStartNow: Bool
    /// A sheet of the job waits for the user.
    public var isWaitingForUser: Bool
    /// The job ended.
    public var isFinished: Bool
    /// A cancelled copy that can be resumed: its row offers [Resume] (OPS-G012, OPS-044).
    public var canResumeCopy: Bool = false
    /// "Pause copying to “Downloads”".
    public var pauseHelp: String
    /// "Resume copying to “Downloads”".
    public var resumeHelp: String
    /// "Cancel copying to “Downloads”".
    public var cancelHelp: String
    /// The full VoiceOver value ("45 percent, about 2 minutes remaining, 34 megabytes per
    /// second"; "Paused, 45 percent").
    public var accessibilityValue: String
    /// The whole percent for the accessibility throttle.
    public var percent: Int?
    /// The summary of a finished row (OPS-G034).
    public var summary: OperationSummary?
    /// The folder the job writes into (link target of the destination name).
    public var destinationFolder: URL?
    /// The folder the job reads from (link target of the source name, OPS-041).
    public var sourceFolder: URL?
    /// The error the job waits on, shown inside the row (A11Y-G012).
    public var pendingError: PendingError?

    /// An error shown in its progress row while the job waits (A11Y-G012): the warning glyph,
    /// the error text and the row's own Skip / Try Again buttons, which answer the job's error
    /// sheet.
    public struct PendingError: Hashable, Sendable {
        /// The error text ("You need permission to perform this action").
        public var text: String
        /// The buttons offered in the row (Skip, Try Again), as recovery button identifiers and titles.
        public var buttons: [Button]

        /// One row button.
        public struct Button: Hashable, Sendable {
            /// The sheet button it presses.
            public var id: String
            /// The title.
            public var title: String

            /// A button.
            public init(id: String, title: String) {
                self.id = id
                self.title = title
            }
        }

        /// An error.
        public init(text: String, buttons: [Button]) {
            self.text = text
            self.buttons = buttons
        }
    }
    /// The source and destination names (link ranges in the headline).
    public var sourceName: String?
    public var destinationName: String?
    /// A move (⎋ asks before cancelling, OPS-044).
    public var isMove: Bool

    /// The row of `state`; `sourceFolder` makes the source name a link, `pendingError` shows the
    /// error the job waits on.
    public init(state: OperationJobState, formatter: DialogFormatter, sourceFolder: URL? = nil, pendingError: PendingError? = nil) {
        let progress = state.progress
        id = state.id
        self.sourceFolder = sourceFolder
        self.pendingError = state.isFinished ? nil : pendingError
        kind = progress.kind
        headline = progress.headline
        sourceName = progress.sourceName
        destinationName = progress.destinationName
        destinationFolder = state.destinationFolder
        isFinished = state.isFinished
        isWaitingForUser = state.isWaitingForUser
        isMove = progress.kind == .move
        let phase = progress.phase
        let percentFormat = formatter.percentFormat
        let sizeFormat = formatter.sizeFormat

        if let cloud = state.cloudStatus {
            statusText = cloud.text
        } else if state.isFinished {
            statusText = progress.statusText(formatPercent: percentFormat)
        } else if let detail = state.detail {
            statusText = detail.text
        } else {
            statusText = progress.statusText(formatPercent: percentFormat)
        }
        switch phase {
        case .discovering, .waitingForAdmission, .waitingForNetwork, .waitingForVolume:
            fraction = phase == .discovering ? nil : progress.fractionCompleted
        default:
            fraction = progress.fractionCompleted
        }
        if state.isFinished {
            // A failed job is red; a finished copy whose items the provider could not upload
            // later turns orange (OPS-G025, `needsAttention` without a failure).
            tint = state.failure != nil ? .attention : (state.needsAttention ? .uploadFailed : .neutral)
        } else if state.isWaitingForUser || phase == .waitingForDecision {
            tint = .attention
        } else if phase == .paused {
            tint = .paused
        } else if phase == .running {
            tint = .accent
        } else {
            tint = .neutral
        }
        let running = !state.isFinished
        canPause = running && [.running, .discovering, .waitingForDecision].contains(phase)
        canResume = running && phase == .paused
        canCancel = running
        canStartNow = running && phase == .waitingForAdmission

        let verb = OperationAnnouncements.Verb(progress.kind)
        let destination = progress.destinationName ?? ""
        currentItemText = running ? progress.currentItemText : nil
        currentItemAccessibilityText = running ? progress.currentItemName.map { Self.nowText(verb: verb, name: $0) } : nil
        timeRemainingText = running && phase != .paused ? progress.timeRemainingText : nil
        itemsRemainingText = running ? progress.itemsRemainingText(formatSize: sizeFormat) : nil
        speedText = running && phase == .running ? progress.speedText(formatSize: sizeFormat) : nil
        speedSamples = progress.speedSamples
        bytesPerSecond = phase == .running ? progress.bytesPerSecond : nil
        pauseHelp = Self.help(.pause, verb: verb, destination: destination)
        resumeHelp = Self.help(.resume, verb: verb, destination: destination)
        cancelHelp = Self.help(.cancel, verb: verb, destination: destination)
        percent = progress.percentComplete

        accessibilityValue = Self.accessibilityValue(progress: progress, formatter: formatter, isWaitingForUser: state.isWaitingForUser,
                                                     statusText: statusText)
        summary = OperationSummary(state: state)
    }

    // MARK: Texts

    enum HelpAction { case pause, resume, cancel }

    /// "Cancel copying to “Downloads”" / „Kopieren nach „Downloads“ abbrechen“.
    static func help(_ action: HelpAction, verb: OperationAnnouncements.Verb, destination: String) -> String {
        switch (action, verb) {
        case (.pause, .copy): loc("ops.progress.pause.copy \(destination)")
        case (.pause, .move): loc("ops.progress.pause.move \(destination)")
        case (.pause, .trash): loc("ops.progress.pause.trash")
        case (.pause, .delete): loc("ops.progress.pause.delete")
        case (.pause, .compress): loc("ops.progress.pause.compress \(destination)")
        case (.pause, .extract): loc("ops.progress.pause.extract \(destination)")
        case (.pause, .restore): loc("ops.progress.pause.restore")
        case (.pause, .other): loc("ops.progress.pause.other")
        case (.resume, .copy): loc("ops.progress.resume.copy \(destination)")
        case (.resume, .move): loc("ops.progress.resume.move \(destination)")
        case (.resume, .trash): loc("ops.progress.resume.trash")
        case (.resume, .delete): loc("ops.progress.resume.delete")
        case (.resume, .compress): loc("ops.progress.resume.compress \(destination)")
        case (.resume, .extract): loc("ops.progress.resume.extract \(destination)")
        case (.resume, .restore): loc("ops.progress.resume.restore")
        case (.resume, .other): loc("ops.progress.resume.other")
        case (.cancel, .copy): loc("ops.progress.cancel.copy \(destination)")
        case (.cancel, .move): loc("ops.progress.cancel.move \(destination)")
        case (.cancel, .trash): loc("ops.progress.cancel.trash")
        case (.cancel, .delete): loc("ops.progress.cancel.delete")
        case (.cancel, .compress): loc("ops.progress.cancel.compress \(destination)")
        case (.cancel, .extract): loc("ops.progress.cancel.extract \(destination)")
        case (.cancel, .restore): loc("ops.progress.cancel.restore")
        case (.cancel, .other): loc("ops.progress.cancel.other")
        }
    }

    /// "Now copying: report.pdf" / „Wird kopiert: report.pdf“.
    static func nowText(verb: OperationAnnouncements.Verb, name: String) -> String {
        switch verb {
        case .copy: loc("accessibility.fileOperations.now.copy \(name)")
        case .move: loc("accessibility.fileOperations.now.move \(name)")
        case .trash: loc("accessibility.fileOperations.now.trash \(name)")
        case .delete: loc("accessibility.fileOperations.now.delete \(name)")
        case .compress: loc("accessibility.fileOperations.now.compress \(name)")
        case .extract: loc("accessibility.fileOperations.now.extract \(name)")
        case .restore: loc("accessibility.fileOperations.now.restore \(name)")
        case .other: loc("accessibility.fileOperations.now.other \(name)")
        }
    }

    /// The progress value description of A11Y-G012.
    static func accessibilityValue(progress: OperationProgress, formatter: DialogFormatter, isWaitingForUser: Bool, statusText: String) -> String {
        guard let percent = progress.percentComplete else { return statusText }
        let percentText = loc("accessibility.fileOperations.percent \(percent)")
        if progress.phase == .paused { return loc("accessibility.fileOperations.paused \(percentText)") }
        var parts = [percentText]
        if isWaitingForUser { parts.append(loc("accessibility.fileOperations.waitingForDecision")) }
        if let remaining = progress.estimatedTimeRemaining {
            parts.append(loc("accessibility.fileOperations.remaining \(formatter.spokenDuration(remaining))"))
        }
        if progress.phase == .running, let speed = progress.bytesPerSecond, speed.isFinite, speed > 0 {
            parts.append(loc("accessibility.fileOperations.speed \(formatter.spokenSize(Int64(speed.rounded())))"))
        }
        return parts.joined(separator: ", ")
    }
}

/// Throttles the progress value that VoiceOver sees (A11Y-G012): the value changes at most once
/// per second and only on 5-percent steps (and always for phase changes such as paused or done),
/// so the indicator's value-change notifications stay rare.
public nonisolated struct ProgressAccessibilityThrottle: Hashable, Sendable {
    /// The minimum interval between two changes.
    public static let interval: TimeInterval = 1
    /// The step in percent.
    public static let step = 5

    /// The value VoiceOver sees.
    public private(set) var value: String?
    private var percent: Int?
    private var time: TimeInterval?
    private var phaseKey: String?

    /// A throttle without a value.
    public init() {}

    /// Offers a new value; returns whether the exposed value changed (post a value-change
    /// notification then).
    public mutating func offer(value newValue: String, percent newPercent: Int?, phaseKey newPhase: String, at now: TimeInterval) -> Bool {
        defer { phaseKey = newPhase }
        guard let current = value else {
            accept(newValue, newPercent, now)
            return true
        }
        if newPhase != phaseKey || newPercent == nil || percent == nil {
            guard newValue != current else { return false }
            accept(newValue, newPercent, now)
            return true
        }
        guard let newPercent, let percent, let time else { return false }
        let steppedEnough = newPercent / Self.step != percent / Self.step || newPercent == 100
        guard steppedEnough, now - time >= Self.interval else { return false }
        accept(newValue, newPercent, now)
        return true
    }

    private mutating func accept(_ newValue: String, _ newPercent: Int?, _ now: TimeInterval) {
        value = newValue
        percent = newPercent
        time = now
    }
}
