import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerStores
import ExplorerSystem
import Foundation

/// The background work of a normal launch, after the windows are restored (the requests of
/// waves 1–3). Nothing here delays the first window; every step runs off the main actor where it
/// touches the disk or other processes.
///
/// 1. The login shell's environment for `%VARIABLES%` and tools in the address bar (NAV-043).
/// 2. The tag registry's additive merge of Finder's favourite tags and the tags in use
///    (MAC-G022; the first launch seeds it).
/// 3. The Quick Look preview extensions of the preview pane (PANE-085).
/// 4. The temporary `.rdp` files of Connect with Remote Desktop (DEVICES-G2).
struct LaunchMaintenance {
    /// What one run did (tests, the log).
    struct Report: Hashable {
        /// The number of login-shell variables read (`nil` = not read).
        var loginShellVariables: Int?
        /// The tags the registry merge added.
        var addedTags: [String] = []
        /// Whether the Quick Look catalog was refreshed.
        var refreshedQuickLookCatalog = false
        /// The number of temporary remote-desktop files removed (`nil` = not cleaned).
        var removedRemoteDesktopFiles: Int?
    }

    /// Runs the shells and `pluginkit`.
    var processRunner: any ProcessRunning
    /// The login shell (`nil` = the environment is not read).
    var loginShell: URL?
    /// Finder's favourite tag names (MAC-G022).
    var favoriteTagNames: @Sendable () -> [String]
    /// The caches folder of the temporary `.rdp` files (`nil` = no cleanup).
    var cachesDirectory: URL?
    /// Whether the Quick Look extensions are discovered.
    var refreshesQuickLookCatalog: Bool

    /// The production work: the user's shell, Finder's preferences, `~/Library/Caches`.
    static func production(finderPreferences: FinderPreferencesReader) -> LaunchMaintenance {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        return LaunchMaintenance(processRunner: ProcessRunner(), loginShell: LoginShellEnvironment.userShell(),
                                 favoriteTagNames: { finderPreferences.favoriteTagNames }, cachesDirectory: caches, refreshesQuickLookCatalog: true)
    }

    /// Runs every step for an environment.
    @discardableResult
    func run(in environment: AppEnvironment) async -> Report {
        var report = Report()
        let app = environment.app
        let runner = processRunner
        if let loginShell {
            let variables = await LoginShellEnvironment.read(runner: runner, shell: loginShell)
            app.loginShellEnvironment = variables
            report.loginShellVariables = variables.count
        }
        let favorites = favoriteTagNames
        let usage = app.services.locations.tagUsage
        let seed = await Task.detached {
            TagRegistryStore.Seed(favoriteNames: favorites(), tagsInUse: await usage?.tagUsage() ?? [])
        }.value
        report.addedTags = await app.stores.tags.merge(seed)
        if refreshesQuickLookCatalog {
            await environment.quickLookCatalog.refresh(using: runner)
            report.refreshedQuickLookCatalog = true
        }
        if let cachesDirectory {
            let launcher = RemoteAccessLauncher(temporaryDirectory: RemoteAccessLauncher.defaultTemporaryDirectory(cachesDirectory: cachesDirectory))
            report.removedRemoteDesktopFiles = await launcher.deleteTemporaryFiles()
        }
        Log.app.notice("""
            Launch maintenance: \(report.loginShellVariables ?? -1, privacy: .public) login-shell variables, \
            \(report.addedTags.count, privacy: .public) tags added, \(report.removedRemoteDesktopFiles ?? 0, privacy: .public) RDP files removed
            """)
        return report
    }
}
