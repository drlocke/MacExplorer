import ExplorerCore
import Foundation

/// A terminal app MacExplorer knows how to open at a folder (`integrations.terminalApp`, DEV-128).
public struct TerminalApp: Sendable, Hashable, Identifiable {
    /// How a window or tab is opened at a folder.
    public enum Strategy: Sendable, Hashable {
        /// `NSWorkspace.open([folder], withApplicationAt:)`: the app opens a window at the folder
        /// (Terminal, iTerm2, Ghostty).
        case openFolder
        /// A URL of the app's own scheme; `{path}` is replaced by the percent-encoded path (Warp).
        case urlScheme(String)
        /// Launch a new instance with arguments; `{path}` is replaced by the path (WezTerm).
        case launchArguments([String])
        /// A system service that receives the folder (Terminal's and iTerm2's tab services);
        /// falls back to a new window when the service call fails (MAC-G091).
        case service(String)
        /// A command-line tool inside the app bundle, run with arguments (`wezterm cli spawn`);
        /// falls back to a new window when it fails.
        case bundledTool(relativePath: String, arguments: [String])
    }

    public var bundleIdentifier: String
    /// The app's name (a product name, not localized).
    public var name: String
    public var window: Strategy
    public var tab: Strategy
    /// Whether the app runs `.command` scripts it is asked to open (NAV-047 step 4).
    public var runsCommandFiles: Bool

    public init(bundleIdentifier: String, name: String, window: Strategy, tab: Strategy, runsCommandFiles: Bool) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.window = window
        self.tab = tab
        self.runsCommandFiles = runsCommandFiles
    }

    public var id: String { bundleIdentifier }

    /// Terminal (`com.apple.Terminal`), the default and the fallback of every other choice.
    public static let terminal = TerminalApp(
        bundleIdentifier: "com.apple.Terminal", name: "Terminal", window: .openFolder,
        tab: .service("New Terminal Tab at Folder"), runsCommandFiles: true
    )
    /// iTerm2 (`com.googlecode.iterm2`).
    public static let iTerm2 = TerminalApp(
        bundleIdentifier: "com.googlecode.iterm2", name: "iTerm2", window: .openFolder,
        tab: .service("New iTerm2 Tab Here"), runsCommandFiles: true
    )
    /// Ghostty (`com.mitchellh.ghostty`): opens folders in a new window; it has no external tab
    /// mechanism, so a tab request opens a window.
    public static let ghostty = TerminalApp(
        bundleIdentifier: "com.mitchellh.ghostty", name: "Ghostty", window: .openFolder, tab: .openFolder, runsCommandFiles: false
    )
    /// Warp (`dev.warp.Warp-Stable`) through its `warp://action/…` URL scheme.
    public static let warp = TerminalApp(
        bundleIdentifier: "dev.warp.Warp-Stable", name: "Warp", window: .urlScheme("warp://action/new_window?path={path}"),
        tab: .urlScheme("warp://action/new_tab?path={path}"), runsCommandFiles: false
    )
    /// WezTerm (`com.github.wez.wezterm`): `wezterm start --cwd` for windows, `wezterm cli spawn
    /// --cwd` for a tab in the running instance.
    public static let wezTerm = TerminalApp(
        bundleIdentifier: "com.github.wez.wezterm", name: "WezTerm", window: .launchArguments(["start", "--cwd", "{path}"]),
        tab: .bundledTool(relativePath: "Contents/MacOS/wezterm", arguments: ["cli", "spawn", "--cwd", "{path}"]), runsCommandFiles: false
    )

    /// Every terminal of the `integrations.terminalApp` pop-up, in menu order.
    public static let known: [TerminalApp] = [terminal, iTerm2, ghostty, warp, wezTerm]

    /// The known terminal with a bundle identifier (case-insensitive).
    public static func known(bundleIdentifier: String) -> TerminalApp? {
        known.first { $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier) == .orderedSame }
    }
}

/// The terminal that a request uses after resolving the setting.
public struct TerminalResolution: Sendable, Hashable {
    public var terminal: TerminalApp
    public var applicationURL: URL
    /// The configured app is not installed (or unknown), so Terminal is used (DEV-128).
    public var isFallback: Bool
    public var configuredBundleIdentifier: String

    /// The inline note shown for a fallback ("“Warp” isn’t installed. Terminal is used instead.").
    public var note: String? {
        guard isFallback else { return nil }
        let name = TerminalApp.known(bundleIdentifier: configuredBundleIdentifier)?.name ?? configuredBundleIdentifier
        return loc("terminal.missingFallback \(name)")
    }
}

/// Opens terminal windows and tabs at folders and runs typed command lines in the terminal
/// (DEV-128, MAC-G091, NAV-047).
public final class TerminalLauncher: Sendable {
    /// The per-user folder for the temporary `.command` files of NAV-047.
    public static func defaultCommandDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("MacExplorer/Commands", isDirectory: true)
    }

    private let workspace: any WorkspaceClient
    private let services: any ServicePerforming
    private let processRunner: any ProcessRunning
    private let commandDirectory: URL
    private let queue = IntegrationSupport.makeQueue("terminal")

    /// - Parameters:
    ///   - workspace: opens apps and URLs.
    ///   - services: performs Terminal's and iTerm2's tab services.
    ///   - processRunner: runs bundled command-line tools (WezTerm's `cli spawn`).
    ///   - commandDirectory: where `.command` files are written (NAV-047).
    public init(
        workspace: any WorkspaceClient = SystemWorkspace(),
        services: any ServicePerforming = SystemServicePerformer(),
        processRunner: any ProcessRunning = ProcessRunner(),
        commandDirectory: URL = TerminalLauncher.defaultCommandDirectory()
    ) {
        self.workspace = workspace
        self.services = services
        self.processRunner = processRunner
        self.commandDirectory = commandDirectory
    }

    /// The known terminals that are installed, with their app URLs (Settings pop-up).
    public func installedTerminals() async -> [(terminal: TerminalApp, applicationURL: URL)] {
        let workspace = workspace
        return await IntegrationSupport.run(on: queue) {
            TerminalApp.known.compactMap { terminal in
                workspace.applicationURL(bundleIdentifier: terminal.bundleIdentifier).map { (terminal, $0) }
            }
        }
    }

    /// Resolves `integrations.terminalApp`: a configured app that is not installed or unknown
    /// falls back to Terminal.
    public func resolve(bundleIdentifier: String) async throws(ExplorerError) -> TerminalResolution {
        let workspace = workspace
        let result: TerminalResolution? = await IntegrationSupport.run(on: queue) {
            if let terminal = TerminalApp.known(bundleIdentifier: bundleIdentifier),
               let url = workspace.applicationURL(bundleIdentifier: terminal.bundleIdentifier) {
                return TerminalResolution(terminal: terminal, applicationURL: url, isFallback: false, configuredBundleIdentifier: bundleIdentifier)
            }
            guard let url = workspace.applicationURL(bundleIdentifier: TerminalApp.terminal.bundleIdentifier) else { return nil }
            return TerminalResolution(terminal: .terminal, applicationURL: url, isFallback: true, configuredBundleIdentifier: bundleIdentifier)
        }
        guard let result else { throw ExplorerError(.notFound, itemName: TerminalApp.terminal.name) }
        return result
    }

    /// The folder a terminal opens at: the target itself when it is a folder (packages count as
    /// files), otherwise its parent folder (DEV-128).
    public static func workingFolder(for target: URL) -> URL {
        let resolved = target.resolvingSymlinksInPath()
        let values = try? resolved.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        if values?.isDirectory == true, values?.isPackage != true { return resolved }
        return resolved.deletingLastPathComponent()
    }

    /// `tools.openInTerminal`: a new window of the configured terminal at the target's folder.
    @discardableResult
    public func openWindow(at target: URL, terminalBundleIdentifier: String) async throws(ExplorerError) -> TerminalResolution {
        let resolution = try await resolve(bundleIdentifier: terminalBundleIdentifier)
        let folder = Self.workingFolder(for: target)
        try await perform(resolution.terminal.window, folder: folder, resolution: resolution)
        Log.system.info("Opened \(resolution.terminal.name, privacy: .public) at \(folder.path, privacy: .private)")
        return resolution
    }

    /// `tools.openInTerminalTab` (⌥ alternate, MAC-G091): a new tab at the target's folder; when
    /// the tab mechanism fails, a new window opens instead.
    @discardableResult
    public func openTab(at target: URL, terminalBundleIdentifier: String) async throws(ExplorerError) -> TerminalResolution {
        let resolution = try await resolve(bundleIdentifier: terminalBundleIdentifier)
        let folder = Self.workingFolder(for: target)
        do throws(ExplorerError) {
            try await perform(resolution.terminal.tab, folder: folder, resolution: resolution)
        } catch {
            Log.system.error("Opening a terminal tab failed (\(error.kind.classID, privacy: .public)); opening a window")
            try await perform(resolution.terminal.window, folder: folder, resolution: resolution)
        }
        return resolution
    }

    /// Runs a typed command line in the terminal (NAV-047 step 4): writes a `.command` file (mode
    /// 0700) containing `cd -- '<folder>' && <command line>` and opens it with the terminal (Terminal
    /// when the configured app does not run command files). Returns the script's URL.
    @discardableResult
    public func runCommand(_ commandLine: String, in folder: URL, terminalBundleIdentifier: String) async throws(ExplorerError) -> URL {
        let runner = try await commandRunner(terminalBundleIdentifier: terminalBundleIdentifier)
        let directory = commandDirectory
        let contents = Self.commandFileContents(commandLine: commandLine, folder: folder)
        let script: URL
        do {
            script = try await IntegrationSupport.run(on: queue) {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                let url = directory.appendingPathComponent("MacExplorer-\(UUID().uuidString).command") // posix-name: fixed prefix plus a UUID
                guard FileManager.default.createFile(atPath: url.path, contents: Data(contents.utf8), attributes: [.posixPermissions: 0o700]) else {
                    throw ExplorerError(.writeFailed, url: url)
                }
                return url
            }
        } catch {
            throw ExplorerError(error, url: directory)
        }
        try await openScript(script, with: runner)
        return script
    }

    /// The configured terminal when it runs command files, else Terminal.
    func commandRunner(terminalBundleIdentifier: String) async throws(ExplorerError) -> TerminalResolution {
        let resolution = try await resolve(bundleIdentifier: terminalBundleIdentifier)
        return resolution.terminal.runsCommandFiles ? resolution : try await resolve(bundleIdentifier: TerminalApp.terminal.bundleIdentifier)
    }

    /// Opens a command file with a terminal.
    func openScript(_ script: URL, with runner: TerminalResolution) async throws(ExplorerError) {
        do {
            try await workspace.open([script], withApplicationAt: runner.applicationURL, options: .userOpen)
        } catch {
            throw ExplorerError(error, url: script)
        }
    }

    /// Runs blocking work with the folder of the command files on the launcher's queue.
    func onQueue<T: Sendable>(_ work: @escaping @Sendable (_ commandDirectory: URL) throws -> T) async throws -> T {
        let directory = commandDirectory
        return try await IntegrationSupport.run(on: queue) { try work(directory) }
    }

    /// Removes the command files and SSH sessions of earlier launches (called at launch, NAV-047, SRV-011).
    public func removeStaleCommandFiles() async {
        let directory = commandDirectory
        await IntegrationSupport.run(on: queue) {
            guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
            for file in files where file.lastPathComponent.hasPrefix(SSHPasswordSession.directoryPrefix)
                || (file.pathExtension == "command" && file.lastPathComponent.hasPrefix("MacExplorer-")) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    /// The script of a typed command line: `cd -- '<folder>' && <command line>`.
    public static func commandFileContents(commandLine: String, folder: URL) -> String {
        "#!/bin/zsh\ncd -- \(IntegrationSupport.shellQuoted(folder.path)) && \(commandLine)\n"
    }

    /// The first AutoSuggest row of NAV-047: "Run “ls” in Terminal" / „„ls“ im Terminal ausführen“.
    public static func runCommandTitle(_ command: String) -> String {
        loc("terminal.runCommand \(command)")
    }

    // MARK: - Strategies

    /// Characters allowed unescaped in a URL query value (`&`, `=`, `+`, `?` and `#` are escaped).
    static let queryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&=+?#")
        return set
    }()

    private func perform(_ strategy: TerminalApp.Strategy, folder: URL, resolution: TerminalResolution) async throws(ExplorerError) {
        switch strategy {
        case .openFolder:
            do {
                try await workspace.open([folder], withApplicationAt: resolution.applicationURL, options: .userOpen)
            } catch {
                throw ExplorerError(error, url: folder)
            }
        case .urlScheme(let template):
            let encoded = folder.path.addingPercentEncoding(withAllowedCharacters: Self.queryValueAllowed) ?? folder.path
            guard let url = URL(string: template.replacingOccurrences(of: "{path}", with: encoded)) else {
                throw ExplorerError(.unsupported, url: folder, itemName: resolution.terminal.name)
            }
            let workspace = workspace
            let opened = await IntegrationSupport.run(on: queue) { workspace.open(url) }
            guard opened else { throw ExplorerError(.unsupported, url: folder, itemName: resolution.terminal.name) }
        case .launchArguments(let arguments):
            let options = AppOpenOptions(arguments: arguments.map { $0.replacingOccurrences(of: "{path}", with: folder.path) },
                                         createsNewApplicationInstance: true)
            do {
                try await workspace.openApplication(at: resolution.applicationURL, options: options)
            } catch {
                throw ExplorerError(error, url: folder)
            }
        case .service(let name):
            guard await services.perform(service: name, withFolder: folder) else {
                throw ExplorerError(.unsupported, url: folder, itemName: resolution.terminal.name)
            }
        case .bundledTool(let relativePath, let arguments):
            let tool = resolution.applicationURL.appendingPathComponent(relativePath) // posix-name: fixed bundle-relative tool path from the terminal catalog
            let request = ProcessRequest(executable: tool, arguments: arguments.map { $0.replacingOccurrences(of: "{path}", with: folder.path) },
                                         timeout: .seconds(5))
            do {
                _ = try await processRunner.run(request).checked(tool: tool.lastPathComponent)
            } catch {
                throw ExplorerError(error, url: folder)
            }
        }
    }
}
