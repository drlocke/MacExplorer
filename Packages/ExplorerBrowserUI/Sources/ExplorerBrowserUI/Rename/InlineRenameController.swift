import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// A view that can show the inline rename editor over an item's name (the Details name cell, the
/// label of an icon-grid item).
@MainActor
protocol RenameEditorHost: AnyObject {
    /// Places `field` over the name label (the label is hidden while it edits).
    func showRenameEditor(_ field: FileNameTextField)
    /// Removes the editor and shows the label again.
    func hideRenameEditor(_ field: FileNameTextField)
}

/// The inline rename editor of the item views (OPS-083 … OPS-085, A11Y-G026, OPS-G001).
///
/// The Model's ``RenameCoordinator`` owns the session (stem selection, validation, questions,
/// conflicts, multi-item names, ⇥/⇧⇥ continuation); this controller shows Design's
/// ``FileNameTextField`` (the verbatim field editor that refuses characters the volume rejects)
/// in the layout's rename host, reports the end of editing back and announces the result:
/// "Renamed to report-final.pdf" (medium), "Rename cancelled" (low), the validation message
/// (high, in the balloon that stays open until the next valid key or ⎋, A11Y-G065).
@MainActor
final class InlineRenameController: NSObject, FileNameTextFieldDelegate {
    private unowned let context: BrowserContext
    /// The editor while a rename runs.
    private(set) var field: FileNameTextField?
    /// The item being edited.
    private(set) var itemID: ItemID?
    private weak var host: (any RenameEditorHost)?
    private var isCommitting = false
    /// The announcements the controller made (tests).
    private(set) var lastAnnouncement: String?

    /// How long the validation balloon stays open: until the next valid key or ⎋, not a few
    /// seconds like Windows (A11Y-G026, A11Y-G065).
    static let balloonDuration: Duration = .seconds(24 * 60 * 60)

    init(context: BrowserContext) {
        self.context = context
    }

    /// Whether an editor is open.
    var isEditing: Bool { field != nil }

    // MARK: Starting and ending

    /// Shows the editor for the coordinator's session (``BrowserViewControlling/beginRename(of:)``).
    @discardableResult
    func begin(itemID: ItemID, host: (any RenameEditorHost)?) -> Bool {
        guard let session = context.tab.rename.session, session.itemID == itemID, let host else { return false }
        if let field, self.itemID == itemID, field.currentEditor() != nil { return true }
        removeEditor()
        let field = FileNameTextField(frame: .zero)
        field.fileNameDelegate = self
        field.nameRules = session.rules
        field.balloon.displayDuration = Self.balloonDuration
        // The refusal balloon's text follows the app's text size (A11Y-G081, A11Y-G083).
        field.balloon.typography = context.environment.typography
        let app = context.app
        let tab = context.tab
        field.balloon.announce = { message in
            app.announcements.announce(Announcement(category: .feedback, key: "rename.\(tab.id.uuidString)", text: message, priority: .high,
                                                    scope: tab.window.map { .tab(windowID: $0.id, tabID: tab.id) } ?? .global))
        }
        field.font = context.environment.typography.itemNameFont(for: .details, textSizePerLayout: context.setting(AppSettings.Keys.viewTextSizePerLayout))
        field.setAccessibilityLabel(loc("rename.field.accessibilityLabel"))
        self.field = field
        self.itemID = itemID
        self.host = host
        host.showRenameEditor(field)
        let text = session.initialText
        let selection = Range(session.selectedRange, in: text) ?? text.startIndex..<text.endIndex
        field.beginEditing(name: text, selecting: selection)
        context.infoTips.hide()
        return true
    }

    /// Closes the editor (``BrowserViewControlling/endRename()``: the coordinator committed or
    /// cancelled).
    func end() {
        guard !isCommitting else { return }
        removeEditor()
    }

    private func removeEditor() {
        guard let field else { return }
        let hadFocus = field.currentEditor() != nil
        field.fileNameDelegate = nil
        field.balloon.close()
        host?.hideRenameEditor(field)
        self.field = nil
        itemID = nil
        host = nil
        if hadFocus, let view = context.surface?.itemView { view.window?.makeFirstResponder(view) }
    }

    // MARK: FileNameTextFieldDelegate

    func fileNameTextField(_ field: FileNameTextField, didEndEditing name: String, with end: FileNameEditEnd) {
        guard field === self.field else { return }
        switch end {
        case .cancel:
            announce(loc("rename.cancelled"), priority: .low)
            context.tab.rename.cancel()
            removeEditor()
        case .commit, .commitAndMoveNext, .commitAndMovePrevious:
            let continuation: RenameContinuation = switch end {
            case .commitAndMoveNext: .next
            case .commitAndMovePrevious: .previous
            default: .end
            }
            commit(name, continuation: continuation, field: field)
        }
    }

    private func commit(_ name: String, continuation: RenameContinuation, field: FileNameTextField) {
        guard let session = context.tab.rename.session else {
            removeEditor()
            return
        }
        let original = session.originalName
        let finalName = context.tab.rename.fullName(for: name, session: session)
        isCommitting = true
        Task {
            let result = await self.context.tab.rename.commit(name, then: continuation)
            self.isCommitting = false
            switch result {
            case .done:
                if finalName.trimmingCharacters(in: .whitespaces) != original, !finalName.trimmingCharacters(in: .whitespaces).isEmpty {
                    self.announce(loc("rename.renamedTo \(finalName)"), priority: .medium)
                }
                // The coordinator ended this editor; a ⇥ continuation may have opened the next one.
                if self.field === field, self.context.tab.rename.session?.itemID != session.itemID { self.removeEditor() }
                if self.field === field, self.context.tab.rename.session == nil { self.removeEditor() }
            case .invalid(let message):
                self.reopen(field, text: name, selectingAll: false)
                field.balloon.show(message, below: field)
            case .returnToEditor:
                self.reopen(field, text: name, selectingAll: true)
            }
        }
    }

    private func reopen(_ field: FileNameTextField, text: String, selectingAll: Bool) {
        guard self.field === field else { return }
        let range = selectingAll ? text.startIndex..<text.endIndex : FileNameTextField.stemRange(of: text)
        field.beginEditing(name: text, selecting: range)
    }

    private func announce(_ text: String, priority: AnnouncementPriority) {
        lastAnnouncement = text
        context.announce(text, category: .feedback, priority: priority, key: "rename.\(context.tab.id.uuidString)")
    }
}
