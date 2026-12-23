import ExplorerCore
import Foundation

/// Finds a usable git executable without ever triggering the Command Line Tools install dialog
/// (DEV-127).
///
/// Order: the Command Line Tools' git, the git of the active developer directory
/// (`xcode-select -p`, which never prompts), Xcode's default location, Homebrew
/// (`/opt/homebrew/bin/git`, `/usr/local/bin/git`). `/usr/bin/git` is a shim that shows the
/// install dialog when no developer tools exist, so it is never executed directly; the real
/// binary found above is used instead.
public struct GitToolLocator: Sendable {
    public static let commandLineToolsGit = URL(fileURLWithPath: "/Library/Developer/CommandLineTools/usr/bin/git")
    public static let xcodeDefaultGit = URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Developer/usr/bin/git")
    public static let homebrewGits = [URL(fileURLWithPath: "/opt/homebrew/bin/git"), URL(fileURLWithPath: "/usr/local/bin/git")]
    public static let xcodeSelect = URL(fileURLWithPath: "/usr/bin/xcode-select")

    private let processRunner: any ProcessRunning
    private let isExecutable: @Sendable (URL) -> Bool

    /// - Parameters:
    ///   - processRunner: runs `xcode-select -p`.
    ///   - isExecutable: whether a candidate exists and is executable (tests inject a fake file system).
    public init(
        processRunner: any ProcessRunning = ProcessRunner(),
        isExecutable: @escaping @Sendable (URL) -> Bool = { FileManager.default.isExecutableFile(atPath: $0.path) }
    ) {
        self.processRunner = processRunner
        self.isExecutable = isExecutable
    }

    /// The git executable to use, `nil` when none is installed.
    public func locate() async -> URL? {
        if isExecutable(Self.commandLineToolsGit) { return Self.commandLineToolsGit }
        if let result = try? await processRunner.run(ProcessRequest(executable: Self.xcodeSelect, arguments: ["-p"], timeout: .seconds(5))),
           result.succeeded {
            let developer = result.standardOutputText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !developer.isEmpty {
                let candidate = URL(fileURLWithPath: developer, isDirectory: true).appendingPathComponent("usr/bin/git")
                if isExecutable(candidate) { return candidate }
            }
        }
        if isExecutable(Self.xcodeDefaultGit) { return Self.xcodeDefaultGit }
        return Self.homebrewGits.first(where: isExecutable)
    }
}

/// A Git repository root found for a folder.
public struct GitRepository: Sendable, Hashable {
    /// The working tree root (the folder containing `.git`).
    public var root: URL
    /// The git directory (`.git`, or the directory a `gitdir:` file points to for worktrees and
    /// submodules).
    public var gitDirectory: URL
    /// Whether the root is listed in `integrations.git.repositories`.
    public var isListed: Bool

    public init(root: URL, gitDirectory: URL, isListed: Bool) {
        self.root = root
        self.gitDirectory = gitDirectory
        self.isListed = isListed
    }

    /// The files whose changes invalidate the cached status (DEV-127): `HEAD`, `index`, `refs`.
    public var metadataPaths: [URL] {
        [gitDirectory.appendingPathComponent("HEAD"), gitDirectory.appendingPathComponent("index"),
         gitDirectory.appendingPathComponent("refs", isDirectory: true)]
    }
}

/// The Git settings of Settings ▸ Integrations ▸ Source control (DEV-123).
public struct GitIntegrationSettings: Sendable, Hashable {
    /// `integrations.git.showStatus`.
    public var showsStatus: Bool
    /// `integrations.git.detectRepositories` (default false, Windows parity).
    public var detectsRepositories: Bool
    /// `integrations.git.repositories`, resolved from their bookmarks.
    public var listedRepositories: [URL]

    public init(showsStatus: Bool = true, detectsRepositories: Bool = false, listedRepositories: [URL] = []) {
        self.showsStatus = showsStatus
        self.detectsRepositories = detectsRepositories
        self.listedRepositories = listedRepositories
    }
}

/// Finds the repository of a folder (DEV-123): walks up looking for `.git` (a directory, or a
/// `gitdir:` file for worktrees and submodules). Detected roots on network volumes and in cloud
/// storage (dataless files) are skipped unless listed explicitly.
public struct GitRepositoryLocator: Sendable {
    private let isRemoteOrCloud: @Sendable (URL) -> Bool

    /// - Parameter isRemoteOrCloud: whether a folder is on a network volume or inside cloud
    ///   storage (default: `volumeIsLocalKey` and the iCloud/File Provider roots).
    public init(isRemoteOrCloud: @escaping @Sendable (URL) -> Bool = GitRepositoryLocator.isRemoteOrCloud) {
        self.isRemoteOrCloud = isRemoteOrCloud
    }

    /// The repository that applies to `folder` under `settings`, `nil` when Git data must not
    /// be shown there.
    public func repository(for folder: URL, settings: GitIntegrationSettings) -> GitRepository? {
        guard settings.showsStatus else { return nil }
        let path = IntegrationSupport.canonicalPath(folder)
        let listedRoot = settings.listedRepositories
            .map(IntegrationSupport.canonicalPath)
            .filter { IntegrationSupport.path(path, isInside: $0) }
            .max { $0.count < $1.count }
        if let found = walkUp(from: URL(fileURLWithPath: path, isDirectory: true)) {
            let foundRoot = IntegrationSupport.canonicalPath(found.root)
            // The nearest repository belongs to a listed folder when it lies inside it
            // (submodules, nested repositories) or contains it (a listed subfolder).
            if let listedRoot, IntegrationSupport.path(foundRoot, isInside: listedRoot) || IntegrationSupport.path(listedRoot, isInside: foundRoot) {
                return GitRepository(root: found.root, gitDirectory: found.gitDirectory, isListed: true)
            }
            if settings.detectsRepositories, !isRemoteOrCloud(found.root) {
                return found
            }
        }
        return nil
    }

    /// Walks up from `folder` to the first folder containing `.git`.
    public func walkUp(from folder: URL) -> GitRepository? {
        var current = folder.standardizedFileURL
        while true {
            if let repository = gitRepository(at: current, isListed: false) { return repository }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path || current.path == "/" { return nil }
            current = parent
        }
    }

    /// The repository rooted at `root`, `nil` when `root` has no usable `.git`.
    public func gitRepository(at root: URL, isListed: Bool) -> GitRepository? {
        let dotGit = root.appendingPathComponent(".git")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) else { return nil }
        if isDirectory.boolValue {
            guard FileManager.default.fileExists(atPath: dotGit.appendingPathComponent("HEAD").path) else { return nil }
            return GitRepository(root: root, gitDirectory: dotGit, isListed: isListed)
        }
        guard let target = Self.gitDirectory(fromGitFile: dotGit) else { return nil }
        return GitRepository(root: root, gitDirectory: target, isListed: isListed)
    }

    /// Resolves a `.git` file (`gitdir: ../.git/worktrees/x`), relative to the file's folder.
    static func gitDirectory(fromGitFile file: URL) -> URL? {
        guard let data = try? Data(contentsOf: file, options: .uncached), data.count < 4096 else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        guard let line = text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("gitdir:") }) else { return nil }
        let value = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return nil }
        let url = value.hasPrefix("/")
            ? URL(fileURLWithPath: value, isDirectory: true)
            : file.deletingLastPathComponent().appendingPathComponent(value, isDirectory: true).standardizedFileURL // posix-name: POSIX path read from the gitdir line
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Network volumes (`volumeIsLocalKey` false) and cloud storage (iCloud Drive, File Provider).
    public static func isRemoteOrCloud(_ url: URL) -> Bool {
        let path = url.path
        if path.contains("/Library/Mobile Documents/") || path.contains("/Library/CloudStorage/") { return true }
        if (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == false { return true }
        // iCloud Desktop & Documents: the path says nothing, the item does.
        return CloudProviderDetector.reportsUbiquitousItem(url)
    }
}
