import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// An attachment of a mail.
public struct MailAttachment: Sendable, Hashable {
    public var name: String
    public var mimeType: String
    public var data: Data
    public var contentID: String?
    /// Shown inline in the body (images referenced by `cid:`).
    public var isInline: Bool

    public init(name: String, mimeType: String, data: Data, contentID: String? = nil, isInline: Bool = false) {
        self.name = name
        self.mimeType = mimeType
        self.data = data
        self.contentID = contentID
        self.isInline = isInline
    }
}

/// A parsed mail (PANE-089).
public struct MailMessage: Sendable, Hashable {
    public var from: String
    public var to: String
    public var cc: String
    public var subject: String
    public var date: Date?
    public var htmlBody: String?
    public var textBody: String?
    public var attachments: [MailAttachment]

    public init(from: String, to: String, cc: String, subject: String, date: Date?, htmlBody: String?, textBody: String?, attachments: [MailAttachment]) {
        self.from = from
        self.to = to
        self.cc = cc
        self.subject = subject
        self.date = date
        self.htmlBody = htmlBody
        self.textBody = textBody
        self.attachments = attachments
    }

    /// Parses an RFC 822 message (`.eml`).
    public static func parse(eml data: Data) -> MailMessage {
        let root = MIMEParser.parse(data)
        var html: String?
        var text: String?
        var attachments: [MailAttachment] = []
        func visit(_ part: MIMEPart) {
            if part.isMultipart {
                if part.contentType == "multipart/alternative" {
                    // The richest alternative that we can show: HTML over plain text.
                    if let htmlPart = part.parts.last(where: { $0.contentType == "text/html" }), html == nil { html = htmlPart.text }
                    if let textPart = part.parts.first(where: { $0.contentType == "text/plain" }), text == nil { text = textPart.text }
                    for nested in part.parts where nested.isMultipart { visit(nested) }
                    return
                }
                for nested in part.parts { visit(nested) }
                return
            }
            let isAttachment = part.disposition == "attachment" || (part.fileName != nil && !part.contentType.hasPrefix("text/"))
            if !isAttachment, part.contentType == "text/html", html == nil { html = part.text; return }
            if !isAttachment, part.contentType == "text/plain", text == nil { text = part.text; return }
            if part.contentType == "message/rfc822", let inner = part.parts.first {
                attachments.append(MailAttachment(name: part.fileName ?? (inner.decodedHeader("Subject") ?? "message") + ".eml",
                                                  mimeType: part.contentType, data: part.body))
                return
            }
            let inline = part.disposition != "attachment" && part.contentID != nil
            attachments.append(MailAttachment(name: part.fileName ?? part.contentID ?? loc("preview.mail.unnamedAttachment"),
                                              mimeType: part.contentType, data: part.body, contentID: part.contentID, isInline: inline))
        }
        visit(root)
        return MailMessage(
            from: root.decodedHeader("From") ?? "", to: root.decodedHeader("To") ?? "", cc: root.decodedHeader("Cc") ?? "",
            subject: root.decodedHeader("Subject") ?? "", date: root.header("Date").flatMap(MIMEParser.parseDate),
            htmlBody: html, textBody: text, attachments: attachments
        )
    }

    /// Unwraps an Apple Mail `.emlx` file: a byte count line, the RFC 822 message, a plist.
    public static func unwrapEMLX(_ data: Data) -> Data {
        guard let newline = data.firstIndex(of: 0x0A) else { return data }
        let countText = String(decoding: data[data.startIndex..<newline], as: UTF8.self).trimmingCharacters(in: .whitespaces)
        guard let count = Int(countText) else { return data }
        let start = data.index(after: newline)
        let end = min(data.endIndex, start + count)
        return data[start..<end]
    }

    /// The attachments shown in the list (inline images are part of the body).
    public var listedAttachments: [MailAttachment] { attachments.filter { !$0.isInline } }
}

/// The mail preview (PANE-089).
public struct MailPreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .mail
    public var item: PreviewItem
    public var message: MailMessage
    /// The body as a web document (HTML sanitized by the web rules, or escaped plain text).
    public var body: WebPreviewContent
    /// Where attachments are extracted when opened.
    public var attachmentFolder: URL

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        MailPreviewViewController(content: self, context: context)
    }

    /// Extracts an attachment into the temporary folder and returns its URL (read-only copy).
    public func extract(_ attachment: MailAttachment) throws -> URL {
        let folder = attachmentFolder.appendingPathComponent(UUID().uuidString, isDirectory: true) // posix-name: a UUID string
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The attachment name is a display name (a "/" in it is stored as ":", NAV-G001); "." and
        // ".." never name the folder itself or its parent.
        let name = attachment.name.trimmingCharacters(in: .whitespaces)
        let url = FileNameCodec.appending(displayName: ["", ".", ".."].contains(name) ? "attachment" : name, to: folder)
        try attachment.data.write(to: url, options: .atomic)
        // The attachment inherits the message's quarantine (Gatekeeper checks it when opened);
        // the attribute is written before the file becomes read-only.
        if let quarantine = FileProbe.extendedAttribute(FileProbe.quarantineAttribute, of: item.url, followsLinks: true) {
            let result = quarantine.withUnsafeBytes { buffer in
                setxattr(url.path, FileProbe.quarantineAttribute, buffer.baseAddress, quarantine.count, 0, 0)
            }
            if result != 0 {
                Log.preview.error("Could not quarantine the extracted attachment \(url.path, privacy: .private): errno \(errno, privacy: .public)")
            }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        return url
    }
}

/// `.eml`, `.emlx` and Outlook `.msg` files (PANE-089).
public struct MailPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .mail
    public let temporaryDirectory: URL
    public init(temporaryDirectory: URL) { self.temporaryDirectory = temporaryDirectory }
    public var displayName: String { loc("preview.previewer.mail") }

    public func canPreview(_ item: PreviewItem) -> Bool {
        ["eml", "emlx", "msg"].contains(item.fileExtension) || item.contentType?.identifier == "com.apple.mail.email"
    }

    public func isActiveContent(_ item: PreviewItem) -> Bool { false }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let ext = item.fileExtension
        let message = try await PreviewWork.shared.run { flag -> MailMessage in
            let data = try FileProbe.readAll(of: url, maximumLength: 128 * 1024 * 1024, cancellation: flag)
            if ext == "msg" || CompoundFile.isCompoundFile(data) {
                do {
                    return try OutlookMessageReader.read(data)
                } catch {
                    throw PreviewError.failed(ExplorerError(.corrupt, url: url))
                }
            }
            return MailMessage.parse(eml: ext == "emlx" ? MailMessage.unwrapEMLX(data) : data)
        }
        try Task.checkCancellation()
        let folder = url.deletingLastPathComponent()
        let remote = context.allowsRemoteContent
        let document: WebPreviewContent.Document
        let showsBanner: Bool
        if let html = message.htmlBody {
            let inline = message.attachments.filter { $0.contentID != nil }
            if inline.isEmpty {
                document = .html(html, baseURL: folder)
            } else {
                let resources = inline.map { WebArchiveBuilder.Resource(url: "cid:\($0.contentID ?? "")", mimeType: $0.mimeType, data: $0.data) }
                let archive = try WebArchiveBuilder.archive(
                    main: WebArchiveBuilder.Resource(url: url.absoluteString, mimeType: "text/html", data: Data(html.utf8), textEncoding: "utf-8"),
                    subresources: resources)
                document = .webArchive(archive, baseURL: folder)
            }
            showsBanner = !remote && WebContentRules.referencesRemoteContent(html)
        } else {
            let text = MarkdownRenderer.escape(message.textBody ?? "")
            document = .html("<!DOCTYPE html><html><head><meta charset=\"utf-8\"><meta name=\"color-scheme\" content=\"light dark\"><style>body{font:13px -apple-system,sans-serif;white-space:pre-wrap;word-wrap:break-word;margin:12px;}</style></head><body>\(text)</body></html>", baseURL: folder)
            showsBanner = false
        }
        let body = WebPreviewContent(providerID: .mail, item: item, document: document, readAccessFolder: folder, allowsRemoteContent: remote,
                                     showsBlockedBanner: showsBanner)
        return MailPreviewContent(item: item, message: message, body: body,
                                  attachmentFolder: temporaryDirectory.appendingPathComponent("Mail", isDirectory: true))
    }
}

@MainActor
final class MailPreviewViewController: PreviewContentViewController {
    let content: MailPreviewContent
    private(set) var bodyController: WebPreviewViewController!
    private(set) var headerFields: [String: NSTextField] = [:]
    private(set) var attachmentButtons: [ClosureButton] = []

    init(content: MailPreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let message = content.message
        let dates = DateFormatter()
        dates.locale = LocalizationOverride.formattingLocale
        dates.dateStyle = .medium
        dates.timeStyle = .short
        var rows: [(String, String, String)] = [
            ("from", loc("preview.mail.from"), message.from), ("to", loc("preview.mail.to"), message.to),
        ]
        if !message.cc.isEmpty { rows.append(("cc", loc("preview.mail.cc"), message.cc)) }
        rows.append(("subject", loc("preview.mail.subject"), message.subject))
        if let date = message.date { rows.append(("date", loc("preview.mail.date"), dates.string(from: date))) }
        let grid = NSGridView(numberOfColumns: 2, rows: 0)
        grid.rowSpacing = 3
        grid.columnSpacing = 8
        for (key, label, value) in rows {
            let labelField = PreviewUI.label(label, font: .systemFont(ofSize: NSFont.smallSystemFontSize), color: .secondaryLabelColor)
            labelField.alignment = .right
            let valueField = PreviewUI.label(value, font: key == "subject" ? .boldSystemFont(ofSize: NSFont.smallSystemFontSize) : .systemFont(ofSize: NSFont.smallSystemFontSize),
                                             color: .labelColor, lines: 2, selectable: true)
            valueField.setAccessibilityLabel(loc("preview.accessibility.labelValue \(label) \(value)"))
            headerFields[key] = valueField
            grid.addRow(with: [labelField, valueField])
        }
        grid.column(at: 0).xPlacement = .trailing
        let header = NSStackView(views: [grid])
        header.orientation = .vertical
        header.alignment = .leading
        header.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 8, right: 12)
        var top: [NSView] = [header]
        let attachments = message.listedAttachments
        if !attachments.isEmpty {
            let sizes = SizeFormatter(locale: LocalizationOverride.formattingLocale)
            var views: [NSView] = [PreviewUI.label(loc("preview.mail.attachments \(attachments.count)"))]
            for attachment in attachments {
                let title = "\(attachment.name) (\(sizes.string(fromByteCount: Int64(attachment.data.count))))"
                let button = PreviewUI.button(title) { [weak self] in self?.open(attachment) }
                button.bezelStyle = .recessed
                button.controlSize = .small
                button.image = NSWorkspace.shared.icon(for: UTType(filenameExtension: (attachment.name as NSString).pathExtension) ?? .data)
                button.image?.size = NSSize(width: 16, height: 16)
                button.imagePosition = .imageLeading
                button.menu = attachmentMenu(for: attachment)
                button.toolTip = loc("preview.mail.attachmentHelp")
                attachmentButtons.append(button)
                views.append(button)
            }
            let list = NSStackView(views: views)
            list.orientation = .horizontal
            list.spacing = 6
            list.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 8, right: 12)
            let scroll = NSScrollView()
            scroll.documentView = list
            scroll.hasHorizontalScroller = true
            scroll.autohidesScrollers = true
            scroll.drawsBackground = false
            scroll.translatesAutoresizingMaskIntoConstraints = false
            scroll.heightAnchor.constraint(equalToConstant: 34).isActive = true
            top.append(scroll)
        }
        let separator = NSBox()
        separator.boxType = .separator
        top.append(separator)
        let body = WebPreviewViewController(content: content.body, context: context)
        addChild(body)
        bodyController = body
        view = PreviewUI.column(top, content: body.view)
    }

    private func attachmentMenu(for attachment: MailAttachment) -> NSMenu {
        let menu = NSMenu()
        let open = NSMenuItem(title: loc("preview.action.open"), action: nil, keyEquivalent: "")
        let openTarget = MenuAction { [weak self] in self?.open(attachment) }
        open.target = openTarget
        open.action = #selector(MenuAction.run)
        open.representedObject = openTarget
        let save = NSMenuItem(title: loc("preview.mail.saveAttachment"), action: nil, keyEquivalent: "")
        let saveTarget = MenuAction { [weak self] in self?.save(attachment) }
        save.target = saveTarget
        save.action = #selector(MenuAction.run)
        save.representedObject = saveTarget
        menu.addItem(open)
        menu.addItem(save)
        return menu
    }

    /// Extracts an attachment to the temporary folder and opens it (PANE-089). A failure is
    /// shown in the preview and reported through the app's feedback (A11Y-G121).
    func open(_ attachment: MailAttachment) {
        do {
            let url = try content.extract(attachment)
            context.open(url)
        } catch {
            Log.preview.error("Extracting a mail attachment failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            showFailure(loc("preview.mail.openFailed \(attachment.name)"))
        }
    }

    /// Saves an attachment with a save panel.
    func save(_ attachment: MailAttachment) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = attachment.name
        let handler: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.write(attachment, to: url)
        }
        if let window = view.window { panel.beginSheetModal(for: window, completionHandler: handler) } else { panel.begin(completionHandler: handler) }
    }

    /// Writes an attachment where the save panel chose. A failure is shown in the preview and
    /// reported through the app's feedback (A11Y-G121).
    func write(_ attachment: MailAttachment, to url: URL) {
        do {
            try attachment.data.write(to: url, options: .atomic)
        } catch {
            Log.preview.error("Saving a mail attachment failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            showFailure(loc("preview.mail.saveFailed \(attachment.name)"))
        }
    }

    override func tearDown() { bodyController?.tearDown() }
    override var preferredFocusView: NSView? { bodyController?.preferredFocusView }
}

/// A menu item target that runs a closure.
@MainActor
final class MenuAction: NSObject {
    private let action: @MainActor () -> Void
    init(_ action: @escaping @MainActor () -> Void) { self.action = action }
    @objc func run() { action() }
}
