import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

// MARK: - Cloud files and saving

/// Whether a document is stored only in the cloud, and its download (DEV-135: cloud-only files
/// are offered a download before they are summarized).
public protocol CloudDocumentDownloading: Sendable {
    /// Whether the file's contents are not on this Mac.
    func isCloudOnly(_ url: URL) async -> Bool
    /// Downloads the file's contents (bounded wait).
    func download(_ url: URL) async throws(ExplorerError)
}

/// The production check over ExplorerSystem's cloud resource access
/// (`ubiquitousItemDownloadingStatus`, `startDownloadingUbiquitousItem(at:)`), waiting at most
/// two minutes.
public struct UbiquitousDocumentDownloader: CloudDocumentDownloading {
    private let resources: any CloudResourceAccessing

    /// A downloader over `resources` (the system's resource values by default).
    public init(resources: any CloudResourceAccessing = SystemCloudResourceReader()) {
        self.resources = resources
    }

    public func isCloudOnly(_ url: URL) async -> Bool {
        let resources = resources
        return await Task.detached {
            guard let snapshot = try? resources.snapshot(of: url, domainRoot: nil), snapshot.isUbiquitous else { return false }
            return snapshot.downloadingStatus != .current
        }.value
    }

    public func download(_ url: URL) async throws(ExplorerError) {
        let resources = resources
        let started: Result<Void, ExplorerError> = await Task.detached {
            do {
                try resources.startDownloading(url)
                return .success(())
            } catch {
                return .failure(ExplorerError(error, url: url))
            }
        }.value
        try started.get()
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            if await !isCloudOnly(url) { return }
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { throw ExplorerError(.cancelled, url: url) }
        }
        throw ExplorerError(.timeout, url: url)
    }
}

/// [Save as Text…] of the summary (tests answer from a script).
@MainActor
public protocol TextSavePanelPresenting: AnyObject {
    /// The file to write, `nil` = cancelled.
    func chooseTextFile(suggestedName: String, parent: NSWindow?) async -> URL?
}

/// The production save panel for plain text.
public final class SystemTextSavePanel: TextSavePanelPresenting {
    /// A presenter.
    public init() {}

    public func chooseTextFile(suggestedName: String, parent: NSWindow?) async -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        let response: NSApplication.ModalResponse
        if let parent, parent.isVisible {
            response = await panel.beginSheetModal(for: parent)
        } else {
            response = panel.runModal()
        }
        return response == .OK ? panel.url : nil
    }
}

// MARK: - Summary panel (DEV-135)

/// The Summarize panel (DEV-135, `tools.summarize`): the summary of a document streams in as
/// the model writes it ("Reading the document…", "Summarizing part 2 of 5…"), with [Copy],
/// [Save as Text…] and the note "Summary created on this Mac." Documents without text show
/// "There's no text to summarize in “X”." Everything runs on this Mac.
public final class SummaryPanelController: NSObject, NSWindowDelegate {
    /// Announcements and refusals (set by the owner).
    public var feedback: DialogFeedback = .none
    /// The document.
    public let document: URL
    /// The window.
    public let window: NSPanel
    /// "Summarizing part 2 of 5…", the error, or nothing when done.
    public let statusLabel: NSTextField
    /// The summary.
    public let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 460, height: 260))
    /// [Copy].
    public let copyButton: NSButton
    /// [Save as Text…].
    public let saveButton: NSButton
    /// [Close].
    public let closeButton: NSButton
    /// The summary so far.
    public private(set) var summary = ""
    /// Whether the summary is complete.
    public private(set) var isFinished = false
    private let pasteboard: NSPasteboard
    private let savePanel: any TextSavePanelPresenting
    private let presenter: any WindowPresenting
    private var task: Task<Void, Never>?
    /// Called when the panel closes.
    public var onClose: (() -> Void)?

    /// A panel for `document`.
    public init(document: URL, pasteboard: NSPasteboard, savePanel: any TextSavePanelPresenting, presenter: any WindowPresenting) {
        self.document = document
        self.pasteboard = pasteboard
        self.savePanel = savePanel
        self.presenter = presenter
        let width: CGFloat = 480
        statusLabel = FormGridView.note(loc("summary.reading"), width: width)
        copyButton = makeButton(loc("summary.copy"), identifier: "summary.copy", target: nil, action: nil)
        saveButton = makeButton(loc("summary.save"), identifier: "summary.save", target: nil, action: nil)
        closeButton = makeButton(loc("summary.close"), identifier: "summary.close", target: nil, action: nil)
        closeButton.keyEquivalent = "\u{1b}"
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.setAccessibleName(loc("summary.textLabel"))
        textView.setAccessibilityIdentifier("summary.text")
        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 260).isActive = true
        textView.minSize = NSSize(width: 0, height: 260)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        let title = loc("summary.title \(FileNameCodec.displayName(of: document))")
        let buttons = FormGridView.row([copyButton, saveButton, closeButton])
        let content = SheetBuilder.content([FormGridView.heading(title), statusLabel, scroll,
                                            FormGridView.note(AIActions.onDeviceNote, width: width), buttons])
        window = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize), styleMask: [.titled, .closable, .utilityWindow],
                         backing: .buffered, defer: true)
        window.contentView = content
        window.title = title
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.setAccessibilityIdentifier("summary.panel")
        super.init()
        window.delegate = self
        copyButton.target = self
        copyButton.action = #selector(copyPressed(_:))
        saveButton.target = self
        saveButton.action = #selector(savePressed(_:))
        closeButton.target = self
        closeButton.action = #selector(closePressed(_:))
        updateButtons()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        task?.cancel()
    }

    /// Shows the panel and streams the summary of `events`.
    public func show(streaming events: AsyncThrowingStream<SummaryEvent, any Error>) {
        window.center()
        presenter.orderFront(window, makeKey: true)
        task = Task { [weak self] in
            do {
                for try await event in events {
                    guard let self else { return }
                    self.handle(event)
                }
            } catch {
                guard let self else { return }
                let explorerError = error as? ExplorerError
                self.statusLabel.stringValue = explorerError?.underlyingDescription ?? explorerError?.message ?? error.localizedDescription
                self.statusLabel.textColor = .systemRed
                self.statusLabel.isHidden = false
                self.feedback.refuse(self.statusLabel.stringValue)
            }
            self?.updateButtons()
        }
    }

    /// Waits until the stream ended (tests).
    public func waitUntilDone() async {
        await task?.value
    }

    private func handle(_ event: SummaryEvent) {
        switch event {
        case .extractingText:
            statusLabel.stringValue = loc("summary.reading")
        case .summarizingPart(let index, let count):
            statusLabel.stringValue = loc("summary.part \(String(index)) \(String(count))")
        case .text(let text):
            show(text)
            statusLabel.stringValue = loc("summary.writing")
        case .finished(let text):
            show(text)
            isFinished = true
            statusLabel.stringValue = ""
            statusLabel.isHidden = true
            feedback.announce(loc("summary.done"))
        }
        updateButtons()
    }

    private func show(_ text: String) {
        summary = text
        textView.string = text
        textView.scrollToEndOfDocument(nil)
    }

    private func updateButtons() {
        copyButton.isEnabled = !summary.isEmpty
        saveButton.isEnabled = isFinished && !summary.isEmpty
    }

    @objc private func copyPressed(_ sender: Any?) {
        pasteboard.clearContents()
        pasteboard.setString(summary, forType: .string)
        feedback.announce(loc("summary.copied"))
    }

    @objc private func savePressed(_ sender: Any?) {
        Task { await saveAsText() }
    }

    /// [Save as Text…]: the summary as a `.txt` file ("Report summary.txt").
    public func saveAsText() async {
        let name = loc("summary.fileName \(NameGenerator.split(document.lastPathComponent, isFolder: false).base)") + ".txt" // lint:allow file name: localized base name, then the extension
        guard let url = await savePanel.chooseTextFile(suggestedName: name, parent: window) else { return }
        let text = summary
        let failure: String? = await Task.detached {
            do {
                try Data(text.utf8).write(to: url, options: .atomic)
                return nil
            } catch {
                return ExplorerError(error, url: url).message
            }
        }.value
        if let failure { feedback.refuse(failure) }
    }

    @objc private func closePressed(_ sender: Any?) {
        close()
    }

    /// Closes the panel (the summary stops).
    public func close() {
        task?.cancel()
        presenter.orderOut(window)
        onClose?()
    }

    public func windowWillClose(_ notification: Notification) {
        task?.cancel()
        onClose?()
    }
}

// MARK: - Ask panel (DEV-136)

/// The Ask About This File panel (DEV-136, `tools.askAboutFile`): a chat about a document next
/// to the window. One session per file is kept while the panel is open (asking about another
/// file switches to its session, coming back continues the first); answers stream in and cite
/// the section they come from when possible. Image questions are not offered (they need macOS
/// 27).
public final class AskPanelController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    /// Announcements and refusals (set by the owner).
    public var feedback: DialogFeedback = .none
    /// The window.
    public let window: NSPanel
    /// The conversation.
    public let transcriptView = NSTextView(frame: NSRect(x: 0, y: 0, width: 360, height: 360))
    /// The question.
    public let questionField: NSTextField
    /// [Ask].
    public let askButton: NSButton
    /// "Reading the document…", errors.
    public let statusLabel: NSTextField
    /// The document asked about now.
    public private(set) var document: URL?
    /// The conversations so far, by document path.
    public private(set) var transcripts: [String: [(question: String, answer: String)]] = [:]
    private var sessions: [String: DocumentQuestionSession] = [:]
    private let ai: AIActions
    private let presenter: any WindowPresenting
    private var task: Task<Void, Never>?
    /// Called when the panel closes (the sessions end).
    public var onClose: (() -> Void)?

    /// A panel over `ai`.
    public init(ai: AIActions, presenter: any WindowPresenting) {
        self.ai = ai
        self.presenter = presenter
        let width: CGFloat = 380
        questionField = NSTextField()
        questionField.placeholderString = loc("ask.placeholder")
        questionField.setAccessibleName(loc("ask.questionLabel"))
        questionField.setAccessibilityIdentifier("ask.question")
        questionField.translatesAutoresizingMaskIntoConstraints = false
        questionField.widthAnchor.constraint(equalToConstant: width - 80).isActive = true
        askButton = makeButton(loc("ask.ask"), identifier: "ask.ask", target: nil, action: nil)
        statusLabel = FormGridView.note("", width: width)
        transcriptView.isEditable = false
        transcriptView.isSelectable = true
        transcriptView.font = .systemFont(ofSize: NSFont.systemFontSize)
        transcriptView.textContainerInset = NSSize(width: 6, height: 6)
        transcriptView.setAccessibleName(loc("ask.transcriptLabel"))
        transcriptView.setAccessibilityIdentifier("ask.transcript")
        transcriptView.isVerticallyResizable = true
        transcriptView.autoresizingMask = [.width]
        let scroll = NSScrollView()
        scroll.documentView = transcriptView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 360).isActive = true
        let content = SheetBuilder.content([scroll, statusLabel, FormGridView.row([questionField, askButton]),
                                            FormGridView.note(loc("ask.onDevice"), width: width)])
        window = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize), styleMask: [.titled, .closable, .resizable, .utilityWindow],
                         backing: .buffered, defer: true)
        window.contentView = content
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.setAccessibilityIdentifier("ask.panel")
        super.init()
        window.delegate = self
        questionField.delegate = self
        questionField.target = self
        questionField.action = #selector(askPressed(_:))
        askButton.target = self
        askButton.action = #selector(askPressed(_:))
        updateButtons()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        task?.cancel()
    }

    /// Whether the panel offers questions about images (never on macOS 26).
    public var offersImageQuestions: Bool { ai.supportsImageQuestions }

    /// Shows the panel for `url` next to `parent`; the file's earlier conversation continues.
    public func show(for url: URL, next parent: NSWindow?) {
        document = url
        window.title = loc("ask.title \(FileNameCodec.displayName(of: url))")
        if let parent {
            let frame = parent.frame
            window.setFrameTopLeftPoint(NSPoint(x: frame.maxX + 8, y: frame.maxY))
        }
        renderTranscript()
        statusLabel.stringValue = ""
        presenter.orderFront(window, makeKey: true)
        window.makeFirstResponder(questionField)
        updateButtons()
    }

    /// Asks the current document a question; the answer streams into the transcript.
    public func ask(_ question: String) async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = document, !trimmed.isEmpty else { return }
        let key = url.standardizedFileURL.path
        statusLabel.stringValue = loc("ask.reading")
        askButton.isEnabled = false
        defer { updateButtons() }
        let session: DocumentQuestionSession
        if let existing = sessions[key] {
            session = existing
        } else {
            do throws(ExplorerError) {
                session = try await ai.askSession(for: url)
            } catch {
                statusLabel.stringValue = error.underlyingDescription ?? error.message
                feedback.refuse(statusLabel.stringValue)
                return
            }
            sessions[key] = session
        }
        transcripts[key, default: []].append((trimmed, ""))
        questionField.stringValue = ""
        statusLabel.stringValue = loc("ask.answering")
        renderTranscript()
        do {
            var answer = ""
            for try await snapshot in await session.ask(trimmed) {
                answer = snapshot
                if var entries = transcripts[key], !entries.isEmpty {
                    entries[entries.count - 1].answer = snapshot
                    transcripts[key] = entries
                }
                if document?.standardizedFileURL.path == key { renderTranscript() }
            }
            statusLabel.stringValue = ""
            feedback.announce(answer)
        } catch {
            statusLabel.stringValue = (error as? ExplorerError)?.message ?? error.localizedDescription
            feedback.refuse(statusLabel.stringValue)
        }
    }

    /// The number of sessions kept (one per file asked about).
    public var sessionCount: Int { sessions.count }

    private func renderTranscript() {
        guard let url = document else { return }
        let entries = transcripts[url.standardizedFileURL.path] ?? []
        let text = NSMutableAttributedString()
        let body = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        for entry in entries {
            text.append(NSAttributedString(string: entry.question + "\n", attributes: [.font: NSFont.boldSystemFont(ofSize: body.pointSize),
                                                                                        .foregroundColor: NSColor.labelColor]))
            text.append(NSAttributedString(string: (entry.answer.isEmpty ? "…" : entry.answer) + "\n\n",
                                           attributes: [.font: body, .foregroundColor: NSColor.labelColor]))
        }
        transcriptView.textStorage?.setAttributedString(text)
        transcriptView.scrollToEndOfDocument(nil)
    }

    private func updateButtons() {
        askButton.isEnabled = document != nil && !questionField.stringValue.trimmingCharacters(in: .whitespaces).isEmpty
    }

    public func controlTextDidChange(_ obj: Notification) {
        updateButtons()
    }

    @objc private func askPressed(_ sender: Any?) {
        let question = questionField.stringValue
        task = Task { await ask(question) }
    }

    /// Closes the panel; its sessions end.
    public func close() {
        task?.cancel()
        sessions = [:]
        transcripts = [:]
        presenter.orderOut(window)
        onClose?()
    }

    public func windowWillClose(_ notification: Notification) {
        task?.cancel()
        sessions = [:]
        transcripts = [:]
        onClose?()
    }
}

// MARK: - Runner

extension DialogCoordinator {
    /// Summarize (DEV-135): a cloud-only document is offered a download first; then the panel
    /// streams the summary. Returns the panel, `nil` when the user declined the download.
    @discardableResult
    public func summarize(_ url: URL, ai: AIActions, downloader: any CloudDocumentDownloading = UbiquitousDocumentDownloader(),
                          savePanel: any TextSavePanelPresenting = SystemTextSavePanel(), anchor: DialogAnchor) async -> SummaryPanelController? {
        if await downloader.isCloudOnly(url) {
            let name = FileNameCodec.displayName(of: url)
            let content = AlertContent(message: loc("summary.downloadQuestion \(name)"), informativeText: loc("summary.downloadDetail"),
                                       buttons: [DialogButtonSpec(id: "download", title: loc("summary.download"), role: .default),
                                                 DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
            let answer = await AlertRunner.run(content, environment: environment, host: host,
                                               placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
            guard answer.buttonID == "download" else { return nil }
            do throws(ExplorerError) {
                try await downloader.download(url)
            } catch {
                environment.reportRefusal(error.message)
                return nil
            }
        }
        let panel = SummaryPanelController(document: url, pasteboard: environment.pasteboard, savePanel: savePanel, presenter: services.windowPresenter)
        panel.feedback = DialogFeedback(environment: environment)
        environment.textScaling.register(panel.window, sizing: .grow)
        summaryPanels.append(panel)
        panel.onClose = { [weak self, weak panel] in self?.summaryPanels.removeAll { $0 === panel } }
        panel.show(streaming: ai.summarize(url))
        return panel
    }

    /// Ask About This File… (DEV-136): the panel next to the anchor's window with the file's
    /// conversation (one session per file while the panel is open).
    @discardableResult
    public func askAboutFile(_ url: URL, ai: AIActions, anchor: DialogAnchor) -> AskPanelController {
        let panel = askPanel ?? AskPanelController(ai: ai, presenter: services.windowPresenter)
        if askPanel == nil {
            panel.feedback = DialogFeedback(environment: environment)
            environment.textScaling.register(panel.window, sizing: .grow)
            panel.onClose = { [weak self] in self?.askPanel = nil }
            askPanel = panel
        }
        panel.show(for: url, next: anchor.windowID.flatMap(services.browserWindow))
        return panel
    }
}
