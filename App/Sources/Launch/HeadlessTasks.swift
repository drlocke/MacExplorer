import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerSystem
import Foundation

/// The work `main.swift` does before `NSApplication.run()`: the headless uninstall reset,
/// the descriptor limit and the forced language.
enum HeadlessTasks {
    /// Runs `--reset-integration [--purge]` (MAC-G076, D-70): restores Finder, removes
    /// `NSFileViewer`, unregisters the login item, unregisters from Launch Services, resets the
    /// privacy grants and, with `--purge` or `PURGE=1`, removes the user's data and MacExplorer's
    /// own Keychain items (the saved disk image and volume passwords; `make uninstall PURGE=1`).
    /// The Homebrew cask's `zap` therefore passes `--reset-integration` alone (D-107). No window is
    /// shown; the summary goes to standard output. Returns the process exit status (0 when every
    /// step succeeded).
    static func runIntegrationReset(arguments: [String], environment: [String: String]) -> Int32 {
        let options = IntegrationReset.headlessOptions(arguments: arguments, environment: environment)
        let reset = IntegrationReset(keychainCleaner: MacExplorerKeychain().cleaner)
        let box = ReportBox()
        Task { @MainActor in
            box.report = await reset.run(options)
            CFRunLoopStop(CFRunLoopGetMain())
        }
        // The steps may deliver completions on the main queue, so the main run loop keeps running.
        while box.report == nil {
            CFRunLoopRun()
        }
        let result = box.report ?? IntegrationResetReport()
        let text = result.summaryLines.joined(separator: "\n") + "\n"
        FileHandle.standardOutput.write(Data(text.utf8))
        Log.app.notice("Headless integration reset finished (success: \(result.succeeded, privacy: .public))")
        return result.succeeded ? 0 : 1
    }

    /// Holds the report of the reset until the run loop stops.
    private final class ReportBox {
        var report: IntegrationResetReport?
    }

    /// Raises the soft `RLIMIT_NOFILE` (OPS-G018, TABS-G11) unless `-MXTestForceNOFILE` keeps a
    /// lower limit for the descriptor stress test (OPS-G022). Returns the limit in effect.
    @discardableResult
    static func configureDescriptorLimit(_ arguments: LaunchArguments) -> Int {
        // macOS 27: `+[NSFileHandle initialize]` raises the soft limit itself (by 2304, first
        // reached from AppKit's state restoration after launch), which would overwrite the value
        // set here. Initializing the class first keeps a forced limit and the raised one in effect.
        _ = FileHandle.standardError
        let initial = DescriptorLimit.current()
        if let forced = arguments.forcedDescriptorLimit {
            var limit = rlimit()
            if getrlimit(RLIMIT_NOFILE, &limit) == 0 {
                limit.rlim_cur = min(rlim_t(forced), limit.rlim_max)
                if setrlimit(RLIMIT_NOFILE, &limit) != 0 {
                    Log.app.error("setrlimit(RLIMIT_NOFILE, \(forced, privacy: .public)) failed with errno \(errno, privacy: .public)")
                }
            }
            let now = DescriptorLimit.current()?.soft ?? rlim_t(forced)
            Log.app.notice("Descriptor limit forced to \(now, privacy: .public) (initial \(initial?.soft ?? 0, privacy: .public))")
            return Int(now)
        }
        let raised = DescriptorLimit.raiseSoftLimit()
        Log.app.notice("Descriptor limit: initial \(initial?.soft ?? 0, privacy: .public), now \(raised, privacy: .public)")
        return Int(raised)
    }

    /// Applies `-MacExplorerLanguage <code>`: every MacExplorer string lookup uses that language
    /// (`LocalizationOverride.globalLanguage`; system panels keep the system language).
    static func applyLanguage(_ arguments: LaunchArguments) {
        guard let language = arguments.language else { return }
        LocalizationOverride.globalLanguage = language
        Log.app.notice("Forced language \(language, privacy: .public)")
    }
}
