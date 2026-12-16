import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The automatable rows of the display-settings matrix (A11Y-G135): the app launched in the
    /// snapshot mode (temporary stores and fixture home) renders the states of A11Y-G130 — the
    /// main window pages, every layout (Large icons, List, Tiles, Content, Details grouped and
    /// sorted descending), a deep tree, 15 tabs, the image, PDF and video previews and "No
    /// preview available", an empty and an access-denied folder, the empty search, Home with a
    /// collapsed section, the address bar editing, the rename balloon, Properties of a document,
    /// a folder (Sharing, Customize), an alias and a volume (General, Tools, Hardware), the
    /// conflict dialogs, File Operations (also with an error row), Choose Details, the folder
    /// picker and every Settings pane — in light and dark, with Increase Contrast for text forced
    /// on, and at the largest app text size (225 %) in German. The pictures and texts go to
    /// `build/snapshots/a11y/<row>/<state>-<lang>` (dialogs `…-<window>.png`) for the review of
    /// the CHECK.md table; every run's review must show no clipped text.
    ///
    /// The system-setting rows (Increase Contrast, Reduce Transparency, Show Borders, Reduce
    /// Highlighting Effects, Differentiate Without Colour, Reduce Motion, largest system text size,
    /// sidebar icon size, scroll bars, Invert Colours, colour filters, pointer size, Zoom) cannot be
    /// set by a test and stay manual.
    @Suite(.timeLimit(.minutes(5))) struct DisplaySettingsSnapshotE2ETests {
        /// One row of the matrix.
        nonisolated struct Row: Sendable, CustomTestStringConvertible {
            let name: String
            let arguments: [String]
            let languages: [String]
            var testDescription: String { name }

            /// The rows of the matrix.
            static let all: [Row] = [
            Row(name: "light", arguments: [LaunchArguments.snapshotAppearance, "light"], languages: ["en", "de"]),
            Row(name: "dark", arguments: [LaunchArguments.snapshotAppearance, "dark"], languages: ["en", "de"]),
            Row(name: "increase-text-contrast", arguments: ["-accessibility.increaseTextContrast", "always"], languages: ["en", "de"]),
            Row(name: "text-size-225", arguments: ["-accessibility.textSize", "2.25"], languages: ["de"]),
            Row(name: "reduce-motion", arguments: ["-accessibility.reduceMotion", "always"], languages: ["en"]),
            ]
        }

        /// One state of the window the matrix renders.
        nonisolated struct State: Sendable {
            let name: String
            let location: String
            let extra: [String]
            /// The dialog windows the state also renders (`<state>-<lang>-<window>.png`).
            let windows: [String]

            init(_ name: String, _ location: String, _ extra: [String] = [], windows: [String] = []) {
                self.name = name
                self.location = location
                self.extra = extra
                self.windows = windows
            }
        }

        /// The states per row in five groups (each one test case, so every case stays well within
        /// the time limit): A11Y-G130's main window states; the layouts and views; the panes,
        /// previews and transient states; Properties and the conflict dialogs; File Operations,
        /// the sheets and the Settings window.
        nonisolated enum StateGroup: String, Sendable, CaseIterable, CustomTestStringConvertible {
            case window
            case layouts
            case content
            case dialogs
            case moreDialogs
            var testDescription: String { rawValue }

            var states: [State] {
                let select = LaunchArguments.snapshotSelect
                let pane = LaunchArguments.snapshotPane
                let dialog = LaunchArguments.snapshotDialog
                let layout = LaunchArguments.snapshotLayout
                let state = LaunchArguments.snapshotState
                switch self {
                case .window:
                    return [
                        State("documents", "Documents"), State("home", "home"), State("this-mac", "thismac"), State("gallery", "gallery"),
                        State("trash", "trash"), State("search", "search:notes"),
                        State("details-pane", "Documents", [pane, "details", select, "Meeting notes.md"]),
                        State("preview-pane", "Documents", [pane, "preview", select, "Meeting notes.md"]),
                    ]
                case .layouts:
                    return [
                        State("icons", "Pictures", [layout, ViewLayout.largeIcons.rawValue]),
                        State("list", "Documents", [layout, ViewLayout.list.rawValue]),
                        State("tiles", "Documents", [layout, ViewLayout.tiles.rawValue]),
                        State("content", "Documents", [layout, ViewLayout.content.rawValue]),
                        State("details-grouped", "Documents", [state, LaunchArguments.SnapshotState.detailsGrouped.rawValue]),
                        State("details-descending", "Documents", [state, LaunchArguments.SnapshotState.detailsDescending.rawValue]),
                        State("deep-tree", "Documents/Projects/Website", ["-navigation.pane.expandToOpenFolder", "true"]),
                        State("tabs-15", "Documents", [LaunchArguments.snapshotTabs, "15"]),
                    ]
                case .content:
                    return [
                        State("preview-image", "Pictures", [pane, "preview", select, "Beach.png"]),
                        State("preview-pdf", "Downloads", [pane, "preview", select, SnapshotFixture.manualName]),
                        State("preview-video", "Downloads", [pane, "preview", select, SnapshotFixture.movieName]),
                        State("preview-none", "Downloads", [pane, "preview", select, SnapshotFixture.noPreviewName]),
                        State("empty-folder", "Public"),
                        State("denied-folder", "~/" + SnapshotFixture.lockedFolderName),
                        State("search-empty", "search:nothing-matches-this"),
                        State("home-collapsed", "home", [state, LaunchArguments.SnapshotState.homeCollapsed.rawValue]),
                        State("address-edit", "Documents", [state, LaunchArguments.SnapshotState.addressEdit.rawValue]),
                        State("rename-invalid", "Documents", [select, "Meeting notes.md", state, LaunchArguments.SnapshotState.renameInvalid.rawValue],
                              windows: ["renameBalloon"]),
                    ]
                case .dialogs:
                    return [
                        State("properties", "Documents", [select, "Meeting notes.md", dialog, "properties"], windows: ["properties.general"]),
                        State("properties-folder", "Documents", [select, "Invoices", dialog, "properties"],
                              windows: ["properties.general", "properties.sharing", "properties.customize"]),
                        State("properties-alias", "Downloads", [select, SnapshotFixture.aliasName, dialog, "properties"], windows: ["properties.general", "properties.alias"]),
                        // The snapshot's startup volume is the fixture's (no device, so no Hardware
                        // tab; the hosted dialog audit walks a real volume's Hardware tab).
                        State("properties-volume", "Documents", [dialog, LaunchArguments.SnapshotDialog.volumeProperties.rawValue],
                              windows: ["properties.general", "properties.tools"]),
                        State("conflicts", "Documents", [dialog, "conflicts"], windows: ["replaceOrSkip", "fileConflicts"]),
                    ]
                case .moreDialogs:
                    return [
                        State("file-operations", "Documents", [dialog, "fileOperations"], windows: ["fileOperations", "fileOperations.details"]),
                        State("file-operations-error", "Documents", [dialog, LaunchArguments.SnapshotDialog.fileOperationsError.rawValue],
                              windows: ["fileOperations.error"]),
                        State("choose-details", "Documents", [dialog, "chooseDetails"], windows: ["chooseDetails"]),
                        State("folder-picker", "Documents", [select, "Meeting notes.md", dialog, "folderPicker"], windows: ["folderPicker"]),
                        State("settings", "Documents", [dialog, "settings"], windows: SettingsTab.allCases.map { "settings.\($0.rawValue)" }),
                    ]
                }
            }
        }

        /// Clipped texts of the dialogs that are known defects of other packages (reported), by
        /// row; every other one fails.
        nonisolated static let knownClippedDialogTexts: [(row: String, window: String, pattern: String, note: String)] = []

        /// `build/snapshots/a11y` of the repository the tests were built from.
        static var outputRoot: URL {
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appending(components: "build", "snapshots", "a11y", directoryHint: .isDirectory)
        }

        /// Renders one state of a row in a language and copies the pictures and texts into the
        /// matrix folder.
        static func render(_ row: Row, state: State, language: String) async throws -> SnapshotTexts {
            let name = "\(state.name)-\(language)"
            let output = try TemporaryDirectory(prefix: "MacExplorerDisplaySettings")
            let process = Process()
            process.executableURL = Bundle.main.executableURL
            process.arguments = [LaunchArguments.snapshot, output.url.path, LaunchArguments.snapshotName, name, LaunchArguments.snapshotLocation, state.location,
                                 "-AppleLanguages", "(\(language))"] + state.extra + row.arguments
            var environment = ProcessInfo.processInfo.environment.filter { key, _ in !key.hasPrefix("XC") && !key.hasPrefix("DYLD_") && !key.hasPrefix("__XC") }
            environment["LLVM_PROFILE_FILE"] = "/dev/null"
            process.environment = environment
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            let status = await awaitChildExit(process)
            #expect(status == 0, "\(row.name) \(name): the snapshot child ended normally")
            let folder = outputRoot.appending(component: row.name, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // The window's picture and texts and the pictures of its dialogs (`<name>-<window>.png`).
            for file in try FileManager.default.contentsOfDirectory(atPath: output.url.path) where file == "\(name).json" || (file.hasPrefix(name) && file.hasSuffix(".png")) {
                let target = folder.appending(component: file)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.copyItem(at: output.url.appending(component: file), to: target)
            }
            return try JSONDecoder().decode(SnapshotTexts.self, from: Data(contentsOf: output.url.appending(component: "\(name).json")))
        }

        @Test(arguments: Row.all, StateGroup.allCases)
        func everyStateRendersWithoutClippedText(_ row: Row, _ group: StateGroup) async throws {
            for language in row.languages {
                for state in group.states {
                    let texts = try await Self.render(row, state: state, language: language)
                    let label = "\(row.name) \(state.name)-\(language)"
                    let review = try #require(texts.review, "\(label): the review was written")
                    #expect(texts.language == language)
                    let clipped = LocalizationE2ETests.unknownClippedTexts(review.clippedTexts)
                    #expect(clipped.isEmpty, "\(label): clipped without a tooltip:\n\(clipped.joined(separator: "\n"))")
                    let picture = Self.outputRoot.appending(components: row.name, "\(state.name)-\(language).png")
                    #expect(FileManager.default.fileExists(atPath: picture.path), "\(label): the picture is in the matrix folder")
                    for window in state.windows {
                        let dialog = try #require(review.dialogs[window], "\(label): the \(window) window was reviewed (\(review.dialogs.keys.sorted()))")
                        var unknown: [String] = []
                        for text in dialog.clippedTexts {
                            if let known = Self.knownClippedDialogTexts.first(where: { known in
                                known.row == row.name && known.window == window && text.range(of: known.pattern, options: .regularExpression) != nil
                            }) {
                                withKnownIssue(Comment(rawValue: known.note)) { Issue.record(Comment(rawValue: "\(window): \(text)")) }
                            } else {
                                unknown.append(text)
                            }
                        }
                        #expect(unknown.isEmpty, "\(label) \(window): clipped without a tooltip:\n\(unknown.joined(separator: "\n"))")
                        let windowPicture = Self.outputRoot.appending(components: row.name,
                                                                      "\(state.name)-\(language)-\(LaunchArguments.SnapshotRequest.sanitized(window)).png")
                        #expect(FileManager.default.fileExists(atPath: windowPicture.path), "\(label): the \(window) picture is in the matrix folder")
                    }
                }
            }
        }

        /// The text size row really renders larger text: the window's labels grow.
        @Test func theLargestAppTextSizeIsApplied() async throws {
            let standard = try await Self.render(Row(name: "text-size-100", arguments: [], languages: ["de"]), state: State("documents", "Documents"), language: "de")
            let largest = try await Self.render(Row.all[3], state: State("documents", "Documents"), language: "de")
            let standardSize = try #require(standard.review?.largestFontSize)
            let largestSize = try #require(largest.review?.largestFontSize)
            #expect(largestSize >= standardSize * 2, "225 %: \(largestSize) pt vs \(standardSize) pt")
            try? FileManager.default.removeItem(at: Self.outputRoot.appending(component: "text-size-100", directoryHint: .isDirectory))
        }
    }
}
