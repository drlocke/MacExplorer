import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import ImageIO

/// Two images side by side or on top of each other (CMP-009). In the overlay a slider fades from
/// the left image to the right one; both keep their size relation, so a changed crop shows.
@MainActor
final class ComparisonImageView: NSView {
    /// How the images are shown.
    enum Mode: Int { case sideBySide, overlay }

    private let modeControl = NSSegmentedControl(labels: [loc("comparison.images.sideBySide"), loc("comparison.images.overlay")], trackingMode: .selectOne, target: nil, action: nil)
    private let slider = NSSlider(value: 0.5, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let leftLabel = NSTextField(labelWithString: loc("comparison.side.left"))
    private let rightLabel = NSTextField(labelWithString: loc("comparison.side.right"))
    private let canvas = ComparisonImageCanvas(frame: .zero)
    private var urls: [URL] = []
    private var modified: [Date?] = []
    private var loadTask: Task<Void, Never>?

    var mode = Mode.sideBySide {
        didSet {
            modeControl.selectedSegment = mode.rawValue
            canvas.mode = mode
            for view in [slider, leftLabel, rightLabel] { view.isHidden = mode == .sideBySide }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        modeControl.target = self
        modeControl.action = #selector(modeChanged)
        modeControl.selectedSegment = 0
        modeControl.setAccessibilityLabel(loc("comparison.images.mode"))
        slider.target = self
        slider.action = #selector(fadeChanged)
        slider.setAccessibilityLabel(loc("comparison.images.fade"))
        for view in [canvas, modeControl, slider, leftLabel, rightLabel] as [NSView] { addSubview(view) }
        for label in [leftLabel, rightLabel] { label.setAccessibilityElement(false) }
        mode = .sideBySide
        canvas.fade = slider.doubleValue
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit { loadTask?.cancel() }

    nonisolated override var isFlipped: Bool { true }
    var keyViews: [NSView] { [modeControl] + (mode == .overlay ? [slider] : []) }
    var style: ComparisonStyle? {
        didSet {
            guard let style else { return }
            for label in [leftLabel, rightLabel] {
                label.font = style.typography.font(.secondary)
                label.textColor = style.palette.secondaryText
            }
            modeControl.font = style.typography.font(.secondary)
            needsLayout = true
        }
    }

    /// Shows a pair of images; a changed file is read again.
    func show(left: URL, right: URL, leftInfo: ComparisonSideInfo?, rightInfo: ComparisonSideInfo?) {
        let dates = [leftInfo?.modified, rightInfo?.modified]
        guard urls != [left, right] || modified != dates else { return }
        urls = [left, right]
        modified = dates
        canvas.setAccessibilityLabel(loc("comparison.images.label"))
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            async let leftImage = ComparisonImageLoader.image(at: left)
            async let rightImage = ComparisonImageLoader.image(at: right)
            let images = await (leftImage, rightImage)
            guard !Task.isCancelled, let self else { return }
            self.canvas.images = [images.0, images.1]
            self.canvas.pixelSizes = [leftInfo?.pixelSize, rightInfo?.pixelSize]
        }
    }

    /// Both images arrived (tests).
    var isLoaded: Bool { canvas.images.count == 2 && canvas.images.allSatisfy { $0 != nil } }

    @objc private func modeChanged() { setMode(Mode(rawValue: modeControl.selectedSegment) ?? .sideBySide) }
    @objc private func fadeChanged() { canvas.fade = slider.doubleValue }

    func setMode(_ mode: Mode) {
        self.mode = mode
        onKeyViewsChange?()
        needsLayout = true
    }

    /// The slider came or went.
    var onKeyViewsChange: (() -> Void)?

    override func layout() {
        super.layout()
        let control = modeControl.fittingSize
        let barHeight = max(control.height, 22) + 16
        var x = ComparisonColumns.padding
        modeControl.frame = NSRect(x: x, y: 8, width: control.width, height: control.height)
        x = modeControl.frame.maxX + 24
        let left = leftLabel.fittingSize, right = rightLabel.fittingSize
        leftLabel.frame = NSRect(x: x, y: (barHeight - left.height) / 2, width: left.width, height: left.height)
        x = leftLabel.frame.maxX + 8
        let sliderWidth = max(60, min(240, bounds.width - x - right.width - 8 - ComparisonColumns.padding))
        slider.frame = NSRect(x: x, y: (barHeight - 22) / 2, width: sliderWidth, height: 22)
        rightLabel.frame = NSRect(x: slider.frame.maxX + 8, y: (barHeight - right.height) / 2, width: right.width, height: right.height)
        canvas.frame = NSRect(x: 0, y: barHeight, width: bounds.width, height: max(0, bounds.height - barHeight))
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.contentBackground.setFill()
        bounds.fill()
    }
}

/// Draws the two images.
@MainActor
final class ComparisonImageCanvas: NSView {
    var images: [CGImage?] = [] { didSet { needsDisplay = true } }
    var pixelSizes: [CGSize?] = []
    var mode = ComparisonImageView.Mode.sideBySide { didSet { needsDisplay = true } }
    /// 0 = only the left image, 1 = only the right one.
    var fade = 0.5 { didSet { needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func size(_ index: Int) -> CGSize {
        if pixelSizes.indices.contains(index), let size = pixelSizes[index], size.width > 0 { return size }
        guard images.indices.contains(index), let image = images[index] else { return .zero }
        return CGSize(width: image.width, height: image.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard images.count == 2, let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .high
        let half = bounds.width / 2
        let cells = mode == .sideBySide ? [NSRect(x: 0, y: 0, width: half, height: bounds.height), NSRect(x: half, y: 0, width: half, height: bounds.height)] : [bounds, bounds]
        // One scale for both images: a smaller image looks smaller.
        let area = cells[0].insetBy(dx: 12, dy: 12)
        let largest = CGSize(width: max(size(0).width, size(1).width), height: max(size(0).height, size(1).height))
        guard largest.width > 0, largest.height > 0, area.width > 0, area.height > 0 else { return }
        let points = 1 / (window?.backingScaleFactor ?? 2)
        let scale = min(area.width / largest.width, area.height / largest.height, max(1, points * 2))
        for index in 0 ... 1 {
            guard let image = images[index] else { continue }
            let size = CGSize(width: size(index).width * scale, height: size(index).height * scale)
            let cell = cells[index]
            context.saveGState()
            if mode == .overlay { context.setAlpha(index == 0 ? min(1, (1 - fade) * 4) : fade) }
            context.draw(image, in: CGRect(x: cell.midX - size.width / 2, y: cell.midY - size.height / 2, width: size.width, height: size.height))
            context.restoreGState()
        }
        if mode == .sideBySide {
            Theme.separator.setFill()
            NSRect(x: half, y: 0, width: 1, height: bounds.height).fill()
        }
    }
}

/// Reads an image at a size that fits any screen.
nonisolated enum ComparisonImageLoader {
    private static let maximumPixels = 4_096

    static func image(at url: URL) async -> CGImage? {
        await withCheckedContinuation { continuation in
            DispatchQueue(label: "de.macexplorer.browser.comparisonImage", qos: .userInitiated).async {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maximumPixels,
                ]
                let image = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
                continuation.resume(returning: image)
            }
        }
    }
}
