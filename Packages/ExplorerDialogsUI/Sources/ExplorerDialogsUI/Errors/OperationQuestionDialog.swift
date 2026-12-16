import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// A question of a running job (locked items OPS-081, items that can't go to the Trash OPS-078,
/// busy sources OPS-G016/OPS-G017, invalid names OPS-073/DEV-055, lost properties OPS-054,
/// "File Changed While Copying" OPS-G015, cloud warnings MAC-G041…MAC-G044, disconnected and
/// failing devices OPS-G032/OPS-G033, aliases on the Desktop OPS-101, undo of changed items
/// OPS-109). ExplorerOperations' `OperationQuestion` provides texts, buttons, the default and
/// the check boxes; this dialog lays them out in the "Interrupted Action" layout.
///
/// - The default choice has ↩; ⎋ and ⌘. choose Cancel, else Stop. Questions without either
///   (OPS-G015: Try Again / Skip / Keep Copy) cancel the job with ⎋ through ``cancelJob`` and
///   answer with the safe choice.
/// - "Open Disk Utility" opens Disk Utility and keeps the question open (the job stays paused).
/// - "Do this for all current items" or "Don't ask again" appear where the question offers them;
///   "Don't ask again" turns `files.iCloud.warnBeforeRemoving` off (MAC-G040).
public final class OperationQuestionDialog {
    /// The question.
    public let question: OperationQuestion
    /// The sheet.
    public let sheet: DecisionSheet
    /// Cancels the job of the question (⎋ in questions without Cancel or Stop).
    public var cancelJob: (() -> Void)?
    private let environment: DialogEnvironment

    /// A dialog for `question` of `job`.
    public init(question: OperationQuestion, job: OperationProgress, environment: DialogEnvironment) {
        self.question = question
        self.environment = environment
        sheet = DecisionSheet(content: Self.content(for: question, job: job), environment: environment)
        sheet.onAuxiliary = { [weak self] id in
            if id == OperationChoice.openDiskUtility.rawValue { self?.environment.systemActions.openDiskUtility() }
        }
        sheet.onUnhandledEscape = { [weak self] in
            guard let self else { return nil }
            self.cancelJob?()
            return DecisionSheetResult(buttonID: self.question.safeChoice.rawValue)
        }
    }

    /// The choice pressed by ⎋: Cancel, else Stop, else none.
    static func escapeChoice(of question: OperationQuestion) -> OperationChoice? {
        [.cancel, .stop].first { question.choices.contains($0) }
    }

    /// The sheet content of a question (pure; tested without windows).
    public static func content(for question: OperationQuestion, job: OperationProgress) -> DecisionSheetContent {
        let escape = escapeChoice(of: question)
        let buttons = question.choices.map { choice -> DialogButtonSpec in
            let role: DialogButtonRole
            if choice == question.defaultChoice {
                role = .default
            } else if choice == escape {
                role = .cancel
            } else if choice == .openDiskUtility {
                role = .auxiliary
            } else if question.isDestructive(choice) {
                role = .destructive
            } else {
                role = .normal
            }
            // Provider alerts (MAC-G045) keep their own labels: [Continue] or the provider's
            // label, [Cancel] or the provider's label, a single [OK] when the rule blocks.
            return DialogButtonSpec(id: choice.rawValue, title: question.title(for: choice), role: role)
        }
        var checkbox: String?
        if question.offersApplyToAll {
            checkbox = loc("dialog.applyToAll")
        } else if question.offersSuppression {
            checkbox = loc("dialog.dontAskAgain")
        }
        let item = question.items.count == 1 ? question.items.first.map { ItemSummary(url: $0) } : nil
        return DecisionSheetContent(
            header: job.headline,
            title: question.title,
            message: question.message,
            informativeText: question.informativeText,
            item: item,
            buttons: buttons,
            escapeButtonID: escape?.rawValue,
            checkboxTitle: checkbox,
            isError: false
        )
    }

    /// Presents the sheet; task cancellation answers with the safe choice.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> OperationAnswer {
        let cancel = DecisionSheetResult(buttonID: question.safeChoice.rawValue)
        let result = await sheet.run(host: host, placement: placement, cancelResult: cancel)
        let answer = Self.answer(for: result, question: question)
        if answer.suppressesFutureWarnings {
            // "Don't ask again" of the iCloud warnings turns the warning off (MAC-G040).
            environment.setBool(AppSettings.Keys.filesICloudWarnBeforeRemoving, false)
        }
        return answer
    }

    /// The answer for a sheet result (pure).
    public static func answer(for result: DecisionSheetResult, question: OperationQuestion) -> OperationAnswer {
        let choice = OperationChoice(rawValue: result.buttonID) ?? question.safeChoice
        let applies = question.offersApplyToAll && result.isCheckboxOn
        let suppresses = question.offersSuppression && result.isCheckboxOn && choice != .cancel
        return OperationAnswer(choice, appliesToAll: applies, suppressesFutureWarnings: suppresses)
    }
}
