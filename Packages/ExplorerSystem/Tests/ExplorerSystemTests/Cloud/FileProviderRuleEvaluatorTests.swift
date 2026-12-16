import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// MAC-G045: the exception-free predicate subset of File Provider activation rules.
struct ProviderPredicateTests {
    typealias V = ProviderPredicate.Value
    static let values: [String: V] = [
        "action": .string("MoveOut"), "sourceItem.filename": .string("Café Plan.PDF"), "sourceItem.isFolder": .bool(false),
        "sourceItemsCount": .number(3), "sourceItem.contentType": .string("com.adobe.pdf"),
    ]

    static func evaluate(_ format: String) -> Bool? { ProviderPredicate.parse(format)?.evaluate(values) }

    @Test func comparisons() {
        #expect(Self.evaluate("action == 'MoveOut'") == true)
        #expect(Self.evaluate("action = \"MoveOut\"") == true)
        #expect(Self.evaluate("action != 'Trash'") == true)
        #expect(Self.evaluate("action <> 'MoveOut'") == false)
        #expect(Self.evaluate("sourceItemsCount > 2") == true)
        #expect(Self.evaluate("sourceItemsCount >= 3 AND sourceItemsCount <= 3") == true)
        #expect(Self.evaluate("sourceItemsCount < 3") == false)
        #expect(Self.evaluate("sourceItemsCount =< 3 && sourceItemsCount => 3") == true)
        #expect(Self.evaluate("sourceItemsCount > -1") == true)
        #expect(Self.evaluate("sourceItem.isFolder == NO") == true)
        #expect(Self.evaluate("sourceItem.isFolder == 0") == true)
        #expect(Self.evaluate("sourceItem.isFolder == TRUE") == false)
    }

    @Test func stringOperatorsAndOptions() {
        #expect(Self.evaluate("sourceItem.filename ENDSWITH '.PDF'") == true)
        #expect(Self.evaluate("sourceItem.filename ENDSWITH '.pdf'") == false)
        #expect(Self.evaluate("sourceItem.filename ENDSWITH[c] '.pdf'") == true)
        #expect(Self.evaluate("sourceItem.filename BEGINSWITH 'Cafe'") == false, "diacritics count without [d]")
        #expect(Self.evaluate("sourceItem.filename BEGINSWITH[cd] 'cafe'") == true)
        #expect(Self.evaluate("sourceItem.filename BEGINSWITH[n] 'Café'") == true, "[n] is accepted")
        #expect(Self.evaluate("sourceItem.filename CONTAINS 'Plan'") == true)
        #expect(Self.evaluate("sourceItem.filename LIKE '*Plan.P?F'") == true)
        #expect(Self.evaluate("sourceItem.filename LIKE[c] '*plan*'") == true)
        #expect(Self.evaluate("sourceItem.filename MATCHES '.*\\\\.PDF'") == true)
        #expect(Self.evaluate("sourceItem.filename MATCHES '[invalid'") == false)
        #expect(Self.evaluate("action IN {'Move', 'MoveOut'}") == true)
        #expect(Self.evaluate("action IN {'Trash'}") == false)
        #expect(Self.evaluate("'Move' IN action") == true, "IN on a string is containment")
    }

    @Test func typeConformance() {
        #expect(Self.evaluate("sourceItem.contentType UTI-CONFORMS-TO 'public.data'") == true)
        #expect(Self.evaluate("sourceItem.contentType UTI-CONFORMS-TO 'public.image'") == false)
        #expect(Self.evaluate("sourceItem.contentType UTI-EQUALS 'com.adobe.pdf'") == true)
    }

    @Test func logic() {
        #expect(Self.evaluate("action == 'MoveOut' AND NOT sourceItem.isFolder == YES") == true)
        #expect(Self.evaluate("action == 'Trash' OR sourceItemsCount == 3") == true)
        #expect(Self.evaluate("(action == 'Trash' || action == 'Delete') && sourceItemsCount == 3") == false)
        #expect(Self.evaluate("!(action == 'Trash')") == true)
        #expect(Self.evaluate("TRUEPREDICATE") == true)
        #expect(Self.evaluate("FALSEPREDICATE OR TRUEPREDICATE") == true)
        #expect(Self.evaluate("sourceItem.missing == nil") == nil, "unknown key paths cannot be evaluated")
        #expect(Self.evaluate("action == nil") == false)
    }

    @Test func malformedFormatsNeverCrash() {
        for format in ["action ==", "(action == 'x'", "$var == 1", "action === 'x'", "@count > 1", "action == 'unterminated",
                       "action == 'x' AND", "", "action ~ 'x'", "action == {'a',", "action BETWEEN {1, 2}", "a[bad] == 1"] {
            #expect(ProviderPredicate.parse(format) == nil, "\(format)")
        }
    }

    @Test func keyPathsAreCollected() {
        let predicate = ProviderPredicate.parse("action == 'Move' AND (sourceItem.isFolder == YES OR NOT destinationItem.filename BEGINSWITH 'x')")
        #expect(predicate?.keyPaths == ["action", "sourceItem.isFolder", "destinationItem.filename"])
        #expect(ProviderPredicate.parse("TRUEPREDICATE")?.keyPaths.isEmpty == true)
    }

    @Test func stringEscapes() {
        #expect(ProviderPredicate.parse("action == 'It\\'s'")?.evaluate(["action": .string("It's")]) == true)
    }
}

/// MAC-G045: declared warnings of third-party File Provider domains, with a fixture extension.
@Suite(.timeLimit(.minutes(3)))
struct FileProviderRuleEvaluatorTests {
    nonisolated(unsafe) static let rules: [[String: Any]] = [
        [
            "ActivationRule": "action == 'MoveOut'",
            "Alert": [
                "LocalizedTitle": "MoveOutTitle",
                "LocalizedSubTitle": ["NSStringFormat": "MoveOutMessage", "NSStringFormatValues": ["sourceItem.filename"]],
                "LocalizedRecoveryOptions": ["Continue": "MoveOutContinue", "Cancel": "MoveOutCancel"],
                "RecoveryOptions": ["Continue": true, "Destructive": true],
            ] as [String: Any],
        ],
        ["ActivationRule": "action == 'Trash' AND sourceItem.isFolder == YES", "Alert": ["LocalizedTitle": "TrashBlocked"]],
        ["ActivationRule": "action == 'Delete' AND userInfo.isShared == YES", "Alert": ["LocalizedTitle": "Shared"]],
        [
            "ActivationRule": "action == 'Copy'",
            "SubInteractions": [
                ["ActivationRule": "sourceItem.contentType UTI-CONFORMS-TO 'public.image'", "Alert": ["LocalizedTitle": "ImageCopy"]],
            ],
        ],
        ["ActivationRule": "action == 'Rename' AND"],
    ]

    static func writeStrings(_ strings: [String: String], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: strings, format: .xml, options: 0).write(to: url)
    }

    /// "Google Drive.app/Contents/PlugIns/FileProvider.appex" with English and German strings.
    static func makeExtension(in directory: TemporaryDirectory) throws -> URL {
        let appex = directory.url("Applications/Google Drive.app/Contents/PlugIns/FileProvider.appex")
        let contents = appex.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": "com.google.drivefs.fpext", "CFBundlePackageType": "XPC!", "CFBundleName": "FileProvider",
            "NSExtension": ["NSExtensionPointIdentifier": "com.apple.fileprovider-nonui", "NSFileProviderUserInteractions": rules] as [String: Any],
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        try writeStrings(["MoveOutTitle": "Move out of Google Drive?", "MoveOutMessage": "“%@” will no longer be shared.", "MoveOutContinue": "Move",
                          "MoveOutCancel": "Keep in Drive"],
                         to: contents.appendingPathComponent("Resources/en.lproj/InfoPlist.strings"))
        try writeStrings(["TrashBlocked": "Folders can’t be moved to the Trash here."],
                         to: contents.appendingPathComponent("Resources/en.lproj/Localizable.strings"))
        try writeStrings(["MoveOutTitle": "Aus Google Drive verschieben?", "MoveOutMessage": "„%@“ wird nicht mehr geteilt.",
                          "MoveOutContinue": "Verschieben", "MoveOutCancel": "In Drive behalten"],
                         to: contents.appendingPathComponent("Resources/de.lproj/InfoPlist.strings"))
        return appex
    }

    static let provider = CloudProviderDetector.provider(folderName: "GoogleDrive-alex@example.com",
                                                          root: URL(fileURLWithPath: "/Users/alex/Library/CloudStorage/GoogleDrive-alex@example.com"))

    static func context(_ action: FileProviderAction, _ name: String, folder: Bool = false) -> FileProviderInteractionContext {
        FileProviderInteractionContext(action: action, sourceItems: [FileProviderItemInfo(url: URL(fileURLWithPath: "/x/" + name), isFolder: folder)])
    }

    @Test func rulesAreParsedFromTheInfoPlist() {
        let parsed = FileProviderRuleEvaluator.parseRules(infoPlist: ["NSExtension": ["NSFileProviderUserInteractions": Self.rules]])
        #expect(parsed.count == 5)
        #expect(parsed[0].isEvaluable)
        #expect(parsed[0].alert?.allowsContinue == true)
        #expect(parsed[0].alert?.isDestructive == true)
        #expect(parsed[0].alert?.message?.formatValues == ["sourceItem.filename"])
        #expect(parsed[1].alert?.allowsContinue == false, "no recovery options")
        #expect(parsed[2].usesUserInfo)
        #expect(!parsed[2].isEvaluable)
        #expect(parsed[3].subInteractions.count == 1)
        #expect(parsed[4].predicate == nil, "a malformed rule is kept but never matches")
        #expect(FileProviderRuleEvaluator.parseRules(infoPlist: [:]).isEmpty)
    }

    @Test func aMoveOutRuleShowsTheProvidersAlert() async throws {
        let directory = try TemporaryDirectory()
        let appex = try Self.makeExtension(in: directory)
        let evaluator = FileProviderRuleEvaluator(runner: nil, extensions: [FileProviderRuleEvaluator.extensionInfo(bundleURL: appex)])
        let english = try #require(await evaluator.alert(for: Self.context(.moveOut, "Plan.pdf"), provider: Self.provider, language: "en"))
        #expect(english.title == "Move out of Google Drive?")
        #expect(english.message == "“Plan.pdf” will no longer be shared.")
        #expect(english.continueButtons == ["Move"])
        #expect(english.dismissButton == "Keep in Drive")
        #expect(english.isDestructive)
        #expect(!english.blocksAction)
        let german = try #require(await evaluator.alert(for: Self.context(.moveOut, "Plan.pdf"), provider: Self.provider, language: "de"))
        #expect(german.title == "Aus Google Drive verschieben?")
        #expect(german.message == "„Plan.pdf“ wird nicht mehr geteilt.")
        #expect(german.continueButtons == ["Verschieben"])
        let forced = await LocalizationOverride.withLanguage("de") {
            await evaluator.alert(for: Self.context(.moveOut, "Plan.pdf"), provider: Self.provider)
        }
        #expect(forced?.title == "Aus Google Drive verschieben?", "the forced language selects the provider's localization")
    }

    @Test func aRuleWithoutRecoveryOptionsBlocksWithOK() async throws {
        let directory = try TemporaryDirectory()
        let appex = try Self.makeExtension(in: directory)
        let evaluator = FileProviderRuleEvaluator(runner: nil, extensions: [FileProviderRuleEvaluator.extensionInfo(bundleURL: appex)])
        let alert = try #require(await evaluator.alert(for: Self.context(.trash, "Folder", folder: true), provider: Self.provider, language: "en"))
        #expect(alert.blocksAction)
        #expect(alert.title == "Folders can’t be moved to the Trash here.", "Localizable.strings is the fallback table")
        #expect(LocalizationOverride.withLanguage("en") { alert.dismissButton } == "OK")
        #expect(await evaluator.alert(for: Self.context(.trash, "file.txt"), provider: Self.provider, language: "en") == nil)
    }

    @Test func rulesThatCannotBeEvaluatedAreSkipped() async throws {
        let directory = try TemporaryDirectory()
        let appex = try Self.makeExtension(in: directory)
        let evaluator = FileProviderRuleEvaluator(runner: nil, extensions: [FileProviderRuleEvaluator.extensionInfo(bundleURL: appex)])
        #expect(await evaluator.alert(for: Self.context(.delete, "a.txt"), provider: Self.provider, language: "en") == nil, "userInfo rules are skipped")
        #expect(await evaluator.alert(for: Self.context(.rename, "a.txt"), provider: Self.provider, language: "en") == nil)
    }

    @Test func subInteractionsRefineARule() async throws {
        let directory = try TemporaryDirectory()
        let appex = try Self.makeExtension(in: directory)
        let evaluator = FileProviderRuleEvaluator(runner: nil, extensions: [FileProviderRuleEvaluator.extensionInfo(bundleURL: appex)])
        let image = await evaluator.alert(for: Self.context(.copy, "photo.jpg"), provider: Self.provider, language: "en")
        #expect(image?.title == "ImageCopy", "an untranslated key is shown as is")
        #expect(await evaluator.alert(for: Self.context(.copy, "notes.txt"), provider: Self.provider, language: "en") == nil)
    }

    @Test func itemsMapToTheExtensionOfTheirProvider() async throws {
        let directory = try TemporaryDirectory()
        let appex = try Self.makeExtension(in: directory)
        let evaluator = FileProviderRuleEvaluator(runner: nil, extensions: [FileProviderRuleEvaluator.extensionInfo(bundleURL: appex)])
        #expect(await evaluator.extensionFor(Self.provider)?.appName == "Google Drive")
        let oneDrive = CloudProviderDetector.provider(folderName: "OneDrive-Personal", root: URL(fileURLWithPath: "/x"))
        #expect(await evaluator.extensionFor(oneDrive) == nil)
        let iCloud = CloudProviderDetector(homeDirectory: URL(fileURLWithPath: "/Users/alex")).iCloudDrive
        #expect(await evaluator.extensionFor(iCloud) == nil, "iCloud Drive declares no rules")
        #expect(await evaluator.alert(for: Self.context(.moveOut, "a"), provider: oneDrive) == nil)
    }

    @Test func extensionsAreFoundWithPluginKit() async throws {
        let directory = try TemporaryDirectory()
        let appex = try Self.makeExtension(in: directory)
        let runner = DeviceScriptedRunner()
        runner.on("pluginkit", output: """
        +    com.google.drivefs.fpext(98.0)\tE0C2B8B6-0000-0000-0000-000000000000\t2026-09-01 10:00:00 +0000\t\(appex.path)
             com.example.broken(1.0)\tUUID\t2026-09-01 10:00:00 +0000\t/nowhere/Broken.app/Contents/PlugIns/B.appex
        (no path here)
        """)
        let evaluator = FileProviderRuleEvaluator(runner: runner)
        let extensions = await evaluator.extensions()
        #expect(extensions.map(\.appName) == ["Google Drive", "Broken"])
        #expect(extensions.first?.rules.count == 5)
        #expect(extensions.last?.rules.isEmpty == true, "an unreadable bundle has no rules")
        #expect(runner.requests.first?.arguments == ["-m", "-p", "com.apple.fileprovider-nonui", "-v"])
        _ = await evaluator.extensions()
        #expect(runner.requests.count == 1, "the list is cached")
        await evaluator.invalidateCache()
        _ = await evaluator.extensions()
        #expect(runner.requests.count == 2)
        #expect(await FileProviderRuleEvaluator(runner: nil).extensions().isEmpty)
    }

    @Test func pluginKitOutputAndAppNames() {
        let urls = FileProviderRuleEvaluator.parsePluginKitOutput("+ id(1)\tU\tD\t/Applications/OneDrive.app/Contents/PlugIns/FP.appex\nnothing\n")
        #expect(urls.map(\.path) == ["/Applications/OneDrive.app/Contents/PlugIns/FP.appex"])
        #expect(FileProviderRuleEvaluator.appName(of: urls[0]) == "OneDrive")
        #expect(FileProviderRuleEvaluator.appName(of: URL(fileURLWithPath: "/Library/X.appex")) == nil)
        #expect(FileProviderRuleEvaluator.normalized("Google Drive") == "googledrive")
        #expect(FileProviderRuleEvaluator.normalized("One-Drive_") == "onedrive")
    }

    @Test func formatsAreFilledSafely() {
        #expect(FileProviderRuleEvaluator.safeFormat("“%@” and “%@”", ["a", "b"]) == "“a” and “b”")
        #expect(FileProviderRuleEvaluator.safeFormat("%2$@ before %1$@", ["a", "b"]) == "b before a")
        #expect(FileProviderRuleEvaluator.safeFormat("%d items, %lld bytes", ["3", "10"]) == "3 items, 10 bytes")
        #expect(FileProviderRuleEvaluator.safeFormat("100%% done", []) == "100% done")
        #expect(FileProviderRuleEvaluator.safeFormat("%@ and %@", ["only"]) == "only and ", "missing arguments are empty")
        #expect(FileProviderRuleEvaluator.safeFormat("%f stays", ["x"]) == "%f stays")
        #expect(FileProviderRuleEvaluator.safeFormat("trailing %", []) == "trailing %")
    }

    @Test func itemInfoFromURLs() {
        let pdf = FileProviderItemInfo(url: URL(fileURLWithPath: "/x/a.pdf"), isFolder: false)
        #expect(pdf.contentType == "com.adobe.pdf")
        #expect(pdf.filename == "a.pdf")
        let folder = FileProviderItemInfo(url: URL(fileURLWithPath: "/x/Folder"), isFolder: true)
        #expect(folder.contentType == "public.folder")
        let unknown = FileProviderItemInfo(url: URL(fileURLWithPath: "/x/file.zzzunknown"), isFolder: false)
        #expect(!unknown.contentType.isEmpty)
        #expect(FileProviderAction.moveOut.rawValue == "MoveOut")
        #expect(FileProviderAction.allCases.count == 9)
    }

    @Test func defaultButtonsWithoutProviderLabels() {
        let template = FileProviderInteractionRule.AlertTemplate(title: nil, message: nil, allowsContinue: true, isDestructive: false,
                                                                continueKey: nil, cancelKey: nil)
        let alert = LocalizationOverride.withLanguage("de") {
            FileProviderRuleEvaluator.alert(for: template, bundleURL: URL(fileURLWithPath: "/nonexistent.appex"), context: Self.context(.move, "a"),
                                            language: "de")
        }
        #expect(alert.title == "Der Cloudanbieter erlaubt diese Aktion nicht.")
        #expect(alert.continueButtons == ["Fortfahren"])
        #expect(alert.dismissButton == "Abbrechen")
    }
}
