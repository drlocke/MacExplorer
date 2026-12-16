import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// Disconnect Network Drive… (DEV-048): every mounted share and saved mapping with a check box,
/// its network path and status ("Connected" / "Saved mapping"), [Cancel] [Disconnect]. The
/// result is the identities of the checked drives.
public final class DisconnectDrivesSheet: NSObject {
    /// The request.
    public let request: DisconnectNetworkDrivesRequest
    /// The window.
    public let window: DialogWindow
    /// One check box per drive, in list order.
    public let checkboxes: [NSButton]
    /// [Disconnect].
    public let disconnectButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private var session: DialogSession<[String]?>?

    /// A sheet for `request`.
    public init(request: DisconnectNetworkDrivesRequest) {
        self.request = request
        let width: CGFloat = 440
        checkboxes = request.drives.map { drive in
            let box = makeCheckbox(drive.title, identifier: "disconnect.\(drive.id)", target: nil, action: nil)
            box.state = drive.isChecked ? .on : .off
            box.setAccessibilityHelp(Self.detail(of: drive))
            return box
        }
        disconnectButton = DialogButton(spec: DialogButtonSpec(id: "disconnect", title: NetworkMounter.disconnectButtonTitle, role: .default),
                                        target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let rows: [NSView] = zip(request.drives, checkboxes).map { drive, box in
            let detail = FormGridView.note(Self.detail(of: drive), width: width - 24)
            detail.hideFromAccessibility()
            let column = FormGridView.column([box, detail], spacing: 1)
            column.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 4, right: 0)
            return column
        }
        let list = FormGridView.column(rows, spacing: 6)
        list.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        let scroll = NSScrollView()
        let clip = FlippedView()
        clip.translatesAutoresizingMaskIntoConstraints = false
        list.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(list)
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            list.topAnchor.constraint(equalTo: clip.topAnchor),
            list.bottomAnchor.constraint(equalTo: clip.bottomAnchor),
        ])
        scroll.documentView = clip
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: min(CGFloat(request.drives.count) * 44 + 16, 240)).isActive = true
        clip.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive = true
        let heading = FormGridView.heading(request.question)
        let intro = FormGridView.note(loc("disconnect.intro"), width: width)
        let buttons = SheetBuilder.buttonRow([cancelButton, disconnectButton], width: width)
        let content = SheetBuilder.content([heading, intro, scroll, buttons])
        window = SheetBuilder.window(content: content, title: loc("disconnect.title"), cancelButton: cancelButton, initialFirstResponder: checkboxes.first)
        super.init()
        for box in checkboxes {
            box.target = self
            box.action = #selector(checkboxChanged(_:))
        }
        disconnectButton.target = self
        disconnectButton.action = #selector(disconnectPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        updateButton()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// "smb://nas/Projects · Connected" / "· Saved mapping".
    static func detail(of drive: DisconnectNetworkDrivesRequest.Drive) -> String {
        let status = drive.isMounted ? loc("disconnect.status.connected") : loc("disconnect.status.mapping")
        guard let url = drive.url else { return status }
        return ServerAddress.displayString(of: url) + " · " + status
    }

    /// Shows the sheet; the checked identities, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> [String]? {
        let session = DialogSession<[String]?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    /// The identities of the checked drives.
    public var checkedIDs: [String] {
        zip(request.drives, checkboxes).filter { $0.1.state == .on }.map(\.0.id)
    }

    private func updateButton() {
        disconnectButton.isEnabled = !checkedIDs.isEmpty
    }

    @objc private func checkboxChanged(_ sender: NSButton) {
        updateButton()
    }

    @objc private func disconnectPressed(_ sender: Any?) {
        guard !checkedIDs.isEmpty else { return }
        session?.finish(checkedIDs)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

// MARK: - Show Clipboard (CMD-502)

/// What the clipboard holds, as Edit ▸ Show Clipboard describes it (like Finder's clipboard
/// window): file names, text, an image or an unknown type.
public enum ClipboardContents: Hashable, Sendable {
    /// Nothing.
    case empty
    /// Files or folders (names in order).
    case files([String])
    /// Text.
    case text(String)
    /// An image with its pixel size.
    case image(width: Int, height: Int)
    /// Data of other types (their identifiers).
    case other([String])

    /// Reads a pasteboard.
    @MainActor
    public static func read(_ pasteboard: NSPasteboard) -> ClipboardContents {
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !urls.isEmpty { return .files(urls.map { FileNameCodec.displayName(of: $0) }) }
        if let text = pasteboard.string(forType: .string), !text.isEmpty { return .text(text) }
        if let image = NSImage(pasteboard: pasteboard), let rep = image.representations.first {
            return .image(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        let types = (pasteboard.types ?? []).map(\.rawValue)
        return types.isEmpty ? .empty : .other(types)
    }

    /// The first line of the window ("Clipboard contents: 3 items").
    public var summary: String {
        switch self {
        case .empty: loc("clipboard.empty")
        case .files(let names): loc("clipboard.files \(names.count)")
        case .text: loc("clipboard.text")
        case .image(let width, let height): loc("clipboard.image \(String(width)) \(String(height))")
        case .other: loc("clipboard.other")
        }
    }

    /// The body text (names, the text itself, the types).
    public var body: String {
        switch self {
        case .empty: ""
        case .files(let names): names.joined(separator: "\n")
        case .text(let text): text.count > 20_000 ? String(text.prefix(20_000)) + "…" : text
        case .image: ""
        case .other(let types): types.joined(separator: "\n")
        }
    }
}

/// Edit ▸ Show Clipboard (CMD-502): a small window with what the clipboard holds, updated while
/// it is shown.
public final class ClipboardWindowController: NSObject, NSWindowDelegate {
    /// The window.
    public let window: NSPanel
    /// The first line.
    public let summaryLabel = NSTextField(labelWithString: "")
    /// The contents.
    public let textView = NSTextView()
    /// The shown contents.
    public private(set) var contents: ClipboardContents = .empty
    private let pasteboard: NSPasteboard
    private let presenter: any WindowPresenting
    private var changeCount = -1
    private var timer: Timer?

    /// A window over `pasteboard`.
    public init(pasteboard: NSPasteboard, presenter: any WindowPresenting = AppKitWindowPresenter()) {
        self.pasteboard = pasteboard
        self.presenter = presenter
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 300), styleMask: [.titled, .closable, .resizable, .utilityWindow],
                         backing: .buffered, defer: true)
        window.title = loc("clipboard.title")
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.setAccessibilityIdentifier("clipboard.window")
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.setAccessibleName(loc("clipboard.title"))
        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        textView.autoresizingMask = [.width]
        scroll.translatesAutoresizingMaskIntoConstraints = false
        summaryLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let stack = SheetBuilder.content([summaryLabel, scroll])
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * DialogMetrics.margin).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        window.contentView = stack
        super.init()
        window.delegate = self
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        timer?.invalidate()
    }

    /// Whether the window is shown.
    public var isShown: Bool { presenter.isVisible(window) }

    /// Shows the window (brings it forward when open).
    public func show() {
        refresh()
        if !isShown { window.center() }
        presenter.orderFront(window, makeKey: true)
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshIfChanged() }
        }
    }

    /// Re-reads the pasteboard.
    public func refresh() {
        changeCount = pasteboard.changeCount
        contents = ClipboardContents.read(pasteboard)
        summaryLabel.stringValue = contents.summary
        textView.string = contents.body
    }

    private func refreshIfChanged() {
        if pasteboard.changeCount != changeCount { refresh() }
    }

    public func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        presenter.orderOut(window)
    }
}
