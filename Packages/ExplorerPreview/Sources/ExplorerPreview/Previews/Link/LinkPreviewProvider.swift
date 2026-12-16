import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// Resolves aliases and symbolic links for previews (PANE-090, MAC-G002) without UI and
/// without mounting volumes. Synchronous; call it on a work queue.
public enum LinkResolver {
    /// The existing final target of an alias or symbolic link, `nil` when it is broken.
    public static func resolveTarget(of url: URL, kind: ItemKind, knownTarget: URL? = nil) -> URL? {
        let candidate: URL?
        if let knownTarget {
            candidate = knownTarget
        } else {
            switch kind {
            case .alias: candidate = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])
            case .symlink: candidate = resolveSymbolicLink(url)
            default: candidate = nil
            }
        }
        guard let candidate, FileManager.default.fileExists(atPath: candidate.path) else { return nil }
        // Follow chains (a link to an alias) once more.
        if let values = try? candidate.resourceValues(forKeys: [.isAliasFileKey, .isSymbolicLinkKey]) {
            if values.isSymbolicLink == true { return resolveSymbolicLink(candidate).flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }
            if values.isAliasFile == true, candidate != url {
                return (try? URL(resolvingAliasFileAt: candidate, options: [.withoutUI, .withoutMounting]))
                    .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            }
        }
        return candidate
    }

    /// The fully resolved destination of a symbolic link.
    static func resolveSymbolicLink(_ url: URL) -> URL? {
        guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else { return nil }
        let absolute = destination.hasPrefix("/") ? URL(fileURLWithPath: destination)
            : url.deletingLastPathComponent().appendingPathComponent(destination) // posix-name: relative POSIX path stored in the link
        return absolute.standardizedFileURL.resolvingSymlinksInPath()
    }

    /// The stored destination text of a broken symbolic link or alias (for the link card).
    static func storedDestination(of url: URL, kind: ItemKind) -> String? {
        switch kind {
        case .symlink:
            return try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)
        case .alias:
            guard let data = try? URL.bookmarkData(withContentsOf: url),
                  let values = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data) else { return nil }
            return values.path
        default:
            return nil
        }
    }
}

/// The link card (PANE-090): aliases and links whose original is missing, internet shortcuts
/// (`.webloc`, `.inetloc`, `.url`) and Windows shortcuts (`.lnk`). Nothing is fetched.
public struct LinkCardContent: PreviewContent {
    public enum Kind: Sendable, Hashable {
        /// An alias or symbolic link whose original is missing.
        case brokenLink
        /// An internet shortcut with its URL.
        case internetShortcut(URL)
        /// A Windows shortcut with its stored target (read-only).
        case windowsShortcut(target: String?, arguments: String?, workingDirectory: String?)
    }

    public let providerID: PreviewProviderID = .link
    public var item: PreviewItem
    public var kind: Kind
    /// The stored destination of a broken link, when readable.
    public var storedDestination: String?

    /// The card of a broken alias or symbolic link.
    static func broken(link: PreviewItem) -> LinkCardContent {
        LinkCardContent(item: link, kind: .brokenLink, storedDestination: LinkResolver.storedDestination(of: link.url, kind: link.kind))
    }

    /// The headline of the card.
    public var headline: String {
        switch kind {
        case .brokenLink: return loc("preview.link.originalMissing")
        case .internetShortcut(let url): return url.absoluteString
        case .windowsShortcut(let target, _, _):
            let shown = target ?? loc("preview.link.unknownTarget")
            return loc("preview.link.shortcutTo \(shown)")
        }
    }

    /// The detail rows (label, value).
    public var details: [(String, String)] {
        switch kind {
        case .brokenLink:
            return storedDestination.map { [(loc("preview.link.detail.original"), $0)] } ?? []
        case .internetShortcut(let url):
            return [(loc("preview.link.detail.url"), url.absoluteString)]
        case .windowsShortcut(let target, let arguments, let workingDirectory):
            var rows: [(String, String)] = []
            if let target { rows.append((loc("preview.link.detail.target"), target)) }
            if let arguments, !arguments.isEmpty { rows.append((loc("preview.link.detail.arguments"), arguments)) }
            if let workingDirectory, !workingDirectory.isEmpty { rows.append((loc("preview.link.detail.workingFolder"), workingDirectory)) }
            return rows
        }
    }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        LinkCardViewController(content: self, context: context)
    }
}

/// A link's target previewed with the banner "Alias of %@" / "Symbolic link to %@" and
/// [Show Original] (PANE-090).
public struct LinkedPreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .link
    public var link: PreviewItem
    public var target: PreviewItem
    /// The state of the target's preview.
    public var inner: PreviewState

    /// The banner text.
    public var bannerText: String {
        let name = target.url.lastPathComponent
        return link.kind == .symlink ? loc("preview.link.symbolicLinkTo \(name)") : loc("preview.link.aliasOf \(name)")
    }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        LinkedPreviewViewController(content: self, context: context)
    }
}

/// `.webloc`, `.inetloc` and `.url` files (PANE-090).
public struct InternetShortcutPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .link
    public init() {}
    public var displayName: String { loc("preview.previewer.link") }

    public func canPreview(_ item: PreviewItem) -> Bool {
        ["webloc", "inetloc", "url"].contains(item.fileExtension) || item.conforms(to: .internetShortcut) || item.conforms(to: .internetLocation)
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let isWindows = item.fileExtension == "url"
        let shortcut = try await PreviewWork.shared.run { flag in
            let data = try FileProbe.readAll(of: url, maximumLength: 1024 * 1024, cancellation: flag)
            do {
                return isWindows ? try ShellLinkParser.parseInternetShortcut(data) : try ShellLinkParser.parseWebLocation(data)
            } catch {
                throw PreviewError.failed(ExplorerError(.corrupt, url: url))
            }
        }
        return LinkCardContent(item: item, kind: .internetShortcut(shortcut.url))
    }
}

/// Windows `.lnk` shortcuts on shared volumes (PANE-090, DEV-181): "Shortcut to %@" with the
/// stored target, arguments and working folder, read-only.
public struct WindowsShortcutPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .link
    public init() {}
    public var displayName: String { loc("preview.previewer.link") }

    public func canPreview(_ item: PreviewItem) -> Bool { item.fileExtension == "lnk" }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let link = try await PreviewWork.shared.run { flag in
            let data = try FileProbe.readAll(of: url, maximumLength: 4 * 1024 * 1024, cancellation: flag)
            guard ShellLinkParser.isShellLink(data), let link = try? ShellLinkParser.parse(data) else {
                throw PreviewError.failed(ExplorerError(.corrupt, url: url))
            }
            return link
        }
        return LinkCardContent(item: item, kind: .windowsShortcut(target: link.displayTarget, arguments: link.arguments,
                                                                  workingDirectory: link.workingDirectory))
    }
}

// MARK: - Views

@MainActor
final class LinkCardViewController: PreviewContentViewController {
    let content: LinkCardContent
    private(set) var headlineField: NSTextField?
    private(set) var actionButton: ClosureButton?

    init(content: LinkCardContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let container = PreviewContainerView()
        let icon = NSImageView()
        let type = content.item.contentType ?? .data
        icon.image = NSWorkspace.shared.icon(for: type)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 96).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true

        let name = PreviewUI.label(content.item.displayName, font: .boldSystemFont(ofSize: NSFont.systemFontSize), color: .labelColor, lines: 2)
        name.alignment = .center
        let headline = PreviewUI.label(content.headline, font: .systemFont(ofSize: NSFont.systemFontSize), color: .secondaryLabelColor,
                                       lines: 3, selectable: true)
        headline.alignment = .center
        headlineField = headline
        var views: [NSView] = [icon, name, headline]
        for (label, value) in content.details {
            let row = NSStackView(views: [
                PreviewUI.label(label, font: .systemFont(ofSize: NSFont.smallSystemFontSize), color: .secondaryLabelColor),
                PreviewUI.label(value, font: .systemFont(ofSize: NSFont.smallSystemFontSize), color: .labelColor, lines: 2, selectable: true),
            ])
            row.orientation = .horizontal
            row.spacing = 6
            row.setAccessibilityElement(true)
            row.setAccessibilityRole(.group)
            row.setAccessibilityLabel(loc("preview.accessibility.labelValue \(label) \(value)"))
            views.append(row)
        }
        switch content.kind {
        case .internetShortcut(let url):
            let button = PreviewUI.button(loc("preview.action.open")) { [weak self] in self?.context.openExternal(url) }
            actionButton = button
            views.append(button)
        case .brokenLink, .windowsShortcut:
            break
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        container.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -16),
        ])
        view = container
    }

    override var preferredFocusView: NSView? { actionButton ?? headlineField }
}

@MainActor
final class LinkedPreviewViewController: PreviewContentViewController {
    let content: LinkedPreviewContent
    private(set) var innerController: PreviewContentViewController?
    private(set) var showOriginalButton: ClosureButton?
    private var stateView: PreviewStateView?

    init(content: LinkedPreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let original = content.target.url
        let show = PreviewUI.button(loc("preview.link.showOriginal")) { [weak self] in
            guard let self else { return }
            self.context.revealOriginal(of: self.content.link.url)
        }
        showOriginalButton = show
        let banner = PreviewBannerView(symbol: "arrowshape.turn.up.right", message: content.bannerText, buttons: [show])
        banner.toolTip = original.path
        let body: NSView
        if let innerContent = content.inner.content {
            let innerContext = PreviewViewContext(item: content.target, linkSource: content.link, conditions: context.conditions,
                                                  permissions: context.permissions, pane: context.pane, textScale: context.textScale,
                                                  feedback: context.feedback, rerender: context.rerender)
            let controller = innerContent.makeViewController(context: innerContext)
            addChild(controller)
            innerController = controller
            body = controller.view
        } else {
            let state = PreviewStateView()
            if let presentation = content.inner.presentation() {
                state.apply(presentation) { [weak self] action in self?.context.pane?.perform(action) }
            }
            stateView = state
            body = state
        }
        view = PreviewUI.column([banner], content: body)
    }

    override func tearDown() { innerController?.tearDown() }
    override func textScaleDidChange() {
        guard let innerController else { return }
        innerController.context.textScale = context.textScale
        innerController.textScaleDidChange()
    }
    override var mediaURL: URL? { innerController?.mediaURL }
    override func pauseMedia() { innerController?.pauseMedia() }
    override func togglePlayback() -> Bool { innerController?.togglePlayback() ?? false }
    override var preferredFocusView: NSView? { innerController?.preferredFocusView ?? showOriginalButton }
    override var handlesSpace: Bool { innerController?.handlesSpace ?? false }
}
