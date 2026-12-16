import AppKit
import CoreText
import ExplorerCore
import Foundation

/// Installs fonts for the user (PANE-088). The production implementation registers with Core
/// Text; tests inject a fake so the test machine's fonts never change.
public protocol FontInstalling: Sendable {
    /// Whether every face of the font file is installed (available by PostScript name).
    func isInstalled(postScriptNames: [String]) -> Bool
    /// Installs the font file for the current user.
    func install(_ url: URL) async throws
}

/// `CTFontManagerRegisterFontURLs(_:.user, true, …)`.
public struct SystemFontInstaller: FontInstalling {
    public init() {}

    public func isInstalled(postScriptNames: [String]) -> Bool {
        guard !postScriptNames.isEmpty else { return false }
        let available = Set((CTFontManagerCopyAvailablePostScriptNames() as? [String]) ?? [])
        return postScriptNames.allSatisfy { available.contains($0) }
    }

    public func install(_ url: URL) async throws {
        let failure: ExplorerError? = await withCheckedContinuation { continuation in
            Self.register(url) { continuation.resume(returning: $0) }
        }
        if let failure { throw failure }
    }

    /// Registers a font URL; `completion` receives `nil` or the error (built outside any actor
    /// because Core Text calls the handler on its own queue).
    nonisolated static func register(_ url: URL, completion: @escaping @Sendable (ExplorerError?) -> Void) {
        CTFontManagerRegisterFontURLs([url] as CFArray, .user, true) { errors, done -> Bool in
            if done {
                let list = errors as? [NSError] ?? []
                completion(list.first.map { ExplorerError($0, url: url) })
            }
            return true
        }
    }
}

/// One face of a font file.
public struct FontFace: Sendable, Hashable {
    public var postScriptName: String
    public var fullName: String
    public var familyName: String
    public var styleName: String
    public var version: String?
    public var copyright: String?
}

/// A font specimen (PANE-088).
public struct FontPreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .font
    public var item: PreviewItem
    public var faces: [FontFace]
    let descriptors: UncheckedSendableBox<[CTFontDescriptor]>
    /// Whether the font is installed (the button reads "Installed").
    public var isInstalled: Bool
    /// Installs the font ([Install Font]).
    public var installer: any FontInstalling

    /// The specimen sizes.
    public static let sampleSizes: [CGFloat] = [12, 18, 24, 36, 48, 60, 72]
    /// The alphabet, digits and punctuation lines.
    public static let characterLines = [
        "ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", "1234567890", ".,;:!?¿¡&@#$%€()[]{}\"'«»-–—/*+=<>",
    ]

    /// The localized sample sentence ("The quick brown fox…" / „Victor jagt zwölf Boxkämpfer…“).
    public static var sampleSentence: String { loc("preview.font.sample") }

    /// Whether the file holds several faces (the face pop-up appears).
    public var isCollection: Bool { faces.count > 1 }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        FontPreviewViewController(content: self, context: context)
    }
}

/// `.ttf`, `.otf`, `.ttc`, `.otc`, `.dfont` specimens with [Install Font] (PANE-088).
public struct FontPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .font
    public let installer: any FontInstalling
    public init(installer: any FontInstalling = SystemFontInstaller()) { self.installer = installer }
    public var displayName: String { loc("preview.previewer.font") }

    public func canPreview(_ item: PreviewItem) -> Bool {
        ["ttf", "otf", "ttc", "otc", "dfont", "woff", "woff2"].contains(item.fileExtension) || item.conforms(to: .font)
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let installer = installer
        return try await PreviewWork.shared.run { _ -> FontPreviewContent in
            guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], !descriptors.isEmpty else {
                throw PreviewError.failed(ExplorerError(.corrupt, url: url))
            }
            let faces = descriptors.map(Self.face(of:))
            return FontPreviewContent(item: item, faces: faces, descriptors: UncheckedSendableBox(descriptors),
                                      isInstalled: installer.isInstalled(postScriptNames: faces.map(\.postScriptName)), installer: installer)
        }
    }

    static func face(of descriptor: CTFontDescriptor) -> FontFace {
        let font = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
        func name(_ key: CFString) -> String? {
            guard let value = CTFontCopyName(font, key) as String?, !value.isEmpty else { return nil }
            return value
        }
        let postScript = CTFontCopyPostScriptName(font) as String
        return FontFace(
            postScriptName: postScript, fullName: name(kCTFontFullNameKey) ?? postScript, familyName: name(kCTFontFamilyNameKey) ?? postScript,
            styleName: name(kCTFontStyleNameKey) ?? "", version: name(kCTFontVersionNameKey), copyright: name(kCTFontCopyrightNameKey)
        )
    }
}

@MainActor
final class FontPreviewViewController: PreviewContentViewController {
    let content: FontPreviewContent
    private(set) var facePopUp: NSPopUpButton?
    private(set) var installButton: ClosureButton!
    private(set) var specimenView: NSTextView!
    private(set) var selectedFace = 0
    private(set) var installed: Bool
    private var nameField: NSTextField!
    private var detailField: NSTextField!
    private var installTask: Task<Void, Never>?
    let installer: any FontInstalling

    init(content: FontPreviewContent, context: PreviewViewContext) {
        self.content = content
        self.installed = content.isInstalled
        self.installer = content.installer
        super.init(context: context)
    }

    override func loadView() {
        nameField = PreviewUI.label("", font: .boldSystemFont(ofSize: NSFont.systemFontSize + 1), color: .labelColor, lines: 2, selectable: true)
        detailField = PreviewUI.label("", lines: 4, selectable: true)
        installButton = PreviewUI.button("") { [weak self] in self?.install() }
        var header: [NSView] = [nameField]
        if content.isCollection {
            let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
            popUp.addItems(withTitles: content.faces.map(\.fullName))
            popUp.target = self
            popUp.action = #selector(faceChanged(_:))
            popUp.controlSize = .small
            popUp.setAccessibilityLabel(loc("preview.font.face"))
            facePopUp = popUp
            header.append(popUp)
        }
        header += [detailField, installButton]
        let headerStack = NSStackView(views: header)
        headerStack.orientation = .vertical
        headerStack.alignment = .leading
        headerStack.spacing = 6
        headerStack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 8, right: 12)

        let scroll = NSTextView.scrollableTextView()
        let text = (scroll.documentView as? NSTextView) ?? NSTextView()
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = true
        text.backgroundColor = .textBackgroundColor
        text.textContainerInset = NSSize(width: 10, height: 10)
        text.setAccessibilityLabel(loc("preview.font.specimen"))
        specimenView = text
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        view = PreviewUI.column([headerStack], content: scroll)
        showFace(0)
        updateInstallButton()
    }

    override var preferredFocusView: NSView? { specimenView }

    override func tearDown() { installTask?.cancel() }

    @objc private func faceChanged(_ sender: NSPopUpButton) { showFace(sender.indexOfSelectedItem) }

    /// Shows the specimen of a face.
    func showFace(_ index: Int) {
        guard content.faces.indices.contains(index) else { return }
        selectedFace = index
        facePopUp?.selectItem(at: index)
        let face = content.faces[index]
        nameField.stringValue = face.fullName
        let details = [face.version, face.copyright].compactMap { $0 }
        detailField.stringValue = details.joined(separator: "\n")
        detailField.isHidden = details.isEmpty
        specimenView.textStorage?.setAttributedString(specimen(for: content.descriptors.value[index]))
    }

    /// The specimen text: characters at 18 pt, then the sample sentence at 12–72 pt.
    func specimen(for descriptor: CTFontDescriptor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let lineFont = CTFontCreateWithFontDescriptor(descriptor, 18, nil) as NSFont
        for line in FontPreviewContent.characterLines {
            result.append(NSAttributedString(string: line + "\n", attributes: [.font: lineFont, .foregroundColor: NSColor.textColor]))
        }
        result.append(NSAttributedString(string: "\n"))
        for size in FontPreviewContent.sampleSizes {
            result.append(NSAttributedString(string: "\(Int(size))\n", attributes: [.font: small, .foregroundColor: NSColor.secondaryLabelColor]))
            let font = CTFontCreateWithFontDescriptor(descriptor, size, nil) as NSFont
            result.append(NSAttributedString(string: FontPreviewContent.sampleSentence + "\n", attributes: [.font: font, .foregroundColor: NSColor.textColor]))
        }
        return result
    }

    private func updateInstallButton() {
        installButton.title = installed ? loc("preview.font.installed") : loc("preview.font.install")
        installButton.isEnabled = !installed
    }

    /// [Install Font]: registers the font for the user.
    func install(completion: (@MainActor () -> Void)? = nil) {
        guard !installed else { return }
        installButton.isEnabled = false
        let url = content.item.url
        let installer = installer
        installTask = Task { [weak self] in
            do {
                try await installer.install(url)
                guard let self else { return }
                self.installed = true
            } catch {
                Log.preview.error("Installing a font failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
                // Shown in the preview and reported through the app's feedback (A11Y-G121).
                self?.showFailure(loc("preview.font.installFailed"))
            }
            self?.updateInstallButton()
            completion?()
        }
    }
}
