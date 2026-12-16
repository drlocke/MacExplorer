import AppKit
import ExplorerCore
import ExplorerPreview
import Foundation
import QuartzCore
import UniformTypeIdentifiers

/// The icon of an item in every layout, the navigation pane and the panes (VIEW-103, VIEW-140,
/// VIEW-141, VIEW-160, VIEW-163, VIEW-164, VIEW-165, DEV-062, A11Y-G092).
///
/// The view shows the icon from ExplorerPreview's `IconService` at once (the synchronous
/// placeholder, then the real icon), and — when ``ItemIconContent/requestsThumbnail`` — the
/// thumbnail from `ThumbnailService`, cross-faded in unless motion is reduced. Badges are layers
/// at the VIEW-165 positions (``ItemBadgePlanner``): the link arrow is part of `IconService`'s
/// icon image and laid over thumbnails, the cloud, lock, quarantine, sharing and Git badges come
/// from `IconService.badge`, mini-badges for colour-only signals are SF Symbols in `labelColor`.
/// Cut and hidden items draw the image at 50 % opacity (60 % with Increase Contrast); badges stay
/// opaque so the non-colour signal remains readable.
///
/// Loading runs off the main actor; every ``configure(_:)`` starts a new generation, and results
/// of an older generation are dropped, so reused cells never show a stale image. A load never
/// keeps the view alive: it holds the view weakly between its steps, stops when the view leaves
/// its window (and resumes when it returns) and is cancelled when the view is released. Without
/// an ``imageProvider`` the view draws the SF Symbol of the item's kind. The view is not an
/// accessibility element itself: the item's cell uses ``accessibilityBadgeStates`` in its
/// description (``AXItemDescriptor``).
@MainActor
public final class ItemIconView: NSView {
    /// The image source (IconService and ThumbnailService in production).
    public var imageProvider: (any ItemImageProviding)?

    /// The accessibility environment (Increase Contrast, Differentiate Without Colour, Reduce Motion).
    public var environment: AccessibilityEnvironment? {
        didSet { observeEnvironment() }
    }

    /// The style settings that are not part of the environment (`view.colorCompressedEncrypted`).
    public var colorsCompressedAndEncrypted = false {
        didSet { if colorsCompressedAndEncrypted != oldValue { applyStyle() } }
    }

    /// The content shown.
    public private(set) var content: ItemIconContent?

    /// Whether a real thumbnail (not the type icon) is shown.
    public private(set) var showsThumbnail = false

    /// The displayed image (icon or thumbnail).
    public private(set) var displayedImage: CGImage?

    /// The current badge plan.
    public private(set) var badgePlan = ItemBadgePlan(badges: [], states: [])

    /// The generation of the current content (increments with every ``configure(_:)``).
    public private(set) var generation = 0

    /// The load of the current generation (tests and cell prefetching may await it).
    public private(set) var loadTask: Task<Void, Never>? {
        didSet { loadCanceller.task = loadTask }
    }

    /// Whether the load of the current generation is still running.
    public private(set) var isLoading = false

    /// Whether the displayed image is the kind symbol (no ``imageProvider``).
    public private(set) var showsKindSymbol = false

    /// Called when the check box is clicked (VIEW-191: toggles the item like ⌘-click).
    public var onCheckboxToggle: (@MainActor () -> Void)?
    /// Called when the (x) of a cancellable progress is clicked (MAC-G051: cancels the publisher).
    public var onCancelProgress: (@MainActor () -> Void)?

    private let imageLayer = CALayer()
    /// Cancels the running load when the view is released (readable from `deinit`).
    private let loadCanceller = LoadCanceller()
    /// A load was stopped because the view left its window; it restarts when the view returns.
    private var loadWasInterrupted = false
    private var badgeLayers: [CALayer] = []
    private var checkboxButton: CheckboxOverlay?
    private var progressBar: ItemProgressBarView?
    private var progressRing: ProgressRing?
    private var progressCancelButton: AccessibleButton?
    private var videoDuration: String?
    private var applicationIcon: CGImage?
    private var environmentTracker: ObservationTracker?
    /// What the badge layers were last built for; layout passes that change nothing keep them.
    private var renderedBadges: BadgeRenderKey?

    private struct BadgeRenderKey: Equatable {
        var plan: ItemBadgePlan
        var scale: CGFloat
        var appearance: Theme.AppearanceKind
        var applicationIcon: ObjectIdentifier?
        var provider: ObjectIdentifier?
    }

    /// How many times the badge layers were rebuilt (diagnostics and tests).
    public private(set) var badgeLayerBuildCount = 0

    /// An icon view.
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureLayers()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureLayers()
    }

    deinit {
        loadCanceller.cancel()
    }

    private func configureLayers() {
        wantsLayer = true
        layer?.masksToBounds = false
        imageLayer.contentsGravity = .resizeAspect
        imageLayer.minificationFilter = .trilinear
        layer?.addSublayer(imageLayer)
        setAccessibilityElement(false)
    }

    nonisolated public override var isFlipped: Bool { false }

    // MARK: Content

    /// Shows `content`. Synchronously displays the placeholder icon (or a cached thumbnail), then
    /// loads the real icon and thumbnail off the main actor.
    public func configure(_ content: ItemIconContent) {
        // Only the progress moved (MAC-G051, OPS-G005: up to ten times a second): the image stays.
        if var unchanged = self.content, unchanged.progress != content.progress, !loadWasInterrupted {
            unchanged.progress = content.progress
            if unchanged == content {
                self.content = content
                applyStyle()
                return
            }
        }
        let isSameItem = self.content?.item.id == content.item.id
        self.content = content
        generation += 1
        loadTask?.cancel()
        videoDuration = nil
        applicationIcon = nil
        if !isSameItem || !content.requestsThumbnail { showsThumbnail = false }
        loadWasInterrupted = false
        let current = generation
        let scale = backingScale
        let appearance = IconAppearance(effectiveAppearance)
        let iconRequest = content.iconRequest(scale: scale, appearance: appearance)
        let thumbnailRequest = content.thumbnailRequest(scale: scale)

        if let provider = imageProvider {
            if let thumbnailRequest, let cached = provider.cachedThumbnail(for: thumbnailRequest) {
                display(cached.cgImage, isThumbnail: true, animated: false)
                videoDuration = cached.durationText
            } else if let placeholder = provider.placeholderIcon(for: iconRequest) {
                display(placeholder.cgImage, isThumbnail: false, animated: false)
            }
        }
        guard let provider = imageProvider else {
            showKindSymbol(for: content)
            applyStyle()
            isLoading = false
            loadTask = nil
            return
        }
        showsKindSymbol = false
        applyStyle()
        isLoading = true
        let box = WeakIconView(self)
        loadTask = Task {
            await Self.load(into: box, generation: current, provider: provider, iconRequest: iconRequest, thumbnailRequest: thumbnailRequest,
                            appearance: appearance, scale: scale)
            if let view = box.view, view.generation == current { view.isLoading = false }
        }
    }

    /// Drops the content (cell reuse) and cancels loading.
    public func clear() {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        isLoading = false
        loadWasInterrupted = false
        content = nil
        showsThumbnail = false
        showsKindSymbol = false
        displayedImage = nil
        imageLayer.contents = nil
        applyStyle()
    }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        // Leaving the window (a detached layout, a removed cell): nothing loads for it any more.
        guard window != nil, newWindow == nil, isLoading else { return }
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        isLoading = false
        loadWasInterrupted = true
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Back in a window: the interrupted load starts again (cached images show at once).
        if window != nil, loadWasInterrupted, let content { configure(content) }
    }

    /// Loads the icon, then the thumbnail and the application badge. The view is held weakly and
    /// looked up again after every suspension, so a released or reconfigured view ends the load.
    private static func load(into box: WeakIconView, generation expected: Int, provider: any ItemImageProviding, iconRequest: IconRequest,
                             thumbnailRequest: ThumbnailRequest?, appearance: IconAppearance, scale: CGFloat) async {
        func current() -> ItemIconView? {
            guard let view = box.view, view.generation == expected, !Task.isCancelled else { return nil }
            return view
        }
        if current()?.showsThumbnail == false, let icon = await provider.icon(for: iconRequest) {
            guard let view = current() else { return }
            if !view.showsThumbnail { view.display(icon.cgImage, isThumbnail: false, animated: false) }
        }
        guard let thumbnailRequest, current() != nil else { return }
        let outcome = await provider.thumbnail(for: thumbnailRequest)
        guard let image = outcome.image else { return }
        let applicationIconRequest: (type: UTType, side: CGFloat)? = {
            guard let view = current() else { return nil }
            view.videoDuration = image.durationText
            view.display(image.cgImage, isThumbnail: true, animated: true)
            view.applyStyle()
            guard let content = view.content, content.showsFileIconOnThumbnails,
                  view.badgePlan.badges.contains(where: { $0.kind == .applicationIcon }), let type = content.item.contentType else { return nil }
            return (type, (content.iconSize * ItemBadgePlanner.applicationIconFraction).rounded())
        }()
        guard let applicationIconRequest else { return }
        let appIcon = await provider.defaultApplicationIcon(for: applicationIconRequest.type, pointSize: applicationIconRequest.side, scale: scale,
                                                            appearance: appearance)
        guard let view = current() else { return }
        view.applicationIcon = appIcon?.cgImage
        view.applyStyle()
    }

    /// Draws the SF Symbol of the item's kind (no image provider: tests, previews, packages
    /// without IconService).
    private func showKindSymbol(for content: ItemIconContent) {
        let symbol = SymbolCatalog.symbolName(for: content.item.kind)
        guard let image = KindSymbolRenderer.image(symbol: symbol, edge: content.iconSize, scale: backingScale, appearance: effectiveAppearance) else { return }
        display(image, isThumbnail: false, animated: false)
        showsKindSymbol = true
    }

    private func display(_ image: CGImage, isThumbnail: Bool, animated: Bool) {
        if animated, let environment {
            Motion.crossfade(Motion.thumbnailSwap, level: Motion.level(in: environment), on: imageLayer)
        } else if animated {
            Motion.crossfade(Motion.thumbnailSwap, level: .full, on: imageLayer)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = image
        CATransaction.commit()
        displayedImage = image
        showsThumbnail = isThumbnail
    }

    // MARK: Style and badges

    /// The style of the icon (ghosting and mini-badges).
    public var style: ItemStyle {
        let state = content?.visualState ?? ItemVisualState()
        let environment = ItemStyle.Environment(
            increasesContrast: self.environment?.increasesContrast ?? false,
            showsNonColorBadges: self.environment?.showsNonColorBadges ?? false,
            increasesTextContrast: self.environment?.increasesTextContrast ?? false,
            colorsCompressedAndEncrypted: colorsCompressedAndEncrypted
        )
        return ItemStyle(state: state, environment: environment, shape: .icon)
    }

    /// The opacity of the image (0.5 / 0.6 for ghosted items, else 1).
    public var imageAlpha: CGFloat { CGFloat(imageLayer.opacity) }

    /// The spoken badge states that Core's speech formatter does not cover.
    public var accessibilityBadgeStates: [String] { badgePlan.additionalAccessibilityStates }

    /// The icon frame inside the view: the icon edge, centred.
    public var iconRect: CGRect {
        let edge = min(content?.iconSize ?? min(bounds.width, bounds.height), min(bounds.width, bounds.height))
        return CGRect(x: bounds.midX - edge / 2, y: bounds.midY - edge / 2, width: edge, height: edge).integral
    }

    public override var intrinsicContentSize: NSSize {
        guard let content else { return NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
        return NSSize(width: content.iconSize, height: content.iconSize)
    }

    public override func layout() {
        super.layout()
        applyStyle()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let content { configure(content) }
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if let content { configure(content) }
    }

    private func applyStyle() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let style = style
        imageLayer.frame = iconRect
        imageLayer.opacity = Float(style.iconAlpha)
        guard let content else {
            badgePlan = ItemBadgePlan(badges: [], states: [])
            updateBadgeLayers()
            return
        }
        badgePlan = ItemBadgePlanner.plan(for: content, showsThumbnail: showsThumbnail, videoDuration: videoDuration, style: style, iconRect: iconRect)
        updateBadgeLayers()
        updateProgressOverlay(content.progress)
    }

    // MARK: Progress (MAC-G051, OPS-G005)

    /// The progress shown over the icon.
    public var progressOverlay: ItemProgressOverlay? { content?.progress }

    /// The progress bar subview, when shown.
    public var progressBarView: ItemProgressBarView? { progressBar }

    /// The progress ring subview, when shown (tests).
    public var progressRingView: ProgressRing? { progressRing }

    /// The (x) button of a cancellable progress, when shown.
    public var progressCancelButtonView: NSButton? { progressCancelButton }

    private func updateProgressOverlay(_ overlay: ItemProgressOverlay?) {
        let reducesMotion = environment?.reducesMotion ?? false
        if let overlay, overlay.style == .bar {
            let bar = progressBar ?? ItemProgressBarView(frame: .zero)
            if progressBar == nil {
                addSubview(bar)
                progressBar = bar
            }
            bar.fraction = overlay.fraction
            bar.reducesMotion = reducesMotion
            bar.frame = ItemProgressOverlay.barFrame(in: iconRect)
        } else {
            progressBar?.removeFromSuperview()
            progressBar = nil
        }
        if let overlay, overlay.style == .ring {
            let ring = progressRing ?? ProgressRing(frame: .zero)
            if progressRing == nil {
                ring.setAccessibilityElement(false)
                addSubview(ring)
                progressRing = ring
            }
            ring.fraction = overlay.fraction
            ring.reducesMotion = reducesMotion
            ring.frame = ItemProgressOverlay.ringFrame(in: iconRect)
        } else {
            progressRing?.removeFromSuperview()
            progressRing = nil
        }
        if let overlay, overlay.isCancellable {
            let button = progressCancelButton ?? AccessibleButton(symbolName: "xmark.circle.fill", label: AccessibleControlLabel(label: ItemProgressOverlay.cancelTitle),
                                                                  target: self, action: #selector(cancelProgressPressed(_:)))
            if progressCancelButton == nil {
                button.isBordered = false
                button.imageScaling = .scaleProportionallyUpOrDown
                button.contentTintColor = NSColor.secondaryLabelColor
                button.toolTip = ItemProgressOverlay.cancelTitle
                addSubview(button)
                progressCancelButton = button
            }
            button.frame = ItemProgressOverlay.cancelFrame(in: iconRect)
        } else {
            progressCancelButton?.removeFromSuperview()
            progressCancelButton = nil
        }
    }

    @objc private func cancelProgressPressed(_ sender: Any?) {
        onCancelProgress?()
    }

    private func updateBadgeLayers() {
        let scale = backingScale
        var checkboxState: MenuItemState.Check?
        var checkboxFrame = CGRect.zero
        for badge in badgePlan.badges {
            if case .checkbox(let state) = badge.kind {
                checkboxState = state
                checkboxFrame = badge.frame
            }
        }
        updateCheckbox(state: checkboxState, frame: checkboxFrame)

        let key = BadgeRenderKey(
            plan: badgePlan, scale: scale, appearance: Theme.AppearanceKind(effectiveAppearance),
            applicationIcon: applicationIcon.map { ObjectIdentifier($0) }, provider: imageProvider.map { ObjectIdentifier($0) }
        )
        guard key != renderedBadges else { return }
        renderedBadges = key
        badgeLayerBuildCount += 1
        badgeLayers.forEach { $0.removeFromSuperlayer() }
        badgeLayers.removeAll()
        let appearance = IconAppearance(effectiveAppearance)
        for badge in badgePlan.badges {
            let image: CGImage?
            switch badge.kind {
            case .icon(let iconBadge):
                image = imageProvider?.badge(iconBadge, pointSize: badge.frame.height, scale: scale, appearance: appearance)?.cgImage
            case .readOnlyVolume:
                image = imageProvider?.badge(.locked, pointSize: badge.frame.height, scale: scale, appearance: appearance)?.cgImage
            case .partialDownload:
                image = MiniBadgeRenderer.image(symbol: SymbolCatalog.Glyph.partialDownload.name, edge: badge.frame.height, scale: scale,
                                                appearance: effectiveAppearance)
            case .partialCopy:
                image = MiniBadgeRenderer.image(symbol: SymbolCatalog.Glyph.partialCopy.name, edge: badge.frame.height, scale: scale,
                                                appearance: effectiveAppearance)
            case .mini(let mini):
                image = MiniBadgeRenderer.image(symbol: mini.symbolName, edge: badge.frame.height, scale: scale, appearance: effectiveAppearance)
            case .applicationIcon:
                image = applicationIcon
            case .videoDuration(let text):
                image = MiniBadgeRenderer.durationImage(text, size: badge.frame.size, scale: scale)
            case .checkbox:
                continue
            }
            guard let image else { continue }
            let layer = CALayer()
            layer.contents = image
            layer.contentsGravity = .resizeAspect
            layer.frame = badge.frame
            layer.contentsScale = scale
            if case .applicationIcon = badge.kind {
                layer.shadowOpacity = 0.3
                layer.shadowRadius = 1.5
                layer.shadowOffset = CGSize(width: 0, height: -0.5)
            }
            self.layer?.addSublayer(layer)
            badgeLayers.append(layer)
        }
    }

    private func updateCheckbox(state: MenuItemState.Check?, frame: CGRect) {
        guard let state else {
            checkboxButton?.removeFromSuperview()
            checkboxButton = nil
            return
        }
        let button = checkboxButton ?? CheckboxOverlay(kind: .item)
        if checkboxButton == nil {
            button.onToggle = { [weak self] in self?.onCheckboxToggle?() }
            addSubview(button)
            checkboxButton = button
        }
        button.check = state
        button.frame = Metrics.hitRect(for: frame, minimum: Metrics.minimumHitTarget)
    }

    /// The check box subview, when shown.
    public var checkbox: CheckboxOverlay? { checkboxButton }

    private var backingScale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    private func observeEnvironment() {
        environmentTracker?.invalidate()
        guard let environment else { return }
        environmentTracker = ObservationTracker.track { [weak self] in
            _ = environment.snapshot
            _ = environment.increaseTextContrastSetting
            self?.applyStyle()
        }
    }
}

/// Holds an icon view weakly for its load (the load never extends the view's life).
@MainActor
private final class WeakIconView {
    weak var view: ItemIconView?

    init(_ view: ItemIconView) {
        self.view = view
    }
}

/// The running load of an icon view, cancellable from its `deinit`.
private nonisolated final class LoadCanceller: @unchecked Sendable {
    private let lock = NSLock()
    private var storedTask: Task<Void, Never>?

    var task: Task<Void, Never>? {
        get { lock.withLock { storedTask } }
        set { lock.withLock { storedTask = newValue } }
    }

    func cancel() {
        lock.withLock { storedTask }?.cancel()
    }
}

/// Renders the kind symbol of an item without an image provider: the SF Symbol in
/// `secondaryLabelColor`, hierarchical, filling 80 % of the icon edge.
@MainActor
enum KindSymbolRenderer {
    private struct Key: Hashable {
        var symbol: String
        var pixels: Int
        var appearance: Theme.AppearanceKind
    }

    private static var cache: [Key: CGImage] = [:]

    static func image(symbol: String, edge: CGFloat, scale: CGFloat, appearance: NSAppearance) -> CGImage? {
        let kind = Theme.AppearanceKind(appearance)
        let key = Key(symbol: symbol, pixels: Int((edge * scale).rounded()), appearance: kind)
        if let cached = cache[key] { return cached }
        let pixels = max(1, key.pixels)
        guard edge > 0, let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: CGFloat(pixels) / edge, y: CGFloat(pixels) / edge)
        let rect = CGRect(x: 0, y: 0, width: edge, height: edge)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        appearance.performAsCurrentDrawingAppearance {
            let configuration = NSImage.SymbolConfiguration(pointSize: edge * 0.7, weight: .regular)
                .applying(NSImage.SymbolConfiguration(hierarchicalColor: .secondaryLabelColor))
            if let symbolImage = SymbolCatalog.image(symbol).withSymbolConfiguration(configuration) {
                let size = symbolImage.size
                let fit = min(rect.width * 0.8 / max(size.width, 1), rect.height * 0.8 / max(size.height, 1))
                let target = CGRect(x: rect.midX - size.width * fit / 2, y: rect.midY - size.height * fit / 2,
                                    width: size.width * fit, height: size.height * fit)
                symbolImage.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = context.makeImage()
        if cache.count > 128 { cache.removeAll() }
        cache[key] = image
        return image
    }
}

/// Renders mini-badges (SF Symbols in `labelColor` on a plate) and the video duration badge.
@MainActor
enum MiniBadgeRenderer {
    private struct Key: Hashable {
        var symbol: String
        var pixels: Int
        var dark: Bool
        var highContrast: Bool
    }

    private static var cache: [Key: CGImage] = [:]

    static func image(symbol: String, edge: CGFloat, scale: CGFloat, appearance: NSAppearance) -> CGImage? {
        let kind = Theme.AppearanceKind(appearance)
        let key = Key(symbol: symbol, pixels: Int((edge * scale).rounded()), dark: kind.isDark, highContrast: kind.isHighContrast)
        if let cached = cache[key] { return cached }
        let pixels = max(1, key.pixels)
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: CGFloat(pixels) / edge, y: CGFloat(pixels) / edge)
        let rect = CGRect(x: 0, y: 0, width: edge, height: edge)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        appearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.withAlphaComponent(0.95).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: edge * 0.02, dy: edge * 0.02)).fill()
            let configuration = NSImage.SymbolConfiguration(pointSize: edge * 0.62, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [Theme.badgeGlyph]))
            let symbolImage = SymbolCatalog.image(symbol).withSymbolConfiguration(configuration)
            if let symbolImage {
                let size = symbolImage.size
                let fit = min(rect.width * 0.8 / max(size.width, 1), rect.height * 0.8 / max(size.height, 1))
                let target = CGRect(x: rect.midX - size.width * fit / 2, y: rect.midY - size.height * fit / 2,
                                    width: size.width * fit, height: size.height * fit)
                symbolImage.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = context.makeImage()
        if cache.count > 256 { cache.removeAll() }
        cache[key] = image
        return image
    }

    static func durationImage(_ text: String, size: CGSize, scale: CGFloat) -> CGImage? {
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let rect = CGRect(origin: .zero, size: size)
        Theme.mediaBadgeBackground.setFill()
        NSBezierPath(roundedRect: rect, xRadius: size.height / 3, yRadius: size.height / 3).fill()
        let font = NSFont.monospacedDigitSystemFont(ofSize: size.height * 0.62, weight: .semibold)
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: Theme.mediaBadgeText])
        let textSize = string.size()
        string.draw(at: CGPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
