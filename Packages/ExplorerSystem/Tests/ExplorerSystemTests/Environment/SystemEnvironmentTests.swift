import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

// MARK: - SystemLinks

@Suite(.timeLimit(.minutes(3)))
struct SystemLinksTests {
    @Test func everyPaneIsASystemSettingsDeepLink() {
        for pane in SystemSettingsPane.allCases {
            #expect(pane.url.scheme == "x-apple.systempreferences", "\(pane)")
        }
        #expect(SystemSettingsPane.fullDiskAccess.url.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
        #expect(SystemSettingsPane.automation.url.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
        #expect(SystemSettingsPane.filesAndFolders.url.absoluteString.hasSuffix("?Privacy_FilesAndFolders"))
        #expect(SystemSettingsPane.localNetwork.url.absoluteString.hasSuffix("?Privacy_LocalNetwork"))
        #expect(SystemSettingsPane.appManagement.url.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")
        #expect(!SystemSettingsPane.appManagement.usesSettingsExtension)
        #expect(SystemSettingsPane.keyboard.url.absoluteString == "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
        #expect(SystemSettingsPane.systemSettings.url.absoluteString == "x-apple.systempreferences:")
    }

    static let extensionsFolder = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions")
    static var installedExtensionIdentifiers: Set<String> {
        let bundles = (try? FileManager.default.contentsOfDirectory(at: extensionsFolder, includingPropertiesForKeys: nil)) ?? []
        return Set(bundles.compactMap { Bundle(url: $0)?.bundleIdentifier })
    }

    /// Whether this Mac is a virtual machine (`kern.hv_vmm_present`): GitHub's hosted runners lack
    /// some hardware panes (for example Touch ID), so the check below only runs on real Macs.
    static var isVirtualMachine: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("kern.hv_vmm_present", &value, &size, nil, 0) == 0 && value == 1
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: SystemLinksTests.extensionsFolder.path) && !SystemLinksTests.isVirtualMachine))
    func settingsExtensionIdentifiersExistOnThisSystem() {
        let installed = Self.installedExtensionIdentifiers
        for pane in SystemSettingsPane.allCases where pane.usesSettingsExtension {
            #expect(installed.contains(pane.paneIdentifier ?? ""), "missing \(pane.paneIdentifier ?? "")")
        }
    }

    @Test func openingAPaneOpensItsURLThroughTheWorkspace() async {
        let workspace = WorkspaceRecorder()
        let links = SystemLinks(workspace: workspace)
        #expect(await links.open(.fullDiskAccess))
        #expect(workspace.calls == [.openURL(SystemSettingsPane.fullDiskAccess.url)])
        workspace.openURLResult = false
        #expect(await links.open(.sound) == false)
    }

    @Test func systemAppsResolveThroughLaunchServicesOrTheirStandardLocation() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try AppBundleFixture.make(in: directory.url, name: "Disk Utility", bundleIdentifier: "com.apple.DiskUtility")
        let workspace = WorkspaceRecorder()
        workspace.bundles["com.apple.DiskUtility"] = bundle
        let links = SystemLinks(workspace: workspace, fileExists: { _ in false })
        #expect(await links.applicationURL(of: .diskUtility) == bundle)
        #expect(await links.applicationURL(of: .activityMonitor) == nil)
        #expect(await links.isInstalled(.activityMonitor) == false)
        #expect(await links.displayName(of: .diskUtility) == "Disk Utility")
        try await links.open(.diskUtility)
        #expect(workspace.calls.last == .openApplication(bundle, arguments: [], newInstance: false))
        await #expect(throws: ExplorerError.self) { try await links.open(.activityMonitor) }

        let standard = SystemLinks(workspace: WorkspaceRecorder(), fileExists: { $0 == SystemApp.timeMachine.standardLocation.path })
        #expect(await standard.applicationURL(of: .timeMachine) == SystemApp.timeMachine.standardLocation)
    }

    @Test func systemAppBundleIdentifiersAndLocations() {
        #expect(SystemApp.finder.bundleIdentifier == "com.apple.finder")
        #expect(SystemApp.finder.standardLocation.path == "/System/Library/CoreServices/Finder.app")
        #expect(SystemApp.timeMachine.standardLocation.path == "/System/Applications/Time Machine.app")
        #expect(Set(SystemApp.allCases.map(\.bundleIdentifier)).count == SystemApp.allCases.count)
    }
}

// MARK: - PermissionsService

@Suite(.timeLimit(.minutes(3)))
struct PermissionsServiceTests {
    struct ScriptedProbe: PrivacyProbing {
        var results: [String: PrivacyProbeResult]
        func probe(_ url: URL) -> PrivacyProbeResult { results[url.lastPathComponent] ?? .missing }
    }

    @Test func theFirstConclusiveProbeDecides() async {
        let home = URL(fileURLWithPath: "/Users/alex")
        let denied = PermissionsService(homeDirectory: home, prober: ScriptedProbe(results: [".Trash": .permissionDenied, "Safari": .readable]))
        #expect(await denied.fullDiskAccessStatus() == .denied)
        let granted = PermissionsService(homeDirectory: home, prober: ScriptedProbe(results: [".Trash": .readable]))
        #expect(await granted.fullDiskAccessStatus() == .granted)
        let skipsMissing = PermissionsService(homeDirectory: home, prober: ScriptedProbe(results: ["Safari": .readable]))
        #expect(await skipsMissing.fullDiskAccessStatus() == .granted)
        let inconclusive = PermissionsService(homeDirectory: home, prober: ScriptedProbe(results: [".Trash": .inconclusive(errno: EACCES)]))
        #expect(await inconclusive.fullDiskAccessStatus() == .undetermined)
        #expect(await PermissionsService(homeDirectory: home, prober: ScriptedProbe(results: [:])).fullDiskAccessStatus() == .undetermined)
    }

    @Test func probeLocationsAreFullDiskAccessOnlyFolders() {
        let locations = PermissionsService.fullDiskAccessProbeLocations(homeDirectory: URL(fileURLWithPath: "/Users/alex"))
        #expect(locations.map(\.path) == ["/Users/alex/.Trash", "/Users/alex/Library/Safari", "/Users/alex/Library/Safari/Bookmarks.plist", "/Users/alex/Library/Mail"])
    }

    @Test func theRealProbeReadsTemporaryFolders() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Readable")
        let file = try directory.createFile("Readable/file.txt", contents: "x")
        let probe = FileSystemPrivacyProbe()
        #expect(probe.probe(folder) == .readable)
        #expect(probe.probe(file) == .readable)
        #expect(probe.probe(directory.url("Missing")) == .missing)
        let locked = try directory.createFolder("Locked")
        try directory.setPermissions("Locked", 0o000)
        defer { try? directory.setPermissions("Locked", 0o755) }
        // POSIX denial (EACCES) is not a privacy denial.
        #expect(probe.probe(locked) == .inconclusive(errno: EACCES))
        #expect(FileSystemPrivacyProbe.classify(EPERM) == .permissionDenied)
    }

    @Test func privacyPanesAndErrorClassification() async {
        let workspace = WorkspaceRecorder()
        let service = PermissionsService(probeLocations: [], links: SystemLinks(workspace: workspace))
        #expect(await service.openPrivacySettings(for: .fullDiskAccess))
        #expect(workspace.calls == [.openURL(SystemSettingsPane.fullDiskAccess.url)])
        #expect(PrivacyCategory.automation.settingsPane == .automation)
        #expect(PermissionsService.privacyCategory(for: ExplorerError(.privacyDenied), isInsideUserFolders: true) == .filesAndFolders)
        #expect(PermissionsService.privacyCategory(for: ExplorerError(.privacyDenied), isInsideUserFolders: false) == .fullDiskAccess)
        #expect(PermissionsService.privacyCategory(for: ExplorerError(.accessDenied), isInsideUserFolders: true) == nil)
    }

    @Test(arguments: [
        ("192.168.1.10", true), ("10.0.0.1", true), ("172.16.5.4", true), ("172.31.255.255", true), ("172.32.0.1", false),
        ("169.254.3.3", true), ("8.8.8.8", false), ("nas.local", true), ("NAS.local.", true), ("fe80::1", true), ("[fd00::2]", true),
        ("2001:db8::1", false), ("example.com", false), ("300.1.1.1", false),
    ])
    func localNetworkHosts(host: String, isLocal: Bool) {
        #expect(LocalNetworkPrivacy.isLocalNetworkHost(host) == isLocal)
    }

    @Test func localNetworkDenialDetection() {
        #expect(LocalNetworkPrivacy.isPolicyDenied(dnsServiceError: -65570))
        #expect(!LocalNetworkPrivacy.isPolicyDenied(dnsServiceError: -65563))
        #expect(LocalNetworkPrivacy.isProbablyDenied(posixCode: EHOSTUNREACH, host: "192.168.0.2"))
        #expect(!LocalNetworkPrivacy.isProbablyDenied(posixCode: EHOSTUNREACH, host: "example.com"))
        #expect(!LocalNetworkPrivacy.isProbablyDenied(posixCode: ECONNREFUSED, host: "192.168.0.2"))
    }
}

// MARK: - AccessibilityPreferencesReader

struct AccessibilityPreferencesReaderTests {
    struct FixedOptions: AccessibilityDisplayOptionsReading {
        var options: AccessibilityDisplayOptions
        @MainActor func displayOptions() -> AccessibilityDisplayOptions { options }
    }

    func reader(_ value: Any?) -> AccessibilityPreferencesReader {
        let preferences = PreferencesInMemory()
        preferences.setValue(value, forKey: AccessibilityPreferencesReader.fontSizeCategoryKey, in: .universalAccess)
        return AccessibilityPreferencesReader(preferences: preferences, displayOptionsReader: FixedOptions(options: .standard),
                                              bundleIdentifier: "de.macexplorer.MacExplorer")
    }

    @Test func defaultMissingMalformedAndUnknownValuesAre100Percent() {
        #expect(reader(["global": "DEFAULT", "version": "3.0", "com.apple.finder": "UseGlobal"]).systemTextScale() == 1.0)
        #expect(reader(nil).systemTextScale() == 1.0)
        #expect(reader(42).systemTextScale() == 1.0)
        #expect(reader(["global": 7]).systemTextScale() == 1.0)
        #expect(reader(["global": "SOMETHING_NEW"]).systemTextScale() == 1.0)
        #expect(reader([1, 2, 3]).systemTextScale() == 1.0)
        #expect(reader(Data([0xFF])).systemTextScale() == 1.0)
    }

    @Test func everySliderPositionMapsToTheStepNearestToItsPointSize() {
        // D-66: 85, 100, 125, 150, 175, 200 and 225 %.
        #expect(AccessibilityPreferencesReader.textScaleSteps == [0.85, 1.0, 1.25, 1.5, 1.75, 2.0, 2.25])
        #expect(AccessibilityPreferencesReader.recordedPreferenceVersion == "3.0")
        // The value each position of the slider stores (macOS 27.0.1) and the step it maps to.
        let positions: [(stored: String, label: String, scale: Double)] = [
            ("XXXS", "9 pt", 0.85), ("XXS", "10 pt", 0.85), ("XS", "11 pt", 0.85), ("S", "12 pt", 0.85),
            ("DEFAULT", "Default", 1.0), ("M", "13 pt", 1.0), ("L", "14 pt", 1.0),
            ("XL", "15 pt", 1.25), ("XXL", "16 pt", 1.25), ("XXXL", "17 pt", 1.25),
            ("AX1", "20 pt", 1.5), ("AX2", "24 pt", 1.75), ("AX3", "29 pt", 2.25), ("AX4", "35 pt", 2.25), ("AX5", "42 pt", 2.25),
        ]
        #expect(AccessibilityPreferencesReader.recordedSliderPositions.map(\.name) == positions.map(\.stored), "slider order")
        #expect(AccessibilityPreferencesReader.recordedSliderPositions.map { $0.points.map { "\($0) pt" } ?? "Default" } == positions.map(\.label))
        for position in positions {
            let preference: [String: Any] = ["global": position.stored, "version": "3.0", "com.apple.finder": "UseGlobal"]
            #expect(reader(preference).systemTextScale() == position.scale, "\(position.stored) (\(position.label))")
        }
        // Moving the slider up never makes MacExplorer's text smaller, the ends reach 85 % and
        // 225 %, and every step is a D-66 step.
        let scales = AccessibilityPreferencesReader.recordedSliderPositions.map { AccessibilityPreferencesReader.textScale(forSliderPoints: $0.points) }
        #expect(scales == scales.sorted())
        #expect(scales.first == 0.85 && scales.last == 2.25)
        #expect(AccessibilityPreferencesReader.categoryScales.count == 15)
        for scale in AccessibilityPreferencesReader.categoryScales.values {
            #expect(AccessibilityPreferencesReader.textScaleSteps.contains(scale))
        }
        // The mapping is the step nearest to the slider's point size over the 13-pt body.
        #expect(AccessibilityPreferencesReader.bodyPointSize == 13)
        #expect(AccessibilityPreferencesReader.textScale(forSliderPoints: 26) == 2.0)
        #expect(AccessibilityPreferencesReader.textScale(forSliderPoints: 13) == 1.0)
        #expect(AccessibilityPreferencesReader.textScale(forSliderPoints: nil) == 1.0)
        // Other spellings of the stored values and a bare string value.
        #expect(reader(["global": "xl"]).systemTextScale() == 1.25)
        #expect(reader(["global": "Ax2"]).systemTextScale() == 1.75)
        #expect(reader("AX5").systemTextScale() == 2.25)
    }

    /// A11Y-G080 (recorded values): the slider table of the System Settings Accessibility
    /// extension of the macOS the suite runs on — the value each position stores and the point
    /// size its label shows, in slider order — equals the recording. Running the suite on macOS
    /// 26 and 27 checks the recording on both releases; the lookup only reads the system binary
    /// and changes no setting.
    @Test(.enabled(if: SystemSettingsTextSizeTable.extensionExists))
    func theRecordingMatchesTheSliderTableOfThisMacOS() throws {
        let table = try #require(SystemSettingsTextSizeTable.read(), "the text-size table was not found in \(SystemSettingsTextSizeTable.path); re-record A11Y-G080")
        let recorded = AccessibilityPreferencesReader.recordedSliderPositions.map { SystemSettingsTextSizeTable.Entry(name: $0.name, points: $0.points ?? 0) }
        #expect(table == recorded, "System Settings: \(table.map { "\($0.name)=\($0.points)" })")
    }

    @Test func dynamicTypeNamesAndUnknownNamesAre100Percent() {
        // System Settings stores the short names only; Dynamic Type names (which it writes for
        // UIKit apps elsewhere) and other spellings are not values of the preference.
        for name in ["UICTContentSizeCategoryXL", "UICTContentSizeCategoryAccessibilityM", "AccessibilityXXXL", "XSMALL", "EXTRALARGE",
                     "accessibility1", "Large", "LARGER", "AX6", "XXXXL", "Custom", "UseGlobal", ""] {
            #expect(reader(["global": name]).systemTextScale() == 1.0, "\(name)")
        }
    }

    @Test func aPerAppEntryWinsUnlessItNamesNoSize() {
        #expect(reader(["global": "DEFAULT", "de.macexplorer.MacExplorer": "XL"]).systemTextScale() == 1.25)
        #expect(reader(["global": "AX1", "de.macexplorer.MacExplorer": "UseGlobal"]).systemTextScale() == 1.5)
        #expect(reader(["global": "AX2", "de.macexplorer.MacExplorer": "Custom"]).systemTextScale() == 1.75)
        #expect(reader(["global": "XXS", "com.apple.finder": "AX5"]).systemTextScale() == 0.85, "another app's entry is ignored")
        #expect(reader(["global": "AX3", "de.macexplorer.MacExplorer": 3]).systemTextScale() == 2.25, "a malformed entry falls back")
    }

    @Test func nearestStepClampsToTheScale() {
        #expect(AccessibilityPreferencesReader.nearestStep(to: 0.5) == 0.85)
        #expect(AccessibilityPreferencesReader.nearestStep(to: 1.12) == 1.0)
        #expect(AccessibilityPreferencesReader.nearestStep(to: 1.2) == 1.25)
        #expect(AccessibilityPreferencesReader.nearestStep(to: 1.3) == 1.25)
        #expect(AccessibilityPreferencesReader.nearestStep(to: 9) == 2.25)
        #expect(AccessibilityPreferencesReader.nearestStep(to: .nan) == 1.0)
    }

    @Test func thePointerSizeIsReadDefensively() {
        func factor(_ value: Any?) -> Double {
            let preferences = PreferencesInMemory()
            preferences.setValue(value, forKey: AccessibilityPreferencesReader.pointerSizeKey, in: .universalAccess)
            return AccessibilityPreferencesReader(preferences: preferences, displayOptionsReader: FixedOptions(options: .standard))
                .pointerSizeFactor()
        }
        #expect(AccessibilityPreferencesReader.pointerSizeKey == "mouseDriverCursorSize")
        #expect(factor(nil) == 1.0)
        #expect(factor(3.0) == 3.0)
        #expect(factor(NSNumber(value: 1.5)) == 1.5)
        #expect(factor("2.25") == 2.25)
        #expect(factor(9.0) == 4.0)
        #expect(factor(0.4) == 1.0)
        #expect(factor(0) == 1.0)
        #expect(factor(-2) == 1.0)
        #expect(factor(Double.nan) == 1.0)
        #expect(factor(Double.infinity) == 1.0)
        #expect(factor("large") == 1.0)
        #expect(factor(["size": 3]) == 1.0)
        #expect(factor(Data([0x01])) == 1.0)
    }

    @Test func slowKeysAreReadDefensively() {
        func enabled(_ value: Any?) -> Bool {
            let preferences = PreferencesInMemory()
            preferences.setValue(value, forKey: AccessibilityPreferencesReader.slowKeysKey, in: .universalAccess)
            return AccessibilityPreferencesReader(preferences: preferences, displayOptionsReader: FixedOptions(options: .standard))
                .isSlowKeysEnabled()
        }
        #expect(!enabled(nil))
        #expect(enabled(true))
        #expect(enabled(NSNumber(value: 1)))
        #expect(enabled("YES"))
        #expect(!enabled(false))
        #expect(!enabled("maybe"))
        #expect(!enabled(["on": true]))
    }

    @MainActor @Test func displayOptionsComeFromTheReader() {
        let options = AccessibilityDisplayOptions(reduceMotion: true, increaseContrast: true, voiceOverEnabled: true)
        let reader = AccessibilityPreferencesReader(preferences: PreferencesInMemory(), displayOptionsReader: FixedOptions(options: options))
        #expect(reader.displayOptions() == options)
        _ = SystemAccessibilityDisplayOptions().displayOptions()
    }
}

// MARK: - SystemShortcutService

struct SystemShortcutServiceTests {
    final class FixtureSource: SymbolicHotKeysSource, @unchecked Sendable {
        let effective: [SymbolicHotKeyRecord]
        let preferences: Any?
        init(effective: [SymbolicHotKeyRecord], preferences: Any?) {
            self.effective = effective
            self.preferences = preferences
        }
        func effectiveHotKeys() -> [SymbolicHotKeyRecord] { effective }
        func preferenceEntries() -> Any? { preferences }
    }

    static func entry(enabled: Bool, keyCode: Int, modifiers: Int) -> [String: Any] {
        ["enabled": enabled, "value": ["parameters": [65535, keyCode, modifiers], "type": "standard"]]
    }

    let controlOne = PhysicalChord(keyCode: 18, modifiers: [.control])

    @Test func anEnabledKnownShortcutIsHard() {
        let service = SystemShortcutService(source: FixtureSource(
            effective: [SymbolicHotKeyRecord(keyCode: 18, carbonModifiers: 0x1000, isEnabled: true)],
            preferences: ["118": Self.entry(enabled: true, keyCode: 18, modifiers: 262144)]
        ))
        let conflict = LocalizationOverride.withLanguage("en") { service.snapshot().conflict(for: controlOne) }
        #expect(conflict == .hard(hotKeyID: 118, name: "Switch to Desktop 1"))
        #expect(conflict?.blocksBinding == true)
        LocalizationOverride.withLanguage("en") { #expect(conflict?.badge == "macOS: Switch to Desktop 1 (on)") }
        LocalizationOverride.withLanguage("de") {
            let german = service.snapshot().conflict(for: controlOne)
            #expect(german?.badge == "macOS: Zu Schreibtisch 1 wechseln (ein)")
        }
    }

    @Test func aDisabledShortcutIsLatent() {
        let service = SystemShortcutService(source: FixtureSource(
            effective: [SymbolicHotKeyRecord(keyCode: 18, carbonModifiers: 0x1000, isEnabled: false)],
            preferences: ["118": Self.entry(enabled: false, keyCode: 18, modifiers: 262144)]
        ))
        let conflict = service.snapshot().conflict(for: controlOne)
        #expect(conflict == .latent(hotKeyID: 118))
        #expect(conflict?.blocksBinding == false)
        LocalizationOverride.withLanguage("en") { #expect(conflict?.badge == "macOS shortcut, currently off") }
        LocalizationOverride.withLanguage("de") { #expect(conflict?.badge == "macOS-Kurzbefehl, derzeit aus") }
    }

    @Test func anEnabledShortcutWithoutKnownNameIsUnknownOwner() {
        let chord = PhysicalChord(keyCode: 1, modifiers: [.control, .command])
        let service = SystemShortcutService(source: FixtureSource(
            effective: [SymbolicHotKeyRecord(keyCode: 1, carbonModifiers: 0x1100, isEnabled: true)], preferences: nil))
        let conflict = service.snapshot().conflict(for: chord)
        #expect(conflict == .unknownOwner)
        LocalizationOverride.withLanguage("en") { #expect(conflict?.badge == "May be reserved by macOS") }
        LocalizationOverride.withLanguage("de") { #expect(conflict?.badge == "Möglicherweise von macOS reserviert") }
        #expect(service.snapshot().conflict(for: PhysicalChord(keyCode: 2, modifiers: [.command])) == nil)
    }

    @Test func effectiveDefaultsAreIdentifiedWithoutPreferences() {
        let service = SystemShortcutService(source: FixtureSource(
            effective: [SymbolicHotKeyRecord(keyCode: 49, carbonModifiers: 0x100, isEnabled: true)], preferences: [:]))
        let snapshot = service.snapshot()
        #expect(snapshot.hotKeys.first?.id == 64)
        LocalizationOverride.withLanguage("en") {
            #expect(snapshot.conflict(for: PhysicalChord(keyCode: 49, modifiers: [.command])) == .hard(hotKeyID: 64, name: "Show Spotlight search"))
        }
    }

    @Test func preferenceOnlyEntriesStillCount() {
        let service = SystemShortcutService(source: FixtureSource(effective: [], preferences: ["119": Self.entry(enabled: false, keyCode: 19, modifiers: 262144)]))
        #expect(service.snapshot().conflict(for: PhysicalChord(keyCode: 19, modifiers: [.control])) == .latent(hotKeyID: 119))
    }

    @Test func malformedPreferencesNeverCrash() {
        let values: [Any?] = [nil, 3, "text", ["x": 1], ["12": ["enabled": true]], ["12": ["enabled": 1, "value": ["parameters": [65535]]]],
                              ["12": ["enabled": 1, "value": ["parameters": [65535, 65535, 0], "type": "standard"]]],
                              ["12": ["enabled": 1, "value": ["parameters": [65535, 12, 0], "type": "button"]]]]
        for value in values {
            #expect(SystemShortcutService.parsePreferences(value).isEmpty)
        }
    }

    @Test func modifierConversions() {
        #expect(PhysicalChord(keyCode: 0, carbonModifiers: 0x100 | 0x200 | 0x800 | 0x1000 | 0x20000).modifiers == [.command, .shift, .option, .control, .function])
        #expect(PhysicalChord(keyCode: 0, eventModifierFlags: 0x20000 | 0x40000 | 0x80000 | 0x100000 | 0x800000).modifiers == [.command, .shift, .option, .control, .function])
        #expect(PhysicalChord(keyCode: 0, eventModifierFlags: 262144).modifiers == [.control])
    }

    @Test func namesAreLocalizedForKnownIdentifiers() {
        LocalizationOverride.withLanguage("en") {
            #expect(SystemShortcutService.name(forHotKeyID: 32) == "Mission Control")
            #expect(SystemShortcutService.name(forHotKeyID: 126) == "Switch to Desktop 9")
            #expect(SystemShortcutService.name(forHotKeyID: 9999) == nil)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(SystemShortcutService.name(forHotKeyID: 36) == "Schreibtisch anzeigen")
        }
        for key in SystemShortcutService.nameKeys.values {
            #expect(integrationString(key, language: "en") != key)
            #expect(integrationString(key, language: "de") != key)
        }
    }

    static let symbolicHotKeysPlist = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences/com.apple.symbolichotkeys.plist")

    @Test func theRealSourceOnlyReads() throws {
        let before = try? FileManager.default.attributesOfItem(atPath: Self.symbolicHotKeysPlist.path)[.modificationDate] as? Date
        let snapshot = SystemShortcutService().snapshot()
        #expect(!snapshot.hotKeys.isEmpty)
        let after = try? FileManager.default.attributesOfItem(atPath: Self.symbolicHotKeysPlist.path)[.modificationDate] as? Date
        #expect(before == after)
    }
}

// MARK: - UISoundPlayer

struct UISoundPlayerTests {
    final class SpyOutput: UISoundOutput, @unchecked Sendable {
        private let lock = NSLock()
        private var _played: [URL] = []
        var played: [URL] { lock.withLock { _played } }
        func playUISound(at url: URL) -> Bool {
            lock.withLock { _played.append(url) }
            return true
        }
    }

    final class TestClock: @unchecked Sendable {
        private let lock = NSLock()
        private var instant = ContinuousClock.now
        func now() -> ContinuousClock.Instant { lock.withLock { instant } }
        func advance(_ duration: Duration) { lock.withLock { instant = instant.advanced(by: duration) } }
    }

    func player(_ output: SpyOutput, clock: TestClock, clickFile: URL, preferences: PreferencesInMemory = PreferencesInMemory()) -> UISoundPlayer {
        UISoundPlayer(output: output, preferences: preferences, clickFile: { clickFile }, now: { clock.now() })
    }

    @Test func offByDefaultAndOncePer100Milliseconds() throws {
        let directory = try TemporaryDirectory()
        let click = try #require(ClickSoundSynthesizer.cachedClickFile(in: directory.url))
        let output = SpyOutput(), clock = TestClock()
        let player = player(output, clock: clock, clickFile: click)
        #expect(!player.playNavigationClick(enabled: false, sound: .click))
        #expect(output.played.isEmpty)
        #expect(player.playNavigationClick(enabled: true, sound: .click))
        clock.advance(.milliseconds(40))
        #expect(!player.playNavigationClick(enabled: true, sound: .click))
        clock.advance(.milliseconds(60))
        #expect(player.playNavigationClick(enabled: true, sound: .click))
        #expect(output.played == [click, click])
    }

    @Test func systemAndCustomSounds() throws {
        let directory = try TemporaryDirectory()
        let sounds = try directory.createFolder("Sounds")
        _ = try directory.createFile("Sounds/Tink.aiff", contents: "x")
        _ = try directory.createFile("Sounds/Pop.aiff", contents: "x")
        _ = try directory.createFile("Sounds/readme.txt", contents: "x")
        let custom = try directory.createFile("mine.wav", contents: "x")
        let output = SpyOutput(), clock = TestClock()
        let player = UISoundPlayer(output: output, preferences: PreferencesInMemory(), clickFile: { nil }, now: { clock.now() }, systemSoundsFolder: sounds)
        #expect(player.systemSounds().map(\.lastPathComponent) == ["Pop.aiff", "Tink.aiff"])
        #expect(player.playNavigationClick(enabled: true, sound: .system("Tink")))
        clock.advance(.seconds(1))
        #expect(player.playNavigationClick(enabled: true, sound: .file(custom)))
        clock.advance(.seconds(1))
        #expect(!player.playNavigationClick(enabled: true, sound: .system("Missing")))
        #expect(output.played.map(\.lastPathComponent) == ["Tink.aiff", "mine.wav"])
    }

    @Test func settingValues() {
        #expect(NavigationClickSound(settingValue: "click") == .click)
        #expect(NavigationClickSound(settingValue: "") == .click)
        #expect(NavigationClickSound(settingValue: "Tink") == .system("Tink"))
        #expect(NavigationClickSound(settingValue: "/Users/alex/click.wav") == .file(URL(fileURLWithPath: "/Users/alex/click.wav")))
        #expect(NavigationClickSound.file(URL(fileURLWithPath: "/a/b.wav")).settingValue == "/a/b.wav")
        #expect(NavigationClickSound(settingValue: NavigationClickSound.system("Pop").settingValue) == .system("Pop"))
        LocalizationOverride.withLanguage("en") { #expect(UISoundPlayer.title(of: .click) == "Click") }
        LocalizationOverride.withLanguage("de") { #expect(UISoundPlayer.title(of: .click) == "Klick") }
    }

    @Test func trashSoundsFollowTheSetting() throws {
        let output = SpyOutput()
        let player = UISoundPlayer(output: output, preferences: PreferencesInMemory(), clickFile: { nil })
        #expect(!player.playTrashSound(.moveToTrash, enabled: false))
        #expect(player.playTrashSound(.emptyTrash, enabled: true))
        #expect(output.played == [TrashSound.emptyTrash.fileURL])
        #expect(TrashSound.moveToTrash.fileURL.lastPathComponent == "move to trash.aif")
    }

    @Test func uiSoundEffectsSwitch() {
        #expect(UISoundPlayer(output: SpyOutput(), preferences: PreferencesInMemory(), clickFile: { nil }).isUISoundEffectsEnabled)
        let off = PreferencesInMemory([.global: ["com.apple.sound.uiaudio.enabled": 0]])
        #expect(!UISoundPlayer(output: SpyOutput(), preferences: off, clickFile: { nil }).isUISoundEffectsEnabled)
        LocalizationOverride.withLanguage("de") { #expect(UISoundPlayer.uiSoundEffectsOffNote.contains("Toneffekte")) }
    }

    @Test func theClickIsAValidWAVFile() throws {
        let data = ClickSoundSynthesizer.clickWAVData()
        #expect(data.prefix(4) == Data("RIFF".utf8))
        #expect(data[8..<12] == Data("WAVE".utf8))
        let sampleCount = ClickSoundSynthesizer.sampleRate * 12 / 1000
        #expect(data.count == 44 + sampleCount * 2)
        let directory = try TemporaryDirectory()
        let file = try #require(ClickSoundSynthesizer.cachedClickFile(in: directory.url))
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(ClickSoundSynthesizer.cachedClickFile(in: directory.url) == file)
    }

    @Test func theSystemOutputPlaysAUISound() throws {
        let directory = try TemporaryDirectory()
        let silent = directory.url("silence.wav")
        try ClickSoundSynthesizer.wavData(samples: [Int16](repeating: 0, count: 441), sampleRate: 44_100).write(to: silent)
        let output = SystemUISoundOutput()
        #expect(output.playUISound(at: silent))
        #expect(!output.playUISound(at: directory.url("missing.wav")))
    }
}

// MARK: - Support

@Suite(.timeLimit(.minutes(3)))
struct IntegrationSupportTests {
    @Test func timeoutsReturnAtTheDeadlineEvenForBlockingWork() async throws {
        // The work blocks its queue for up to 10 s and ignores cancellation; the caller must
        // resume at the 100 ms deadline. The margin to the 10 s keeps this independent of load.
        let queue = IntegrationSupport.makeQueue("test.timeout")
        let release = DispatchSemaphore(value: 0)
        let clock = ContinuousClock()
        let start = clock.now
        await #expect(throws: ExplorerError.self) {
            _ = try await IntegrationSupport.withTimeout(.milliseconds(100)) {
                await IntegrationSupport.run(on: queue) { _ = release.wait(timeout: .now() + 10); return 1 }
            }
        }
        let elapsed = start.duration(to: clock.now)
        release.signal()  // Ends the abandoned work instead of leaving it blocked for 10 s.
        #expect(elapsed >= .milliseconds(100))
        #expect(elapsed < .seconds(5), "the caller resumed at the deadline, not when the blocking work ended")
        let value = try await IntegrationSupport.withTimeout(.seconds(5)) { 42 }
        #expect(value == 42)
    }

    @Test func pathHelpers() {
        #expect(IntegrationSupport.path("/a/b", isInside: "/a"))
        #expect(IntegrationSupport.path("/a", isInside: "/a"))
        #expect(!IntegrationSupport.path("/ab", isInside: "/a"))
        #expect(IntegrationSupport.path("/a/b", isInside: "/"))
        #expect(IntegrationSupport.shellQuoted("it's") == "'it'\\''s'")
    }

    @Test func outputNamingFollowsTheDuplicateStyle() throws {
        let directory = try TemporaryDirectory()
        let first = ActionOutputNaming.uniqueURL(in: directory.url, baseName: "Photo - blurred", pathExtension: "jpg", style: .windows)
        #expect(first.lastPathComponent == "Photo - blurred.jpg")
        _ = try directory.createFile("Photo - blurred.jpg")
        #expect(ActionOutputNaming.uniqueURL(in: directory.url, baseName: "Photo - blurred", pathExtension: "jpg", style: .windows).lastPathComponent
            == "Photo - blurred (2).jpg")
        #expect(ActionOutputNaming.uniqueURL(in: directory.url, baseName: "Photo - blurred", pathExtension: "jpg", style: .finder).lastPathComponent
            == "Photo - blurred 2.jpg")
    }
}

// MARK: - System Settings text-size table (A11Y-G080)

/// The text-size slider table of the System Settings Accessibility extension, read from its
/// binary (read-only).
///
/// The extension keeps the slider positions as a static Swift array of (stored value, point
/// size, name) records: two small strings (16 bytes each, ASCII bytes then `0xE0 | length` in
/// the last byte) around a 64-bit point size, `0` for `DEFAULT`. The array is found by its
/// `DEFAULT` record and walked in both directions while records decode; its header (count,
/// then capacity × 2) must agree. The slider uses the full table; a 13-position subset without
/// 9 and 17 pt serves the UIKit apps, so the longest table is the slider's. Every slice of the
/// universal binary holds the same tables.
enum SystemSettingsTextSizeTable {
    struct Entry: Equatable, CustomStringConvertible {
        var name: String
        var points: Int
        var description: String { "\(name)=\(points)" }
    }

    static let path = "/System/Library/ExtensionKit/Extensions/AccessibilitySettingsExtension.appex/Contents/MacOS/AccessibilitySettingsExtension"
    static let recordSize = 40

    static var extensionExists: Bool { FileManager.default.isReadableFile(atPath: path) }

    /// The table in slider order, `nil` when no table decodes.
    static func read() -> [Entry]? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return nil }
        return table(in: data)
    }

    /// The longest table whose header agrees (other arrays of the same record type are shorter).
    static func table(in data: Data) -> [Entry]? {
        let bytes = [UInt8](data)
        let anchor = Data(smallString("DEFAULT") + [UInt8](repeating: 0, count: 8) + smallString("DEFAULT"))
        var tables: [[Entry]] = []
        var searchStart = data.startIndex
        while let found = data.range(of: anchor, in: searchStart..<data.endIndex) {
            searchStart = found.lowerBound + 1
            var first = found.lowerBound - data.startIndex
            while first - recordSize >= 0, entry(at: first - recordSize, in: bytes) != nil { first -= recordSize }
            var entries: [Entry] = []
            var offset = first
            while let next = entry(at: offset, in: bytes) {
                entries.append(next)
                offset += recordSize
            }
            if first >= 16, integer(at: first - 16, in: bytes) == entries.count, integer(at: first - 8, in: bytes) == entries.count * 2 {
                tables.append(entries)
            }
        }
        return tables.max { $0.count < $1.count }
    }

    /// The bytes of a Swift small ASCII string.
    static func smallString(_ text: String) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 16)
        for (index, byte) in text.utf8.enumerated() { bytes[index] = byte }
        bytes[15] = 0xE0 | UInt8(text.utf8.count)
        return bytes
    }

    private static func entry(at offset: Int, in bytes: [UInt8]) -> Entry? {
        guard offset >= 0, offset + recordSize <= bytes.count,
              let name = string(at: offset, in: bytes), let points = integer(at: offset + 16, in: bytes), (0...200).contains(points),
              string(at: offset + 24, in: bytes) == name else { return nil }
        return Entry(name: name, points: points)
    }

    private static func string(at offset: Int, in bytes: [UInt8]) -> String? {
        let discriminator = bytes[offset + 15]
        guard discriminator & 0xF0 == 0xE0 else { return nil }
        let count = Int(discriminator & 0x0F)
        guard (1...15).contains(count), bytes[(offset + count)..<(offset + 15)].allSatisfy({ $0 == 0 }) else { return nil }
        let characters = bytes[offset..<(offset + count)]
        guard characters.allSatisfy({ (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) }) else { return nil }
        return String(decoding: characters, as: UTF8.self)
    }

    private static func integer(at offset: Int, in bytes: [UInt8]) -> Int? {
        guard offset >= 0, offset + 8 <= bytes.count else { return nil }
        var value: UInt64 = 0
        for index in (0..<8).reversed() { value = value << 8 | UInt64(bytes[offset + index]) }
        return value > UInt64(Int.max) ? nil : Int(value)
    }
}
