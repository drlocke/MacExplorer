import ExplorerCore
import ExplorerSystem
import Foundation

/// The command-line arguments MacExplorer understands (plan §4.7, MAC-G074, MAC-G076, MAC-G086,
/// OPS-G018 and the snapshot mode of `make snapshots`).
///
/// | Argument | Effect |
/// |---|---|
/// | `--reset-integration [--purge]` | Headless uninstall reset before `NSApplicationMain` (MAC-G076, D-70). |
/// | `--reset-settings` | Resets the default selection of Reset All Settings, then relaunches (MAC-G074). |
/// | `-MacExplorerLanguage <code>` | Forces MacExplorer's own strings into a language (`LocalizationOverride.globalLanguage`). |
/// | `--debug-menu` | Shows the hidden Debug menu (plan §4.7). |
/// | `--snapshot <dir>` | Renders the main window into PNG files and quits (visual review). |
/// | `--snapshot-location <path or name>` | The location of the snapshot window. |
/// | `--snapshot-layout <layout>` | The layout of the snapshot window (a `ViewLayout` raw value). |
/// | `--snapshot-appearance light\|dark` | The appearance of the snapshot. |
/// | `--snapshot-name <name>` | The file name stem of the snapshot (default: derived from the options). |
/// | `--snapshot-scale <n>` | Renders on a display with at least `n` pixels per point (`2` for the documentation's pictures); fails without one. |
/// | `--snapshot-width <pt>` | The content width of the snapshot window (default 1180 pt; localization runs check narrow windows). |
/// | `--snapshot-pane details\|preview` | Shows the details or preview pane in the snapshot window (PANE-165 reviews). |
/// | `--snapshot-select <name>` | Selects the item of that name in the snapshot window's folder (the panes show it). |
/// | `--snapshot-dialog <dialog>` | Also reviews a dialog (a `SnapshotDialog` raw value): `properties` opens Properties of the selected item and reviews each of its tabs (MAC-G088, PANE-165). |
/// | `--snapshot-tabs <n>` | Opens `n` tabs at the location (1–50). |
/// | `--snapshot-state <state>` | Puts the window into a transient state before it is rendered (a `SnapshotState` raw value, A11Y-G135). |
/// | `--snapshot-text <text>` | The text typed in the `command-finder` state (PAL-001; default "new"). |
/// | `-MXTestForceNOFILE <n>` | Keeps the soft descriptor limit at `n` instead of raising it (OPS-G018, OPS-G022). |
/// | `-MXTestScreens <json>` | Places windows on this display arrangement (a JSON array of `WindowPlacer.ScreenSnapshot`) instead of the real screens (TABS-G2). |
///
/// The snapshot mode and the `-MXTest…` arguments exist only for tests, `make snapshots` and
/// `make perf`: distribution builds (`#if DISTRIBUTION`, `DISTRIBUTION=1 make build`) neither know their names
/// nor parse them, so ``snapshot``, ``forcedDescriptorLimit`` and ``injectedScreens`` stay `nil`
/// there and the snapshot code is not compiled.
///
/// Settings overrides (`-<settings key> <value>`) are read by `SettingsStore` itself.
nonisolated struct LaunchArguments: Hashable, Sendable {
    /// `--reset-settings`.
    static let resetSettings = "--reset-settings"
    /// `-MacExplorerLanguage`.
    static let language = "-MacExplorerLanguage"
    /// `--debug-menu`.
    static let debugMenu = "--debug-menu"
    #if !DISTRIBUTION
    /// `--snapshot`.
    static let snapshot = "--snapshot"
    /// `--snapshot-location`.
    static let snapshotLocation = "--snapshot-location"
    /// `--snapshot-layout`.
    static let snapshotLayout = "--snapshot-layout"
    /// `--snapshot-appearance`.
    static let snapshotAppearance = "--snapshot-appearance"
    /// `--snapshot-name`.
    static let snapshotName = "--snapshot-name"
    /// `--snapshot-width`.
    static let snapshotWidth = "--snapshot-width"
    /// `--snapshot-scale`.
    static let snapshotScale = "--snapshot-scale"
    /// `--snapshot-pane`.
    static let snapshotPane = "--snapshot-pane"
    /// `--snapshot-select`.
    static let snapshotSelect = "--snapshot-select"
    /// `--snapshot-dialog`.
    static let snapshotDialog = "--snapshot-dialog"
    /// `--snapshot-measure-spare`.
    static let snapshotMeasureSpare = "--snapshot-measure-spare"
    /// `--snapshot-tabs`.
    static let snapshotTabs = "--snapshot-tabs"
    /// `--snapshot-state`.
    static let snapshotState = "--snapshot-state"
    /// `--snapshot-text`.
    static let snapshotText = "--snapshot-text"
    /// `-MXTestForceNOFILE`.
    static let forceDescriptorLimit = "-MXTestForceNOFILE"
    /// `-MXTestScreens`.
    static let testScreens = "-MXTestScreens"
    #endif
    /// The argument AppKit adds when it relaunches the app after Reset All Settings.
    static let relaunchedAfterReset = "--relaunched-after-reset"

    /// The appearance of a snapshot.
    enum SnapshotAppearance: String, Hashable, Sendable, CaseIterable {
        /// Aqua.
        case light
        /// Dark Aqua.
        case dark
    }

    /// The right pane of a snapshot.
    enum SnapshotPane: String, Hashable, Sendable, CaseIterable {
        /// The details pane.
        case details
        /// The preview pane.
        case preview
    }

    /// A dialog the snapshot also reviews (MAC-G088: the localization runs' missing-strings and
    /// double-length checks of the main dialogs); each of its windows is also rendered as
    /// `<stem>-<window>.png` (A11Y-G135, the display-settings matrix).
    enum SnapshotDialog: String, Hashable, Sendable, CaseIterable {
        /// Properties of the selected item, every tab.
        case properties
        /// The Settings window, every pane.
        case settings
        /// "Replace or Skip Files" and "File Conflicts" of a copy onto a file with the same name.
        case conflicts
        /// The File Operations window with that copy, compact and with More details.
        case fileOperations
        /// The Batch Rename sheet on the folder's files.
        case batchRename
        /// The Choose Details sheet of the folder.
        case chooseDetails
        /// The folder picker of Move To….
        case folderPicker
        /// Properties of the startup volume, every tab (General, Tools, Hardware …; A11Y-G135).
        case volumeProperties
        /// The File Operations window whose copy waits in its row for the answer to a read error
        /// (the row's error buttons; A11Y-G135).
        case fileOperationsError
        /// Free Up Space in a cloud with sample numbers (DEV-212).
        case freeUpCloud
        /// The editor of a sample server and of a new one, and Connect to Server (SRV-006, SRV-009).
        case serverEditor
        /// The checklist of the SSH import with sample hosts (SRV-009).
        case sshImport
    }

    /// A transient state of the window the snapshot renders (A11Y-G135).
    enum SnapshotState: String, Hashable, Sendable, CaseIterable {
        /// The address bar edits its path (⌘L).
        case addressEdit = "address-edit"
        /// Details grouped by Type.
        case detailsGrouped = "details-grouped"
        /// Details sorted by Name, descending.
        case detailsDescending = "details-descending"
        /// Home with its Recent section collapsed.
        case homeCollapsed = "home-collapsed"
        /// The selected item is renamed inline and a colon was typed: the field refuses it and
        /// its balloon explains why (the balloon is reviewed as the window `renameBalloon`).
        case renameInvalid = "rename-invalid"
        /// The tab (Downloads) shows the Invoices folder as its second folder (TAB-083).
        case twoFolders = "two-folders"
        /// Three workspaces, the first one open with a split tab and a second tab (TAB-085).
        case workspaces
        /// The finished disk space analysis of the folder: chart and folders (DEV-206).
        case diskSpace = "disk-space"
        /// The largest files of the folder (DEV-207).
        case largestFiles = "largest-files"
        /// The duplicates of the folder with their marks (DEV-208, DEV-209).
        case duplicates
        /// Two project folders compared in the tab (CMP-002).
        case comparison
        /// A text of those folders compared line by line (CMP-006).
        case comparisonText = "comparison-text"
        /// Find Command or Folder… with a typed text (PAL-001).
        case commandFinder = "command-finder"
        /// The Automatic Rules window with sample rules, reviewed as the windows `rules.editor`,
        /// `rules.gallery` and `rules.activity` (RULE-001).
        case automaticRules = "automatic-rules"
        /// The overview of all servers and the navigation pane with sample servers (SRV-001, SRV-004).
        case servers
    }

    /// What `--snapshot` renders.
    struct SnapshotRequest: Hashable, Sendable {
        /// The folder the PNG files are written to (created when missing).
        var outputDirectory: URL
        /// The location: an absolute path, `~`-path or one of the names of ``SnapshotRequest/locationNames``.
        var location: String?
        /// The layout of the window's tab.
        var layout: ViewLayout?
        /// The appearance (`nil` = the system appearance).
        var appearance: SnapshotAppearance?
        /// The file name stem.
        var name: String?
        /// The content width of the window (`nil` = the default size).
        var width: Double?
        /// The right pane to show (`nil` = as the settings say).
        var pane: SnapshotPane? = nil
        /// The name of the item to select in the window's folder.
        var selection: String? = nil
        /// A dialog to review as well.
        var dialog: SnapshotDialog? = nil
        /// Whether the snapshot also measures the spare window's footprint (VIEWS-G220).
        var measuresSpare = false
        /// The number of tabs of the window (all at the location; 1 when not given).
        var tabCount = 1
        /// A transient state to render.
        var state: SnapshotState? = nil
        /// The least pixels per point of the display the window is rendered on (`nil` = any).
        var scale: Double? = nil
        /// The text typed in the state ``SnapshotState/commandFinder`` (empty = the empty field).
        var text: String? = nil

        /// The prefix of a search location (`search:<text>` searches Documents for the text).
        static let searchPrefix = "search:"

        /// The names of the virtual locations `--snapshot-location` accepts.
        static let locationNames: [String: Location] = [
            "home": .home, "thismac": .thisMac, "network": .network, "trash": .trash, "gallery": .gallery,
            "libraries": .libraries, "alltags": .allTags, "applications": .special(.applications), "utilities": .special(.utilities),
        ]

        /// The file name stem: `--snapshot-name`, else `<location>-<layout>-<appearance>-<language>`.
        func fileStem(language: String?) -> String {
            if let name, !name.isEmpty { return Self.sanitized(name) }
            var parts: [String] = []
            parts.append(location.map { ($0 as NSString).lastPathComponent }.map(Self.sanitized) ?? "start")
            if let layout { parts.append(layout.rawValue) }
            if let appearance { parts.append(appearance.rawValue) }
            if let language { parts.append(language) }
            return parts.joined(separator: "-")
        }

        /// A file-name-safe form of a text (letters, digits, `-` and `_`).
        static func sanitized(_ text: String) -> String {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
            let mapped = text.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
            let result = String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
            return result.isEmpty ? "snapshot" : result
        }
    }

    /// `--reset-integration` was passed (handled in `main.swift`, no windows).
    var requestsIntegrationReset: Bool
    /// `--reset-settings` was passed.
    var requestsSettingsReset: Bool
    /// The language of `-MacExplorerLanguage`.
    var language: String?
    /// `--debug-menu` was passed.
    var showsDebugMenu: Bool
    /// The snapshot request of `--snapshot`.
    var snapshot: SnapshotRequest?
    /// The descriptor limit forced by `-MXTestForceNOFILE`.
    var forcedDescriptorLimit: Int?
    /// The display arrangement of `-MXTestScreens` (`nil` = the real screens).
    var injectedScreens: [WindowPlacer.ScreenSnapshot]?
    /// The app was relaunched after Reset All Settings (no second reset).
    var isRelaunchAfterReset: Bool

    /// Parses `arguments` (`CommandLine.arguments`; the first element is the executable).
    init(_ arguments: [String]) {
        func value(after name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.index(after: index) < arguments.endIndex else { return nil }
            let next = arguments[arguments.index(after: index)]
            return next.hasPrefix("--") ? nil : next
        }
        requestsIntegrationReset = arguments.contains(IntegrationReset.headlessArgument)
        isRelaunchAfterReset = arguments.contains(Self.relaunchedAfterReset)
        requestsSettingsReset = arguments.contains(Self.resetSettings) && !isRelaunchAfterReset
        language = value(after: Self.language).map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        showsDebugMenu = arguments.contains(Self.debugMenu)
        #if DISTRIBUTION
        forcedDescriptorLimit = nil
        injectedScreens = nil
        snapshot = nil
        #else
        forcedDescriptorLimit = value(after: Self.forceDescriptorLimit).flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
        injectedScreens = value(after: Self.testScreens).flatMap(InjectedScreens.decode)
        if let directory = value(after: Self.snapshot) {
            let expanded = (directory as NSString).expandingTildeInPath
            let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            let output = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded, isDirectory: true) : base.appending(path: expanded, directoryHint: .isDirectory)
            snapshot = SnapshotRequest(
                outputDirectory: output,
                location: value(after: Self.snapshotLocation),
                layout: value(after: Self.snapshotLayout).flatMap(ViewLayout.init(rawValue:)),
                appearance: value(after: Self.snapshotAppearance).flatMap { SnapshotAppearance(rawValue: $0.lowercased()) },
                name: value(after: Self.snapshotName),
                width: value(after: Self.snapshotWidth).flatMap(Double.init).flatMap { $0 >= 400 && $0 <= 4_000 ? $0 : nil },
                pane: value(after: Self.snapshotPane).flatMap { SnapshotPane(rawValue: $0.lowercased()) },
                selection: value(after: Self.snapshotSelect).flatMap { $0.isEmpty ? nil : $0 },
                dialog: value(after: Self.snapshotDialog).flatMap { name in SnapshotDialog.allCases.first { $0.rawValue.lowercased() == name.lowercased() } },
                measuresSpare: arguments.contains(Self.snapshotMeasureSpare),
                tabCount: value(after: Self.snapshotTabs).flatMap(Int.init).map { min(max($0, 1), 50) } ?? 1,
                state: value(after: Self.snapshotState).flatMap { SnapshotState(rawValue: $0.lowercased()) },
                scale: value(after: Self.snapshotScale).flatMap(Double.init).flatMap { $0 >= 1 ? $0 : nil },
                text: value(after: Self.snapshotText)
            )
        } else {
            snapshot = nil
        }
        #endif
    }

    /// The arguments of this process.
    static var current: LaunchArguments { LaunchArguments(CommandLine.arguments) }
}
