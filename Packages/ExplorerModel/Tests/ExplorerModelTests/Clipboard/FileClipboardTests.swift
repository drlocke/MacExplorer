import AppKit
import ExplorerCore
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct FileClipboardTests {
    private func items(_ fixture: ModelFixture, _ names: [String]) -> [FileItem] {
        fixture.files(names, in: "Documents")
    }

    private var markerType: NSPasteboard.PasteboardType { FileClipboard.markerType }

    // MARK: OPS-001, OPS-002

    @Test func copyWritesOneFileURLPerItemPlusTheCopyMarker() async throws {
        let fixture = try await ModelFixture.make()
        let files = items(fixture, ["a.txt", "b.txt", "c.txt"])
        #expect(fixture.app.clipboard.copy(files))
        let pasteboard = fixture.testPasteboard.pasteboard
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        #expect(urls.count == 3)
        #expect(pasteboard.pasteboardItems?.compactMap { $0.string(forType: markerType) } == ["copy"])
        #expect(fixture.app.clipboard.ownedChangeCount == pasteboard.changeCount)
        #expect(fixture.app.clipboard.cutItemIDs.isEmpty)
        #expect(fixture.app.clipboard.ownedItemCount == 3)
    }

    @Test func cutMarksAsMoveAndGhostsTheItems() async throws {
        let fixture = try await ModelFixture.make()
        let files = items(fixture, ["a.txt", "b.txt"])
        let window = try await fixture.openWindow(at: "Documents")
        let browser = RecordingBrowserViewController()
        window.activeTab?.browserView = browser
        #expect(fixture.app.clipboard.cut(files))
        #expect(fixture.testPasteboard.pasteboard.pasteboardItems?.compactMap { $0.string(forType: markerType) } == ["move"])
        #expect(fixture.app.clipboard.isCut(files[0]))
        #expect(fixture.app.clipboard.hasPendingCut)
        #expect(browser.invalidatedItems == Set(files.map(\.id)))
        #expect(fixture.app.clipboard.isPolling)
    }

    @Test func cutFoldersGhostTheirVisibleDescendants() async throws {
        let fixture = try await ModelFixture.make()
        let folder = fixture.fileSystem.addFolder(fixture.home + "/Documents/Folder")
        _ = fixture.app.clipboard.cut([folder])
        #expect(fixture.app.clipboard.isCut(fixture.id("Documents/Folder/inner.txt")))
        #expect(!fixture.app.clipboard.isCut(fixture.id("Documents/Other.txt")))
    }

    // MARK: OPS-003

    @Test func anotherWriterEndsTheCutWithinOnePollAndOnActivation() async throws {
        let fixture = try await ModelFixture.make()
        let files = items(fixture, ["a.txt"])
        _ = fixture.app.clipboard.cut(files)
        fixture.testPasteboard.pasteboard.clearContents()
        fixture.testPasteboard.pasteboard.setString("text", forType: .string)
        #expect(fixture.app.clipboard.hasPendingCut)
        fixture.scheduler.advance(by: FileClipboard.pollInterval + 0.01)
        #expect(!fixture.app.clipboard.hasPendingCut)
        #expect(!fixture.app.clipboard.isPolling)

        _ = fixture.app.clipboard.cut(files)
        fixture.testPasteboard.pasteboard.clearContents()
        fixture.app.applicationDidBecomeActive()
        #expect(!fixture.app.clipboard.hasPendingCut)
    }

    @Test func escapeCancelsTheCutAndPasteThenCopies() async throws {
        let fixture = try await ModelFixture.make()
        let files = items(fixture, ["a.txt"])
        fixture.fileSystem.addFolder(fixture.home + "/Target")
        _ = fixture.app.clipboard.cut(files)
        let changeCount = fixture.testPasteboard.pasteboard.changeCount
        #expect(fixture.app.clipboard.cancelCut())
        #expect(!fixture.app.clipboard.hasPendingCut)
        #expect(fixture.testPasteboard.pasteboard.changeCount == changeCount)
        #expect(!fixture.app.clipboard.cancelCut())
        let result = await fixture.app.clipboard.paste(into: fixture.url("Target"), origin: .none)
        guard case .submitted(_, let isMove) = result else {
            Issue.record("expected a job, got \(result)")
            return
        }
        #expect(!isMove)
        guard case .copy? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected a copy")
            return
        }
    }

    @Test func pastingACutMovesAndClearsThePasteboard() async throws {
        let fixture = try await ModelFixture.make()
        let files = items(fixture, ["a.txt", "b.txt"])
        fixture.fileSystem.addFolder(fixture.home + "/Target")
        fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome() }
        _ = fixture.app.clipboard.cut(files)
        let result = await fixture.app.clipboard.paste(into: fixture.url("Target"), origin: .none)
        guard case .submitted(_, true) = result else {
            Issue.record("expected a move, got \(result)")
            return
        }
        guard case .move(let sources, let destination)? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected a move intent")
            return
        }
        #expect(sources.count == 2)
        #expect(destination.lastPathComponent == "Target")
        try await eventuallyOnMain { !fixture.app.clipboard.hasPendingCut }
        #expect(fixture.testPasteboard.pasteboard.pasteboardItems?.isEmpty ?? true)
        #expect(!fixture.app.clipboard.canPaste)
    }

    @Test func cutPastedIntoItsOwnFolderDoesNothing() async throws {
        let fixture = try await ModelFixture.make()
        let files = items(fixture, ["a.txt"])
        _ = fixture.app.clipboard.cut(files)
        #expect(await fixture.app.clipboard.paste(into: fixture.url("Documents"), origin: .none) == .sameFolder)
    }

    @Test func removedCutItemsLeaveOnlyThemselves() async throws {
        let fixture = try await ModelFixture.make()
        let files = items(fixture, ["a.txt", "b.txt"])
        _ = fixture.app.clipboard.cut(files)
        fixture.app.clipboard.itemsDisappeared([files[0].id])
        #expect(!fixture.app.clipboard.isCut(files[0]))
        #expect(fixture.app.clipboard.isCut(files[1]))
    }

    @Test func copyAfterCutEndsTheCut() async throws {
        let fixture = try await ModelFixture.make()
        let files = items(fixture, ["a.txt"])
        _ = fixture.app.clipboard.cut(files)
        _ = fixture.app.clipboard.copy(files)
        #expect(!fixture.app.clipboard.hasPendingCut)
        _ = fixture.app.clipboard.cut(files)
        fixture.app.clipboard.copyPaths(of: files.map(\.url))
        #expect(!fixture.app.clipboard.hasPendingCut)
    }

    // MARK: OPS-010

    @Test func foreignFileURLsWithOurMarkerPasteAsCopy() async throws {
        let fixture = try await ModelFixture.make()
        let file = items(fixture, ["a.txt"])[0]
        fixture.fileSystem.addFolder(fixture.home + "/Target")
        let pasteboard = fixture.testPasteboard.pasteboard
        pasteboard.clearContents()
        let marker = NSPasteboardItem()
        marker.setString("move", forType: markerType)
        pasteboard.writeObjects([file.url as NSURL, marker])
        let result = await fixture.app.clipboard.paste(into: fixture.url("Target"), origin: .none)
        guard case .submitted(_, false) = result else {
            Issue.record("expected a copy, got \(result)")
            return
        }
        let forced = await fixture.app.clipboard.paste(into: fixture.url("Target"), origin: .none, forcesMove: true)
        guard case .submitted(_, true) = forced else {
            Issue.record("⌥⌘V moves, got \(forced)")
            return
        }
    }

    // MARK: OPS-012

    @Test func validationNeverReadsPasteboardContents() async throws {
        let fixture = try await ModelFixture.make()
        let files = items(fixture, ["a.txt"])
        _ = fixture.app.clipboard.cut(files)
        fixture.fakes.pasteboard.resetReads()
        _ = fixture.app.clipboard.canPaste
        _ = fixture.app.clipboard.canPasteAsNewFile
        _ = fixture.app.clipboard.ownedItemCount
        _ = fixture.app.clipboard.isCut(files[0])
        fixture.scheduler.advance(by: 10)
        fixture.app.applicationDidBecomeActive()
        #expect(fixture.fakes.pasteboard.contentReads.isEmpty)
    }

    @Test func pasteAsNewFileAndNothingToPaste() async throws {
        let fixture = try await ModelFixture.make()
        let pasteboard = fixture.testPasteboard.pasteboard
        pasteboard.clearContents()
        #expect(await fixture.app.clipboard.paste(into: fixture.url("Documents"), origin: .none) == .nothingToPaste)
        #expect(fixture.fakes.sounds.sounds.contains("beep"))
        pasteboard.clearContents()
        pasteboard.setString("Hello", forType: .string)
        #expect(fixture.app.clipboard.canPasteAsNewFile)
        let result = await fixture.app.clipboard.pasteAsNewFile(into: fixture.url("Documents"), origin: .none)
        guard case .submitted = result, case .newDocument(_, let name, let content, _)? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected a new document, got \(result)")
            return
        }
        LocalizationOverride.withLanguage("en") { #expect(DragPasteboard.pastedTextName(extension: "txt") == "Pasted Text.txt") }
        #expect(name.hasSuffix(".txt"))
        guard case .data(let data) = content else {
            Issue.record("expected data")
            return
        }
        #expect(String(decoding: data, as: UTF8.self) == "Hello")
    }

    @Test func pasteAliasCreatesAliasesWithoutConsumingTheCut() async throws {
        let fixture = try await ModelFixture.make()
        let files = items(fixture, ["a.txt"])
        fixture.fileSystem.addFolder(fixture.home + "/Target")
        _ = fixture.app.clipboard.cut(files)
        let result = await fixture.app.clipboard.pasteAlias(into: fixture.url("Target"), origin: .none)
        guard case .submitted = result, case .createAliases(let targets, _, .pasteAlias)? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected aliases, got \(result)")
            return
        }
        #expect(targets.count == 1)
        #expect(fixture.app.clipboard.hasPendingCut)
    }

    // MARK: DEV-081

    @Test func archiveEntriesAreCopiedAsPrivatePayloadAndPastedByExtraction() async throws {
        let fixture = try await ModelFixture.make()
        let archive = URL(filePath: fixture.home + "/Documents/Archive.zip")
        let entries = ["docs/a.txt", "docs/b.txt"].map {
            FileItem(url: archive, name: ($0 as NSString).lastPathComponent, kind: .archiveEntry, archivePath: $0)
        }
        fixture.fileSystem.addFolder(fixture.home + "/Target")
        #expect(fixture.app.clipboard.copy(entries))
        #expect(fixture.testPasteboard.pasteboard.availableType(from: [FileClipboard.archiveEntriesType]) != nil)
        let result = await fixture.app.clipboard.paste(into: fixture.url("Target"), origin: .none)
        guard case .submitted = result, case .extract(let source, _, let paths, let inner, _)? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected an extraction, got \(result)")
            return
        }
        #expect(source.lastPathComponent == "Archive.zip")
        #expect(paths == ["docs/a.txt", "docs/b.txt"])
        #expect(inner == "docs")
    }

    // MARK: Copy as Path

    @Test func pathFormats() {
        let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
        let url = URL(filePath: "/Users/alex/My Files/a.txt")
        #expect(FileClipboard.pathText(url, format: .quoted, abbreviatesHome: false, home: home) == "\"/Users/alex/My Files/a.txt\"")
        #expect(FileClipboard.pathText(url, format: .plain, abbreviatesHome: true, home: home) == "~/My Files/a.txt")
        #expect(FileClipboard.pathText(url, format: .shellEscaped, abbreviatesHome: true, home: home) == "~/'My Files/a.txt'")
        // OPS-014: the single-quoted form, with ' written as '\''.
        let tmp = URL(filePath: "/tmp/x/My File.txt")
        #expect(FileClipboard.pathText(tmp, format: .shellEscaped, abbreviatesHome: false, home: home) == "'/tmp/x/My File.txt'")
        let quote = URL(filePath: "/tmp/x/it's")
        #expect(FileClipboard.pathText(quote, format: .shellEscaped, abbreviatesHome: false, home: home) == "'/tmp/x/it'\\''s'")
        #expect(FileClipboard.pathText(tmp, format: .plain, abbreviatesHome: false, home: home) == "/tmp/x/My File.txt")
        #expect(FileClipboard.pathText(home, format: .shellEscaped, abbreviatesHome: true, home: home) == "~")
        #expect(FileClipboard.pathText(url, format: .fileURL, abbreviatesHome: true, home: home).hasPrefix("file:///Users/alex/My%20Files"))
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct ClipboardAnnouncementTests {
    @Test func clipboardTextsAreShownAndAnnounced() async throws {
        let fixture = try await ModelFixture.make()
        let files = fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        LocalizationOverride.withLanguage("en") {
            _ = fixture.app.clipboard.cut(files)
            #expect(fixture.app.feedback.message(for: nil)?.text == "3 items cut")
            fixture.scheduler.advance(by: 1)
            _ = fixture.app.clipboard.copy([files[0]])
            #expect(fixture.app.feedback.message(for: nil)?.text == "a.txt copied")
            fixture.scheduler.advance(by: 1)
            fixture.app.clipboard.copyPaths(of: files.map(\.url))
            #expect(fixture.app.feedback.message(for: nil)?.text == "3 paths copied")
            fixture.scheduler.advance(by: 1)
            _ = fixture.app.clipboard.cut([files[0]])
            fixture.scheduler.advance(by: 1)
            _ = fixture.app.clipboard.cancelCut()
            #expect(fixture.app.feedback.message(for: nil)?.text == "Cut cancelled")
            fixture.scheduler.advance(by: 3)
        }
        let texts = fixture.fakes.announcements.texts
        #expect(texts.contains("3 items cut"))
        #expect(texts.contains("a.txt copied"))
        #expect(texts.contains("3 paths copied"))
        #expect(texts.contains("Cut cancelled"))
        #expect(fixture.app.feedback.message(for: nil) == nil)
    }

    @Test func externalChangeWhileActiveAnnouncesTheCancelledCut() async throws {
        let fixture = try await ModelFixture.make()
        let files = fixture.files(["a.txt"], in: "Documents")
        LocalizationOverride.withLanguage("de") {
            _ = fixture.app.clipboard.cut(files)
            fixture.scheduler.advance(by: 1)
            fixture.testPasteboard.pasteboard.clearContents()
            fixture.scheduler.advance(by: 1)
        }
        #expect(fixture.fakes.announcements.texts.last == "Ausschneiden aufgehoben. Die Zwischenablage wurde geändert.")
    }

    @Test func nothingToPasteIsShownAnnouncedAndBeeps() async throws {
        let fixture = try await ModelFixture.make()
        fixture.testPasteboard.pasteboard.clearContents()
        await LocalizationOverride.$language.withValue("de") {
            _ = await fixture.app.clipboard.paste(into: fixture.url("Documents"), origin: .none)
        }
        #expect(fixture.app.feedback.message(for: nil)?.text == "Nichts zum Einsetzen")
        #expect(fixture.fakes.announcements.texts.contains("Nichts zum Einsetzen"))
        #expect(fixture.fakes.sounds.sounds == ["beep"])
    }
}
