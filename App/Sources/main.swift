import AppKit
import ExplorerSystem
import Foundation

// The app is started manually (instead of `@main`) so that the headless tasks run before
// `NSApplicationMain` and the delegate exists before `NSApplication.run()` dispatches the
// launch Apple Events (open folder, reveal).
MainActor.assumeIsolated {
    let arguments = LaunchArguments.current
    if arguments.requestsIntegrationReset {
        // MAC-G076, D-70: `MacExplorer --reset-integration [--purge]` (make uninstall), no windows.
        exit(HeadlessTasks.runIntegrationReset(arguments: CommandLine.arguments, environment: ProcessInfo.processInfo.environment))
    }
    // VIEWS-G222: the Launch interval runs from here to the first frame of the first window.
    LaunchInstrumentation.beginLaunch()
    HeadlessTasks.configureDescriptorLimit(arguments)
    HeadlessTasks.applyLanguage(arguments)
    // The application object is MacExplorer's subclass (the digit-row fallback, MENUS-G7).
    let application = ExplorerApplication.shared
    let runMode = RunMode.current(arguments: arguments)
    // Test hosts and snapshot children never restore windows or ask to reopen them.
    runMode.configureWindowPersistence()
    let delegate = AppDelegate(runMode: runMode, arguments: arguments)
    application.delegate = delegate
    withExtendedLifetime(delegate) {
        application.run()
    }
}
