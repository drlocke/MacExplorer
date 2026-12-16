import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// A language model that answers with fixed snapshots and records the prompts.
nonisolated final class ScriptedLanguageModel: LanguageModelProviding, @unchecked Sendable {
    final class Session: LanguageModelSessioning, @unchecked Sendable {
        let owner: ScriptedLanguageModel
        let instructions: String

        init(owner: ScriptedLanguageModel, instructions: String) {
            self.owner = owner
            self.instructions = instructions
        }

        func respond(to prompt: String) async throws -> String {
            owner.record(prompt)
            return "Part summary."
        }

        func streamResponse(to prompt: String) -> AsyncThrowingStream<String, any Error> {
            owner.record(prompt)
            let snapshots = owner.snapshots
            return AsyncThrowingStream { continuation in
                for snapshot in snapshots { continuation.yield(snapshot) }
                continuation.finish()
            }
        }
    }

    private let lock = NSLock()
    private var prompts: [String] = []
    private var sessionCount = 0
    let snapshots: [String]

    init(snapshots: [String] = ["The report", "The report covers Q3 sales."]) {
        self.snapshots = snapshots
    }

    var recordedPrompts: [String] { lock.withLock { prompts } }
    var createdSessions: Int { lock.withLock { sessionCount } }
    func record(_ prompt: String) { lock.withLock { prompts.append(prompt) } }

    var availability: AIModelAvailability { .available }
    func supportsLanguage(_ languageCode: String) -> Bool { true }
    var contextSize: Int { 4_096 }
    func tokenCount(for text: String) async -> Int? { nil }
    func makeSession(instructions: String) -> any LanguageModelSessioning {
        lock.withLock { sessionCount += 1 }
        return Session(owner: self, instructions: instructions)
    }
}

/// A cloud downloader with a fixed answer.
nonisolated final class FakeDownloader: CloudDocumentDownloading, @unchecked Sendable {
    private let lock = NSLock()
    private var cloudOnly: Bool
    private var downloads: [URL] = []

    init(cloudOnly: Bool) {
        self.cloudOnly = cloudOnly
    }

    var downloaded: [URL] { lock.withLock { downloads } }

    func isCloudOnly(_ url: URL) async -> Bool { lock.withLock { cloudOnly } }
    func download(_ url: URL) async throws(ExplorerError) {
        lock.withLock {
            downloads.append(url)
            cloudOnly = false
        }
    }
}

/// A save panel that answers with a fixed file.
final class FixedTextSavePanel: TextSavePanelPresenting {
    let url: URL?
    private(set) var suggestedNames: [String] = []

    init(url: URL?) {
        self.url = url
    }

    func chooseTextFile(suggestedName: String, parent: NSWindow?) async -> URL? {
        suggestedNames.append(suggestedName)
        return url
    }
}

/// Summarize (DEV-135) and Ask About This File (DEV-136).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct AIPanelsTests {
    @Test func theSummaryStreamsIntoThePanelAndCanBeCopiedAndSaved() async throws {
        let fixture = try await CoordinatorFixture.make()
        let document = try fixture.base.temp.createFile("Users/alex/Documents/Report.md", contents: "# Q3\n\nSales grew by 12 percent in the third quarter.")
        let model = ScriptedLanguageModel()
        let target = fixture.base.temp.url("Users/alex/Desktop/summary.txt")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let savePanel = FixedTextSavePanel(url: target)
        let panel = try #require(await fixture.coordinator.summarize(document, ai: AIActions(model: model), downloader: FakeDownloader(cloudOnly: false),
                                                                     savePanel: savePanel, anchor: fixture.anchor))
        #expect(fixture.presenter.calls.contains(.orderFront(makeKey: true)), "the panel appears")
        await panel.waitUntilDone()
        #expect(panel.isFinished)
        #expect(panel.textView.string == "The report covers Q3 sales.", "the last snapshot of the stream")
        #expect(model.recordedPrompts.first?.contains("Sales grew by 12 percent") == true, "the document's text is summarized")
        #expect(panel.copyButton.isEnabled)
        #expect(panel.saveButton.isEnabled)
        panel.copyButton.performClick(nil)
        #expect(fixture.base.testPasteboard.pasteboard.string(forType: .string) == "The report covers Q3 sales.")
        await panel.saveAsText()
        #expect(try String(contentsOf: target, encoding: .utf8) == "The report covers Q3 sales.")
        #expect(savePanel.suggestedNames.first?.hasSuffix(".txt") == true)
        panel.close()
        #expect(fixture.coordinator.summaryPanels.isEmpty)
    }

    @Test func aDocumentWithoutTextShowsTheMessage() async throws {
        let fixture = try await CoordinatorFixture.make()
        let empty = try fixture.base.temp.createFile("Users/alex/Documents/Empty.txt", contents: "")
        let panel = try #require(await fixture.coordinator.summarize(empty, ai: AIActions(model: ScriptedLanguageModel()),
                                                                     downloader: FakeDownloader(cloudOnly: false),
                                                                     savePanel: FixedTextSavePanel(url: nil), anchor: fixture.anchor))
        await panel.waitUntilDone()
        #expect(!panel.isFinished)
        #expect(panel.statusLabel.stringValue == AIActions.noTextMessage("Empty.txt"))
        #expect(!panel.saveButton.isEnabled)
        panel.close()
    }

    @Test func aCloudOnlyDocumentIsOfferedADownloadFirst() async throws {
        let fixture = try await CoordinatorFixture.make()
        let document = try fixture.base.temp.createFile("Users/alex/Documents/Cloud.txt", contents: "Contents of a document stored in iCloud Drive.")
        let downloader = FakeDownloader(cloudOnly: true)
        let coordinator = fixture.coordinator
        let anchor = fixture.anchor
        let declined = Task {
            await coordinator.summarize(document, ai: AIActions(model: ScriptedLanguageModel()), downloader: downloader,
                                        savePanel: FixedTextSavePanel(url: nil), anchor: anchor)
        }
        let alert = try await fixture.base.waitForPresentation()
        let cancel = try #require(alert.window.contentView?.allSubviews.compactMap { $0 as? NSButton }.first { $0.title == loc("dialog.cancel") })
        cancel.performClick(nil)
        #expect(await declined.value == nil, "nothing happens without the download")
        #expect(downloader.downloaded.isEmpty)
        let accepted = Task {
            await coordinator.summarize(document, ai: AIActions(model: ScriptedLanguageModel()), downloader: downloader,
                                        savePanel: FixedTextSavePanel(url: nil), anchor: anchor)
        }
        try await eventuallyOnMain { fixture.base.host.visible.count == 1 }
        let download = try #require(fixture.base.host.visible.last?.window.contentView?.allSubviews.compactMap { $0 as? NSButton }
            .first { $0.title == loc("summary.download") })
        download.performClick(nil)
        let panel = try #require(await accepted.value)
        #expect(downloader.downloaded.map(\.lastPathComponent) == ["Cloud.txt"])
        await panel.waitUntilDone()
        #expect(panel.isFinished)
        panel.close()
    }

    @Test func theAskPanelKeepsOneSessionPerFileWhileItIsOpen() async throws {
        let fixture = try await CoordinatorFixture.make()
        let first = try fixture.base.temp.createFile("Users/alex/Documents/Plan.txt", contents: "The plan starts in March and ends in June.")
        let second = try fixture.base.temp.createFile("Users/alex/Documents/Notes.txt", contents: "Notes about the budget.")
        let model = ScriptedLanguageModel(snapshots: ["It starts", "It starts in March [Section 1]."])
        let ai = AIActions(model: model)
        let panel = fixture.coordinator.askAboutFile(first, ai: ai, anchor: fixture.anchor)
        #expect(!panel.offersImageQuestions, "no image questions on macOS 26")
        await panel.ask("When does the plan start?")
        await panel.ask("And when does it end?")
        #expect(model.createdSessions == 1, "one session for the file")
        #expect(panel.transcripts[first.standardizedFileURL.path]?.map(\.question) == ["When does the plan start?", "And when does it end?"])
        #expect(panel.transcriptView.string.contains("It starts in March [Section 1]."))
        #expect(model.recordedPrompts.first == "When does the plan start?")
        _ = fixture.coordinator.askAboutFile(second, ai: ai, anchor: fixture.anchor)
        await panel.ask("What is it about?")
        #expect(model.createdSessions == 2, "another file gets its own session")
        #expect(panel.sessionCount == 2)
        _ = fixture.coordinator.askAboutFile(first, ai: ai, anchor: fixture.anchor)
        #expect(panel.transcriptView.string.contains("When does the plan start?"), "the first conversation continues")
        panel.close()
        #expect(fixture.coordinator.askPanel == nil)
        #expect(panel.sessionCount == 0, "closing the panel ends the sessions")
    }
}
