import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// A11Y-G020 and A11Y-G121 in ExplorerPreview: announcements go through the host's
/// `AnnouncementCenter` (``PreviewFeedback/announce``) and failed actions are shown in the
/// preview and reported through the host's `UserFeedback` (``PreviewFeedback/reportFailure``:
/// status-bar message, announcement and alert sound). Nothing posts `announcementRequested` or
/// beeps directly.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct PreviewFeedbackTests {
    static let sourcesRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Sources/ExplorerPreview")

    /// The code part of a line: a trailing `//` comment is removed unless it is inside a string.
    static func code(of line: Substring) -> Substring {
        var inString = false
        var previous: Character?
        for index in line.indices {
            let character = line[index]
            if character == "\"", previous != "\\" { inString.toggle() }
            if !inString, character == "/", previous == "/" { return line[..<line.index(before: index)] }
            previous = character
        }
        return line
    }

    @Test func noSourcePostsAnnouncementsOrBeepsItself() throws {
        let pattern = try Regex(#"NSSound\.beep\(\)|(^|[^A-Za-z0-9_.])NSBeep\(\)|AudioServicesPlayAlertSound\(|\.announcementRequested\b"#)
        var findings: [String] = []
        var files = 0
        let enumerator = try #require(FileManager.default.enumerator(at: Self.sourcesRoot, includingPropertiesForKeys: nil))
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files += 1
            let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
            for (number, line) in lines.enumerated() where Self.code(of: line).contains(pattern) {
                findings.append("\(url.lastPathComponent):\(number + 1)")
            }
        }
        #expect(files > 40)
        #expect(findings.isEmpty, "\(findings)")
        // The rule itself.
        #expect(Self.code(of: "x() // NSSound.beep()").contains(pattern) == false)
        #expect(Self.code(of: "NSSound.beep()").contains(pattern))
    }

    @Test func quickLookAnnouncesTheItemThroughTheHost() {
        // MAC-G012 / A11Y-G017 text, posted through AnnouncementCenter (A11Y-G020).
        let (controller, panel, host) = QuickLookPanelControllerTests.controller()
        let recorder = FeedbackRecorder()
        controller.feedback = recorder.feedback
        LocalizationOverride.withLanguage("en") {
            controller.open(snapshot: QuickLookPanelControllerTests.snapshot(3), fullScreen: false)
            controller.begin(panel)
            panel.currentPreviewItemIndex = 2
        }
        #expect(recorder.announcements == ["file 0, 1 of 3", "file 2, 3 of 3"])
        #expect(recorder.priorities == [.medium, .medium])
        #expect(host.shown.map(\.1) == [2])
        // Without a host nothing is posted, but the text is still computed for diagnostics.
        let (silent, silentPanel, _) = QuickLookPanelControllerTests.controller()
        LocalizationOverride.withLanguage("de") {
            silent.open(snapshot: QuickLookPanelControllerTests.snapshot(2), fullScreen: false)
            silent.begin(silentPanel)
        }
        #expect(silent.lastAnnouncement == "file 0, 1 von 2")
    }

    @Test func visualLookUpAnnouncesTheOutcomeThroughTheHost() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("flower.jpg"), width: 64, height: 48, type: .jpeg)
        let analyzer = VisualLookUpWindowControllerTests.FakeAnalyzer()
        let recorder = FeedbackRecorder()
        let viewer = VisualLookUpWindowController(imageURL: url, analyzer: analyzer, feedback: recorder.feedback)
        await LocalizationOverride.$language.withValue("en") { await viewer.waitForAnalysis() }
        #expect(viewer.phase == .noResults)
        #expect(recorder.announcements == ["No results found for this image."])
        #expect(recorder.priorities == [.medium])
        #expect(viewer.lastAnnouncement == "No results found for this image.")
        viewer.close()
    }

    // MARK: Failures are shown and reported (A11Y-G121)

    static func mailController(temporaryDirectory: URL, folder: TemporaryDirectory, recorder: FeedbackRecorder)
        async throws -> (MailPreviewViewController, MailAttachment, NSWindow) {
        let url = try folder.createFile("message.eml", data: MailPreviewTests.emlData())
        let item = await PreviewItem.file(url)
        let content = try #require(try await MailPreviewProvider(temporaryDirectory: temporaryDirectory).prepare(item, context: PreviewContext()) as? MailPreviewContent)
        let controller = try #require(content.makeViewController(context: .standalone(item: item, feedback: recorder.feedback)) as? MailPreviewViewController)
        let window = ViewTesting.window(for: controller)
        let attachment = try #require(content.message.listedAttachments.first)
        return (controller, attachment, window)
    }

    @Test func aMailAttachmentThatCannotBeOpenedIsShownAndReported() async throws {
        let folder = try TemporaryDirectory()
        // A file where the attachment folder should be: extracting fails.
        let blocker = try folder.createFile("blocker", contents: "not a folder")
        let recorder = FeedbackRecorder()
        let (controller, attachment, _) = try await Self.mailController(temporaryDirectory: blocker, folder: folder, recorder: recorder)
        LocalizationOverride.withLanguage("en") { controller.open(attachment) }
        let expected = "The attachment “\(attachment.name)” couldn’t be opened."
        #expect(recorder.failures == [expected])
        let notice = try #require(controller.failureNotice)
        #expect(notice.superview === controller.view)
        #expect(notice.message == expected)
        #expect(notice.accessibilityLabel() == expected)
        #expect(notice.accessibilityRole() == .group)
        #expect(!notice.isHidden)
        // The close button removes the notice.
        notice.closeButton.performClick(nil)
        #expect(controller.failureNotice == nil)
        #expect(notice.superview == nil)
        controller.tearDown()
    }

    @Test func aMailAttachmentThatCannotBeSavedIsShownAndReportedInGerman() async throws {
        let folder = try TemporaryDirectory()
        let blocker = try folder.createFile("blocker", contents: "not a folder")
        let recorder = FeedbackRecorder()
        let (controller, attachment, _) = try await Self.mailController(temporaryDirectory: folder.url("tmp"), folder: folder, recorder: recorder)
        LocalizationOverride.withLanguage("de") { controller.write(attachment, to: blocker.appendingPathComponent("saved.bin")) }
        let expected = "Der Anhang „\(attachment.name)“ konnte nicht gesichert werden."
        #expect(recorder.failures == [expected])
        #expect(controller.failureNotice?.message == expected)
        // A successful save reports nothing.
        controller.write(attachment, to: folder.url("saved.bin"))
        #expect(recorder.failures.count == 1)
        #expect(FileManager.default.contents(atPath: folder.url("saved.bin").path) == attachment.data)
        controller.tearDown()
    }

    @Test func extractedAttachmentsKeepSlashesAsOneComponent() async throws {
        // NAV-G001: the attachment name is a display name; "/" is stored as ":".
        let folder = try TemporaryDirectory()
        let item = PreviewItem(url: folder.url("m.eml"))
        let content = MailPreviewContent(item: item, message: MailMessage(from: "", to: "", cc: "", subject: "", date: nil, htmlBody: nil, textBody: "",
                                                                            attachments: []),
                                         body: WebPreviewContent(providerID: .mail, item: item, document: .html("", baseURL: folder.url), readAccessFolder: folder.url,
                                                                 allowsRemoteContent: false, showsBlockedBanner: false),
                                         attachmentFolder: folder.url("Mail"))
        let slashed = try content.extract(MailAttachment(name: "AC/DC.txt", mimeType: "text/plain", data: Data("x".utf8)))
        #expect(slashed.lastPathComponent == "AC:DC.txt")
        #expect(slashed.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL == folder.url("Mail").standardizedFileURL)
        let dots = try content.extract(MailAttachment(name: "..", mimeType: "text/plain", data: Data("x".utf8)))
        #expect(dots.lastPathComponent == "attachment")
    }

    @Test func aWrongPDFPasswordIsShownAnnouncedAndBeepsThroughTheHost() async throws {
        let folder = try TemporaryDirectory()
        let url = try PDFFixtures.write(to: folder.url("locked.pdf"), pages: 1, userPassword: "secret")
        let item = await PreviewItem.file(url)
        let content = try #require(try await PDFPreviewProvider().prepare(item, context: PreviewContext()) as? PDFPreviewContent)
        let recorder = FeedbackRecorder()
        let controller = try #require(content.makeViewController(context: .standalone(item: item, feedback: recorder.feedback)) as? PDFPreviewViewController)
        _ = LocalizationOverride.withLanguage("en") { ViewTesting.window(for: controller) }
        controller.passwordField?.stringValue = "wrong"
        LocalizationOverride.withLanguage("en") { controller.unlock(nil) }
        #expect(controller.passwordMessage?.stringValue == "The password is incorrect.")
        #expect(recorder.failures == ["The password is incorrect."])
    }

    @Test func aPDFSearchWithoutMatchesSaysSoNextToTheField() async throws {
        let folder = try TemporaryDirectory()
        let url = try PDFFixtures.write(to: folder.url("find.pdf"), pages: 2, word: "Kalimera")
        let item = await PreviewItem.file(url)
        let content = try #require(try await PDFPreviewProvider().prepare(item, context: PreviewContext()) as? PDFPreviewContent)
        let recorder = FeedbackRecorder()
        let controller = try #require(content.makeViewController(context: .standalone(item: item, feedback: recorder.feedback)) as? PDFPreviewViewController)
        _ = ViewTesting.window(for: controller)
        controller.showFind()
        #expect(LocalizationOverride.withLanguage("en") { controller.find("absent-word") } == 0)
        #expect(controller.findStatus == "No matches")
        #expect(controller.findStatusLabel?.isHidden == false)
        #expect(recorder.failures == ["No matches"])
        #expect(LocalizationOverride.withLanguage("de") { controller.find("Kalimera") } == 1)
        #expect(controller.findStatus == "1 von 1")
        #expect(recorder.failures.count == 1)
        _ = controller.find("")
        #expect(controller.findStatusLabel?.isHidden == true)
    }

    @Test func textThatCannotBeFormattedIsShownAndReported() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("broken.json", contents: #"{"a": [1, 2"#)
        let item = await PreviewItem.file(url)
        let content = try #require(try await TextPreviewProvider().prepare(item, context: PreviewContext()) as? TextPreviewContent)
        let recorder = FeedbackRecorder()
        let controller = try #require(content.makeViewController(context: .standalone(item: item, feedback: recorder.feedback)) as? TextPreviewViewController)
        _ = ViewTesting.window(for: controller)
        #expect(controller.formatToggle != nil)
        await LocalizationOverride.$language.withValue("en") {
            await withCheckedContinuation { continuation in controller.setFormatted(true) { continuation.resume() } }
        }
        #expect(controller.formatToggle?.state == .off)
        #expect(recorder.failures == ["The text couldn’t be formatted."])
        #expect(controller.failureNotice?.message == "The text couldn’t be formatted.")
        #expect(controller.displayedText == #"{"a": [1, 2"#)
    }

    @Test(.enabled(if: FontFixtures.singleFont != nil))
    func aFontThatCannotBeInstalledIsShownAndReported() async throws {
        let folder = try TemporaryDirectory()
        let source = try #require(FontFixtures.singleFont)
        let url = folder.url(source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: url)
        let item = await PreviewItem.file(url)
        let content = try #require(try await FontPreviewProvider(installer: FailingFontInstaller()).prepare(item, context: PreviewContext()) as? FontPreviewContent)
        let recorder = FeedbackRecorder()
        let controller = try #require(content.makeViewController(context: .standalone(item: item, feedback: recorder.feedback)) as? FontPreviewViewController)
        _ = ViewTesting.window(for: controller)
        await LocalizationOverride.$language.withValue("de") {
            await withCheckedContinuation { continuation in controller.install { continuation.resume() } }
        }
        #expect(!controller.installed)
        #expect(controller.installButton.isEnabled)
        #expect(recorder.failures == ["Die Schrift konnte nicht installiert werden."])
        #expect(controller.failureNotice?.message == "Die Schrift konnte nicht installiert werden.")
    }

    @Test func contentInThePaneReportsThroughThePanesFeedback() async throws {
        let folder = try TemporaryDirectory()
        let (pane, _, _) = PreviewPaneViewControllerTests.pane([FakeProvider()])
        let recorder = FeedbackRecorder()
        pane.feedback = recorder.feedback
        pane.show(.single(try await PreviewPaneViewControllerTests.file(folder)))
        await pane.waitForRender()
        let content = try #require(pane.contentController)
        content.showFailure("Something failed.")
        #expect(recorder.failures == ["Something failed."])
        #expect(content.failureNotice?.message == "Something failed.")
        // A host connected later is used from then on.
        let later = FeedbackRecorder()
        pane.feedback = later.feedback
        content.context.reportFailure("Again.")
        #expect(later.failures == ["Again."])
        #expect(recorder.failures.count == 1)
    }

    @Test func failureTextsInBothLanguages() {
        #expect(LocalizationOverride.withLanguage("en") { loc("preview.mail.openFailed \("a.pdf")") } == "The attachment “a.pdf” couldn’t be opened.")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.mail.openFailed \("a.pdf")") } == "Der Anhang „a.pdf“ konnte nicht geöffnet werden.")
        #expect(LocalizationOverride.withLanguage("en") { loc("preview.font.installFailed") } == "The font couldn’t be installed.")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.text.formatFailed") } == "Der Text konnte nicht formatiert werden.")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.pdf.find.noMatches") } == "Keine Treffer")
        #expect(LocalizationOverride.withLanguage("en") { loc("preview.notice.close") } == "Close")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.notice.close") } == "Schließen")
    }
}
