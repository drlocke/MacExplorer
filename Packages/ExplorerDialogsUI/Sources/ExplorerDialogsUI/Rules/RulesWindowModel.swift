import AppKit
import ExplorerCore
import ExplorerModel
import Foundation
import Observation

/// The state of the Automatic Rules window (RULE-001 … RULE-012): what is selected, edits that
/// are not applied yet, the live preview and the questions the window asks.
///
/// A rule that is off is saved with every change. A rule that is on goes on with its saved form
/// until the user applies the changes, so a half-typed condition never moves a file.
@Observable
@MainActor
public final class RulesWindowModel {
    /// What the right side shows.
    public enum Selection: Hashable, Sendable {
        /// The templates of a new rule.
        case gallery
        /// What the rules did.
        case activity
        /// The editor of a rule.
        case rule(UUID)
    }

    /// The state of the preview.
    public enum PreviewState: Hashable, Sendable {
        /// Reading the folder.
        case loading
        /// The result.
        case loaded(RulePreview)
    }

    /// What the window asks and shows outside of itself.
    public struct Actions {
        /// Shows an alert on the window.
        public var ask: (AlertContent) async -> AlertResult
        /// Lets the user choose a folder.
        public var chooseFolder: (URL?) async -> URL?
        /// Lets the user choose an app.
        public var chooseApplication: () async -> URL?
        /// Lets the user choose where to save the exported rules.
        public var chooseExportFile: (String) async -> URL?
        /// Lets the user choose a file with rules.
        public var chooseImportFile: () async -> URL?
        /// Shows items in a browser window.
        public var showItems: ([URL]) -> Void
        /// Opens the guide.
        public var showHelp: () -> Void
        /// Announces something to VoiceOver.
        public var announce: (String) -> Void

        /// Actions that do nothing (previews, tests that replace some of them).
        public init() {
            ask = { AlertResult(buttonID: $0.escapeID ?? "") }
            chooseFolder = { _ in nil }
            chooseApplication = { nil }
            chooseExportFile = { _ in nil }
            chooseImportFile = { nil }
            showItems = { _ in }
            showHelp = {}
            announce = { _ in }
        }
    }

    /// The app.
    public let app: AppModel
    /// The rules.
    public var center: RulesCenter { app.rules }
    /// What the right side shows.
    public private(set) var selection: Selection
    /// The folder a new rule starts with (Create Rule for This Folder…).
    public private(set) var newRuleFolder: URL?
    /// Changes of rules that are on, not applied yet.
    public private(set) var drafts: [UUID: FileRule] = [:]
    /// The preview of the selected rule.
    public private(set) var preview: PreviewState = .loading
    /// The names of the user's shortcuts.
    public private(set) var shortcutNames: [String] = []
    /// The rule that Run Now works on.
    public private(set) var runningRule: UUID?
    /// The last result of Run Now for the selected rule.
    public private(set) var runResult: String?
    /// The questions and panels.
    @ObservationIgnored public var actions = Actions()
    /// The app text size (A11Y-G081).
    @ObservationIgnored public var textScaling: DialogTextScaler?

    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var previewedRule: FileRule?

    /// The time the preview waits for more typing.
    static let previewDelay: Duration = .milliseconds(350)

    /// A model; it starts with the first rule, or with the templates when there is none.
    public init(app: AppModel) {
        self.app = app
        selection = app.rules.rules.first.map { .rule($0.id) } ?? .gallery
        schedulePreview(delay: .zero)
    }

    // MARK: Selection

    /// Shows something on the right side.
    public func select(_ selection: Selection) {
        guard self.selection != selection else { return }
        self.selection = selection
        if selection != .gallery { newRuleFolder = nil }
        runResult = nil
        schedulePreview(delay: .zero)
    }

    /// Shows the templates for a new rule, for a folder when given.
    public func startNewRule(folder: URL? = nil) {
        select(.gallery)
        newRuleFolder = folder
    }

    /// The selected rule with its unapplied changes.
    public var selectedRule: FileRule? {
        guard case .rule(let id) = selection else { return nil }
        return editedRule(id)
    }

    /// A rule with its unapplied changes.
    public func editedRule(_ id: UUID) -> FileRule? { drafts[id] ?? center.rule(id) }

    /// Whether a rule has changes that are not applied yet.
    public func hasDraft(_ id: UUID) -> Bool { drafts[id] != nil }

    // MARK: Editing

    /// Changes the selected rule.
    public func edit(_ body: (inout FileRule) -> Void) {
        guard case .rule(let id) = selection, let saved = center.rule(id), var rule = editedRule(id) else { return }
        body(&rule)
        guard rule != editedRule(id) else { return }
        if saved.isEnabled {
            // The name does nothing, so it needs no Apply.
            if rule.name != saved.name {
                var renamed = saved
                renamed.name = rule.name
                center.save(renamed)
            }
            drafts[id] = rule.behavesLike(saved) ? nil : rule
        } else {
            center.save(rule)
        }
        runResult = nil
        schedulePreview()
    }

    /// Applies the changes of a rule that is on. Returns `false` when something is missing.
    @discardableResult
    public func applyDraft(_ id: UUID) -> Bool {
        guard let draft = drafts[id], center.issues(of: draft).isEmpty else { return false }
        drafts[id] = nil
        center.save(draft)
        actions.announce(loc("rules.announce.applied"))
        return true
    }

    /// Forgets the changes of a rule that is on.
    public func discardDraft(_ id: UUID) {
        drafts[id] = nil
        schedulePreview()
    }

    /// Asks what to do with unapplied changes before the window closes; `false` = stay open.
    public func confirmClose() async -> Bool {
        let changed = drafts.keys.filter { center.rule($0) != nil }
        guard let first = changed.first, let rule = center.rule(first) else {
            drafts = [:]
            return true
        }
        let canApply = changed.allSatisfy { id in drafts[id].map { center.issues(of: $0).isEmpty } ?? true }
        var buttons = [DialogButtonSpec(id: "cancel", title: loc("rules.button.cancel"), role: .cancel),
                       DialogButtonSpec(id: "discard", title: loc("rules.button.discard"), role: .destructive)]
        if canApply { buttons.append(DialogButtonSpec(id: "apply", title: loc("rules.button.apply"), role: .default)) }
        let answer = await actions.ask(AlertContent(
            message: changed.count == 1 ? loc("rules.close.message \(RuleSentence.title(of: rule))") : loc("rules.close.messageSeveral"),
            informativeText: canApply ? loc("rules.close.info") : loc("rules.close.infoIncomplete"), style: .warning, buttons: buttons
        ))
        switch answer.buttonID {
        case "apply": changed.forEach { applyDraft($0) }
        case "discard": changed.forEach { discardDraft($0) }
        default: return false
        }
        return true
    }

    // MARK: The list

    /// Creates a rule from a template and opens it in the editor.
    public func add(_ template: RuleTemplate) {
        let folders = RuleTemplate.Folders(homeDirectory: app.homeDirectory.path(percentEncoded: false), cloud: app.cloudRoots.first?.path)
        let rule = template.makeRule(folders: folders, folder: newRuleFolder.map { Location.normalizedPath($0.path(percentEncoded: false)) })
        select(.rule(center.add(rule)))
        actions.announce(loc("rules.announce.added \(RuleSentence.title(of: rule))"))
    }

    /// Copies a rule; the copy is off and selected.
    public func duplicate(_ id: UUID) {
        if let copy = center.duplicate(id) { select(.rule(copy)) }
    }

    /// Deletes a rule after a question.
    public func delete(_ id: UUID) async {
        guard let rule = center.rule(id) else { return }
        let answer = await actions.ask(AlertContent(
            message: loc("rules.delete.message \(RuleSentence.title(of: rule))"), informativeText: loc("rules.delete.info"), style: .warning,
            buttons: [DialogButtonSpec(id: "cancel", title: loc("rules.button.cancel"), role: .cancel),
                      DialogButtonSpec(id: "delete", title: loc("rules.button.delete"), role: .destructive)]
        ))
        guard answer.buttonID == "delete" else { return }
        let index = center.rules.firstIndex { $0.id == id } ?? 0
        drafts[id] = nil
        center.delete([id])
        let next = center.rules.indices.contains(index) ? center.rules[index] : center.rules.last
        select(next.map { .rule($0.id) } ?? .gallery)
    }

    /// Moves a rule up or down.
    public func move(_ id: UUID, by offset: Int) {
        guard center.move(id, by: offset), let index = center.rules.firstIndex(where: { $0.id == id }) else { return }
        actions.announce(loc("rules.announce.position \(index + 1) \(center.rules.count)"))
    }

    /// The keys of the … menu (RULE-012): ⌘D duplicates, ⌥⌘↑ and ⌥⌘↓ move the selected rule.
    func performShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, case .rule(let id) = selection else { return false }
        switch (event.modifierFlags.intersection([.command, .option, .shift, .control]), event.specialKey) {
        case (.command, nil) where event.charactersIgnoringModifiers?.lowercased() == "d": duplicate(id)
        case ([.command, .option], .upArrow?): move(id, by: -1)
        case ([.command, .option], .downArrow?): move(id, by: 1)
        default: return false
        }
        return true
    }

    // MARK: Turning on, running

    /// The switch: turns a rule off at once, or on after the question what happens to the items
    /// that are already there.
    public func setOn(_ id: UUID, _ isOn: Bool) async {
        guard let rule = center.rule(id), rule.isEnabled != isOn else { return }
        guard isOn else {
            // What was not applied yet belongs to the rule that is now off, so it is kept.
            let draft = drafts.removeValue(forKey: id)
            center.turnOff(id)
            if let draft { center.save(draft) }
            return
        }
        if let issue = center.issues(of: rule).first {
            select(.rule(id))
            _ = await actions.ask(AlertContent(message: loc("rules.turnOn.incomplete"), informativeText: issue.message,
                                               buttons: [DialogButtonSpec(id: "ok", title: loc("rules.button.ok"), role: .default)]))
            return
        }
        // Existing items are included only when the user says so, after seeing how many match
        // (RULE-008). A rule on a schedule may match them later, so it asks then, too. A rule
        // that only runs by hand looks at everything anyway.
        var includesExisting = false
        if rule.trigger.event != .manual {
            let preview = await center.preview(of: rule)
            let count = preview.matchCount
            if count > 0 || (rule.trigger.event.looksAtWholeFolder && preview.itemCount > 0) {
                let answer = await actions.ask(AlertContent(
                    message: loc("rules.turnOn.message \(RuleSentence.title(of: rule))"),
                    informativeText: count > 0 ? loc("rules.turnOn.info \(count)") : loc("rules.turnOn.infoLater"),
                    buttons: [DialogButtonSpec(id: "cancel", title: loc("rules.button.cancel"), role: .cancel),
                              DialogButtonSpec(id: "on", title: loc("rules.button.turnOn"), role: .default)],
                    checkboxTitle: count > 0 ? loc("rules.turnOn.existing \(count)") : loc("rules.turnOn.existingLater")
                ))
                guard answer.buttonID == "on" else { return }
                includesExisting = answer.isCheckboxOn
            }
        }
        guard center.turnOn(id, includingExistingItems: includesExisting) else { return }
        actions.announce(loc("rules.announce.on \(RuleSentence.title(of: rule))"))
    }

    /// Run Now: handles every matching item once, after a question that says how many.
    public func runNow(_ id: UUID) async {
        guard runningRule == nil, let rule = center.rule(id) else { return }
        let preview = await center.preview(of: rule)
        guard preview.matchCount > 0 else {
            runResult = preview.problem?.message ?? loc("rules.run.nothing")
            return
        }
        let answer = await actions.ask(AlertContent(
            message: loc("rules.run.message \(preview.matchCount)"), informativeText: RuleSentence.summary(of: rule),
            buttons: [DialogButtonSpec(id: "cancel", title: loc("rules.button.cancel"), role: .cancel),
                      DialogButtonSpec(id: "run", title: loc("rules.button.run"), role: .default)]
        ))
        guard answer.buttonID == "run" else { return }
        runningRule = id
        let handled = await center.runNow(id)
        runningRule = nil
        runResult = loc("rules.run.done \(handled)")
        actions.announce(runResult ?? "")
        schedulePreview(delay: .zero)
    }

    // MARK: Activity

    /// Undoes one line of the activity list.
    public func undo(_ activity: RuleActivity) async {
        guard let problem = await center.undo(activity.id) else {
            actions.announce(loc("rules.announce.undone \(activity.itemName)"))
            return schedulePreview(delay: .zero)
        }
        _ = await actions.ask(AlertContent(message: loc("rules.undo.failed \(activity.itemName)"), informativeText: problem, style: .warning,
                                           buttons: [DialogButtonSpec(id: "ok", title: loc("rules.button.ok"), role: .default)]))
    }

    /// Shows where an item is now.
    public func reveal(_ activity: RuleActivity) {
        guard let path = activity.undoneAt == nil ? activity.resultPath : activity.sourcePath else { return }
        actions.showItems([URL(filePath: path)])
    }

    // MARK: Export and import

    /// Writes rules into a file.
    public func export(_ ids: Set<UUID>) async {
        let name = ids.count == 1 ? ids.first.flatMap { center.rule($0) }.map(RuleSentence.title(of:)) : nil
        guard let data = center.exportData(ids), let url = await actions.chooseExportFile(name ?? loc("rules.window.title")) else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            await showFileError(ExplorerError(error, url: url))
        }
    }

    /// Adds the rules of a file; they are off.
    public func importRules() async {
        guard let url = await actions.chooseImportFile() else { return }
        let contents = try? Data(contentsOf: url) // lint:allow reads the rules file the user chose in the open panel
        guard let data = contents, let ids = center.importRules(data) else {
            _ = await actions.ask(AlertContent(message: loc("rules.import.failed"), informativeText: loc("rules.import.failedInfo"), style: .warning,
                                               buttons: [DialogButtonSpec(id: "ok", title: loc("rules.button.ok"), role: .default)]))
            return
        }
        if let first = ids.first { select(.rule(first)) }
    }

    private func showFileError(_ error: ExplorerError) async {
        _ = await actions.ask(AlertContent(message: error.message, style: .warning,
                                           buttons: [DialogButtonSpec(id: "ok", title: loc("rules.button.ok"), role: .default)]))
    }

    // MARK: Values of the controls

    /// Lets the user choose a folder for a control of the editor.
    public func chooseFolder(startingAt path: String) async -> String? {
        let start = path.isEmpty ? app.homeDirectory : URL(filePath: path, directoryHint: .isDirectory)
        return await actions.chooseFolder(start).map { Location.normalizedPath($0.path(percentEncoded: false)) }
    }

    /// The folders the folder menus offer: the user's standard folders and those of other rules.
    public func suggestedFolders(besides path: String) -> [String] {
        let home = Location.normalizedPath(app.homeDirectory.path(percentEncoded: false))
        let standard = ["Downloads", "Desktop", "Documents", "Pictures"].map { home + "/" + $0 }
        let used = center.rules.flatMap { [$0.folderPath] + $0.actions.map(\.folderPath) }
        var seen: Set<String> = [path, ""]
        return (standard + used).filter { seen.insert($0).inserted }.prefix(10).map { $0 }
    }

    /// The user's tags for the tag controls.
    public var knownTags: [FinderTag] {
        app.stores.tags.entries.map { FinderTag(name: $0.name, color: $0.color) }
    }

    /// Reads the names of the shortcuts, once the editor needs them.
    public func loadShortcutNames() async {
        guard shortcutNames.isEmpty else { return }
        shortcutNames = await center.shortcutNames()
    }

    // MARK: Preview

    /// Reads the preview again (the button, and after the window became active).
    public func refreshPreview() {
        previewedRule = nil
        schedulePreview(delay: .zero)
    }

    private func schedulePreview(delay: Duration = RulesWindowModel.previewDelay) {
        previewTask?.cancel()
        guard let rule = selectedRule else {
            previewedRule = nil
            return
        }
        if previewedRule?.id != rule.id { preview = .loading }
        previewTask = Task { [weak self] in
            if delay != .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let center = self?.center else { return }
            let result = await center.preview(of: rule)
            guard !Task.isCancelled, let self else { return }
            self.previewedRule = rule
            self.preview = .loaded(result)
        }
    }

    /// Waits for the preview (tests, snapshots).
    public func waitForPreview() async {
        await previewTask?.value
    }
}
