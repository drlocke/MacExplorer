import ExplorerCore
import ExplorerModel
import Foundation

/// Comparing folders and files (CMP-001 … CMP-012): the entry points from the selection, a
/// remembered item and another tab, and the commands of a comparison tab.
final class CompareCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .compareMenu, .compareSelection, .compareWithRemembered, .compareRemember, .compareWithTab, .compareCopyToLeft, .compareCopyToRight,
        .comparePreviousDifference, .compareNextDifference, .compareSwapSides, .compareOptionsMenu, .compareIgnoreWhitespace, .compareIgnoreCase,
        .compareIgnoreLineEndings, .compareIncludeHiddenItems,
    ]

    /// The settings behind the options (CMP-007).
    static let options: [CommandID: SettingKey<Bool>] = [
        .compareIgnoreWhitespace: AppSettings.Keys.uiComparisonIgnoresWhitespace,
        .compareIgnoreCase: AppSettings.Keys.uiComparisonIgnoresCase,
        .compareIgnoreLineEndings: AppSettings.Keys.uiComparisonIgnoresLineEndings,
        .compareIncludeHiddenItems: AppSettings.Keys.uiComparisonIncludesHiddenItems,
    ]

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        if let key = Self.options[command] { return .toggle(context.app.settings[key]) }
        switch command {
        case .compareMenu, .compareOptionsMenu:
            return .enabled
        case .compareSelection:
            return selectionState(in: context)
        case .compareRemember:
            return Self.comparableItems(in: context).count == 1 ? .enabled : Self.absent(in: context)
        case .compareWithRemembered:
            return rememberedState(in: context)
        case .compareWithTab:
            return Self.otherTabs(in: context).isEmpty ? Self.absent(in: context) : .enabled
        default:
            return comparisonState(for: command, in: context)
        }
    }

    /// Context menus leave out what does not apply; the menu bar shows it disabled.
    private static func absent(in context: CommandContext) -> CommandState { context.surface == .contextMenu ? .hidden : .disabled }

    private func selectionState(in context: CommandContext) -> CommandState {
        let items = Self.comparableItems(in: context)
        guard items.count == 2 else {
            return context.surface == .contextMenu ? .hidden : .unavailable(CommandTexts.compareSelectTwo)
        }
        return Self.areSameKind(items[0], items[1]) ? .enabled : .unavailable(CommandTexts.compareSameKind)
    }

    private func rememberedState(in context: CommandContext) -> CommandState {
        guard let remembered = context.app.rememberedForComparison, let item = Self.comparableItems(in: context).first, context.itemCount == 1,
              item.url.commandPath != remembered.url.commandPath else { return Self.absent(in: context) }
        var state: CommandState = Self.areSameKind(remembered, item) ? .enabled : .unavailable(CommandTexts.compareSameKind)
        state.title = .text(CommandTexts.compareWith(remembered.displayName))
        return state
    }

    private func comparisonState(for command: CommandID, in context: CommandContext) -> CommandState {
        guard let model = context.tab?.comparison else { return .disabled }
        switch command {
        case .compareCopyToLeft, .compareCopyToRight:
            switch model.content {
            case .loading, .failed: return .disabled
            case .folders: return model.selection.isEmpty ? .unavailable(CommandTexts.compareSelectPairs) : .enabled
            case .text, .images, .bytes: return model.isByteEqual ? .unavailable(CommandTexts.compareNothingToCopy) : .enabled
            }
        case .comparePreviousDifference, .compareNextDifference:
            var state = CommandState.enabledIf(model.canStep(forward: command == .compareNextDifference))
            // The command bar counts along: "Difference 1 of 3".
            if command == .compareNextDifference, context.surface == .commandBar { state.title = model.differenceText.map(CommandTitle.text) }
            return state
        case .compareSwapSides:
            return .enabled
        default:
            return .disabled
        }
    }

    // MARK: Items

    /// The items that can be compared: files and folders on disk, none inside an archive.
    static func comparableItems(in context: CommandContext) -> [FileItem] {
        guard context.archiveFree, !context.isInTrash else { return [] }
        let items = context.items
        return items.contains { $0.kind == .virtual || $0.kind == .alias || VirtualItems.isVirtual($0) } ? [] : items
    }

    /// Whether two items can stand against each other. Links and packages show what they are
    /// when they are read.
    static func areSameKind(_ first: FileItem, _ second: FileItem) -> Bool {
        func isFolder(_ item: FileItem) -> Bool? {
            switch item.kind {
            case .folder, .volume: true
            case .file: false
            default: nil
            }
        }
        guard let first = isFolder(first), let second = isFolder(second) else { return true }
        return first == second
    }

    /// The folder Compare with Tab starts from: the clicked tab or folder, else the active tab's.
    private static func baseFolder(in context: CommandContext) -> URL? {
        if let id = context.clickedTabID { return context.app.tab(withID: id)?.folderURL }
        return context.clickedLocation?.folderURL ?? context.tab?.folderURL
    }

    /// The folders of the other open tabs in all windows, each once; the second folder of a tab
    /// is included.
    static func otherTabs(in context: CommandContext) -> [TabModel] {
        guard let base = baseFolder(in: context) else { return [] }
        var seen: Set<String> = [base.commandPath]
        let own = context.window
        let tabs = (own?.allTabs ?? []) + context.app.windows.filter { $0 !== own }.flatMap(\.allTabs)
        return tabs.filter { tab in tab.folderURL.map { seen.insert($0.commandPath).inserted } ?? false }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        if let key = Self.options[command] {
            context.app.set(!context.app.settings[key], for: key)
            return .performed
        }
        switch command {
        case .compareMenu, .compareOptionsMenu:
            return .performed
        case .compareSelection:
            let items = Self.comparableItems(in: context)
            guard items.count == 2 else { return .unavailable }
            return open(items[0].url, items[1].url, in: context)
        case .compareRemember:
            guard let item = Self.comparableItems(in: context).first else { return .unavailable }
            context.app.rememberedForComparison = item
            context.app.feedback.report(CommandTexts.compareRemembered(item.displayName), category: .clipboard, windowID: context.window?.id)
            return .performed
        case .compareWithRemembered:
            guard let remembered = context.app.rememberedForComparison, let item = Self.comparableItems(in: context).first else { return .unavailable }
            return open(remembered.url, item.url, in: context)
        case .compareWithTab:
            guard case .url(let other)? = context.payload, let base = Self.baseFolder(in: context) else { return .performed }
            // Beside each other, the folders keep their sides.
            let isLeading = context.tab?.isLeadingSide ?? true
            let isOtherSide = context.clickedTabID == nil && context.tab?.otherSide?.folderURL?.commandPath == other.commandPath
            return isOtherSide && !isLeading ? open(other, base, in: context) : open(base, other, in: context)
        case .compareCopyToLeft, .compareCopyToRight:
            return await copy(to: command == .compareCopyToLeft ? .left : .right, in: context)
        case .comparePreviousDifference, .compareNextDifference:
            guard let model = context.tab?.comparison else { return .unavailable }
            model.step(forward: command == .compareNextDifference)
            return .performed
        case .compareSwapSides:
            guard let tab = context.tab, case .comparison(let request) = tab.location else { return .unavailable }
            _ = await tab.replaceLocation(with: .comparison(request.swapped))
            return .performed
        default:
            return .unhandled
        }
    }

    /// Opens the comparison in a new tab, so both places stay open.
    private func open(_ left: URL, _ right: URL, in context: CommandContext) -> CommandResult {
        guard let window = context.window ?? context.app.targetWindow else { return .unavailable }
        TabCommands.commitPendingRename(in: window)
        let tab = window.openTab(at: .comparison(ComparisonRequest(left: left, right: right)))
        TabCommands.focusItemList(of: tab, in: window)
        return .performed
    }

    /// Copies the selected pairs (or the compared file) to a side. The plan is shown first when
    /// several items are copied or something is replaced (CMP-008).
    private func copy(to side: ComparisonSide, in context: CommandContext) async -> CommandResult {
        guard let model = context.tab?.comparison else { return .unavailable }
        let plan = model.copyPlan(to: side)
        guard !plan.isEmpty else {
            context.app.feedback.report(CommandTexts.compareNothingToCopy, category: .clipboard, windowID: context.window?.id)
            return .performed
        }
        if plan.needsConfirmation || !plan.kindMismatches.isEmpty || !plan.unreadable.isEmpty {
            guard let dialogs = context.app.dialogs else { return .unavailable }
            let request = ComparisonCopyRequest(plan: plan, source: model.request.url(side.other), target: model.request.url(side))
            guard await dialogs.confirmComparisonCopy(request, anchor: context.dialogAnchor) else { return .cancelled }
        }
        return .submitted(await context.app.operations.submit(model.copyIntent(for: plan), origin: context.origin(selects: false)))
    }
}

extension DynamicCommandMenus {
    /// The other tabs' folders of Compare with Tab ▸ (CMP-011).
    func comparisonTabEntries(in context: CommandContext) -> [CommandMenuEntry] {
        CompareCommands.otherTabs(in: context).compactMap { tab in
            guard let url = tab.folderURL else { return nil }
            return CommandMenuEntry(command: .compareWithTab, title: tab.titleInfo.baseTitle, payload: .url(url), toolTip: url.commandPath, iconURL: url)
        }
    }
}
