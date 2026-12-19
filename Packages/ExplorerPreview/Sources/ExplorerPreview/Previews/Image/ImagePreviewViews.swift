import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// Writes a copy of the previewed file when an image is dragged out of the preview (PANE-098:
/// images are dragged as file promises, so the original is never moved). The witnesses are
/// `nonisolated` explicitly: the SDK marks two of them main-actor, but Foundation may call them on
/// its file coordination queue (see `ArchiveEntryPromiseDelegate`).
final class PreviewFilePromiseDelegate: NSObject, NSFilePromiseProviderDelegate, @unchecked Sendable {
    let url: URL
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    init(url: URL) { self.url = url }

    nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        url.lastPathComponent
    }

    nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo destination: URL,
                             completionHandler: @escaping ((any Error)?) -> Void) {
        do {
            if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
            try FileManager.default.copyItem(at: url, to: destination)
            completionHandler(nil)
        } catch {
            Log.preview.error("Writing the dragged preview file failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            completionHandler(error)
        }
    }

    nonisolated func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue { queue }
}

/// A checkerboard behind transparent images (PANE-082).
///
/// It covers exactly the rectangle the image is drawn in (aspect-fitted and centred like the
/// image view on top of it, aligned inward to device pixels) and never draws outside its bounds:
/// views do not clip their drawing by default since macOS 14, and the last row and column of
/// squares used to spill 2–8 pt over the top and right edge of the picture.
@MainActor
final class CheckerboardView: NSView {
    /// The side of one square.
    static let square: CGFloat = 8

    var showsCheckerboard = false { didSet { needsDisplay = true } }
    /// The size of the image drawn on top (its aspect decides the covered rectangle).
    var imageSize: CGSize? { didSet { needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The rectangle the checkerboard fills: the image's aspect-fit rectangle in the bounds.
    var checkerRect: NSRect {
        var rect = bounds
        if let size = imageSize, size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 {
            let scale = min(bounds.width / size.width, bounds.height / size.height)
            let fitted = CGSize(width: size.width * scale, height: size.height * scale)
            rect = NSRect(x: bounds.midX - fitted.width / 2, y: bounds.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
        }
        return backingAlignedRect(rect, options: .alignAllEdgesInward).intersection(bounds)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard showsCheckerboard else { return }
        let area = checkerRect
        let clip = area.intersection(dirtyRect)
        guard !clip.isEmpty else { return }
        let square = Self.square
        let light = NSColor(white: 0.97, alpha: 1), dark = NSColor(white: 0.85, alpha: 1) // lint:allow transparency checkerboard, the same in every appearance (PANE-082)
        light.setFill()
        clip.fill()
        dark.setFill()
        var y = area.minY
        var row = 0
        while y < area.maxY {
            var x = area.minX + (row % 2 == 0 ? 0 : square)
            while x < area.maxX {
                NSRect(x: x, y: y, width: square, height: square).intersection(clip).fill()
                x += square * 2
            }
            y += square
            row += 1
        }
    }
}

/// The image element: an `NSImageView` (role image, A11Y-G016) that opens the file on
/// double-click and drags a file promise.
@MainActor
final class PreviewImageView: NSImageView, NSDraggingSource {
    var fileURL: URL?
    var onDoubleClick: (() -> Void)?
    private var mouseDownEvent: NSEvent?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        mouseDownEvent = event
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownEvent, let fileURL, let image else { return }
        let distance = hypot(event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y)
        guard distance > 3 else { return }
        mouseDownEvent = nil
        let type = (try? fileURL.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? UTType(filenameExtension: fileURL.pathExtension) ?? .image
        let delegate = PreviewFilePromiseDelegate(url: fileURL)
        let provider = NSFilePromiseProvider(fileType: type.identifier, delegate: delegate)
        provider.userInfo = delegate
        let item = NSDraggingItem(pasteboardWriter: provider)
        let frame = bounds
        item.setDraggingFrame(frame, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) { mouseDownEvent = nil }

    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    override var acceptsFirstResponder: Bool { true }
    override var focusRingType: NSFocusRingType { get { .exterior } set {} }
}

/// Plays the frames of an animated image with their delays (A11Y-G101: only when the system
/// allows animated images or the user pressed Play).
@MainActor
final class FrameAnimator {
    private let url: URL
    private let delays: [Double]
    private let pixelSize: Int
    private var frames: [Int: CGImage] = [:]
    private var index = 0
    private var timer: Timer?
    private var decoding = false
    private let onFrame: (CGImage) -> Void
    /// The number of frames shown so far (tests).
    private(set) var shownFrames = 0

    init(url: URL, delays: [Double], pixelSize: Int, firstFrame: CGImage, onFrame: @escaping (CGImage) -> Void) {
        self.url = url
        self.delays = delays
        self.pixelSize = pixelSize
        self.onFrame = onFrame
        frames[0] = firstFrame
    }

    var isPlaying: Bool { timer != nil }

    func play() {
        guard timer == nil, delays.count > 1 else { return }
        schedule()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func schedule() {
        let delay = delays[index % delays.count]
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.advance() }
        }
    }

    private func advance() {
        guard timer != nil else { return }
        let nextIndex = (index + 1) % delays.count
        if let frame = frames[nextIndex] {
            index = nextIndex
            shownFrames += 1
            onFrame(frame)
            schedule()
            prefetch(after: nextIndex)
        } else {
            prefetch(after: index)
            timer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.advance() }
            }
        }
    }

    private func prefetch(after current: Int) {
        guard !decoding else { return }
        let wanted = (1...3).map { (current + $0) % delays.count }.filter { frames[$0] == nil }
        guard !wanted.isEmpty else { return }
        decoding = true
        let url = url, pixelSize = pixelSize
        // Keep at most 64 MB of decoded frames.
        let budget = 64 << 20
        Task { [weak self] in
            let decoded = await PreviewWork.shared.probe { _ in
                wanted.compactMap { index in
                    ImagePreviewProvider.decode(url: url, index: index, maximumPixelSize: pixelSize, preferEmbedded: false).map { (index, $0) }
                }
            }
            guard let self else { return }
            for (index, frame) in decoded { self.frames[index] = frame }
            let cost = self.frames.values.reduce(0) { $0 + $1.bytesPerRow * $1.height }
            if cost > budget {
                let keep = Set((0...3).map { (self.index + $0) % self.delays.count } + [0])
                self.frames = self.frames.filter { keep.contains($0.key) }
            }
            self.decoding = false
        }
    }
}

@MainActor
final class ImagePreviewViewController: PreviewContentViewController {
    let content: ImagePreviewContent
    private(set) var imageView: PreviewImageView!
    private(set) var scrollView: NSScrollView!
    private(set) var metadataLabel: NSTextField!
    private(set) var pageLabel: NSTextField?
    private(set) var pageStepper: NSStepper?
    private(set) var playButton: ClosureButton?
    private(set) var animator: FrameAnimator?
    private(set) var currentPage = 0
    private let checkerboard = CheckerboardView()
    private var decodeTask: Task<Void, Never>?
    private var fullResolutionLoaded = false
    private var magnifyObserver: (any NSObjectProtocol)?

    init(content: ImagePreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let image = PreviewImageView()
        image.imageScaling = .scaleProportionallyUpOrDown
        image.imageFrameStyle = .none
        image.animates = false
        image.isEditable = false
        image.fileURL = content.item.url
        image.imageAlignment = .alignCenter
        image.setAccessibilityElement(true)
        image.setAccessibilityRole(.image)
        image.setAccessibilityLabel(content.accessibilityLabel)
        image.onDoubleClick = { [weak self] in
            guard let self else { return }
            self.context.open(self.content.item.url)
        }
        imageView = image
        show(content.image)

        checkerboard.showsCheckerboard = content.hasAlpha
        checkerboard.addSubview(image)
        let scroll = NSScrollView()
        scroll.documentView = checkerboard
        scroll.allowsMagnification = true
        scroll.minMagnification = 1
        scroll.maxMagnification = 8
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.contentView = CenteringClipView()
        scroll.documentView = checkerboard
        scrollView = scroll
        magnifyObserver = NotificationCenter.default.addObserver(forName: NSScrollView.didEndLiveMagnifyNotification, object: scroll, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.magnificationChanged() }
        }

        metadataLabel = PreviewUI.label(content.metadataText)
        var barViews: [NSView] = [metadataLabel, PreviewUI.spacer()]
        if content.pageCount > 1 {
            let label = PreviewUI.label(loc("preview.image.page \(1) \(content.pageCount)"))
            let stepper = NSStepper()
            stepper.minValue = 1
            stepper.maxValue = Double(content.pageCount)
            stepper.integerValue = 1
            stepper.valueWraps = false
            stepper.controlSize = .small
            stepper.target = self
            stepper.action = #selector(stepperChanged(_:))
            stepper.setAccessibilityLabel(loc("preview.image.pageStepper"))
            pageLabel = label
            pageStepper = stepper
            barViews += [label, stepper]
        }
        if content.isAnimated {
            let button = ClosureButton(symbol: "play.fill", label: loc("preview.media.play")) { [weak self] in self?.toggleAnimation() }
            playButton = button
            barViews.append(button)
            animator = FrameAnimator(url: content.item.url, delays: content.frameDelays, pixelSize: content.decodedPixelSize, firstFrame: content.image) { [weak self] frame in
                self?.show(frame)
            }
        }
        // The picture sits above the bar, centred with the same margin on every side.
        let container = PreviewContainerView()
        let bar = PreviewUI.bar(barViews)
        for subview in [scroll, bar] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bar.topAnchor),
            bar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        view = container
        if content.isAnimated, context.conditions.animatedImagesEnabled() { startAnimation() }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutImage()
    }

    /// The margin around the picture on every side.
    static let margin: CGFloat = 12

    /// The display size of the image (fitted into the area above the bar less the margins, never
    /// above 100 %).
    var displaySize: CGSize {
        let bounds = CGSize(width: scrollView.contentSize.width - 2 * Self.margin, height: scrollView.contentSize.height - 2 * Self.margin)
        return ImagePreviewContent.displaySize(pixelSize: content.pixelSize, in: bounds)
    }

    /// The image view and the checkerboard share one frame; the clip view centres it.
    private func layoutImage() {
        guard scrollView != nil else { return }
        let frame = NSRect(origin: .zero, size: displaySize)
        if checkerboard.frame != frame { checkerboard.frame = frame }
        if imageView.frame != checkerboard.bounds { imageView.frame = checkerboard.bounds }
    }

    /// Shows a decoded image (a page, an animation frame, the full-resolution decode).
    private func show(_ image: CGImage) {
        imageView.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        checkerboard.imageSize = CGSize(width: image.width, height: image.height)
    }

    /// The checkerboard (tests).
    var checkerboardForTesting: CheckerboardView { checkerboard }

    override var preferredFocusView: NSView? { imageView }

    override func tearDown() {
        animator?.stop()
        decodeTask?.cancel()
        if let magnifyObserver { NotificationCenter.default.removeObserver(magnifyObserver) }
        magnifyObserver = nil
    }

    // MARK: Pages

    @objc private func stepperChanged(_ sender: NSStepper) { showPage(sender.integerValue - 1) }

    /// Shows a page of a multi-page TIFF (0-based).
    func showPage(_ page: Int, completion: (@MainActor () -> Void)? = nil) {
        let page = min(max(0, page), content.pageCount - 1)
        currentPage = page
        pageStepper?.integerValue = page + 1
        pageLabel?.stringValue = loc("preview.image.page \(page + 1) \(content.pageCount)")
        let url = content.item.url, size = content.decodedPixelSize
        decodeTask?.cancel()
        decodeTask = Task { [weak self] in
            let image = await PreviewWork.shared.probe { _ in ImagePreviewProvider.decode(url: url, index: page, maximumPixelSize: size, preferEmbedded: false) }
            guard let self, !Task.isCancelled else { return }
            if let image { self.show(image) }
            completion?()
        }
    }

    // MARK: Animation

    private func startAnimation() {
        animator?.play()
        playButton?.image = NSImage(systemSymbolName: "pause.fill", accessibilityDescription: loc("preview.media.pause"))
        playButton?.setAccessibilityLabel(loc("preview.media.pause"))
        playButton?.toolTip = loc("preview.media.pause")
    }

    private func stopAnimation() {
        animator?.stop()
        playButton?.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: loc("preview.media.play"))
        playButton?.setAccessibilityLabel(loc("preview.media.play"))
        playButton?.toolTip = loc("preview.media.play")
    }

    /// Plays or pauses an animated image (the Play button, A11Y-G101).
    func toggleAnimation() {
        if animator?.isPlaying == true { stopAnimation() } else { startAnimation() }
    }

    override func togglePlayback() -> Bool {
        guard content.isAnimated else { return false }
        toggleAnimation()
        return true
    }

    // MARK: Zoom

    private func magnificationChanged() {
        guard scrollView.magnification > 1.05, !fullResolutionLoaded, !content.isAnimated, !content.isQOI else { return }
        let needed = Int(max(displaySize.width, displaySize.height) * scrollView.magnification * (view.window?.backingScaleFactor ?? 2))
        guard needed > content.decodedPixelSize else { return }
        fullResolutionLoaded = true
        let url = content.item.url, page = currentPage
        let full = min(8192, Int(max(content.pixelSize.width, content.pixelSize.height)))
        decodeTask = Task { [weak self] in
            let image = await PreviewWork.shared.probe { _ in ImagePreviewProvider.decode(url: url, index: page, maximumPixelSize: full, preferEmbedded: false) }
            guard let self, !Task.isCancelled, let image else { return }
            self.show(image)
        }
    }
}

/// A clip view that centres a document smaller than itself.
@MainActor
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let documentView else { return rect }
        let document = documentView.frame
        // Whole points, so the picture's edges stay on device pixels.
        if document.width < rect.width { rect.origin.x = ((document.width - rect.width) / 2).rounded() }
        if document.height < rect.height { rect.origin.y = ((document.height - rect.height) / 2).rounded() }
        return rect
    }
}
