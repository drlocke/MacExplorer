import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The UI language follows the macOS language list with English as the fallback, and
    /// `-MacExplorerLanguage` forces MacExplorer's own strings (MAC-G086). The localization runs
    /// launch the app in the configurations English, German, German double length, pseudo
    /// accented and fallback French, with missing strings shown and right to left (MAC-G088,
    /// PANE-165).
    @Suite(.timeLimit(.minutes(3))) struct LocalizationE2ETests {
        /// The app's localizations without `Base`.
        static var localizations: [String] { Bundle.main.localizations.filter { $0 != "Base" } }

        @Test func theBundleIsLocalizedInEnglishAndGerman() {
            #expect(Set(Self.localizations) == ["en", "de"])
            #expect(Bundle.main.developmentLocalization == "en")
        }

        @Test(arguments: [
            (["fr-FR"], "en"), (["fr-FR", "de-DE"], "de"), (["it-IT"], "en"), (["de-DE"], "de"), (["de-US"], "de"), (["de-CH", "en-GB"], "de"),
            (["en-GB", "de-DE"], "en"),
            // OPS-G040: the fallback cases (fr), (de), (de-AT), (de-CH) and (en-GB).
            (["fr"], "en"), (["de"], "de"), (["de-AT"], "de"), (["de-CH"], "de"), (["en-GB"], "en"),
        ])
        func theLanguageListPicksTheFirstSupportedLanguage(preferences: [String], expected: String) {
            #expect(Bundle.preferredLocalizations(from: Self.localizations, forPreferences: preferences).first == expected)
        }

        @Test func theForcedLanguageOverridesTheSystemListForTheAppStrings() {
            #expect(LocalizationOverride.withLanguage("de") { loc("activity.fileOperations") } != LocalizationOverride.withLanguage("en") { loc("activity.fileOperations") })
            #expect(LocalizationOverride.withLanguage("de") { MenuLayout.MenuID.file.title } == "Ablage")
            #expect(LocalizationOverride.withLanguage("en") { MenuLayout.MenuID.file.title } == "File")
        }

        /// Runs the app binary in snapshot mode with a language list and returns the language the
        /// snapshot was rendered in (the last component of its file name).
        static func renderedLanguage(appleLanguages: String) async throws -> String? {
            let output = try TemporaryDirectory(prefix: "MacExplorerLanguage")
            let executable = try #require(Bundle.main.executableURL)
            let process = Process()
            process.executableURL = executable
            process.arguments = ["--snapshot", output.url.path, "--snapshot-location", "home", "-AppleLanguages", appleLanguages,
                                 "-ApplePersistenceIgnoreState", "YES"]
            let inherited = ProcessInfo.processInfo.environment
            process.environment = ["HOME": inherited["HOME"] ?? NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            let status = await awaitChildExit(process)
            #expect(status == 0)
            let files = try FileManager.default.contentsOfDirectory(atPath: output.url.path).filter { $0.hasSuffix(".png") }
            let stem = try #require(files.first).dropLast(4)
            return stem.split(separator: "-").last.map(String.init)
        }

        @Test func theAppFollowsTheLanguageListItIsLaunchedWith() async throws {
            #expect(try await Self.renderedLanguage(appleLanguages: "(fr-FR, de-DE)") == "de")
            #expect(try await Self.renderedLanguage(appleLanguages: "(it-IT)") == "en")
            #expect(try await Self.renderedLanguage(appleLanguages: "(de-AT)") == "de", "OPS-G040: Austrian German falls back to German")
        }

        // MARK: Localization runs (MAC-G088, PANE-165)

        /// One configuration of the localization runs: the launch arguments of a separately
        /// launched app in the snapshot mode (temporary stores and fixture home, no user data).
        /// These are the configurations of `AppTests/TestPlans/Localization.xctestplan`, run here
        /// as child processes so `make test` runs them.
        nonisolated struct Configuration: Sendable, CustomTestStringConvertible {
            let name: String
            let arguments: [String]
            var testDescription: String { name }

            static let english = Configuration(name: "English", arguments: ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"])
            static let german = Configuration(name: "German", arguments: ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"])
            static let germanDoubleLength = Configuration(name: "German double length",
                                                          arguments: ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-NSDoubleLocalizedStrings", "YES"])
            static let pseudoAccented = Configuration(name: "Pseudo accented", arguments: ["-AppleLanguages", "(en)", "-NSAccentuateLocalizedStrings", "YES"])
            static let fallbackFrench = Configuration(name: "Fallback French", arguments: ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"])
            static let germanMissingStrings = Configuration(name: "German, missing strings shown",
                                                            arguments: ["-AppleLanguages", "(de)", "-NSShowNonLocalizedStrings", "YES"])
            static let rightToLeft = Configuration(name: "Right to left",
                                                   arguments: ["-AppleLanguages", "(en)", "-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"])
            /// German double length in a window of the minimum width (400 pt): the command bar runs
            /// out of room.
            static let germanDoubleLengthNarrow = Configuration(name: "German double length, narrow window",
                                                                arguments: germanDoubleLength.arguments + [LaunchArguments.snapshotWidth, "400"])

            /// The five configurations of the test plan.
            static let plan: [Configuration] = [english, german, germanDoubleLength, pseudoAccented, fallbackFrench]
        }

        /// Clipped texts that are known defects of other packages (reported); every other one fails.
        nonisolated static let knownClippedTexts: [(pattern: String, note: String)] = []

        /// Records the known clipped texts of other packages as known issues and returns the others.
        static func unknownClippedTexts(_ texts: [String]) -> [String] {
            var unknown: [String] = []
            for text in texts {
                if let entry = knownClippedTexts.first(where: { text.range(of: $0.pattern, options: .regularExpression) != nil }) {
                    withKnownIssue(Comment(rawValue: entry.note)) { Issue.record(Comment(rawValue: text)) }
                } else {
                    unknown.append(text)
                }
            }
            return unknown
        }

        /// The review of a snapshot window launched in a configuration.
        static func review(_ configuration: Configuration, extraArguments: [String] = [], suffix: String = "") async throws -> (texts: SnapshotTexts, review: SnapshotReview) {
            let name = "l10n-" + configuration.name.lowercased().replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: ",", with: "") + suffix
            let texts = try await LocalizedFolderNamesE2ETests.snapshotTexts(arguments: [LaunchArguments.snapshotName, name] + configuration.arguments + extraArguments,
                                                                             name: name)
            return (texts, try #require(texts.review, "the snapshot wrote its review"))
        }

        /// The accessibility texts that read `text` (case and diacritics folded).
        static func texts(_ review: SnapshotReview, folding text: String) -> [String] {
            review.accessibilityTexts.filter { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(text.lowercased()) }
        }

        /// Fails on clipped texts that are not known defects.
        static func expectNothingClipped(_ review: SnapshotReview, _ configuration: Configuration) {
            let unknown = unknownClippedTexts(review.clippedTexts)
            #expect(unknown.isEmpty, "\(configuration.name): clipped without a tooltip:\n\(unknown.joined(separator: "\n"))")
        }

        @Test(arguments: Configuration.plan)
        func everyPlanConfigurationRendersLocalizedAndUnclipped(_ configuration: Configuration) async throws {
            let (texts, review) = try await Self.review(configuration)
            #expect(review.accessibilityTexts.count > 50, "the walk reached the window (\(review.accessibilityTexts.count) texts)")
            let keys = review.accessibilityTexts.filter(SnapshotReview.isUppercasedKey)
            #expect(keys.isEmpty, "\(configuration.name): keys instead of texts: \(keys)")
            Self.expectNothingClipped(review, configuration)
            switch configuration.name {
            case Configuration.english.name, Configuration.fallbackFrench.name:
                #expect(texts.language == "en", "\(configuration.name) renders English")
                #expect(review.accessibilityTexts.contains("Navigation Bar"))
            case Configuration.german.name:
                #expect(texts.language == "de")
                #expect(review.accessibilityTexts.contains("Navigationsleiste"))
                #expect(!review.accessibilityTexts.contains("Navigation Bar"), "no English chrome text in German")
            case Configuration.germanDoubleLength.name:
                // Every localized string appears twice and the chrome still fits (nothing clipped).
                #expect(review.accessibilityTexts.contains { $0.components(separatedBy: "Navigationsleiste").count > 2 }, "the strings are doubled")
            case Configuration.pseudoAccented.name:
                let accented = Self.texts(review, folding: "navigation bar")
                #expect(!accented.isEmpty && !accented.contains("Navigation Bar"), "the strings are accented: \(accented)")
            default:
                Issue.record("unexpected configuration \(configuration.name)")
            }
        }

        /// MAC-G088: German double length in a window of the minimum width: nothing is clipped;
        /// the command bar collapses its labels into icons and moves what still does not fit into
        /// its "…" menu.
        @Test func doubleLengthOverflowsTheCommandBarInsteadOfClipping() async throws {
            let (_, review) = try await Self.review(.germanDoubleLengthNarrow)
            #expect((review.commandBarCollapseStage ?? 0) > 0, "the labels collapse into icons")
            // What still does not fit as icons moves into "…" (at 400 pt the icons of the default
            // layout may fit); nothing is clipped either way.
            let collapsedFully = (review.commandBarCollapseStage ?? 0) >= 2
            #expect(collapsedFully || !review.commandBarOverflow.isEmpty,
                    "the command bar collapses fully or overflows into “…” (stage \(String(describing: review.commandBarCollapseStage)), overflow \(review.commandBarOverflow))")
            Self.expectNothingClipped(review, .germanDoubleLengthNarrow)
        }

        /// MAC-G088: with `-NSShowNonLocalizedStrings YES`, a string without a German value would
        /// appear as its key in capitals; the window's accessibility tree has none.
        @Test func noStringOfTheWindowLacksItsGermanValue() async throws {
            let (texts, review) = try await Self.review(.germanMissingStrings)
            #expect(texts.language == "de")
            let keys = review.accessibilityTexts.filter(SnapshotReview.isUppercasedKey)
            #expect(keys.isEmpty, "strings without a German value: \(keys)")
            #expect(review.accessibilityTexts.contains("Navigationsleiste"))
        }

        /// PANE-165: the details pane and the preview pane (showing the selected "Meeting
        /// notes.md") are reviewed like the rest of the window: translated in German (their texts
        /// differ from the English ones), no string without its German value, nothing clipped in
        /// German double length, and mirrored left of the content with right-to-left.
        @Test(arguments: LaunchArguments.SnapshotPane.allCases)
        func theRightPanesAreLocalizedUnclippedAndMirrored(_ pane: LaunchArguments.SnapshotPane) async throws {
            let extra = [LaunchArguments.snapshotPane, pane.rawValue, LaunchArguments.snapshotSelect, "Meeting notes.md"]
            let suffix = "-" + pane.rawValue
            var reviews: [String: SnapshotReview] = [:]
            for configuration in [Configuration.english, .german, .germanDoubleLength, .germanMissingStrings, .rightToLeft] {
                let (_, review) = try await Self.review(configuration, extraArguments: extra, suffix: suffix)
                #expect(review.rightPaneMinX != nil, "\(configuration.name): the \(pane.rawValue) pane is shown")
                #expect(review.rightPaneTexts.contains { $0.contains("Meeting notes") }, "\(configuration.name): the pane shows the selected item: \(review.rightPaneTexts.prefix(20))")
                Self.expectNothingClipped(review, configuration)
                reviews[configuration.name] = review
            }
            let english = try #require(reviews[Configuration.english.name])
            let german = try #require(reviews[Configuration.german.name])
            let translated = english.rightPaneTexts.filter { !german.rightPaneTexts.contains($0) }
            #expect(!translated.isEmpty, "the \(pane.rawValue) pane's English texts are translated in German: \(german.rightPaneTexts.prefix(20))")
            let missing = try #require(reviews[Configuration.germanMissingStrings.name])
            let keys = missing.rightPaneTexts.filter(SnapshotReview.isUppercasedKey)
            #expect(keys.isEmpty, "\(pane.rawValue) pane strings without a German value: \(keys)")
            let mirrored = try #require(reviews[Configuration.rightToLeft.name])
            if let paneX = mirrored.rightPaneMinX, let contentX = mirrored.contentMinX {
                #expect(paneX < contentX, "right to left: the \(pane.rawValue) pane (x \(paneX)) is left of the content (x \(contentX))")
            }
        }

        /// PANE-165: with a forced right-to-left writing direction the panes mirror: the
        /// navigation pane is right of the content.
        @Test func rightToLeftMirrorsThePanes() async throws {
            let (_, review) = try await Self.review(.rightToLeft)
            #expect(review.layoutDirection == "rightToLeft")
            let pane = try #require(review.navigationPaneMinX, "the navigation pane is shown")
            let content = try #require(review.contentMinX, "the content is shown")
            #expect(pane > content, "the navigation pane (x \(pane)) is right of the content (x \(content))")
            Self.expectNothingClipped(review, .rightToLeft)
        }

        /// The pages besides a folder that the missing-strings and double-length runs review
        /// (MAC-G088): This Mac, Network, the Trash, the Gallery, Home and search results.
        nonisolated static let reviewedPages = ["thismac", "network", "trash", "gallery", "home", "search:notes"]

        /// MAC-G088: every page shows no string without its German value
        /// (`-NSShowNonLocalizedStrings YES`), renders German, and nothing is clipped without a
        /// tooltip in German double length.
        @Test(arguments: reviewedPages)
        func everyPageIsLocalizedAndUnclipped(_ page: String) async throws {
            let suffix = "-" + LaunchArguments.SnapshotRequest.sanitized(page)
            let (texts, review) = try await Self.review(.germanMissingStrings, extraArguments: [LaunchArguments.snapshotLocation, page], suffix: suffix)
            #expect(texts.language == "de")
            #expect(review.accessibilityTexts.count > 20, "\(page): the walk reached the page (\(review.accessibilityTexts.count) texts)")
            let keys = review.accessibilityTexts.filter(SnapshotReview.isUppercasedKey)
            #expect(keys.isEmpty, "\(page): strings without a German value: \(keys)")
            #expect(review.accessibilityTexts.contains("Navigationsleiste"), "\(page): the chrome is German")
            let (_, doubled) = try await Self.review(.germanDoubleLength, extraArguments: [LaunchArguments.snapshotLocation, page], suffix: suffix)
            Self.expectNothingClipped(doubled, .germanDoubleLength)
        }

        /// MAC-G088, PANE-165: the tabs of Properties have no string without its German value, and
        /// in German double length nothing is clipped without a tooltip.
        @Test func thePropertiesTabsAreLocalizedAndUnclipped() async throws {
            let arguments = [LaunchArguments.snapshotSelect, "Meeting notes.md", LaunchArguments.snapshotDialog, LaunchArguments.SnapshotDialog.properties.rawValue]
            let (_, review) = try await Self.review(.germanMissingStrings, extraArguments: arguments, suffix: "-properties")
            #expect(review.dialogs.count >= 3, "Properties showed its tabs: \(review.dialogs.keys.sorted())")
            #expect(review.dialogs["properties.general"] != nil)
            for (name, dialog) in review.dialogs.sorted(by: { $0.key < $1.key }) {
                #expect(!dialog.accessibilityTexts.isEmpty, "\(name): the walk reached the tab")
                let keys = dialog.accessibilityTexts.filter(SnapshotReview.isUppercasedKey)
                #expect(keys.isEmpty, "\(name): strings without a German value: \(keys)")
            }
            let (_, doubled) = try await Self.review(.germanDoubleLength, extraArguments: arguments, suffix: "-properties")
            let clipped = doubled.dialogs.sorted(by: { $0.key < $1.key }).flatMap { name, dialog in dialog.clippedTexts.map { "\(name): \($0)" } }
            #expect(clipped.isEmpty, "clipped without a tooltip:\n\(clipped.joined(separator: "\n"))")
        }

        /// The main dialogs besides Properties that the missing-strings and double-length runs
        /// review (MAC-G088): every Settings pane, "Replace or Skip Files" and "File Conflicts",
        /// the File Operations window (compact and with More details), Batch Rename and Choose
        /// Details, with the windows each one is expected to review.
        nonisolated static let reviewedDialogs: [(dialog: LaunchArguments.SnapshotDialog, windows: [String])] = [
            (.settings, SettingsTab.allCases.map { "settings.\($0.rawValue)" }),
            (.conflicts, ["replaceOrSkip", "fileConflicts"]),
            (.fileOperations, ["fileOperations", "fileOperations.details"]),
            (.batchRename, ["batchRename"]),
            (.chooseDetails, ["chooseDetails"]),
            (.freeUpCloud, ["freeUpCloud"]),
        ]

        /// Clipped texts of the main dialogs that are known defects of ExplorerDialogsUI
        /// (reported); every other one fails.
        nonisolated static let knownClippedDialogTexts: [(window: String, pattern: String, note: String)] = []

        /// MAC-G088: the Settings panes and the main dialogs have no string without its German
        /// value (`-NSShowNonLocalizedStrings YES`), and in German double length nothing is clipped
        /// without a tooltip.
        @Test(arguments: reviewedDialogs.map(\.dialog))
        func theMainDialogsAreLocalizedAndUnclipped(_ dialog: LaunchArguments.SnapshotDialog) async throws {
            let expected = try #require(Self.reviewedDialogs.first { $0.dialog == dialog }).windows
            let arguments = [LaunchArguments.snapshotDialog, dialog.rawValue]
            let suffix = "-" + dialog.rawValue
            let (texts, review) = try await Self.review(.germanMissingStrings, extraArguments: arguments, suffix: suffix)
            #expect(texts.language == "de")
            #expect(Set(review.dialogs.keys) == Set(expected), "\(dialog.rawValue): the reviewed windows \(review.dialogs.keys.sorted())")
            for (name, window) in review.dialogs.sorted(by: { $0.key < $1.key }) {
                #expect(window.accessibilityTexts.count > 3, "\(name): the walk reached the window (\(window.accessibilityTexts))")
                let keys = window.accessibilityTexts.filter(SnapshotReview.isUppercasedKey)
                #expect(keys.isEmpty, "\(name): strings without a German value: \(keys)")
            }
            let (_, doubled) = try await Self.review(.germanDoubleLength, extraArguments: arguments, suffix: suffix)
            #expect(Set(doubled.dialogs.keys) == Set(expected), "\(dialog.rawValue), double length: the reviewed windows \(doubled.dialogs.keys.sorted())")
            var clipped: [String] = []
            for (name, window) in doubled.dialogs.sorted(by: { $0.key < $1.key }) {
                for text in window.clippedTexts {
                    if let known = Self.knownClippedDialogTexts.first(where: { $0.window == name && text.range(of: $0.pattern, options: .regularExpression) != nil }) {
                        withKnownIssue(Comment(rawValue: known.note)) { Issue.record(Comment(rawValue: "\(name): \(text)")) }
                    } else {
                        clipped.append("\(name): \(text)")
                    }
                }
            }
            #expect(clipped.isEmpty, "\(dialog.rawValue): clipped without a tooltip in German double length:\n\(clipped.joined(separator: "\n"))")
        }

        @Test func uppercasedKeysAreRecognized() {
            #expect(SnapshotReview.isUppercasedKey("NAVIGATIONBAR.ACCESSIBILITY.LABEL"))
            #expect(SnapshotReview.isUppercasedKey("STATUS.ITEMS %LLD"))
            #expect(!SnapshotReview.isUppercasedKey("Navigation Bar"))
            #expect(!SnapshotReview.isUppercasedKey("PDF"))
            #expect(!SnapshotReview.isUppercasedKey("ID3"))
        }
    }
}
