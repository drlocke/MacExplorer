import AppKit
import ExplorerCore
import Foundation
import ImageIO
import QuartzCore

/// The content view of the slide show: black, keys ←/→/Space/⎋, the HUD appears on mouse
/// movement.
@MainActor
final class SlideShowContentView: NSView {
    var onKey: ((NSEvent) -> Bool)?
    var onMouseMoved: (() -> Void)?
    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        dirtyRect.fill()
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) != true { super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) {
        guard let event = NSApp.currentEvent else { return }
        _ = onKey?(event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) { onMouseMoved?() }
}

/// MacExplorer's own slide show (DEV-146, `media.slideShow`): the images full screen with a
/// crossfade, an auto-hiding HUD (Play/Pause, Previous, Next, Shuffle, Loop, Speed), ←/→,
/// Space and ⎋, images downsampled to the screen by ImageIO with the next two preloaded, and
/// no display sleep while it plays.
@MainActor
public final class SlideShowWindowController: NSWindowController {
    /// The state.
    public private(set) var model: SlideShowModel
    /// Reduce Motion (no crossfade, no HUD fade).
    public let conditions: PreviewSystemConditions
    private let sleepPreventer: any DisplaySleepPreventing
    /// Called after the slide show closed.
    public var onClose: (() -> Void)?

    private let contentView = SlideShowContentView()
    private let front = NSImageView()
    private let hud = NSVisualEffectView()
    private(set) var playButton: ClosureButton!
    private(set) var shuffleButton: NSButton!
    private(set) var loopButton: NSButton!
    private(set) var speedPopUp: NSPopUpButton!
    private var timer: Timer?
    private var hideHUDTask: Task<Void, Never>?
    private var images: [URL: CGImage] = [:]
    private var loading: Set<URL> = []
    /// The image in the view and whether the change to the current image fades.
    private var displayedURL: URL?
    private var fadesNextImage = false
    private let pixelSize: Int
    private var savedPresentationOptions: NSApplication.PresentationOptions?
    /// The number of image changes (tests).
    public private(set) var transitions = 0

    /// Creates the borderless full-screen window on `screen` and shows the first image;
    /// ``start()`` shows the window and starts playing.
    public init(model: SlideShowModel, screen: NSScreen? = NSScreen.main, conditions: PreviewSystemConditions = .live,
                sleepPreventer: any DisplaySleepPreventing = PowerAssertionDisplaySleepPreventer()) {
        self.model = model
        self.conditions = conditions
        self.sleepPreventer = sleepPreventer
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        pixelSize = Int(max(frame.width, frame.height) * (screen?.backingScaleFactor ?? 2))
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true, screen: screen)
        window.level = .mainMenu + 1
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
        window.setAccessibilityLabel(loc("slideShow.accessibility"))
        super.init(window: window)
        buildContent()
        showCurrent(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func buildContent() {
        guard let window else { return }
        contentView.wantsLayer = true
        contentView.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        contentView.onMouseMoved = { [weak self] in self?.showHUD() }
        front.imageScaling = .scaleProportionallyUpOrDown
        front.wantsLayer = true
        front.setAccessibilityRole(.image)
        contentView.addSubview(front)
        front.pin(to: contentView)

        playButton = ClosureButton(symbol: "pause.fill", label: loc("slideShow.pause")) { [weak self] in self?.togglePlaying() }
        let previous = ClosureButton(symbol: "backward.fill", label: loc("slideShow.previous")) { [weak self] in self?.previous() }
        let next = ClosureButton(symbol: "forward.fill", label: loc("slideShow.next")) { [weak self] in self?.next() }
        shuffleButton = NSButton(image: NSImage(systemSymbolName: "shuffle", accessibilityDescription: loc("slideShow.shuffle")) ?? NSImage(),
                                 target: self, action: #selector(toggleShuffle(_:)))
        shuffleButton.setButtonType(.pushOnPushOff)
        shuffleButton.toolTip = loc("slideShow.shuffle")
        shuffleButton.setAccessibilityLabel(loc("slideShow.shuffle"))
        loopButton = NSButton(image: NSImage(systemSymbolName: "repeat", accessibilityDescription: loc("slideShow.loop")) ?? NSImage(),
                              target: self, action: #selector(toggleLoop(_:)))
        loopButton.setButtonType(.pushOnPushOff)
        loopButton.toolTip = loc("slideShow.loop")
        loopButton.setAccessibilityLabel(loc("slideShow.loop"))
        speedPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
        for speed in SlideShowModel.Speed.allCases {
            speedPopUp.addItem(withTitle: speed.title)
            speedPopUp.lastItem?.representedObject = speed.rawValue
        }
        speedPopUp.selectItem(at: SlideShowModel.Speed.allCases.firstIndex(of: model.speed) ?? 1)
        speedPopUp.target = self
        speedPopUp.action = #selector(speedChanged(_:))
        speedPopUp.setAccessibilityLabel(loc("slideShow.speed"))
        let close = ClosureButton(symbol: "xmark", label: loc("slideShow.exit")) { [weak self] in self?.exit() }
        let stack = NSStackView(views: [previous, playButton, next, shuffleButton, loopButton, speedPopUp, close])
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        hud.material = .hudWindow
        hud.blendingMode = .withinWindow
        hud.state = .active
        hud.wantsLayer = true
        hud.layer?.cornerRadius = 12
        hud.appearance = NSAppearance(named: .darkAqua)
        hud.addSubview(stack)
        stack.pin(to: hud)
        contentView.addSubview(hud)
        hud.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            hud.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            hud.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -40),
        ])
        window.contentView = contentView
        window.initialFirstResponder = contentView
        updateControls()
    }

    /// Shows the slide show full screen and starts playing.
    public func start() {
        guard let window else { return }
        savedPresentationOptions = NSApp.presentationOptions
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(contentView)
        showHUD()
        if model.isPlaying { startTimer() }
    }

    /// Ends the slide show (⎋).
    public func exit() {
        stopTimer()
        hideHUDTask?.cancel()
        if let savedPresentationOptions { NSApp.presentationOptions = savedPresentationOptions }
        savedPresentationOptions = nil
        window?.orderOut(nil)
        window?.close()
        onClose?()
    }

    /// Whether the display sleep assertion is held.
    public var preventsDisplaySleep: Bool { sleepPreventer.isActive }

    // MARK: - Keys

    /// ←/→ navigate, Space plays and pauses, ⎋ exits.
    func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 123: previous()
        case 124: next()
        case 49: togglePlaying()
        case 53: exit()
        default: return false
        }
        return true
    }

    // MARK: - Navigation

    /// The next image (restarts the timer; at the end without Loop playback stops).
    public func next() {
        if model.next() { showCurrent(animated: true) }
        syncTimer()
    }

    /// The previous image (restarts the timer).
    public func previous() {
        if model.previous() { showCurrent(animated: true) }
        syncTimer()
    }

    /// Play/Pause.
    public func togglePlaying() {
        model.isPlaying.toggle()
        if model.isPlaying {
            if model.isAtEnd, !model.loops {
                model.restart()
                showCurrent(animated: true)
            }
            startTimer()
        } else {
            stopTimer()
        }
        updateControls()
    }

    @objc private func toggleShuffle(_ sender: NSButton) {
        model.setShuffled(sender.state == .on)
        preload()
    }

    @objc private func toggleLoop(_ sender: NSButton) {
        model.loops = sender.state == .on
        preload()
    }

    @objc private func speedChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? Int, let speed = SlideShowModel.Speed(rawValue: raw) { setSpeed(speed) }
    }

    /// Changes the speed (Slow 10 s, Medium 5 s, Fast 3 s).
    public func setSpeed(_ speed: SlideShowModel.Speed) {
        model.speed = speed
        speedPopUp.selectItem(at: SlideShowModel.Speed.allCases.firstIndex(of: speed) ?? 1)
        syncTimer()
    }

    /// Turns shuffle on or off (tests pass a seeded generator).
    public func setShuffled<Generator: RandomNumberGenerator>(_ shuffled: Bool, using generator: inout Generator) {
        model.setShuffled(shuffled, using: &generator)
        shuffleButton.state = shuffled ? .on : .off
        preload()
    }

    /// Turns looping on or off.
    public func setLoops(_ loops: Bool) {
        model.loops = loops
        loopButton.state = loops ? .on : .off
    }

    // MARK: - Timer

    private func startTimer() {
        stopTimer()
        model.isPlaying = true
        sleepPreventer.begin()
        let interval = TimeInterval(model.speed.rawValue)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.timerFired() }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        sleepPreventer.end()
    }

    /// Restarts the timer while playing, stops it (and the display-sleep assertion) otherwise.
    private func syncTimer() {
        if model.isPlaying { startTimer() } else { stopTimer() }
        updateControls()
    }

    /// The interval of the running timer, `nil` while paused (tests).
    var timerInterval: TimeInterval? { timer?.isValid == true ? timer?.timeInterval : nil }

    /// One timer tick (tests call it directly).
    func timerFired() {
        if model.next() {
            showCurrent(animated: true)
        } else {
            stopTimer()
        }
        updateControls()
    }

    private func updateControls() {
        let playing = model.isPlaying
        playButton?.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: nil)
        let label = playing ? loc("slideShow.pause") : loc("slideShow.play")
        playButton?.setAccessibilityLabel(label)
        playButton?.toolTip = label
    }

    // MARK: - HUD

    private func showHUD() {
        hud.isHidden = false
        hud.alphaValue = 1
        NSCursor.unhide()
        hideHUDTask?.cancel()
        hideHUDTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            let reduceMotion = self.conditions.reduceMotion()
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = reduceMotion ? 0 : 0.3
                self.hud.animator().alphaValue = 0
            }, completionHandler: nil)
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    /// Whether the HUD is visible (tests).
    var isHUDVisible: Bool { !hud.isHidden && hud.alphaValue > 0 }

    // MARK: - Images

    /// The image shown (tests).
    var shownImage: NSImage? { front.image }

    private func showCurrent(animated: Bool) {
        guard let url = model.currentURL else { return }
        front.setAccessibilityLabel(url.lastPathComponent)
        fadesNextImage = animated
        if let image = images[url] {
            display(image, url: url)
        } else {
            // Shown when it arrives, also when a preload already started loading it.
            load(url)
        }
        preload()
    }

    private func display(_ image: CGImage, url: URL) {
        transitions += 1
        displayedURL = url
        // Crossfade between images; Reduce Motion switches without animation.
        lastChangeFaded = fadesNextImage && !conditions.reduceMotion()
        if lastChangeFaded, let layer = front.layer {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.6
            layer.add(fade, forKey: "crossfade")
        }
        front.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    /// Whether the last image change was a crossfade (tests).
    private(set) var lastChangeFaded = false

    /// The current image and the next two stay decoded; everything else is released.
    private func preload() {
        let wanted = Set([model.currentURL].compactMap { $0 } + model.upcoming(2))
        images = images.filter { wanted.contains($0.key) }
        for url in wanted where images[url] == nil { load(url) }
    }

    /// The decoded and loading images (tests: the current one and the next two).
    var preloadedURLs: Set<URL> { Set(images.keys).union(loading) }

    private func load(_ url: URL) {
        guard !loading.contains(url) else { return }
        loading.insert(url)
        let pixels = pixelSize
        Task { [weak self] in
            let image = await PreviewWork.shared.probe { _ -> CGImage? in
                guard let source = ImageDecoding.source(for: url) else { return nil }
                return ImageDecoding.image(from: source, at: CGImageSourceGetPrimaryImageIndex(source), maximumPixelSize: pixels, preferEmbedded: true)
            }
            guard let self else { return }
            self.loading.remove(url)
            guard let image else {
                Log.preview.error("Slide show could not decode \(url.path, privacy: .private)")
                return
            }
            let wanted = [self.model.currentURL].compactMap { $0 } + self.model.upcoming(2)
            guard wanted.contains(url) else { return }
            self.images[url] = image
            if self.model.currentURL == url, self.displayedURL != url { self.display(image, url: url) }
        }
    }

    /// Waits until the current image is displayed (tests).
    func waitForCurrentImage() async {
        for _ in 0..<500 {
            if let url = model.currentURL, displayedURL == url, front.image != nil { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// The URL of the displayed image (tests).
    var displayedImageURL: URL? { displayedURL }
}
