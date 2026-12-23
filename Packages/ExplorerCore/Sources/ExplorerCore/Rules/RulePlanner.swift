import Foundation

/// One resolved step of a rule for one item: what the preview shows and the runner does
/// (RULE-005, RULE-007).
public enum RuleStep: Hashable, Codable, Sendable {
    /// Move into the folder (created when missing).
    case move(folder: String)
    /// Copy into the folder.
    case copy(folder: String)
    /// Give the item this display name.
    case rename(name: String)
    /// Add tags.
    case addTags([FinderTag])
    /// Remove tags.
    case removeTags([String])
    /// Compress into a ZIP archive in the folder.
    case compress(folder: String)
    /// Unpack the archive into the folder.
    case extract(folder: String)
    /// Create an alias in the folder.
    case createAlias(folder: String)
    /// Open with the app at the path.
    case open(application: String)
    /// Free the local copy of a file in a cloud folder; the file stays in the cloud
    /// (RULE-013). `afterUpload`: it came into the cloud a moment ago, so MacExplorer frees it
    /// once it is uploaded.
    case freeUpSpace(afterUpload: Bool)
    /// Move to the Trash.
    case moveToTrash
    /// Show a notification.
    case notify(message: String)
    /// Run a shortcut.
    case runShortcut(name: String)
    /// Run a shell script.
    case runShellScript(String)
    /// Run an AppleScript.
    case runAppleScript(String)

    /// "Move to “Invoices”", "Rename to “2026-07-01 scan.pdf”" … `folderName` names a folder.
    public func title(folderName: (String) -> String) -> String {
        switch self {
        case .move(let folder): loc("rules.step.move \(folderName(folder))")
        case .copy(let folder): loc("rules.step.copy \(folderName(folder))")
        case .rename(let name): loc("rules.step.rename \(name)")
        case .addTags(let tags): loc("rules.step.addTags \(tags.map(\.name).joined(separator: ", "))")
        case .removeTags(let tags): loc("rules.step.removeTags \(tags.joined(separator: ", "))")
        case .compress(let folder): loc("rules.step.compress \(folderName(folder))")
        case .extract(let folder): loc("rules.step.extract \(folderName(folder))")
        case .createAlias(let folder): loc("rules.step.createAlias \(folderName(folder))")
        case .open(let path): loc("rules.step.open \(RuleSentence.applicationName(path))")
        case .freeUpSpace(let afterUpload): afterUpload ? loc("rules.step.freeUpSpaceAfterUpload") : loc("rules.step.freeUpSpace")
        case .moveToTrash: loc("rules.step.moveToTrash")
        case .notify(let message): loc("rules.step.notify \(message)")
        case .runShortcut(let name): loc("rules.step.runShortcut \(name)")
        case .runShellScript: loc("rules.step.runShellScript")
        case .runAppleScript: loc("rules.step.runAppleScript")
        }
    }
}

public extension RuleStep {
    /// Whether the step reads the file, which would download a file that is only in the cloud
    /// (RULE-014). `folder` is where the item is; `cloudRoot` finds the cloud a folder is in.
    ///
    /// Renaming, tagging, moving within the same cloud and the Trash work on the entry alone.
    /// Scripts, shortcuts and apps count as reading: MacExplorer cannot know what they do.
    func readsContents(in folder: String, cloudRoot: (String) -> String?) -> Bool {
        switch self {
        case .copy, .compress, .extract, .open, .runShortcut, .runShellScript, .runAppleScript: true
        case .move(let target): cloudRoot(target) == nil || cloudRoot(target) != cloudRoot(folder)
        case .rename, .addTags, .removeTags, .createAlias, .freeUpSpace, .moveToTrash, .notify: false
        }
    }
}

public extension RulePlan {
    /// Whether carrying the plan out would download the item, which is only in the cloud now.
    func downloadsItem(cloudRoot: (String) -> String?) -> Bool {
        guard item.isCloudOnly else { return false }
        var state = RuleItemState(item: item)
        for step in steps {
            if step.readsContents(in: state.folderPath, cloudRoot: cloudRoot) { return true }
            state = state.applying(step)
        }
        return false
    }
}

/// Where an item is while the actions of a rule run: the start of the next action.
public struct RuleItemState: Hashable, Sendable {
    /// The item as it was matched (dates, tags, source).
    public var item: FileItem
    /// Its folder now.
    public var folderPath: String
    /// Its display name now.
    public var name: String
    /// Its tags now.
    public var tags: [FinderTag]
    /// Whether an earlier action moved it.
    public var wasMoved = false

    /// The state before the first action.
    public init(item: FileItem) {
        self.item = item
        folderPath = Location.normalizedPath(item.url.deletingLastPathComponent().path(percentEncoded: false))
        name = FileNameCodec.display(fromPOSIX: item.name)
        tags = item.tags
    }

    /// The POSIX path of the item now.
    public var path: String { (folderPath == "/" ? "" : folderPath) + "/" + FileNameCodec.posix(fromDisplay: name) }

    /// The state after a step that went as planned.
    public func applying(_ step: RuleStep) -> RuleItemState {
        var state = self
        switch step {
        case .move(let folder):
            state.folderPath = folder
            state.wasMoved = true
        case .rename(let name): state.name = name
        case .addTags(let tags): state.tags += tags
        case .removeTags(let names): state.tags.removeAll { tag in names.contains { RulePlanner.isSameTag($0, tag.name) } }
        default: break
        }
        return state
    }
}

/// The steps of a rule for one item, before anything happened.
public struct RulePlan: Hashable, Sendable {
    /// The item.
    public var item: FileItem
    /// The steps that would change or do something; actions with nothing to do are left out.
    public var steps: [RuleStep]
    /// Where the item ends, as planned.
    public var result: RuleItemState

    /// Whether the rule has nothing to do for the item.
    public var isEmpty: Bool { steps.isEmpty }
}

/// Resolves the actions of a rule for an item: placeholders, folders and names (RULE-005). The
/// preview and the runner use the same functions, so the preview shows what happens.
public struct RulePlanner: Sendable {
    /// The rule.
    public var rule: FileRule
    /// The calendar of the date placeholders.
    public var calendar: Calendar

    /// A planner.
    public init(rule: FileRule, calendar: Calendar = .current) {
        self.rule = rule
        self.calendar = calendar
    }

    /// Every step for an item, assuming each one succeeds.
    public func plan(for item: FileItem) -> RulePlan {
        var state = RuleItemState(item: item)
        var steps: [RuleStep] = []
        for action in rule.actions {
            guard let step = step(for: action, at: state) else { continue }
            steps.append(step)
            state = state.applying(step)
            if step == .moveToTrash { break }
        }
        return RulePlan(item: item, steps: steps, result: state)
    }

    /// The step of an action for an item in a state; `nil` when there is nothing to do (the item
    /// has the name already, is in the folder already, has the tags already).
    public func step(for action: RuleAction, at state: RuleItemState) -> RuleStep? {
        guard !action.isUnsupported, !action.isIncomplete else { return nil }
        let folder = action.folderPath.isEmpty ? state.folderPath : Location.normalizedPath(action.folderPath)
        switch action.kind {
        case .move: return folder == state.folderPath ? nil : .move(folder: folder)
        case .copy: return .copy(folder: folder)
        case .sortIntoSubfolder:
            // Without a chosen folder the subfolders are made in the watched folder, so an item
            // that is already in its subfolder is not nested again.
            let base = action.folderPath.isEmpty && !state.wasMoved ? Location.normalizedPath(rule.folderPath) : folder
            let components = action.subfolder.folderComponents(values(of: state), calendar: calendar).map(FileNameCodec.posix(fromDisplay:))
            guard !components.isEmpty else { return nil }
            let target = (base == "/" ? "" : base) + "/" + components.joined(separator: "/")
            return target == state.folderPath ? nil : .move(folder: target)
        case .rename:
            guard let name = newName(for: action, at: state), !name.isEmpty, !NameValidator.isSameName(name, state.name) else { return nil }
            return .rename(name: name)
        case .addTags:
            let missing = action.tags.filter { tag in !state.tags.contains { Self.isSameTag($0.name, tag.name) } }
            return missing.isEmpty ? nil : .addTags(missing)
        case .removeTags:
            let present = action.tags.map(\.name).filter { name in state.tags.contains { Self.isSameTag($0.name, name) } }
            return present.isEmpty ? nil : .removeTags(present)
        case .compress: return .compress(folder: folder)
        case .extract: return ArchiveFormat(fileName: state.name) == nil || state.item.isFolderLike ? nil : .extract(folder: folder)
        case .createAlias: return .createAlias(folder: folder)
        case .openWith: return .open(application: action.applicationPath)
        case .freeUpSpace:
            // An item that is only in the cloud takes no space here. Folders are left alone: the
            // conditions are about the folder, not about what is in it (RULE-013).
            if state.item.kind == .folder || (!state.wasMoved && state.item.isCloudOnly) { return nil }
            return .freeUpSpace(afterUpload: state.wasMoved)
        case .moveToTrash: return .moveToTrash
        case .notify: return .notify(message: action.message.expanded(values(of: state), calendar: calendar, isName: false))
        case .runShortcut: return .runShortcut(name: action.shortcutName)
        case .runShellScript: return .runShellScript(action.script)
        case .runAppleScript: return .runAppleScript(action.script)
        }
    }

    /// The new display name of Rename; the extension stays.
    private func newName(for action: RuleAction, at state: RuleItemState) -> String? {
        let isFolder = state.item.isFolderLike
        let rule: RenamePlan.Rule
        switch action.renameStyle {
        case .pattern:
            let pathExtension = NameGenerator.split(state.name, isFolder: isFolder).pathExtension
            var name = action.namePattern.expanded(values(of: state), calendar: calendar, isName: true)
            // The extension is kept anyway; a pattern that ends with it does not double it.
            if let pathExtension, action.namePattern.placeholders.contains(.extension), name.lowercased().hasSuffix("." + pathExtension.lowercased()) {
                name = String(name.dropLast(pathExtension.count + 1))
            }
            guard !name.isEmpty else { return nil }
            return pathExtension.map { name + "." + $0 } ?? name
        case .replaceText: rule = .replaceText(RenamePlan.ReplaceText(find: action.text, replacement: action.replacement))
        case .addBefore: rule = .addText(RenamePlan.AddText(text: action.text, position: .beforeName))
        case .addAfter: rule = .addText(RenamePlan.AddText(text: action.text, position: .afterName))
        case .lowercase: rule = .changeCase(RenamePlan.ChangeCase(mode: .lowercase))
        case .uppercase: rule = .changeCase(RenamePlan.ChangeCase(mode: .uppercase))
        }
        guard let name = try? RenamePlan(rules: [rule]).proposedName(for: RenamePlan.Item(name: state.name, isFolder: isFolder), at: 0) else { return nil }
        let (base, pathExtension) = NameGenerator.split(name, isFolder: isFolder)
        let safe = RulePattern.safeName(base)
        guard !safe.isEmpty else { return nil }
        return pathExtension.map { safe + "." + $0 } ?? safe
    }

    /// The placeholder values of an item: its date is the creation date (the time of a download,
    /// screenshot or photo).
    func values(of state: RuleItemState) -> RulePattern.Values {
        let item = state.item
        let (base, pathExtension) = NameGenerator.split(state.name, isFolder: item.isFolderLike)
        return RulePattern.Values(
            name: base, fileExtension: pathExtension?.lowercased() ?? "", kind: RuleItemKind.primary(of: item)?.folderName ?? RuleItemKind.otherFolderName,
            date: item.dateCreated ?? item.dateAdded ?? item.dateModified ?? Date(), source: Self.website(of: item) ?? "",
            tag: state.tags.first?.name ?? ""
        )
    }

    /// The website an item was downloaded from, without "www.": the page if there is one (the
    /// second address), else the file's server.
    static func website(of item: FileItem) -> String? {
        let addresses: [String]
        switch item.extra[.whereFrom] {
        case .strings(let values)?: addresses = values
        case .string(let value)?: addresses = [value]
        default: return nil
        }
        let hosts = addresses.compactMap { URL(string: $0)?.host(percentEncoded: false)?.lowercased() }
        guard let host = hosts.last else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Whether two tag names are the same tag, as Finder compares them.
    static func isSameTag(_ lhs: String, _ rhs: String) -> Bool {
        lhs.precomposedStringWithCanonicalMapping.compare(rhs.precomposedStringWithCanonicalMapping, options: .caseInsensitive) == .orderedSame
    }

    /// Whether a plan needs the download source (an attribute most rules never read).
    public var readsSource: Bool {
        rule.actions.contains { action in
            switch action.kind {
            case .sortIntoSubfolder: action.subfolder.placeholders.contains(.source)
            case .rename: action.renameStyle == .pattern && action.namePattern.placeholders.contains(.source)
            case .notify: action.message.placeholders.contains(.source)
            default: false
            }
        }
    }

    /// Whether a plan needs the tags the item has.
    public var readsTags: Bool {
        rule.actions.contains { action in
            switch action.kind {
            case .addTags, .removeTags: true
            case .sortIntoSubfolder: action.subfolder.placeholders.contains(.tag)
            case .rename: action.renameStyle == .pattern && action.namePattern.placeholders.contains(.tag)
            case .notify: action.message.placeholders.contains(.tag)
            default: false
            }
        }
    }
}

// MARK: - What keeps a rule from running

/// What is missing or wrong in a rule (RULE-003, RULE-008): the rule cannot be turned on until it
/// is fixed.
public enum RuleIssue: Hashable, Sendable {
    /// No folder was chosen.
    case noFolder
    /// The folder belongs to macOS or is inside the Library.
    case protectedFolder
    /// The home folder with subfolders contains the Library.
    case homeWithSubfolders
    /// The rule waits for a drive, but the folder is on the startup disk.
    case folderNotOnDrive
    /// The rule does nothing.
    case noActions
    /// A condition misses its value.
    case incompleteCondition(UUID)
    /// An action misses its folder, tag, app, name or script.
    case incompleteAction(UUID)
    /// An action after Move to Trash never runs.
    case actionAfterTrash(UUID)
    /// The target folder of an action belongs to macOS.
    case protectedTarget(UUID)
    /// Free Up Space works only on items in a cloud folder (RULE-013).
    case notInCloud(UUID)
    /// A condition or action comes from a newer version of MacExplorer.
    case unsupportedPart

    /// What to do, in one sentence.
    public var message: String {
        switch self {
        case .noFolder: loc("rules.issue.noFolder")
        case .protectedFolder: loc("rules.issue.protectedFolder")
        case .homeWithSubfolders: loc("rules.issue.homeWithSubfolders")
        case .folderNotOnDrive: loc("rules.issue.folderNotOnDrive")
        case .noActions: loc("rules.issue.noActions")
        case .incompleteCondition: loc("rules.issue.incompleteCondition")
        case .incompleteAction: loc("rules.issue.incompleteAction")
        case .actionAfterTrash: loc("rules.issue.actionAfterTrash")
        case .protectedTarget: loc("rules.issue.protectedTarget")
        case .notInCloud: loc("rules.issue.notInCloud")
        case .unsupportedPart: loc("rules.issue.unsupportedPart")
        }
    }

    /// The condition or action the issue is about.
    public var partID: UUID? {
        switch self {
        case .incompleteCondition(let id), .incompleteAction(let id), .actionAfterTrash(let id), .protectedTarget(let id), .notInCloud(let id): id
        default: nil
        }
    }
}

public extension FileRule {
    /// Whether the rule does nothing but free space (RULE-013). It can look at an item again and
    /// again: an item that is only in the cloud has nothing left to do, and one that was
    /// downloaded again is worth freeing again.
    var onlyFreesSpace: Bool { !actions.isEmpty && actions.allSatisfy { $0.kind == .freeUpSpace && !$0.isUnsupported } }

    /// Whether the rule looks at every item on every run, without remembering what it handled:
    /// a rule that only frees space, by the clock or by hand.
    var looksAgain: Bool { onlyFreesSpace && (trigger.event == .schedule || trigger.event == .manual) }

    /// Everything that keeps the rule from running, in reading order. `homeDirectory` is the
    /// user's home folder and `isInCloud` tells whether a folder is in a cloud (`nil`: checks
    /// that need them are left out).
    func issues(homeDirectory: String?, isInCloud: ((String) -> Bool)? = nil) -> [RuleIssue] {
        var issues: [RuleIssue] = []
        if folderPath.isEmpty {
            issues.append(.noFolder)
        } else if RuleFolderPolicy.isProtected(folderPath, homeDirectory: homeDirectory) {
            issues.append(.protectedFolder)
        } else if includesSubfolders, let homeDirectory, Location.normalizedPath(folderPath) == Location.normalizedPath(homeDirectory) {
            issues.append(.homeWithSubfolders)
        } else if trigger.event == .driveConnected, !Location.path(Location.normalizedPath(folderPath), isInside: "/Volumes") {
            issues.append(.folderNotOnDrive)
        }
        for condition in conditions.allConditions {
            if condition.isUnsupported { issues.append(.unsupportedPart) } else if condition.isIncomplete { issues.append(.incompleteCondition(condition.id)) }
        }
        if actions.isEmpty { issues.append(.noActions) }
        var isTrashed = false
        var currentFolder = folderPath
        for action in actions {
            if [.move, .sortIntoSubfolder].contains(action.kind), !action.isUnsupported, !action.folderPath.isEmpty { currentFolder = action.folderPath }
            if action.isUnsupported {
                issues.append(.unsupportedPart)
            } else if isTrashed {
                issues.append(.actionAfterTrash(action.id))
            } else if action.isIncomplete {
                issues.append(.incompleteAction(action.id))
            } else if [.move, .copy, .sortIntoSubfolder, .createAlias, .compress, .extract].contains(action.kind), !action.folderPath.isEmpty,
                      RuleFolderPolicy.isProtected(action.folderPath, homeDirectory: homeDirectory) {
                issues.append(.protectedTarget(action.id))
            } else if action.kind == .freeUpSpace, let isInCloud, !currentFolder.isEmpty, !isInCloud(currentFolder) {
                issues.append(.notInCloud(action.id))
            }
            if action.kind == .moveToTrash { isTrashed = true }
        }
        return issues
    }
}

/// Which folders rules never touch (RULE-008).
public enum RuleFolderPolicy {
    /// The folders of macOS. `/Applications` is one: apps are installed and removed there by hand.
    private static let systemRoots = ["/System", "/Library", "/Applications", "/bin", "/sbin", "/usr", "/etc", "/var", "/dev", "/opt", "/cores",
                                      "/private", "/Network"]

    /// Whether a folder belongs to macOS, is (inside) a Library or a Trash, or holds all drives or
    /// all users. iCloud Drive and other cloud folders inside the Library are the user's.
    public static func isProtected(_ path: String, homeDirectory: String?) -> Bool {
        let path = Location.canonicalPath(Location.normalizedPath(path))
        if path == "/" || path == "/Users" || path == "/Volumes" { return true }
        // Temporary folders are below /var and /private but belong to the user.
        if path.hasPrefix("/var/folders/") || Location.path(path, isInside: "/tmp") && path != "/tmp" { return false }
        if systemRoots.contains(where: { Location.path(path, isInside: $0) }) { return true }
        let components = path.split(separator: "/")
        if components.contains(".Trash") || components.contains(".Trashes") { return true }
        var homes = components.count >= 2 && components[0] == "Users" ? ["/Users/" + components[1]] : []
        if let homeDirectory { homes.append(Location.canonicalPath(Location.normalizedPath(homeDirectory))) }
        for home in homes {
            let library = home + "/Library"
            guard Location.path(path, isInside: library) else { continue }
            let isCloud = path.hasPrefix(library + "/Mobile Documents/") || path.hasPrefix(library + "/CloudStorage/")
            return !isCloud
        }
        return false
    }
}
