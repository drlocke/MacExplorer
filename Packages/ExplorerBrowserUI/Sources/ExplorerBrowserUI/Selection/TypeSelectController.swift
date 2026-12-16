import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// Type-ahead in the item list (NAV-093, VIEW-187, A11Y-G025, A11Y-G112, MENUS-G11).
///
/// The item view feeds composed text from its text-input client (`insertText`), so dead keys
/// and Option characters arrive composed (German ⌥L = "@") and nothing is typed while marked
/// text exists. Matching is the Model's (``SelectionModel/typeAhead(_:)``, Core's
/// `TypeSelectMatcher`: display order, the first item for a new prefix, cycling on a repeated
/// letter, case and diacritics ignored, collapsed groups skipped). This controller adds the
/// view rules: the buffer timeout of A11Y-G112, auto-repeated keys ignored, ":" typed as "/"
/// (NAV-G006), the "type into the search box" mode (SRCH-006), scrolling the match into view
/// and the no-match feedback.
@MainActor
final class TypeSelectController {
    private unowned let context: BrowserContext
    /// The prefix typed so far (the Model keeps its own matching state; this copy names the
    /// prefix in the no-match message).
    private(set) var buffer = ""
    private var lastKeyTime: TimeInterval?
    /// The clock: the model's scheduler, so the buffer and the Model's matcher agree.
    var now: () -> TimeInterval

    init(context: BrowserContext) {
        self.context = context
        let scheduler = context.app.scheduler
        now = { scheduler.now }
    }

    /// The buffer timeout (A11Y-G112).
    var timeout: TimeInterval {
        context.environment.timing.typeAheadTimeout(settings: context.settings, environment: context.environment.accessibility)
    }

    /// Whether a prefix is being typed (Space then extends it instead of opening Quick Look).
    var isTyping: Bool {
        guard let lastKeyTime, !buffer.isEmpty else { return false }
        return now() - lastKeyTime < timeout
    }

    /// Handles typed text; returns whether it was consumed.
    @discardableResult
    func handle(text rawText: String, isRepeat: Bool = false) -> Bool {
        guard !rawText.isEmpty else { return false }
        // Held keys never advance type-ahead (A11Y-G112).
        if isRepeat { return true }
        if context.setting(AppSettings.Keys.viewTypingInList) == .typeIntoSearchBox, let chrome = context.tab.window?.chrome {
            chrome.focusSearchField(query: rawText)
            return true
        }
        let text = rawText.replacingOccurrences(of: ":", with: "/")
        let time = now()
        if let lastKeyTime, time - lastKeyTime < timeout { buffer += text } else { buffer = text }
        lastKeyTime = time
        context.tab.selection.typeAheadDelay = timeout
        context.infoTips.hide()
        context.selection.cancelPendingRename()
        guard let match = context.tab.selection.typeAhead(text) else {
            reportNoMatch()
            return true
        }
        context.surface?.focusedGroupID = nil
        context.surface?.showsKeyboardFocus = true
        context.surface?.selectionDidChange()
        context.surface?.scroll(toVisible: .item(match), position: .minimal)
        return true
    }

    /// "No item starts with “xyz”" in the status bar for 2 s and as a low-priority announcement,
    /// without a beep (A11Y-G025).
    private func reportNoMatch() {
        let message = Self.noMatchText(buffer)
        context.app.feedback.report(message, category: .feedback, kind: .information, windowID: context.tab.window?.id, beep: false, priority: .low)
    }

    /// The no-match text.
    static func noMatchText(_ prefix: String) -> String {
        loc("typeAhead.noMatch \(prefix)")
    }

    /// Ends the current prefix (focus left the list, a click).
    func reset() {
        buffer = ""
        lastKeyTime = nil
    }
}
