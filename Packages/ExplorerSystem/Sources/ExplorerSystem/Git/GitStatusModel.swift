import ExplorerCore
import Foundation

/// The Git status of a file or folder (DEV-125), in priority order: a folder shows the
/// highest-priority status of its contents (D-29). Raw values are the value identifiers of
/// Core's `gitStatus` property enumeration.
public enum GitFileStatus: String, Sendable, Hashable, CaseIterable, Comparable {
    case mergeConflict
    case untracked
    case added
    case staged
    case stagedRenamed
    case modified
    case renamed

    /// Lower is more important.
    public var priority: Int { Self.allCases.firstIndex(of: self) ?? Self.allCases.count }

    public static func < (lhs: GitFileStatus, rhs: GitFileStatus) -> Bool { lhs.priority < rhs.priority }

    /// The column text ("Modified" / „Geändert“) from Core's property enumeration.
    public var label: String {
        PropertyEnumeration.enumeration(.gitStatus).label(for: rawValue) ?? rawValue
    }

    /// The value of the `gitStatus` property.
    public var propertyValue: PropertyValue { .string(rawValue) }

    /// The optional icon badge letter (C, U, A, S, R, M), coloured like VS Code by the UI.
    public var badgeLetter: String {
        switch self {
        case .mergeConflict: "C"
        case .untracked: "U"
        case .added: "A"
        case .staged: "S"
        case .stagedRenamed, .renamed: "R"
        case .modified: "M"
        }
    }

    /// The badge's colour role.
    public var badgeTint: BadgeTint {
        switch self {
        case .mergeConflict: .conflict
        case .untracked, .added: .added
        case .staged, .stagedRenamed: .staged
        case .modified: .modified
        case .renamed: .renamed
        }
    }

    /// Semantic colour roles of the badges (the Design package maps them to colours).
    public enum BadgeTint: String, Sendable, Hashable {
        case conflict, added, staged, modified, renamed
    }
}

/// Counts of changes in the index or the working tree ("+1 ~3 −0").
public struct GitChangeCounts: Sendable, Hashable {
    public var added: Int
    public var modified: Int
    public var deleted: Int

    public init(added: Int = 0, modified: Int = 0, deleted: Int = 0) {
        self.added = added
        self.modified = modified
        self.deleted = deleted
    }

    public var isEmpty: Bool { added == 0 && modified == 0 && deleted == 0 }

    /// "+1 ~3 −0" (language-neutral symbols; the minus is U+2212).
    public var summary: String { "+\(added) ~\(modified) \u{2212}\(deleted)" }
}

/// Branch information of `# branch.*` headers (DEV-124).
public struct GitBranchInfo: Sendable, Hashable {
    /// The commit (`# branch.oid`), `nil` before the first commit ("(initial)").
    public var commit: String?
    /// The branch name, `nil` when HEAD is detached.
    public var head: String?
    /// The upstream ("origin/main").
    public var upstream: String?
    public var ahead: Int
    public var behind: Int

    public init(commit: String? = nil, head: String? = nil, upstream: String? = nil, ahead: Int = 0, behind: Int = 0) {
        self.commit = commit
        self.head = head
        self.upstream = upstream
        self.ahead = ahead
        self.behind = behind
    }

    /// The branch shown in the details pane and status bar; "(detached)" for a detached HEAD.
    public var displayName: String { head ?? loc("git.branch.detached") }

    /// "↑2 ↓1", empty without upstream.
    public var aheadBehindText: String {
        guard upstream != nil else { return "" }
        return "\u{2191}\(ahead) \u{2193}\(behind)"
    }
}

/// One record of `git status --porcelain=v2`.
public struct GitStatusEntry: Sendable, Hashable {
    /// The kind of record.
    public enum Kind: Sendable, Hashable {
        /// `1`: an ordinary changed entry.
        case changed
        /// `2`: renamed or copied (`originalPath` is set).
        case renamedOrCopied
        /// `u`: unmerged.
        case unmerged
        /// `?`
        case untracked
        /// `!`
        case ignored
    }

    public var kind: Kind
    /// The index status letter (`X`), `.` when unchanged.
    public var indexStatus: Character
    /// The working-tree status letter (`Y`), `.` when unchanged.
    public var worktreeStatus: Character
    /// The path relative to the repository root (a trailing `/` marks a collapsed folder).
    public var path: String
    /// The source path of a rename or copy.
    public var originalPath: String?

    public init(kind: Kind, indexStatus: Character = ".", worktreeStatus: Character = ".", path: String, originalPath: String? = nil) {
        self.kind = kind
        self.indexStatus = indexStatus
        self.worktreeStatus = worktreeStatus
        self.path = path
        self.originalPath = originalPath
    }

    /// The status of the entry: the highest-priority of its index and working-tree states;
    /// `nil` for ignored entries (the column stays blank).
    public var status: GitFileStatus? {
        switch kind {
        case .unmerged: return .mergeConflict
        case .untracked: return .untracked
        case .ignored: return nil
        case .changed, .renamedOrCopied:
            var candidates: [GitFileStatus] = []
            switch indexStatus {
            case "A": candidates.append(.added)
            case "R", "C": candidates.append(.stagedRenamed)
            case "M", "T", "D": candidates.append(.staged)
            default: break
            }
            switch worktreeStatus {
            case "M", "T", "D": candidates.append(.modified)
            case "R", "C": candidates.append(.renamed)
            case "A": candidates.append(.added)
            default: break
            }
            return candidates.min()
        }
    }
}

/// The parsed result of one status call for a repository.
public struct GitRepositoryStatus: Sendable, Hashable {
    public var root: URL
    public var branch: GitBranchInfo
    public var entries: [GitStatusEntry]
    /// Changes in the index (staged).
    public var indexChanges: GitChangeCounts
    /// Changes in the working tree (untracked files count as added).
    public var worktreeChanges: GitChangeCounts
    public var conflicts: Int

    private var fileStatuses: [String: GitFileStatus]
    private var folderStatuses: [String: GitFileStatus]
    private var untrackedFolders: [String]
    private var ignoredFolders: [String]

    public init(root: URL, branch: GitBranchInfo, entries: [GitStatusEntry]) {
        self.root = root
        self.branch = branch
        self.entries = entries
        var index = GitChangeCounts(), worktree = GitChangeCounts(), conflicts = 0
        var files: [String: GitFileStatus] = [:], folders: [String: GitFileStatus] = [:]
        var untrackedFolders: [String] = [], ignoredFolders: [String] = []
        for entry in entries {
            switch entry.kind {
            case .unmerged: conflicts += 1
            case .untracked: worktree.added += 1
            case .ignored: break
            case .changed, .renamedOrCopied:
                switch entry.indexStatus {
                case "A", "C": index.added += 1
                case "M", "T", "R": index.modified += 1
                case "D": index.deleted += 1
                default: break
                }
                switch entry.worktreeStatus {
                case "A": worktree.added += 1
                case "M", "T", "R", "C": worktree.modified += 1
                case "D": worktree.deleted += 1
                default: break
                }
            }
            var path = entry.path
            let isFolderRecord = path.hasSuffix("/")
            if isFolderRecord { path.removeLast() }
            if entry.kind == .ignored {
                if isFolderRecord { ignoredFolders.append(path) }
                continue
            }
            guard let status = entry.status else { continue }
            if isFolderRecord {
                untrackedFolders.append(path)
                folders[path] = min(folders[path] ?? status, status)
            } else {
                files[path] = min(files[path] ?? status, status)
            }
            // Every ancestor folder shows the highest-priority status of its contents (D-29).
            var ancestor = (path as NSString).deletingLastPathComponent
            while !ancestor.isEmpty {
                folders[ancestor] = min(folders[ancestor] ?? status, status)
                ancestor = (ancestor as NSString).deletingLastPathComponent
            }
            folders[""] = min(folders[""] ?? status, status)
        }
        self.indexChanges = index
        self.worktreeChanges = worktree
        self.conflicts = conflicts
        self.fileStatuses = files
        self.folderStatuses = folders
        self.untrackedFolders = untrackedFolders
        self.ignoredFolders = ignoredFolders
    }

    /// The path of `url` relative to the root, `nil` outside the repository.
    public func relativePath(of url: URL) -> String? {
        let rootPath = IntegrationSupport.canonicalPath(root)
        let path = IntegrationSupport.canonicalPath(url)
        guard IntegrationSupport.path(path, isInside: rootPath) else { return nil }
        return path == rootPath ? "" : String(path.dropFirst(rootPath.count + (rootPath.hasSuffix("/") ? 0 : 1)))
    }

    /// The Git status column of a file or folder (D-29); `nil` for clean and ignored items.
    public func status(of url: URL, isDirectory: Bool) -> GitFileStatus? {
        guard let relative = relativePath(of: url) else { return nil }
        return status(ofRelativePath: relative, isDirectory: isDirectory)
    }

    /// The status of a path relative to the root.
    public func status(ofRelativePath relative: String, isDirectory: Bool) -> GitFileStatus? {
        if ignoredFolders.contains(where: { IntegrationSupport.path(relative, isInside: $0) }) { return nil }
        if untrackedFolders.contains(where: { relative != $0 && IntegrationSupport.path(relative, isInside: $0) }) { return .untracked }
        return isDirectory ? folderStatuses[relative] : (fileStatuses[relative] ?? folderStatuses[relative])
    }

    /// The URLs of changed items directly inside `folder` (status-bar click selects them, DEV-126).
    public func changedItems(in folder: URL) -> [URL] {
        guard let base = relativePath(of: folder) else { return [] }
        var names = Set<String>()
        for path in Array(fileStatuses.keys) + Array(folderStatuses.keys) where !path.isEmpty {
            let parent = (path as NSString).deletingLastPathComponent
            if parent == base { names.insert((path as NSString).lastPathComponent) }
        }
        return names.sorted().map { folder.appendingPathComponent($0) } // posix-name: on-disk names from git's POSIX paths
    }

    /// Whether anything changed.
    public var isClean: Bool { indexChanges.isEmpty && worktreeChanges.isEmpty && conflicts == 0 }

    /// The status-bar summary "main ↑2 | +1 ~3 −0 | +2 ~5 −1" (DEV-126).
    public var statusBarSummary: String {
        var head = branch.displayName
        if branch.upstream != nil, branch.ahead > 0 { head += " \u{2191}\(branch.ahead)" }
        return "\(head) | \(indexChanges.summary) | \(worktreeChanges.summary)"
    }

    /// The details-pane "Changes" line: "+1 ~0 −0 | +0 ~2 −0" (index | working tree).
    public var changesSummary: String { "\(indexChanges.summary) | \(worktreeChanges.summary)" }
}

/// The last commit of a repository or a path (DEV-124, DEV-125).
public struct GitCommitInfo: Sendable, Hashable {
    public var hash: String?
    public var message: String
    public var author: String
    public var date: Date?

    public init(hash: String? = nil, message: String, author: String, date: Date?) {
        self.hash = hash
        self.message = message
        self.author = author
        self.date = date
    }
}

/// Why Git data is not shown.
public enum GitUnavailableReason: String, Sendable, Hashable, Error {
    /// No usable git executable (DEV-127).
    case gitNotInstalled
    /// A status call exceeded the 2-second limit.
    case timeout
    /// Git refused the repository (`safe.directory`).
    case refused
    /// Git failed for another reason.
    case failed

    /// "Git isn’t installed. Install the Command Line Tools to show Git status." /
    /// "Git status unavailable (timeout)".
    public var message: String {
        switch self {
        case .gitNotInstalled: loc("git.notInstalled")
        case .timeout: loc("git.unavailable.timeout")
        case .refused: loc("git.unavailable.refused")
        case .failed: loc("git.unavailable.failed")
        }
    }
}
