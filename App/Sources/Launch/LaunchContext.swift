import AppKit
import ExplorerCore
import Foundation

/// How this process runs.
nonisolated enum RunMode: Hashable, Sendable {
    /// The normal app: the user's stores, session restore, system integration.
    case normal
    /// The host of the hosted `MacExplorerTests`: no environment is built at launch; every test
    /// builds its own ``AppEnvironment`` on temporary roots and nothing touches the user's data.
    case hostedTests
    /// `--snapshot`: one window on temporary stores, rendered into PNG files, then quit.
    case snapshot(LaunchArguments.SnapshotRequest)

    /// The mode of this process: hosted tests are recognized by the environment variables
    /// `xcodebuild test` sets for the test host (the test bundle itself is injected later).
    static func current(arguments: LaunchArguments = .current, environment: [String: String] = ProcessInfo.processInfo.environment) -> RunMode {
        if isHostingTests(environment: environment) { return .hostedTests }
        if let snapshot = arguments.snapshot { return .snapshot(snapshot) }
        return .normal
    }

    /// Whether the environment is the one of a hosted XCTest / Swift Testing run.
    static func isHostingTests(environment: [String: String]) -> Bool {
        ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"].contains { environment[$0] != nil }
    }

    /// The defaults that keep AppKit's window restoration out of test and snapshot processes:
    /// they never reopen saved windows and never show "The last time you opened MacExplorer, it
    /// unexpectedly quit while reopening windows" (a modal alert that would block a test host or
    /// a snapshot child until someone clicks it). `nil` for the normal app.
    var windowPersistenceDefaults: [String: Any]? {
        guard self != .normal else { return nil }
        return ["ApplePersistenceIgnoreState": true, "NSQuitAlwaysKeepsWindows": false]
    }

    /// Registers ``windowPersistenceDefaults`` before `NSApplication` finishes launching (the
    /// registration domain, so an explicit argument still wins).
    func configureWindowPersistence(_ defaults: UserDefaults = .standard) {
        guard let values = windowPersistenceDefaults else { return }
        defaults.register(defaults: values)
    }
}

/// The facts of this launch the session restore needs (TAB-070, TAB-071, MAC-G074): whether it
/// is a login launch and which modifier keys were held.
struct LaunchContext: Hashable {
    /// A normal or a login launch.
    var kind: SessionState.LaunchKind
    /// ⇧ held at launch: the session restore is skipped once (TAB-070).
    var isShiftHeld: Bool
    /// ⌥ held at launch: "Start with default settings?" (MAC-G074).
    var isOptionHeld: Bool

    /// A context.
    init(kind: SessionState.LaunchKind = .normal, isShiftHeld: Bool = false, isOptionHeld: Bool = false) {
        self.kind = kind
        self.isShiftHeld = isShiftHeld
        self.isOptionHeld = isOptionHeld
    }

    /// The context of the running launch: the launch Apple Event (`keyAEPropData` =
    /// `keyAELaunchedAsLogInItem` for login items and "Reopen windows when logging back in") and
    /// the modifier keys held now. Read in `applicationWillFinishLaunching`.
    static func current(event: NSAppleEventDescriptor? = NSAppleEventManager.shared().currentAppleEvent,
                        modifierFlags: NSEvent.ModifierFlags = NSEvent.modifierFlags) -> LaunchContext {
        let flags = modifierFlags.intersection(.deviceIndependentFlagsMask)
        return LaunchContext(kind: isLoginLaunch(event) ? .login : .normal, isShiftHeld: flags.contains(.shift), isOptionHeld: flags.contains(.option))
    }

    /// Whether a launch event marks a login launch.
    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventClass == AEEventClass(kCoreEventClass),
              event.eventID == AEEventID(kAEOpenApplication) || event.eventID == AEEventID(kAEReopenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
}
