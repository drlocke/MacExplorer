import ExplorerCore
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerModel

/// MAC-G045: the app's live wiring of the declared rules of third-party File Provider domains.
/// ``LiveFileProviderRules`` adapts ExplorerSystem's evaluator to the engine; a fixture
/// extension declares a MoveOut rule, and a real move out of `~/Library/CloudStorage` asks the
/// provider's question before any item changes.
@Suite(.timeLimit(.minutes(3)))
struct FileProviderRulesTests {
    /// Records the questions and answers every one with `choice`.
    nonisolated final class RecordingQuestions: OperationQuestionAnswering {
        private let asked = Mutex<[OperationQuestion]>([])
        let choice: OperationChoice

        init(answering choice: OperationChoice) {
            self.choice = choice
        }

        var questions: [OperationQuestion] { asked.withLock { $0 } }

        func answer(_ question: OperationQuestion, in job: OperationProgress) async throws -> OperationAnswer {
            asked.withLock { $0.append(question) }
            return OperationAnswer(choice)
        }
    }

    nonisolated(unsafe) static let rules: [[String: Any]] = [
        [
            "ActivationRule": "action == 'MoveOut'",
            "Alert": [
                "LocalizedTitle": "MoveOutTitle",
                "LocalizedSubTitle": ["NSStringFormat": "MoveOutMessage", "NSStringFormatValues": ["sourceItem.filename"]],
                "LocalizedRecoveryOptions": ["Continue": "MoveOutContinue", "Cancel": "MoveOutCancel"],
                "RecoveryOptions": ["Continue": true],
            ] as [String: Any],
        ],
    ]

    /// "Google Drive.app/Contents/PlugIns/FileProvider.appex" with a MoveOut rule.
    static func makeExtension(in directory: TemporaryDirectory) throws -> URL {
        let appex = directory.url("Applications/Google Drive.app/Contents/PlugIns/FileProvider.appex")
        let contents = appex.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": "com.google.drivefs.fpext", "CFBundlePackageType": "XPC!", "CFBundleName": "FileProvider",
            "NSExtension": ["NSExtensionPointIdentifier": "com.apple.fileprovider-nonui", "NSFileProviderUserInteractions": rules] as [String: Any],
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        let strings = ["MoveOutTitle": "Move out of Google Drive?", "MoveOutMessage": "“%@” will no longer be shared.",
                       "MoveOutContinue": "Move", "MoveOutCancel": "Keep in Drive"]
        let stringsURL = contents.appendingPathComponent("Resources/en.lproj/InfoPlist.strings")
        try FileManager.default.createDirectory(at: stringsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: strings, format: .xml, options: 0).write(to: stringsURL)
        return appex
    }

    static func rules(home: URL, directory: TemporaryDirectory) throws -> LiveFileProviderRules {
        let appex = try makeExtension(in: directory)
        let evaluator = FileProviderRuleEvaluator(runner: nil, extensions: [FileProviderRuleEvaluator.extensionInfo(bundleURL: appex)])
        return LiveFileProviderRules(evaluator: evaluator, homeDirectory: home)
    }

    @Test func domainsAreTheFoldersOfCloudStorage() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.createFolder("Users/alex")
        let rules = try Self.rules(home: home, directory: directory)
        let drive = home.appending(path: "Library/CloudStorage/GoogleDrive-alex@example.com", directoryHint: .isDirectory)
        #expect(rules.domain(containing: drive.appending(path: "Reports/Plan.pdf")) == "GoogleDrive-alex@example.com")
        #expect(rules.domain(containing: drive) == "GoogleDrive-alex@example.com")
        #expect(rules.domain(containing: home.appending(path: "Library/CloudStorage", directoryHint: .isDirectory)) == nil)
        #expect(rules.domain(containing: home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/a.txt")) == nil, "iCloud Drive has no rules")
        #expect(rules.domain(containing: home.appending(path: "Documents/a.txt")) == nil)
        #expect(rules.domain(containing: URL(filePath: "/Users/other/Library/CloudStorage/OneDrive-Personal/a.txt")) == nil)
    }

    @Test func theProvidersMoveOutRuleBecomesTheEnginesAlert() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.createFolder("Users/alex")
        let rules = try Self.rules(home: home, directory: directory)
        let file = home.appending(path: "Library/CloudStorage/GoogleDrive-alex@example.com/Plan.pdf")
        let interaction = FileProviderRuleInteraction(action: .moveOut, sourceItems: [FileProviderRuleItem(url: file, isFolder: false)],
                                                      destination: FileProviderRuleItem(url: home.appending(path: "Documents"), isFolder: true))
        let alert = await LocalizationOverride.$language.withValue("en") {
            await rules.alert(for: interaction, inDomain: "GoogleDrive-alex@example.com")
        }
        let found = try #require(alert)
        #expect(found.title == "Move out of Google Drive?")
        #expect(found.message == "“Plan.pdf” will no longer be shared.")
        #expect(found.continueTitle == "Move" && found.dismissTitle == "Keep in Drive")
        #expect(!found.blocksAction)
        let rename = FileProviderRuleInteraction(action: .rename, sourceItems: [FileProviderRuleItem(url: file, isFolder: false)])
        #expect(await rules.alert(for: rename, inDomain: "GoogleDrive-alex@example.com") == nil, "no rule, no alert")
    }

    @Test func movingAFileOutOfTheDomainAsksTheProviderAndCancelKeepsIt() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.createFolder("Users/alex")
        let file = try directory.createFile("Users/alex/Library/CloudStorage/GoogleDrive-alex@example.com/Plan.pdf", contents: "plan")
        let documents = try directory.createFolder("Users/alex/Documents")
        var services = OperationServices.standard(applicationSupportDirectory: directory.url("Application Support"), homeDirectory: home)
        services.providerRules = try Self.rules(home: home, directory: directory)
        let questions = RecordingQuestions(answering: .cancel)
        let engine = FileOperationEngine(services: services, interaction: OperationInteraction(questions: questions))

        let outcome = try await LocalizationOverride.$language.withValue("en") {
            try await engine.perform(TransferJob(mode: .move, sources: [file], destination: documents, services: services))
        }
        #expect(outcome.wasCancelled)
        #expect(directory.exists("Users/alex/Library/CloudStorage/GoogleDrive-alex@example.com/Plan.pdf"), "Cancel leaves the file in place")
        #expect(!directory.exists("Users/alex/Documents/Plan.pdf"))
        let question = try #require(questions.questions.first)
        #expect(questions.questions.count == 1)
        guard case .providerRule(let alert) = question.kind else {
            Issue.record("expected the provider's question, got \(question.kind)")
            return
        }
        #expect(alert.title == "Move out of Google Drive?")
        #expect(question.choices == [.continue, .cancel])
    }
}
