import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerSystem
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Launch arguments, run modes and the launch context (plan §4.7, MAC-G074, MAC-G076, TAB-071).
    @Suite(.timeLimit(.minutes(2))) struct LaunchTests {
        @Test func theTestHostRunsInHostedTestModeWithoutAnEnvironment() throws {
            let delegate = try #require(NSApp.delegate as? AppDelegate)
            #expect(delegate.runMode == .hostedTests)
            #expect(RunMode.isHostingTests(environment: ProcessInfo.processInfo.environment))
            #expect(!RunMode.isHostingTests(environment: ["HOME": "/Users/alex"]))
        }

        @Test func runModeFollowsTheSnapshotArgument() throws {
            let arguments = LaunchArguments(["MacExplorer", "--snapshot", "/tmp/out"])
            let request = try #require(arguments.snapshot)
            #expect(RunMode.current(arguments: arguments, environment: [:]) == .snapshot(request))
            #expect(RunMode.current(arguments: LaunchArguments(["MacExplorer"]), environment: [:]) == .normal)
            #expect(RunMode.current(arguments: arguments, environment: ["XCTestConfigurationFilePath": "x"]) == .hostedTests)
        }

        /// Test hosts and snapshot children never restore windows, so AppKit's "reopen windows?"
        /// alert never blocks them; the normal app keeps the system behaviour.
        @Test func onlyTheNormalAppRestoresWindows() throws {
            #expect(UserDefaults.standard.bool(forKey: "ApplePersistenceIgnoreState"), "the test host ignores saved window state")
            let snapshot = try #require(LaunchArguments(["MacExplorer", "--snapshot", "/tmp/out"]).snapshot)
            #expect(RunMode.snapshot(snapshot).windowPersistenceDefaults?["ApplePersistenceIgnoreState"] as? Bool == true)
            #expect(RunMode.hostedTests.windowPersistenceDefaults?["NSQuitAlwaysKeepsWindows"] as? Bool == false)
            #expect(RunMode.normal.windowPersistenceDefaults == nil)
        }

        @Test func parsesEveryArgument() {
            let arguments = LaunchArguments([
                "MacExplorer", "--reset-settings", "-MacExplorerLanguage", "de", "--debug-menu", "--snapshot", "/tmp/shots",
                "--snapshot-location", "home", "--snapshot-layout", "details", "--snapshot-appearance", "Dark", "--snapshot-name", "x y",
                "-MXTestForceNOFILE", "256",
            ])
            #expect(arguments.requestsSettingsReset)
            #expect(!arguments.requestsIntegrationReset)
            #expect(arguments.language == "de")
            #expect(arguments.showsDebugMenu)
            #expect(arguments.forcedDescriptorLimit == 256)
            let snapshot = arguments.snapshot
            #expect(snapshot?.outputDirectory.path == "/tmp/shots")
            #expect(snapshot?.location == "home")
            #expect(snapshot?.layout == .details)
            #expect(snapshot?.appearance == .dark)
            #expect(snapshot?.fileStem(language: "de") == "x_y")
        }

        @Test func aRelaunchAfterTheResetDoesNotResetAgain() {
            let arguments = LaunchArguments(["MacExplorer", "--reset-settings", LaunchArguments.relaunchedAfterReset])
            #expect(!arguments.requestsSettingsReset)
            #expect(arguments.isRelaunchAfterReset)
        }

        @Test func recognizesTheHeadlessUninstallReset() {
            #expect(LaunchArguments(["MacExplorer", IntegrationReset.headlessArgument, "--purge"]).requestsIntegrationReset)
            #expect(!LaunchArguments(["MacExplorer"]).requestsIntegrationReset)
        }

        @Test func snapshotFileStemsAreDerivedFromTheOptions() {
            let request = LaunchArguments.SnapshotRequest(outputDirectory: URL(fileURLWithPath: "/tmp"), location: "/Users/alex/Documents",
                                                          layout: .details, appearance: .light, name: nil)
            #expect(request.fileStem(language: "en") == "Documents-details-light-en")
            #expect(LaunchArguments.SnapshotRequest.sanitized("a/b:c") == "a_b_c")
            #expect(LaunchArguments.SnapshotRequest.sanitized("///") == "snapshot")
        }

        @Test func ignoresIncompleteValues() {
            let arguments = LaunchArguments(["MacExplorer", "-MacExplorerLanguage", "--debug-menu", "-MXTestForceNOFILE", "zero"])
            #expect(arguments.language == nil)
            #expect(arguments.showsDebugMenu)
            #expect(arguments.forcedDescriptorLimit == nil)
            #expect(arguments.snapshot == nil)
        }

        @Test func detectsLoginLaunchesFromTheLaunchEvent() {
            let login = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication), targetDescriptor: nil,
                                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            login.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)), forKeyword: AEKeyword(keyAEPropData))
            #expect(LaunchContext.isLoginLaunch(login))
            let normal = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication), targetDescriptor: nil,
                                                returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            #expect(!LaunchContext.isLoginLaunch(normal))
            #expect(!LaunchContext.isLoginLaunch(nil))
            let context = LaunchContext.current(event: login, modifierFlags: [.shift])
            #expect(context.kind == .login)
            #expect(context.isShiftHeld)
            #expect(!context.isOptionHeld)
        }

        @Test func theDescriptorLimitIsRaisedAtLaunch() throws {
            let limit = try #require(DescriptorLimit.current())
            #expect(limit.soft > 256 || limit.hard <= 256)
        }

        @Test func theForcedLanguageReachesTheAppStrings() {
            let english = LocalizationOverride.withLanguage("en") { loc("menu.empty") }
            let german = LocalizationOverride.withLanguage("de") { loc("menu.empty") }
            #expect(english == "No Items")
            #expect(german == "Keine Objekte")
            #expect(LocalizationOverride.withLanguage("de") { loc("quit.runningOperations \(2)") }.hasPrefix("2 Dateivorgänge"))
            #expect(LocalizationOverride.withLanguage("en") { loc("quit.runningOperations \(1)") }.hasPrefix("1 file operation is"))
        }
    }
}
