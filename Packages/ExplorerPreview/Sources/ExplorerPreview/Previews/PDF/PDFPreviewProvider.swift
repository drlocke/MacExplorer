import AppKit
import ExplorerCore
import Foundation
import PDFKit

/// A loaded PDF (PANE-084). The document is created off the main actor from the file's bytes,
/// so no file descriptor stays open and the file is never modified (PANE-099).
public struct PDFPreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .pdf
    public var item: PreviewItem
    let document: UncheckedSendableBox<PDFDocument>
    /// The page count (0 while the document is locked).
    public var pageCount: Int
    /// The document needs a password (PANE-084: "This PDF is locked.").
    public var isLocked: Bool

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        PDFPreviewViewController(content: self, context: context)
    }
}

/// PDF documents through PDFKit (PANE-084).
public struct PDFPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .pdf
    public init() {}
    public var displayName: String { loc("preview.previewer.pdf") }

    /// PDFs up to this size are read into memory; larger ones are mapped.
    static let inMemoryLimit = 256 * 1024 * 1024

    public func canPreview(_ item: PreviewItem) -> Bool { item.conforms(to: .pdf) }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let isLocal = !item.volumeClass.usesNetworkPolicy
        return try await PreviewWork.shared.run { flag -> PDFPreviewContent in
            let size = FileProbe.fileSize(url) ?? 0
            let data: Data
            if size > Int64(Self.inMemoryLimit), isLocal {
                data = try Data(contentsOf: url, options: [.alwaysMapped])
            } else {
                data = try FileProbe.readAll(of: url, maximumLength: max(Self.inMemoryLimit, Int(size)), cancellation: flag)
            }
            try flag.check()
            guard let document = PDFDocument(data: data) else { throw PreviewError.failed(ExplorerError(.corrupt, url: url)) }
            return PDFPreviewContent(item: item, document: UncheckedSendableBox(document), pageCount: document.isLocked ? 0 : document.pageCount,
                                     isLocked: document.isLocked)
        }
    }
}

@MainActor
final class PDFPreviewViewController: PreviewContentViewController, NSSearchFieldDelegate {
    let content: PDFPreviewContent
    private(set) var pdfView: PDFView!
    private(set) var pageLabel: NSTextField!
    private(set) var thumbnailView: PDFThumbnailView?
    private(set) var searchField: NSSearchField?
    private(set) var passwordField: NSSecureTextField?
    private(set) var passwordMessage: NSTextField?
    private(set) var searchResults: [PDFSelection] = []
    /// "2 of 5" or "No matches" next to the find field (PANE-084, A11Y-G121).
    private(set) var findStatusLabel: NSTextField?
    private(set) var searchIndex = 0
    private var toolbar: NSView!
    private var searchBar: NSView!
    private var container: PreviewContainerView!
    private var thumbnailWidth: NSLayoutConstraint?
    private var observers: [any NSObjectProtocol] = []
    private var trackingArea: NSTrackingArea?

    init(content: PDFPreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    var document: PDFDocument { content.document.value }

    override func loadView() {
        container = PDFHoverContainerView()
        if document.isLocked {
            view = makeLockedView()
        } else {
            buildDocumentView()
            view = container
        }
    }

    private func makeLockedView() -> NSView {
        let state = PreviewContainerView()
        let symbol = PreviewUI.symbol("lock.doc", pointSize: 44)
        let message = PreviewUI.label(loc("preview.pdf.locked"), font: .systemFont(ofSize: NSFont.systemFontSize), color: .secondaryLabelColor, lines: 2)
        passwordMessage = message
        let field = NSSecureTextField()
        field.placeholderString = loc("preview.pdf.password")
        field.setAccessibilityLabel(loc("preview.pdf.password"))
        field.target = self
        field.action = #selector(unlock(_:))
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 200).isActive = true
        passwordField = field
        let stack = NSStackView(views: [symbol, message, field])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        state.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: state.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: state.centerYAnchor),
        ])
        return state
    }

    /// Unlocks the document with the password field's value (↩).
    @objc func unlock(_ sender: Any?) {
        guard let passwordField else { return }
        if document.unlock(withPassword: passwordField.stringValue) {
            container.subviews.forEach { $0.removeFromSuperview() }
            buildDocumentView()
            view = container
            rescaleText()
            view.window?.makeFirstResponder(pdfView)
        } else {
            // The message replaces the prompt in place; the app's feedback announces it and plays
            // the alert sound (A11Y-G121).
            let message = loc("preview.pdf.wrongPassword")
            passwordMessage?.stringValue = message
            passwordMessage?.setAccessibilityLabel(message)
            passwordField.stringValue = ""
            context.reportFailure(message)
        }
    }

    private func buildDocumentView() {
        let pdf = PDFView()
        pdf.document = document
        pdf.autoScales = true
        pdf.displayMode = .singlePageContinuous
        pdf.displaysPageBreaks = true
        pdf.displayDirection = .vertical
        pdf.backgroundColor = .underPageBackgroundColor
        pdf.setAccessibilityLabel(loc("preview.pdf.accessibility \(content.item.displayName)"))
        pdfView = pdf

        let thumbnails = PDFThumbnailView()
        thumbnails.pdfView = pdf
        thumbnails.thumbnailSize = NSSize(width: 60, height: 80)
        thumbnails.backgroundColor = .windowBackgroundColor
        thumbnails.isHidden = true
        thumbnailView = thumbnails

        pageLabel = PreviewUI.label("")
        let zoomOut = ClosureButton(symbol: "minus.magnifyingglass", label: loc("preview.pdf.zoomOut")) { [weak self] in self?.pdfView.zoomOut(nil) }
        let zoomIn = ClosureButton(symbol: "plus.magnifyingglass", label: loc("preview.pdf.zoomIn")) { [weak self] in self?.pdfView.zoomIn(nil) }
        let fit = ClosureButton(symbol: "arrow.left.and.right", label: loc("preview.pdf.fitWidth")) { [weak self] in self?.fitWidth() }
        let strip = ClosureButton(symbol: "sidebar.left", label: loc("preview.pdf.thumbnails")) { [weak self] in self?.toggleThumbnails() }
        toolbar = PreviewUI.bar([strip, PreviewUI.spacer(), zoomOut, zoomIn, fit, pageLabel])
        toolbar.alphaValue = 0

        let search = NSSearchField()
        search.placeholderString = loc("preview.pdf.find")
        search.delegate = self
        search.target = self
        search.action = #selector(searchChanged(_:))
        search.sendsWholeSearchString = true
        searchField = search
        let previous = ClosureButton(symbol: "chevron.up", label: loc("preview.pdf.previousMatch")) { [weak self] in self?.moveToMatch(-1) }
        let next = ClosureButton(symbol: "chevron.down", label: loc("preview.pdf.nextMatch")) { [weak self] in self?.moveToMatch(1) }
        let done = ClosureButton(symbol: "xmark.circle", label: loc("preview.pdf.closeFind")) { [weak self] in self?.hideFind() }
        let status = PreviewUI.label("")
        status.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        status.isHidden = true
        findStatusLabel = status
        searchBar = PreviewUI.bar([search, status, previous, next, done])
        searchBar.isHidden = true

        for subview in [thumbnails, pdf, searchBar!, toolbar!] { container.addSubview(subview); subview.translatesAutoresizingMaskIntoConstraints = false }
        let width = thumbnails.widthAnchor.constraint(equalToConstant: 0)
        thumbnailWidth = width
        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: container.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            thumbnails.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            thumbnails.topAnchor.constraint(equalTo: container.topAnchor),
            thumbnails.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            width,
            pdf.leadingAnchor.constraint(equalTo: thumbnails.trailingAnchor),
            pdf.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            pdf.topAnchor.constraint(equalTo: container.topAnchor),
            pdf.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            toolbar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            toolbar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        (container as? PDFHoverContainerView)?.onHover = { [weak self] inside in self?.setToolbarVisible(inside) }
        observers.append(NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: pdf, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePageLabel() }
        })
        updatePageLabel()
    }

    override var preferredFocusView: NSView? { pdfView ?? passwordField }

    override func tearDown() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        document.cancelFindString()
    }

    // MARK: Page indicator

    /// The 1-based current page.
    var currentPageNumber: Int {
        guard let page = pdfView?.currentPage else { return 1 }
        return document.index(for: page) + 1
    }

    private func updatePageLabel() {
        let text = loc("preview.pdf.page \(currentPageNumber) \(document.pageCount)")
        pageLabel?.stringValue = text
        pageLabel?.setAccessibilityLabel(text)
    }

    /// The page indicator text ("Page 1 of 12").
    var pageText: String { pageLabel?.stringValue ?? "" }

    /// Scrolls to a page (1-based).
    func go(toPage number: Int) {
        guard let page = document.page(at: max(0, min(document.pageCount - 1, number - 1))) else { return }
        pdfView.go(to: page)
        updatePageLabel()
    }

    private func setToolbarVisible(_ visible: Bool) {
        let reduceMotion = context.conditions.reduceMotion()
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = reduceMotion ? 0 : 0.15
            toolbar.animator().alphaValue = visible ? 1 : 0
        }
    }

    private func fitWidth() {
        guard let page = pdfView.currentPage else { return }
        let width = page.bounds(for: pdfView.displayBox).width
        guard width > 0 else { return }
        pdfView.autoScales = false
        pdfView.scaleFactor = (pdfView.bounds.width - 24) / width
    }

    private func toggleThumbnails() {
        guard let thumbnailView else { return }
        thumbnailView.isHidden.toggle()
        thumbnailWidth?.constant = thumbnailView.isHidden ? 0 : 84
    }

    // MARK: Find (⌘F while the pane has focus)

    /// ⌘F: shows the find field.
    @objc func performFindPanelAction(_ sender: Any?) { showFind() }

    /// ⌘F through the responder chain (menu item "Find…").
    override func performTextFinderAction(_ sender: Any?) { showFind() }

    func showFind() {
        searchBar?.isHidden = false
        view.window?.makeFirstResponder(searchField)
    }

    private func hideFind() {
        searchBar?.isHidden = true
        pdfView.highlightedSelections = nil
        view.window?.makeFirstResponder(pdfView)
    }

    @objc private func searchChanged(_ sender: NSSearchField) { find(sender.stringValue) }

    /// Finds every occurrence of `text` and selects the first (PANE-084).
    @discardableResult
    func find(_ text: String) -> Int {
        document.cancelFindString()
        guard !text.isEmpty else {
            searchResults = []
            pdfView?.highlightedSelections = nil
            setFindStatus("")
            return 0
        }
        searchResults = document.findString(text, withOptions: [.caseInsensitive, .diacriticInsensitive])
        searchIndex = 0
        pdfView?.highlightedSelections = searchResults
        if let first = searchResults.first {
            pdfView?.setCurrentSelection(first, animate: false)
            pdfView?.scrollSelectionToVisible(nil)
            updateFindPosition()
        } else {
            // Shown next to the field; the app's feedback announces it and beeps (A11Y-G121).
            let message = loc("preview.pdf.find.noMatches")
            setFindStatus(message)
            context.reportFailure(message)
        }
        return searchResults.count
    }

    /// The text next to the find field (tests).
    var findStatus: String { findStatusLabel?.stringValue ?? "" }

    private func setFindStatus(_ text: String) {
        findStatusLabel?.stringValue = text
        findStatusLabel?.setAccessibilityLabel(text)
        findStatusLabel?.isHidden = text.isEmpty
    }

    private func updateFindPosition() {
        guard !searchResults.isEmpty else { return }
        setFindStatus(loc("preview.pdf.find.position \(searchIndex + 1) \(searchResults.count)"))
    }

    private func moveToMatch(_ delta: Int) {
        guard !searchResults.isEmpty else { return }
        searchIndex = (searchIndex + delta + searchResults.count) % searchResults.count
        pdfView.setCurrentSelection(searchResults[searchIndex], animate: true)
        pdfView.scrollSelectionToVisible(nil)
        updateFindPosition()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            hideFind()
            return true
        }
        if selector == #selector(NSResponder.insertNewline(_:)) {
            moveToMatch(1)
            return true
        }
        return false
    }
}

/// Shows the PDF toolbar while the pointer is over the pane (PANE-084: "shown on hover").
@MainActor
final class PDFHoverContainerView: PreviewContainerView {
    var onHover: ((Bool) -> Void)?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        self.area = area
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}
