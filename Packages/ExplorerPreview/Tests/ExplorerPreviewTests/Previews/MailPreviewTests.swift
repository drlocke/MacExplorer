import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// PANE-089: `.eml`, `.emlx` and `.msg`.
@Suite(.timeLimit(.minutes(3)))
struct MailPreviewTests {
    static let eml = """
    From: =?utf-8?Q?J=C3=B6rg?= <joerg@example.com>
    To: Alex <alex@example.com>
    Cc: team@example.com
    Subject: =?utf-8?B?R3LDvMOfZQ==?= and news
    Date: Fri, 25 Sep 2026 14:03:00 +0200
    MIME-Version: 1.0
    Content-Type: multipart/mixed; boundary="outer"

    --outer
    Content-Type: multipart/alternative; boundary="inner"

    --inner
    Content-Type: text/plain; charset=utf-8
    Content-Transfer-Encoding: quoted-printable

    Hallo =
    Welt =E2=82=AC
    --inner
    Content-Type: text/html; charset=utf-8

    <p>Hallo <b>Welt</b> <img src="https://tracker.example.com/pixel.gif"></p>
    --inner--
    --outer
    Content-Type: application/pdf; name="report.pdf"
    Content-Disposition: attachment; filename*=utf-8''R%C3%BCckblick.pdf
    Content-Transfer-Encoding: base64

    JVBERi0xLjQK
    --outer--
    """

    static func emlData() -> Data { Data(eml.replacingOccurrences(of: "\n", with: "\r\n").utf8) }

    @Test func headersBodiesAndAttachmentsAreParsed() throws {
        let message = MailMessage.parse(eml: Self.emlData())
        #expect(message.from == "Jörg <joerg@example.com>")
        #expect(message.to == "Alex <alex@example.com>")
        #expect(message.cc == "team@example.com")
        #expect(message.subject == "Grüße and news")
        #expect(message.date == Date(timeIntervalSince1970: 1_790_337_780))
        #expect(message.textBody?.hasPrefix("Hallo Welt €") == true)
        #expect(message.htmlBody?.contains("<b>Welt</b>") == true)
        #expect(message.listedAttachments.count == 1)
        let attachment = try #require(message.listedAttachments.first)
        #expect(attachment.name == "Rückblick.pdf")
        #expect(attachment.mimeType == "application/pdf")
        #expect(attachment.data.starts(with: Array("%PDF".utf8)))
    }

    @Test func emlxWrapperIsRemoved() {
        var data = Data("\(Self.emlData().count)\n".utf8)
        data.append(Self.emlData())
        data.append(Data("<?xml version=\"1.0\"?><plist></plist>".utf8))
        let message = MailMessage.parse(eml: MailMessage.unwrapEMLX(data))
        #expect(message.subject == "Grüße and news")
        #expect(message.listedAttachments.count == 1)
    }

    @Test func providerBlocksRemoteImagesAndExtractsAttachments() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("message.eml", data: Self.emlData())
        PreviewProviderRegistryTests.quarantine(url)
        let item = await PreviewItem.file(url)
        let provider = MailPreviewProvider(temporaryDirectory: folder.url("tmp"))
        #expect(provider.canPreview(item))
        let content = try #require(try await provider.prepare(item, context: PreviewContext()) as? MailPreviewContent)
        #expect(content.body.showsBlockedBanner)
        guard case .html(let html, _) = content.body.document else { Issue.record("expected HTML"); return }
        #expect(html.contains("<b>Welt</b>"))
        let attachment = try #require(content.message.listedAttachments.first)
        let extracted = try content.extract(attachment)
        #expect(extracted.path.hasPrefix(folder.url("tmp").path))
        #expect(extracted.lastPathComponent == "Rückblick.pdf")
        #expect(try Data(contentsOf: extracted) == attachment.data)
        #expect(!FileManager.default.isWritableFile(atPath: extracted.path))
        #expect(FileProbe.isQuarantined(extracted))
    }

    @Test func inlineImagesBecomeAWebArchive() async throws {
        let folder = try TemporaryDirectory()
        let eml = """
        From: a@example.com
        Subject: Inline
        Content-Type: multipart/related; boundary="rel"

        --rel
        Content-Type: text/html

        <img src="cid:logo@x">
        --rel
        Content-Type: image/png
        Content-ID: <logo@x>
        Content-Transfer-Encoding: base64

        iVBORw0KGgo=
        --rel--
        """
        let url = try folder.createFile("inline.eml", contents: eml)
        let content = try #require(try await MailPreviewProvider(temporaryDirectory: folder.url("tmp")).prepare(await PreviewItem.file(url), context: PreviewContext()) as? MailPreviewContent)
        guard case .webArchive = content.body.document else { Issue.record("expected a web archive"); return }
        #expect(content.message.listedAttachments.isEmpty)
    }

    @Test func plainTextMailsAreEscaped() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("plain.eml", contents: "From: a@example.com\nSubject: Plain\n\nx < y & z\n")
        let content = try #require(try await MailPreviewProvider(temporaryDirectory: folder.url("tmp")).prepare(await PreviewItem.file(url), context: PreviewContext()) as? MailPreviewContent)
        guard case .html(let html, _) = content.body.document else { Issue.record("expected HTML"); return }
        #expect(html.contains("x &lt; y &amp; z"))
        #expect(!content.body.showsBlockedBanner)
    }

    @Test func outlookMessagesAreReadOnly() async throws {
        let attachment = CompoundFileWriter.Node(name: "__attach_version1.0_#00000000", data: nil, children: [
            .init(name: "__substg1.0_3707001F", data: CompoundFileWriter.unicode("notes.txt")),
            .init(name: "__substg1.0_37010102", data: Data("attached text".utf8)),
        ])
        var properties = Data(count: 32)
        let fileTime = UInt64((1_790_337_780 + 11_644_473_600) * 10_000_000)
        properties.append(contentsOf: CompoundFileWriter.le32(0x0039_0040) + CompoundFileWriter.le32(0))
        properties.append(contentsOf: (0..<8).map { UInt8(fileTime >> (8 * UInt64($0)) & 0xFF) })
        let body = String(repeating: "Body text line.\n", count: 400) // larger than the mini stream cutoff
        let data = CompoundFileWriter.build(root: [
            .init(name: "__substg1.0_0037001F", data: CompoundFileWriter.unicode("Quarterly numbers")),
            .init(name: "__substg1.0_0C1A001F", data: CompoundFileWriter.unicode("Jörg Example")),
            .init(name: "__substg1.0_0C1F001F", data: CompoundFileWriter.unicode("joerg@example.com")),
            .init(name: "__substg1.0_0E04001F", data: CompoundFileWriter.unicode("Alex")),
            .init(name: "__substg1.0_1000001F", data: CompoundFileWriter.unicode(body)),
            .init(name: "__properties_version1.0", data: properties),
            attachment,
        ])
        #expect(CompoundFile.isCompoundFile(data))
        let message = try OutlookMessageReader.read(data)
        #expect(message.subject == "Quarterly numbers")
        #expect(message.from == "Jörg Example <joerg@example.com>")
        #expect(message.to == "Alex")
        #expect(message.textBody == body)
        #expect(message.date == Date(timeIntervalSince1970: 1_790_337_780))
        #expect(message.attachments.map(\.name) == ["notes.txt"])
        #expect(message.attachments.first?.data == Data("attached text".utf8))

        let folder = try TemporaryDirectory()
        let url = try folder.createFile("mail.msg", data: data)
        let content = try #require(try await MailPreviewProvider(temporaryDirectory: folder.url("tmp")).prepare(await PreviewItem.file(url), context: PreviewContext()) as? MailPreviewContent)
        #expect(content.message.subject == "Quarterly numbers")
    }

    @Test func compoundFileErrors() {
        #expect(throws: CompoundFile.ReadError.notCompoundFile) { try CompoundFile(data: Data("nope".utf8)) }
        var header = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
        header.append(Data(count: 504))
        #expect(throws: CompoundFile.ReadError.self) { try CompoundFile(data: header) }
    }
}

/// The MIME parser (RFC 2045/2047/2231).
struct MIMEParserTests {
    @Test func encodedWords() {
        #expect(MIMEParser.decodeEncodedWords("=?UTF-8?Q?Gr=C3=BC=C3=9Fe_Welt?=") == "Grüße Welt")
        #expect(MIMEParser.decodeEncodedWords("=?utf-8?B?R3LDvMOfZQ==?= =?utf-8?B?IQ==?=") == "Grüße!")
        #expect(MIMEParser.decodeEncodedWords("=?iso-8859-1?Q?caf=E9?= au lait") == "café au lait")
        #expect(MIMEParser.decodeEncodedWords("plain") == "plain")
        #expect(MIMEParser.decodeEncodedWords("=?bad") == "=?bad")
    }

    @Test func quotedPrintableAndBase64() {
        #expect(MIMEParser.decodeQuotedPrintable(Array("a=3Db=\r\nc=\nd".utf8)) == Data("a=bcd".utf8))
        #expect(MIMEParser.decodeBase64(Array("SGVs\r\nbG8".utf8)) == Data("Hello".utf8))
    }

    @Test func parametersWithQuotesAndContinuations() {
        let (value, parameters) = MIMEParser.parseValueAndParameters("attachment; filename*0*=utf-8''a%C3%A4; filename*1=\".txt\"; size=\"1;2\"")
        #expect(value == "attachment")
        #expect(parameters["filename"] == "aä.txt")
        #expect(parameters["size"] == "1;2")
    }

    @Test func foldedHeadersAndNestedMessages() {
        let data = Data("Subject: a\r\n very long\r\nContent-Type: message/rfc822\r\n\r\nSubject: inner\r\n\r\nbody".utf8)
        let part = MIMEParser.parse(data)
        #expect(part.header("subject") == "a very long")
        #expect(part.parts.first?.header("Subject") == "inner")
        #expect(part.parts.first?.text == "body")
    }

    @Test func datesInSeveralForms() {
        #expect(MIMEParser.parseDate("Fri, 25 Sep 2026 14:03:00 +0200") == Date(timeIntervalSince1970: 1_790_337_780))
        #expect(MIMEParser.parseDate("25 Sep 2026 14:03:00 +0200 (CEST)") == Date(timeIntervalSince1970: 1_790_337_780))
        #expect(MIMEParser.parseDate("yesterday") == nil)
    }

    @Test func charsetsFallBack() {
        #expect(MIMEParser.decodeText(Data([0xE9]), charset: "iso-8859-1") == "é")
        #expect(MIMEParser.decodeText(Data([0x80]), charset: nil) == "€")
        #expect(MIMEParser.decodeText(Data("ok".utf8), charset: "x-unknown") == "ok")
    }
}

@Suite(.timeLimit(.minutes(3)))
@MainActor
struct MailPreviewViewTests {
    @Test func headerFieldsAndAttachmentButtons() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("message.eml", data: MailPreviewTests.emlData())
        let item = await PreviewItem.file(url)
        let content = try #require(try await MailPreviewProvider(temporaryDirectory: folder.url("tmp")).prepare(item, context: PreviewContext()) as? MailPreviewContent)
        // The view loads in the window, so load it in German too (the system may be English).
        let controller = LocalizationOverride.withLanguage("de") {
            let controller = content.makeViewController(context: .standalone(item: item))
            _ = ViewTesting.window(for: controller)
            return controller
        } as! MailPreviewViewController
        #expect(controller.headerFields["from"]?.stringValue == "Jörg <joerg@example.com>")
        #expect(controller.headerFields["subject"]?.stringValue == "Grüße and news")
        #expect(controller.headerFields["cc"] != nil)
        #expect(controller.attachmentButtons.count == 1)
        #expect(ViewTesting.texts(in: controller.view).contains("Von:"))
        controller.tearDown()
    }
}
