import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// The services the standard renderers use; the app injects the production instances, tests
/// pass fakes and temporary folders.
public struct PreviewDependencies: Sendable {
    /// Thumbnails for folder mosaics and the rich-previews-off fallback.
    public var thumbnailService: ThumbnailService
    /// Icons for the rich-previews-off fallback.
    public var iconService: IconService
    /// Archive listings for the archive renderer (ExplorerFileSystem `ArchiveReader`, PANE-093);
    /// `nil` disables the renderer.
    public var archiveListing: (any ArchiveListing)?
    /// Font installation (PANE-088).
    public var fontInstaller: any FontInstalling
    /// Which types Quick Look previews (system types and installed extensions, PANE-085).
    public var quickLookSupport: QuickLookSupport
    /// The folder for extracted mail attachments (PANE-089).
    public var temporaryDirectory: URL
    /// The system state the renderers follow.
    public var conditions: PreviewSystemConditions
    /// The session allow-lists shared with the Quick Look resolver (MAC-G010).
    public var permissions: PreviewSessionPermissions

    /// Collects the services; everything but the two caches has a production default.
    public init(
        thumbnailService: ThumbnailService, iconService: IconService, archiveListing: (any ArchiveListing)? = nil,
        fontInstaller: any FontInstalling = SystemFontInstaller(), quickLookSupport: QuickLookSupport = QuickLookSupport(),
        temporaryDirectory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("MacExplorer/Preview", isDirectory: true),
        conditions: PreviewSystemConditions = .live, permissions: PreviewSessionPermissions = PreviewSessionPermissions()
    ) {
        self.thumbnailService = thumbnailService
        self.iconService = iconService
        self.archiveListing = archiveListing
        self.fontInstaller = fontInstaller
        self.quickLookSupport = quickLookSupport
        self.temporaryDirectory = temporaryDirectory
        self.conditions = conditions
        self.permissions = permissions
    }
}

/// Chooses and runs the renderer of the preview pane (PANE-081, PANE-094…PANE-099).
///
/// The order of the checks for one item:
/// 0. items of a list-only folder: nothing is read, "No preview available." with the reason
///    (NAV-G026);
/// 1. folders: the contents summary with `view.preview.folderContents`, else "No preview
///    available." (PANE-097);
/// 2. aliases and symbolic links: the target is previewed with a banner; broken links show the
///    link card (PANE-090);
/// 3. dataless cloud files: "stored in %@" with [Download Now]; nothing is read (PANE-094);
/// 4. read permission (POSIX or TCC, PANE-094);
/// 5. the renderer: the first provider that handles the item; with rich previews off only the
///    image renderer and the thumbnail fallback (PANE-096);
/// 6. quarantined active formats: the warning with [Preview Anyway] (PANE-095);
/// 7. network volumes: [Load Preview] above the auto-load limit, "Preview is taking too long."
///    after 10 s (PANE-099).
///
/// Rendering runs off the main actor and stops when the calling task is cancelled.
public final class PreviewProviderRegistry: Sendable {
    /// The renderers in priority order.
    public let providers: [any PreviewProvider]
    /// The renderer used when rich previews are off and the item is not an image (PANE-096).
    public let thumbnailFallback: (any PreviewProvider)?
    /// [Preview Anyway] and [Load Remote Content] for this session.
    public let permissions: PreviewSessionPermissions
    private let clock = ContinuousClock()

    /// A registry with explicit renderers (tests, the app uses ``standard(_:)``).
    public init(providers: [any PreviewProvider], thumbnailFallback: (any PreviewProvider)? = nil,
                permissions: PreviewSessionPermissions = PreviewSessionPermissions()) {
        self.providers = providers
        self.thumbnailFallback = thumbnailFallback
        self.permissions = permissions
    }

    /// The registry with every standard renderer.
    public static func standard(_ dependencies: PreviewDependencies) -> PreviewProviderRegistry {
        var providers: [any PreviewProvider] = [
            FolderSummaryProvider(thumbnailService: dependencies.thumbnailService),
            InternetShortcutPreviewProvider(),
            WindowsShortcutPreviewProvider(),
            MailPreviewProvider(temporaryDirectory: dependencies.temporaryDirectory),
            WebPreviewProvider(),
            MarkdownPreviewProvider(),
            SVGPreviewProvider(),
            GCodePreviewProvider(),
            PropertyListPreviewProvider(),
            JSONPreviewProvider(),
            TablePreviewProvider(),
            XMLPreviewProvider(),
            FontPreviewProvider(installer: dependencies.fontInstaller),
            PDFPreviewProvider(),
            ImagePreviewProvider(),
            MediaPreviewProvider(),
            ModelPreviewProvider(),
        ]
        if let archiveListing = dependencies.archiveListing {
            providers.append(ArchivePreviewProvider(listing: archiveListing))
        }
        providers.append(TextPreviewProvider())
        providers.append(QuickLookPreviewProvider(support: dependencies.quickLookSupport))
        return PreviewProviderRegistry(
            providers: providers,
            thumbnailFallback: ThumbnailFallbackProvider(thumbnailService: dependencies.thumbnailService, iconService: dependencies.iconService),
            permissions: dependencies.permissions
        )
    }

    // MARK: - Choosing a renderer

    /// The renderer for an item under the settings, `nil` when there is none ("No preview
    /// available.").
    public func provider(for item: PreviewItem, settings: PreviewSettings, options: PreviewRenderOptions = []) -> (any PreviewProvider)? {
        if options.contains(.showsSource), let text = provider(withID: .text), text.canPreview(item) { return text }
        let candidates = providers.filter { settings.showRichPreviews || !$0.isRichPreview }
        if let match = candidates.first(where: { $0.canPreview(item) }) { return match }
        if !settings.showRichPreviews, !item.isFolder, let thumbnailFallback, thumbnailFallback.canPreview(item) { return thumbnailFallback }
        return nil
    }

    /// The renderer with an identifier.
    public func provider(withID id: PreviewProviderID) -> (any PreviewProvider)? {
        if thumbnailFallback?.id == id { return thumbnailFallback }
        return providers.first { $0.id == id }
    }

    /// Whether the item would show a warning instead of its preview (PANE-095; also used by
    /// the model's Quick Look resolver, MAC-G010). Reads the quarantine attribute fresh, so
    /// Unblock takes effect at once.
    public func isBlockedByQuarantine(_ item: PreviewItem, settings: PreviewSettings) async -> Bool {
        guard settings.blockDownloadedWebFiles, !permissions.isPreviewAllowed(for: item.url) else { return false }
        guard let provider = provider(for: item, settings: settings), provider.isActiveContent(item) else { return false }
        let url = item.url
        return await PreviewWork.shared.probe { _ in FileProbe.isQuarantined(url) }
    }

    // MARK: - Rendering

    /// Renders a selection. Returns `.loading` never; the pane shows the spinner itself while
    /// this runs. Cancellation returns `.empty`.
    public func render(_ selection: PreviewSelection, context: PreviewContext, options: PreviewRenderOptions = []) async -> PreviewState {
        switch selection {
        case .none:
            return .empty
        case .multiple(let count, let focused):
            if context.settings.multipleSelection == .focusedItem, let focused {
                return await render(focused, context: context, options: options)
            }
            return .multiple(count)
        case .single(let item):
            return await render(item, context: context, options: options)
        }
    }

    /// Renders one item (see the type's documentation for the order of the checks).
    public func render(_ item: PreviewItem, context: PreviewContext, options: PreviewRenderOptions = []) async -> PreviewState {
        if item.isLimitedAccess { return .limitedAccess }
        if item.isFolder {
            guard context.settings.folderContents, let provider = provider(withID: .folder) else { return .folder(item.url) }
            return await run(provider, item: item, context: context)
        }
        if item.isLink {
            return await renderLink(item, context: context, options: options)
        }
        return await renderFile(item, context: context, options: options)
    }

    private func renderLink(_ link: PreviewItem, context: PreviewContext, options: PreviewRenderOptions) async -> PreviewState {
        let url = link.url
        let kind = link.kind
        let known = link.linkTarget
        let target = await PreviewWork.shared.probe { _ in LinkResolver.resolveTarget(of: url, kind: kind, knownTarget: known) }
        guard let target else {
            return .content(LinkCardContent.broken(link: link))
        }
        var targetItem = await PreviewItem.load(url: target, volumeClass: link.volumeClass)
        targetItem.displayName = target.lastPathComponent
        // The resolver follows link chains, so the target is never a link itself.
        targetItem.kind = targetItem.isLink ? .file : targetItem.kind
        let inner: PreviewState
        if targetItem.isFolder {
            inner = context.settings.folderContents ? await render(targetItem, context: context, options: options) : .folder(target)
        } else {
            inner = await renderFile(targetItem, context: context, options: options)
        }
        return .content(LinkedPreviewContent(link: link, target: targetItem, inner: inner))
    }

    private func renderFile(_ item: PreviewItem, context: PreviewContext, options: PreviewRenderOptions) async -> PreviewState {
        let url = item.url
        let probed = await PreviewWork.shared.probe { _ -> (FileProbe.ReadAccess, Bool, Bool, Int64?) in
            let dataless = FileProbe.isCloudPlaceholder(url)
            let access = dataless ? .readable : FileProbe.openAccess(url)
            return (access, dataless, FileProbe.isQuarantined(url), FileProbe.fileSize(url))
        }
        if Task.isCancelled { return .empty }
        let (access, probedDataless, quarantined, probedSize) = probed
        if item.isDataless || probedDataless {
            return .offline(provider: item.cloudProviderName ?? loc("preview.cloud.genericProvider"))
        }
        switch access {
        case .readable: break
        case .missing: return .unsupported(.noRenderer)
        case .permissionDenied: return .noPermission(privacyProtected: false)
        case .privacyDenied: return .noPermission(privacyProtected: true)
        }
        guard let provider = provider(for: item, settings: context.settings, options: options) else { return .unsupported(.noRenderer) }
        if context.settings.blockDownloadedWebFiles, quarantined, provider.isActiveContent(item), !permissions.isPreviewAllowed(for: url) {
            return .blockedQuarantine
        }
        if item.volumeClass.usesNetworkPolicy, !options.contains(.ignoresSizeLimit) {
            let size = item.size ?? probedSize ?? 0
            if size > context.settings.networkAutoLoadLimitBytes { return .tooLarge(size) }
        }
        var renderContext = context
        renderContext.allowsRemoteContent = context.allowsRemoteContent || permissions.isRemoteContentAllowed(for: url)
        return await run(provider, item: item, context: renderContext)
    }

    /// Runs a renderer, with the 10 s limit on network and slow volumes (PANE-099).
    private func run(_ provider: any PreviewProvider, item: PreviewItem, context: PreviewContext) async -> PreviewState {
        let token = PerformanceSignposts.begin(.metadataJob, "preview \(provider.id.rawValue)")
        defer { PerformanceSignposts.end(token) }
        let timeout: Duration? = item.volumeClass.usesNetworkPolicy ? context.settings.networkTimeout : nil
        do {
            let content: (any PreviewContent)?
            if let timeout {
                content = try await Self.withTimeout(timeout) { try await provider.prepare(item, context: context) }
            } else {
                content = try await provider.prepare(item, context: context)
            }
            guard let content else { return .timedOut }
            if Task.isCancelled { return .empty }
            return .content(content)
        } catch let error as PreviewError {
            switch error {
            case .unsupported(let reason): return .unsupported(reason)
            case .failed(let failure): return state(for: failure, provider: provider, item: item)
            }
        } catch is CancellationError {
            return .empty
        } catch {
            return state(for: ExplorerError(error, url: item.url), provider: provider, item: item)
        }
    }

    private func state(for failure: ExplorerError, provider: any PreviewProvider, item: PreviewItem) -> PreviewState {
        switch failure.kind {
        case .cancelled: return .empty
        case .accessDenied: return .noPermission(privacyProtected: false)
        case .privacyDenied: return .noPermission(privacyProtected: true)
        case .notDownloaded: return .offline(provider: item.cloudProviderName ?? loc("preview.cloud.genericProvider"))
        case .timeout: return .timedOut
        case .notFound: return .unsupported(.noRenderer)
        default:
            Log.preview.error("Preview failed in \(provider.id.rawValue, privacy: .public) for \(item.url.path, privacy: .private): \(failure.kind.classID, privacy: .public)")
            return .error(previewer: provider.displayName)
        }
    }

    /// Runs `body`; returns `nil` when it did not finish within `timeout` (it is cancelled then).
    ///
    /// A continuation race, not a task group: a group would wait at the deadline for a child
    /// that ignores cancellation (a blocking read on a hung network volume), so the caller
    /// resumes at the deadline and the work finishes on its own.
    static func withTimeout<T: Sendable>(_ timeout: Duration, _ body: @escaping @Sendable () async throws -> T) async throws -> T? {
        let race = TimeoutRace<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T?, any Error>) in
                race.start(continuation, timeout: timeout, body: body)
            }
        } onCancel: {
            race.finish(.failure(CancellationError()))
        }
    }
}

/// The first of the work, the deadline and a cancellation resumes the caller; the others are
/// cancelled and their results dropped.
private final class TimeoutRace<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T?, any Error>?
        var finished = false
        var tasks: [Task<Void, Never>] = []
    }

    private let state = Mutex(State())

    func start(_ continuation: CheckedContinuation<T?, any Error>, timeout: Duration, body: @escaping @Sendable () async throws -> T) {
        let alreadyFinished = state.withLock { state -> Bool in
            if state.finished { return true }
            state.continuation = continuation
            return false
        }
        if alreadyFinished {
            continuation.resume(throwing: CancellationError())
            return
        }
        let work = Task { [self] in
            do {
                finish(.success(try await body()))
            } catch {
                finish(.failure(error))
            }
        }
        let deadline = Task { [self] in
            guard (try? await Task.sleep(for: timeout)) != nil else { return }
            finish(.success(nil))
        }
        let cancelNow = state.withLock { state -> Bool in
            state.tasks = [work, deadline]
            return state.finished
        }
        if cancelNow {
            work.cancel()
            deadline.cancel()
        }
    }

    /// Resumes the caller once; later results are dropped.
    func finish(_ result: Result<T?, any Error>) {
        let (continuation, tasks) = state.withLock { state -> (CheckedContinuation<T?, any Error>?, [Task<Void, Never>]) in
            guard !state.finished else { return (nil, []) }
            state.finished = true
            defer {
                state.continuation = nil
                state.tasks = []
            }
            return (state.continuation, state.tasks)
        }
        for task in tasks { task.cancel() }
        continuation?.resume(with: result)
    }
}
