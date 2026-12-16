import AppKit
import AVFoundation
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation
import QuartzCore

// MARK: - Thumbnail

/// One thumbnail of the Gallery (PANE-057, PANE-063, PANE-066): the picture or video poster
/// filling its justified frame with 4-pt corners and no file name; a tinted placeholder with the
/// type icon until the thumbnail arrives; the `play.fill` badge of videos and the duration
/// capsule ("1:23", `view.icons.videoDurationBadge`); the cloud badge of dataless files (never
/// hydrated); the selection border (accent while the Gallery has focus, gray otherwise), the
/// hover veil, the keyboard focus ring, the item check box (VIEW-191) and the cut/hidden
/// ghosting. Not a mouse target: the Gallery routes every click (the Windows click model); only
/// the inline rename editor takes its own events.
@MainActor
final class GalleryItemView: NSView, RenameEditorHost {
    /// The item shown.
    private(set) var item: FileItem?
    /// The position in timeline order.
    var index = 0
    /// Whether the thumbnail (not the placeholder) is shown.
    private(set) var showsThumbnail = false
    /// The aspect ratio of the loaded thumbnail (upright), reported once per item.
    var onAspectRatio: (@MainActor (ItemID, CGFloat) -> Void)?
    /// The item's check box (check-box selection).
    private(set) var checkbox: CheckboxOverlay?
    private let imageLayer = CALayer()
    private let placeholderLayer = CALayer()
    private let veilLayer = CALayer()
    private let selectionLayer = CAShapeLayer()
    /// The 2-pt `labelColor` outline around the focus ring with Increase Contrast (A11Y-G048).
    /// The ring itself is the system focus ring the document view draws around the thumbnail.
    private let contrastOutlineLayer = CAShapeLayer()
    private let playLayer = CALayer()
    private let durationLayer = CATextLayer()
    private let cloudLayer = CALayer()
    private var loadTask: Task<Void, Never>?
    private var generation = 0
    private var state = ItemVisualState()
    private var showsFocusRing = false
    private var isVideo = false
    private var durationText: String?
    private var showsDuration = false
    /// The text scale's typography: the duration badge follows it (A11Y-G083).
    private var typography = Typography()
    /// The font of the duration badge.
    private var durationFont: NSFont { NSFont.monospacedDigitSystemFont(ofSize: typography.pointSize(.caption), weight: .semibold) }
    /// The height of the duration badge's plate.
    private var durationPlateHeight: CGFloat { max(16, ceil(Typography.lineHeight(of: durationFont)) + 2) }
    private var showsCloud = false
    private var loadedPointSize: CGFloat = 0
    private weak var renameField: FileNameTextField?
    private var previewPlayer: AVQueuePlayer?
    private var previewLooper: AVPlayerLooper?
    private var previewLayer: AVPlayerLayer?

    /// The corner radius of thumbnails.
    static let cornerRadius: CGFloat = 4

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        placeholderLayer.cornerRadius = Self.cornerRadius
        placeholderLayer.contentsGravity = .center
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.masksToBounds = true
        imageLayer.cornerRadius = Self.cornerRadius
        imageLayer.minificationFilter = .trilinear
        veilLayer.cornerRadius = Self.cornerRadius
        veilLayer.isHidden = true
        for shape in [selectionLayer, contrastOutlineLayer] {
            shape.fillColor = nil
            shape.isHidden = true
        }
        contrastOutlineLayer.lineWidth = FocusRingSupport.contrastOutlineWidth
        playLayer.contentsGravity = .resizeAspect
        playLayer.shadowOpacity = 0.6
        playLayer.shadowRadius = 2
        playLayer.shadowOffset = .zero
        durationLayer.alignmentMode = .center
        durationLayer.cornerRadius = 4
        durationLayer.masksToBounds = true
        cloudLayer.contentsGravity = .resizeAspect
        cloudLayer.shadowOpacity = 0.6
        cloudLayer.shadowRadius = 2
        cloudLayer.shadowOffset = .zero
        for sublayer in [placeholderLayer, imageLayer, veilLayer, playLayer, durationLayer, cloudLayer, selectionLayer, contrastOutlineLayer] {
            layer?.addSublayer(sublayer)
        }
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        renameField.flatMap { $0.hitTest(convert(point, to: $0.superview)) }
    }

    // MARK: Content

    /// Shows an item: a cached thumbnail at once, else the placeholder, then the thumbnail
    /// loaded off the main actor (a load for another item is cancelled).
    func configure(item: FileItem, index: Int, provider: (any ItemImageProviding)?, volume: VolumeInfo?, showsDuration: Bool,
                   typography: Typography = Typography()) {
        let isSameItem = self.item?.id == item.id && self.item?.dateModified == item.dateModified
        self.index = index
        self.showsDuration = showsDuration
        self.typography = typography
        isVideo = item.contentType.map { $0.conforms(to: .movie) || $0.conforms(to: .video) } ?? false
        let pointSize = Self.requestSize(for: bounds.size)
        // A larger frame than the loaded thumbnail asks again; a smaller one keeps it (PANE-061).
        if isSameItem, showsThumbnail || loadTask != nil, pointSize <= loadedPointSize * 1.05 {
            self.item = item
            applyBadges()
            return
        }
        self.item = item
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        if !isSameItem {
            showsThumbnail = false
            imageLayer.contents = nil
            durationText = nil
            showsCloud = false
        }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let appearance = IconAppearance(effectiveAppearance)
        let content = ItemIconContent(item: item, iconSize: pointSize, requestsThumbnail: true, volume: volume, showsVideoDuration: showsDuration)
        let iconRequest = ItemIconContent(item: item, iconSize: 32, volume: volume).iconRequest(scale: scale, appearance: appearance)
        guard let provider, let request = content.thumbnailRequest(scale: scale) else {
            showPlaceholder(nil)
            applyBadges()
            return
        }
        if let cached = provider.cachedThumbnail(for: request) {
            show(cached, pointSize: pointSize, animated: false)
        } else if !showsThumbnail {
            showPlaceholder(provider.placeholderIcon(for: iconRequest)?.cgImage)
        }
        applyBadges()
        let expected = generation
        loadTask = Task { [weak self] in
            let outcome = await provider.thumbnail(for: request)
            guard !Task.isCancelled, let self, self.generation == expected else { return }
            self.loadTask = nil
            if let image = outcome.image {
                self.show(image, pointSize: pointSize, animated: true)
            } else {
                self.showsCloud = outcome.showsCloudBadge
                if !self.showsThumbnail, let icon = await provider.icon(for: iconRequest), self.generation == expected {
                    self.showPlaceholder(icon.cgImage)
                }
            }
            self.applyBadges()
        }
    }

    /// The thumbnail size requested for a frame: its longer edge.
    static func requestSize(for size: CGSize) -> CGFloat {
        max(32, ceil(max(size.width, size.height)))
    }

    private func show(_ image: ThumbnailImage, pointSize: CGFloat, animated: Bool) {
        if animated, let environment = accessibility {
            Motion.crossfade(Motion.thumbnailSwap, level: Motion.level(in: environment), on: imageLayer)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = image.cgImage
        displayedImage = image.cgImage
        imageLayer.isHidden = false
        placeholderLayer.contents = nil
        CATransaction.commit()
        showsThumbnail = true
        loadedPointSize = pointSize
        durationText = image.durationText
        showsCloud = false
        if let item, image.cgImage.height > 0 {
            onAspectRatio?(item.id, CGFloat(image.cgImage.width) / CGFloat(image.cgImage.height))
        }
    }

    private func showPlaceholder(_ icon: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        placeholderLayer.contents = icon
        if !showsThumbnail { displayedImage = icon }
        imageLayer.isHidden = !showsThumbnail
        CATransaction.commit()
    }

    // MARK: Hover preview (PANE-063)

    /// Whether a muted hover preview plays.
    var isPlayingPreview: Bool { previewPlayer != nil }

    /// Plays a video muted and looped over the poster frame (`navigation.gallery.playVideosOnHover`).
    func startPreview(of url: URL) {
        guard previewPlayer == nil else { return }
        let player = AVQueuePlayer()
        player.isMuted = true
        let looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        let playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.cornerRadius = Self.cornerRadius
        playerLayer.masksToBounds = true
        playerLayer.frame = bounds
        layer?.insertSublayer(playerLayer, above: imageLayer)
        previewPlayer = player
        previewLooper = looper
        previewLayer = playerLayer
        player.play()
    }

    /// Stops the hover preview.
    func stopPreview() {
        guard let previewPlayer else { return }
        previewPlayer.pause()
        previewLooper?.disableLooping()
        previewLayer?.removeFromSuperlayer()
        self.previewPlayer = nil
        previewLooper = nil
        previewLayer = nil
    }

    /// Drops the item and cancels loading (reuse, detach).
    func clear() {
        stopPreview()
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        item = nil
        showsThumbnail = false
        loadedPointSize = 0
        imageLayer.contents = nil
        placeholderLayer.contents = nil
        displayedImage = nil
    }

    /// The accessibility environment (Reduce Motion for the cross-fade).
    var accessibility: AccessibilityEnvironment?

    // MARK: State

    /// Updates selection, hover, focus and ghosting.
    func update(state: ItemVisualState, showsFocusRing: Bool, checkBoxVisible: Bool, environment: ItemStyle.Environment) {
        self.state = state
        self.showsFocusRing = showsFocusRing
        let style = ItemStyle(state: state, environment: environment, shape: .icon)
        alphaValue = state.isGhosted ? style.iconAlpha : 1
        updateCheckbox(visible: checkBoxVisible)
        applyColors(environment: environment)
        needsLayout = true
    }

    private func updateCheckbox(visible: Bool) {
        if visible {
            let box = checkbox ?? {
                let box = CheckboxOverlay(kind: .item)
                box.setAccessibilityElement(false)
                addSubview(box)
                checkbox = box
                return box
            }()
            box.check = state.isSelected ? .on : .off
            box.isHidden = false
        } else {
            checkbox?.isHidden = true
        }
    }

    private func applyColors(environment: ItemStyle.Environment) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            placeholderLayer.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.12).cgColor
            let border = state.isSelected ? (state.isEmphasized ? Theme.selectionFill : Theme.unemphasizedSelectionFill) : nil
            selectionLayer.strokeColor = border?.cgColor
            selectionLayer.lineWidth = environment.increasesContrast ? 4 : 3
            selectionLayer.isHidden = border == nil
            veilLayer.backgroundColor = (state.isHovered && !state.isSelected ? Theme.mediaHoverVeil : NSColor.clear).cgColor
            veilLayer.isHidden = !(state.isHovered && !state.isSelected)
            contrastOutlineLayer.strokeColor = Theme.focusOutline.cgColor
            contrastOutlineLayer.isHidden = !showsFocusRing || !environment.increasesContrast
            durationLayer.backgroundColor = Theme.mediaBadgeBackground.cgColor
            durationLayer.foregroundColor = Theme.mediaBadgeText.cgColor
        }
    }

    private func applyBadges() {
        let scale = window?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if isVideo {
            let image = SymbolCatalog.image("play.fill", pointSize: 14, weight: .semibold)
            playLayer.contents = Self.tinted(image, color: Theme.mediaGlyph, scale: scale)
            playLayer.isHidden = false
        } else {
            playLayer.isHidden = true
        }
        if isVideo, showsDuration, let durationText {
            durationLayer.string = durationText
            let font = durationFont
            durationLayer.font = font
            durationLayer.fontSize = font.pointSize
            durationLayer.contentsScale = scale
            durationLayer.isHidden = false
        } else {
            durationLayer.isHidden = true
        }
        if showsCloud {
            cloudLayer.contents = Self.tinted(SymbolCatalog.image("icloud.and.arrow.down", pointSize: 13, weight: .semibold), color: Theme.mediaGlyph, scale: scale)
            cloudLayer.isHidden = false
        } else {
            cloudLayer.isHidden = true
        }
        CATransaction.commit()
        needsLayout = true
    }

    /// A symbol image drawn in one colour.
    static func tinted(_ image: NSImage, color: NSColor, scale: CGFloat) -> CGImage? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let tinted = NSImage(size: size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceIn)
            return true
        }
        var rect = NSRect(origin: .zero, size: NSSize(width: size.width * scale, height: size.height * scale))
        return tinted.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let bounds = self.bounds
        placeholderLayer.frame = bounds
        imageLayer.frame = bounds
        previewLayer?.frame = bounds
        veilLayer.frame = bounds
        let lineWidth = selectionLayer.lineWidth
        selectionLayer.frame = bounds
        selectionLayer.path = CGPath(roundedRect: bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2), cornerWidth: Self.cornerRadius, cornerHeight: Self.cornerRadius, transform: nil)
        contrastOutlineLayer.frame = bounds
        contrastOutlineLayer.path = CGPath(roundedRect: bounds.insetBy(dx: -4, dy: -4), cornerWidth: Self.cornerRadius + 4, cornerHeight: Self.cornerRadius + 4, transform: nil)
        let inset: CGFloat = 6
        playLayer.frame = CGRect(x: inset, y: bounds.maxY - inset - 16, width: 16, height: 16)
        if let text = durationLayer.string as? String {
            let width = ceil(NSAttributedString(string: text, attributes: [.font: durationFont]).size().width) + 10
            let height = durationPlateHeight
            durationLayer.frame = CGRect(x: bounds.maxX - inset - width, y: bounds.maxY - inset - height, width: width, height: height)
        }
        cloudLayer.frame = CGRect(x: bounds.maxX - inset - 18, y: inset, width: 18, height: 14)
        CATransaction.commit()
        if let checkbox {
            let side = Metrics.minimumHitTarget
            checkbox.frame = NSRect(x: 4, y: 4, width: side, height: side)
        }
        if let renameField {
            let height = ceil(renameField.intrinsicContentSize.height)
            renameField.frame = NSRect(x: 4, y: bounds.maxY - height - 4, width: max(40, bounds.width - 8), height: height)
        }
    }

    /// The check box's frame (hit testing).
    var checkBoxFrame: NSRect? { checkbox.flatMap { $0.isHidden ? nil : $0.frame } }

    /// Whether the video badge is shown.
    var showsPlayBadge: Bool { !playLayer.isHidden }

    /// Whether the selection border is shown.
    var showsSelection: Bool { !selectionLayer.isHidden }

    /// Whether the thumbnail has the keyboard focus ring (the system ring the document view
    /// draws from ``focusRingShape``, A11Y-G048).
    var showsFocus: Bool { showsFocusRing }

    /// The shape of the focus ring in the view's coordinates: the thumbnail's rounded rectangle.
    var focusRingShape: NSBezierPath {
        NSBezierPath(roundedRect: bounds, xRadius: Self.cornerRadius, yRadius: Self.cornerRadius)
    }
    /// Whether the Increase Contrast outline is shown (tests).
    var showsContrastOutline: Bool { !contrastOutlineLayer.isHidden }

    // MARK: Rename (the Gallery shows no names; the editor floats over the thumbnail's foot)

    func showRenameEditor(_ field: FileNameTextField) {
        renameField = field
        addSubview(field)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    func hideRenameEditor(_ field: FileNameTextField) {
        field.removeFromSuperview()
        if renameField === field { renameField = nil }
    }

    /// The displayed image (drag images, the Quick Look zoom).
    private(set) var displayedImage: CGImage?
}

// MARK: - Month header

/// The header of one month ("September 2026", PANE-057): a level-2 heading in the headline font
/// on an opaque strip, so it can stay at the top of the viewport while its month scrolls
/// (sticky headers).
@MainActor
final class GalleryHeaderView: NSView {
    private let label = NSTextField(labelWithString: "")
    /// The section identity.
    private(set) var sectionID = ""
    /// Whether the header is pinned at the viewport's top (draws its bottom separator).
    var isPinned = false {
        didSet { if isPinned != oldValue { needsDisplay = true } }
    }

    /// The heading level of month headers.
    nonisolated static let headingLevel = 2

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        label.lineBreakMode = .byTruncatingTail
        label.setAccessibilityElement(false)
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(GroupHeaderView.headingRole)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shows a month.
    func configure(sectionID: String, title: String, count: Int, typography: Typography) {
        self.sectionID = sectionID
        label.stringValue = title
        label.font = NSFont.systemFont(ofSize: (typography.pointSize(.body) * 1.15).rounded(), weight: .semibold)
        label.textColor = Theme.primaryText
        setAccessibilityLabel(title)
        setAccessibilityValue(loc("gallery.header.accessibility \(count)"))
        needsLayout = true
    }

    /// The title shown.
    var title: String { label.stringValue }

    override func layout() {
        super.layout()
        let height = ceil(label.intrinsicContentSize.height)
        label.frame = NSRect(x: 0, y: ((bounds.height - height) / 2).rounded(), width: bounds.width, height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.contentBackground.setFill()
        bounds.fill()
        if isPinned {
            Theme.separator.setFill()
            NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
        }
    }

    @available(macOS, deprecated: 10.10)
    nonisolated override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute.rawValue == GroupHeaderView.headingLevelAttribute { return Self.headingLevel }
        return super.accessibilityAttributeValue(attribute)
    }
}

// MARK: - Timeline scrubber

/// The timeline scrubber of the Gallery (PANE-060, A11Y-G005): a slim vertical timeline at the
/// trailing edge (leading in right-to-left layouts) with the years as labels and the months as
/// ticks at their proportional positions, a marker of the visible position, a bubble with
/// "March 2025" while the pointer hovers, and click or drag to scroll to a month. VoiceOver
/// sees an adjustable slider whose value is the current month; increment and decrement move by
/// one month. It follows *Show scroll bars* like a scroller (A11Y-G102): always visible with
/// "Always", otherwise while the grid scrolls or the pointer is over it (``isRevealed``; a
/// faded scrubber stays in the accessibility tree).
@MainActor
final class GalleryScrubberView: NSView {
    /// One mark.
    struct Mark: Equatable {
        /// The section.
        var sectionID: String
        /// The position 0…1.
        var fraction: CGFloat
        /// A year mark.
        var isYear: Bool
        /// The year label of a year mark.
        var label: String
        /// "March 2025".
        var title: String
    }

    /// The marks.
    private(set) var marks: [Mark] = []
    /// The visible position 0…1 (the top edge of the viewport).
    var position: CGFloat = 0 {
        didSet { if position != oldValue { needsDisplay = true } }
    }
    /// The current section (the value).
    private(set) var currentSectionID: String?
    /// The section under the pointer (the bubble).
    private(set) var hoveredFraction: CGFloat?
    /// Scrolls to a section (click, drag, increment, decrement).
    var onScroll: (@MainActor (String) -> Void)?
    /// The section after or before the current one.
    var adjacentSection: (@MainActor (String?, Bool) -> String?)?
    /// The section at a position.
    var sectionAtFraction: (@MainActor (CGFloat) -> String?)?
    private var trackingArea: NSTrackingArea?
    private let bubble = GalleryScrubberBubble(frame: .zero)
    private var typography = Typography()
    /// The pointer is over the scrubber.
    private(set) var isPointerInside = false
    /// The pointer entered or left the scrubber.
    var onHoverChange: (@MainActor () -> Void)?
    /// Whether the scrubber is drawn (it fades out while hidden by the scroll bar preference).
    private(set) var isRevealed = true
    /// Reduce Transparency (and Increase Contrast): the scrubber gets an opaque backing so no
    /// photo shows through its labels (A11Y-G091).
    var usesOpaqueBackground = false {
        didSet { if usesOpaqueBackground != oldValue { needsDisplay = true } }
    }

    /// Shows or fades the scrubber (A11Y-G102); with Reduce Motion it switches at once.
    func setRevealed(_ revealed: Bool, reducesMotion: Bool) {
        guard revealed != isRevealed else { return }
        isRevealed = revealed
        let alpha: CGFloat = revealed ? 1 : 0
        if reducesMotion || window == nil {
            alphaValue = alpha
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = revealed ? 0.1 : 0.3
                animator().alphaValue = alpha
            }
        }
    }

    /// The width of the scrubber (the year labels fit left of the track).
    static let width: CGFloat = 38
    /// The vertical inset of the track.
    static let trackInset: CGFloat = 10

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(loc("gallery.scrubber.label"))
        setAccessibilityHelp(loc("gallery.scrubber.help"))
        bubble.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    /// Shows marks and the current section.
    func configure(marks: [Mark], currentSectionID: String?, typography: Typography) {
        self.marks = marks
        self.currentSectionID = currentSectionID
        self.typography = typography
        setAccessibilityValue(marks.first { $0.sectionID == currentSectionID }?.title ?? "")
        needsDisplay = true
    }

    /// The y coordinate of a fraction.
    func y(ofFraction fraction: CGFloat) -> CGFloat {
        Self.trackInset + min(max(fraction, 0), 1) * max(1, bounds.height - 2 * Self.trackInset)
    }

    /// The fraction of a y coordinate.
    func fraction(atY y: CGFloat) -> CGFloat {
        min(max((y - Self.trackInset) / max(1, bounds.height - 2 * Self.trackInset), 0), 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        if usesOpaqueBackground {
            GlassSurfaceView.opaqueColor(for: .hud).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        let isRTL = userInterfaceLayoutDirection == .rightToLeft
        let trackX = isRTL ? 5 : bounds.width - 5
        Theme.separator.setFill()
        NSRect(x: trackX - 0.5, y: Self.trackInset, width: 1, height: max(0, bounds.height - 2 * Self.trackInset)).fill()
        let font = typography.font(.caption)
        var lastLabelY = -CGFloat.infinity
        for mark in marks {
            let y = y(ofFraction: mark.fraction)
            if mark.isYear {
                NSColor.secondaryLabelColor.setFill()
                NSRect(x: trackX - 4, y: y - 0.5, width: 8, height: 1).fill()
                let text = NSAttributedString(string: mark.label, attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
                let size = text.size()
                // Labels never overlap: a year too close to the previous one draws only its tick.
                guard y - lastLabelY >= size.height + 2 else { continue }
                lastLabelY = y
                let x = isRTL ? trackX + 6 : trackX - 6 - size.width
                if x >= 0, x + size.width <= bounds.width { text.draw(at: NSPoint(x: x, y: min(max(0, y - size.height / 2), bounds.height - size.height))) }
            } else {
                NSColor.tertiaryLabelColor.setFill()
                NSRect(x: trackX - 2, y: y - 0.5, width: 4, height: 1).fill()
            }
        }
        NSColor.controlAccentColor.setFill()
        let markerY = y(ofFraction: position)
        NSBezierPath(roundedRect: NSRect(x: trackX - 3, y: markerY - 1.5, width: 6, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
    }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        showBubble(atY: convert(event.locationInWindow, from: nil).y)
    }

    override func mouseEntered(with event: NSEvent) {
        setPointerInside(true)
    }

    override func mouseExited(with event: NSEvent) {
        hideBubble()
        setPointerInside(false)
    }

    /// The pointer entered or left (tracking areas, tests).
    func setPointerInside(_ inside: Bool) {
        guard inside != isPointerInside else { return }
        isPointerInside = inside
        onHoverChange?()
    }

    override func mouseDown(with event: NSEvent) {
        scrub(toY: convert(event.locationInWindow, from: nil).y)
        guard let window else { return }
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let y = convert(next.locationInWindow, from: nil).y
            if next.type == .leftMouseUp {
                hideBubble()
                break
            }
            scrub(toY: y)
        }
    }

    /// Scrolls to the section at a y coordinate.
    func scrub(toY y: CGFloat) {
        showBubble(atY: y)
        guard let section = sectionAtFraction?(fraction(atY: y)) else { return }
        onScroll?(section)
    }

    private func showBubble(atY y: CGFloat) {
        let fraction = fraction(atY: y)
        hoveredFraction = fraction
        guard let sectionID = sectionAtFraction?(fraction), let title = marks.first(where: { $0.sectionID == sectionID })?.title,
              let superview else { return hideBubble() }
        bubble.configure(title: title, typography: typography)
        if bubble.superview !== superview { superview.addSubview(bubble, positioned: .above, relativeTo: self) }
        let size = bubble.fittingSize
        let local = convert(NSPoint(x: 0, y: y), to: superview)
        let isRTL = userInterfaceLayoutDirection == .rightToLeft
        let x = isRTL ? frame.maxX + 4 : frame.minX - size.width - 4
        let top = superview.isFlipped ? local.y - size.height / 2 : local.y - size.height / 2
        bubble.frame = NSRect(x: x, y: top, width: size.width, height: size.height)
        bubble.isHidden = false
    }

    private func hideBubble() {
        hoveredFraction = nil
        bubble.isHidden = true
    }

    /// The bubble's text (tests).
    var bubbleTitle: String? { bubble.isHidden ? nil : bubble.title }

    // MARK: Accessibility (adjustable slider)

    override func accessibilityPerformIncrement() -> Bool { step(forward: true) }

    override func accessibilityPerformDecrement() -> Bool { step(forward: false) }

    private func step(forward: Bool) -> Bool {
        guard let next = adjacentSection?(currentSectionID, forward) else { return false }
        onScroll?(next)
        currentSectionID = next
        setAccessibilityValue(marks.first { $0.sectionID == next }?.title ?? "")
        NSAccessibility.post(element: self, notification: .valueChanged)
        return true
    }
}

/// The month bubble next to the scrubber: the title on a rounded material capsule.
@MainActor
final class GalleryScrubberBubble: NSView {
    private let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        label.alignment = .center
        addSubview(label)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The title shown.
    var title: String { label.stringValue }

    func configure(title: String, typography: Typography) {
        label.stringValue = title
        label.font = NSFont.systemFont(ofSize: typography.pointSize(.secondary), weight: .semibold)
        label.textColor = Theme.primaryText
        needsLayout = true
    }

    override var fittingSize: NSSize {
        let size = label.intrinsicContentSize
        return NSSize(width: ceil(size.width) + 20, height: ceil(size.height) + 8)
    }

    override func layout() {
        super.layout()
        let height = ceil(label.intrinsicContentSize.height)
        label.frame = NSRect(x: 10, y: ((bounds.height - height) / 2).rounded(), width: bounds.width - 20, height: height)
    }

    override func updateLayer() {
        layer?.backgroundColor = Theme.opaqueHUD.cgColor
        layer?.borderColor = Theme.separator.cgColor
        layer?.borderWidth = 1
    }

    override var wantsUpdateLayer: Bool { true }
}

// MARK: - Gallery bar

/// The thumbnail size slider of the Gallery bar: its name ("Thumbnail size"), role, value and
/// range come from the slider itself, also while macOS draws it as a hosted control
/// (A11Y-G130). The slider is the one accessibility element: AppKit would otherwise expose its
/// cell below it as a second, unnamed slider ("AXSlider > AXSlider “”" in the audit).
@MainActor
final class GallerySizeSlider: NSSlider {
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { loc("gallery.bar.size") }
    override func accessibilityValue() -> Any? { NSNumber(value: doubleValue) }
    override func accessibilityMinValue() -> Any? { NSNumber(value: minValue) }
    override func accessibilityMaxValue() -> Any? { NSNumber(value: maxValue) }
    override func accessibilityChildren() -> [Any]? { [] }
    nonisolated override func accessibilityHitTest(_ point: NSPoint) -> Any? { self }
    override func accessibilityPerformIncrement() -> Bool { step(by: 1) }
    override func accessibilityPerformDecrement() -> Bool { step(by: -1) }

    /// One twentieth of the range per VoiceOver step (16 pt between 80 and 400 pt), sent like a
    /// drag of the knob.
    private func step(by direction: Double) -> Bool {
        let value = min(max(doubleValue + direction * (maxValue - minValue) / 20, minValue), maxValue)
        guard value != doubleValue else { return false }
        doubleValue = value
        sendAction(action, to: target)
        NSAccessibility.post(element: self, notification: .valueChanged)
        return true
    }
}

/// The Collection pull-down of the Gallery bar: one named menu button for VoiceOver, also while
/// macOS draws it as a hosted control; its cell is not a second, unnamed menu button below it
/// (A11Y-G130). Its name is the title it shows ("All Collections" or the chosen collection), so
/// Voice Control users can say what they see (label in name, A11Y-G060); "Collection" is its help.
@MainActor
final class GalleryCollectionButton: NSPopUpButton {
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menuButton }
    override func accessibilityLabel() -> String? { numberOfItems > 0 ? itemTitle(at: 0) : title }
    override func accessibilityHelp() -> String? { loc("gallery.bar.collection") }
    /// No value: the name already is the chosen collection.
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityChildren() -> [Any]? { [] }
    nonisolated override func accessibilityHitTest(_ point: NSPoint) -> Any? { self }
    override func accessibilityPerformPress() -> Bool {
        performClick(nil)
        return true
    }
    override func accessibilityPerformShowMenu() -> Bool { accessibilityPerformPress() }
}

/// The bar above the Gallery (PANE-058, PANE-061, D-49): the Collection pull-down ("All
/// Collections", one entry per collection folder, "Manage Collection…") and the thumbnail size
/// slider between a small and a large photo symbol, which the Gallery always shows.
///
/// Both controls keep a hit target of ``controlHeight`` points, above
/// ``Metrics/minimumHitTarget`` (A11Y-G130, A11Y-G066); the pull-down is as wide as its title
/// needs and carries the title as tooltip when the bar is too narrow for it (German
/// „Alle Sammlungen“).
@MainActor
final class GalleryBarView: NSView {
    /// The collection pull-down.
    let collectionButton = GalleryCollectionButton(frame: .zero, pullsDown: true)
    /// The size slider (80–400 pt).
    let slider = GallerySizeSlider(value: 180, minValue: GalleryModel.thumbnailSizes.lowerBound, maxValue: GalleryModel.thumbnailSizes.upperBound,
                                   target: nil, action: nil)
    private let smallSymbol = NSImageView()
    private let largeSymbol = NSImageView()
    private var palette = Theme.Palette()
    /// A collection was chosen (`nil` = All Collections).
    var onChooseCollection: (@MainActor (GalleryCollectionFolder?) -> Void)?
    /// Manage Collection… was chosen.
    var onManageCollection: (@MainActor () -> Void)?
    /// The slider moved.
    var onSize: (@MainActor (Double) -> Void)?
    private var folders: [GalleryCollectionFolder] = []

    /// The horizontal padding.
    static let padding: CGFloat = 12
    /// The height of the pull-down's and the slider's hit targets (the regular control height).
    static let controlHeight: CGFloat = max(24, Metrics.minimumHitTarget)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        collectionButton.bezelStyle = .push
        collectionButton.isBordered = false
        collectionButton.controlSize = .regular
        collectionButton.setAccessibilityIdentifier("gallery.collection")
        (collectionButton.cell as? NSPopUpButtonCell)?.lineBreakMode = .byTruncatingTail
        slider.controlSize = .regular
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(sliderMoved(_:))
        slider.setAccessibilityLabel(loc("gallery.bar.size"))
        slider.setAccessibilityIdentifier("gallery.size")
        for (view, name) in [(smallSymbol, "photo"), (largeSymbol, "photo")] {
            view.image = SymbolCatalog.image(name, pointSize: name == "photo" && view === smallSymbol ? 10 : 15, weight: .regular)
            view.contentTintColor = NSColor.secondaryLabelColor
            view.imageScaling = .scaleNone
            view.setAccessibilityElement(false)
            addSubview(view)
        }
        addSubview(collectionButton)
        addSubview(slider)
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel(loc("gallery.bar.label"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    /// Shows the collection and the size.
    func configure(folders: [GalleryCollectionFolder], selected: GalleryCollectionFolder?, size: Double, typography: Typography, palette: Theme.Palette) {
        self.folders = folders
        self.palette = palette
        let menu = NSMenu()
        let title = selected?.name ?? GalleryModel.allCollectionsTitle
        // The first item of a pull-down is its title.
        menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let all = NSMenuItem(title: GalleryModel.allCollectionsTitle, action: #selector(chooseCollection(_:)), keyEquivalent: "")
        all.target = self
        all.tag = -1
        all.state = selected == nil ? .on : .off
        menu.addItem(all)
        for (index, folder) in folders.enumerated() {
            let item = NSMenuItem(title: folder.name, action: #selector(chooseCollection(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = folder == selected ? .on : .off
            item.setVisibleImage(SymbolCatalog.image("folder", pointSize: 13))
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let manage = NSMenuItem(title: GalleryModel.manageCollectionTitle, action: #selector(manageCollection(_:)), keyEquivalent: "")
        manage.target = self
        menu.addItem(manage)
        collectionButton.menu = menu
        collectionButton.font = typography.font(.secondary)
        collectionTitle = title
        slider.doubleValue = size
        slider.setAccessibilityValueDescription(loc("gallery.bar.size.value \(Int(size.rounded()))"))
        needsLayout = true
        needsDisplay = true
    }

    /// The title the pull-down shows.
    private var collectionTitle = ""

    /// The height of the bar: the controls' hit targets plus a margin.
    var preferredHeight: CGFloat { max(30, max(Self.controlHeight, ceil(collectionButton.intrinsicContentSize.height)) + 8) }

    /// The width the pull-down needs for its title and arrow (the cell's measure; the intrinsic
    /// size rounds and can be too narrow, which clipped „Alle Sammlungen“).
    var collectionButtonNeededWidth: CGFloat {
        let cellWidth = collectionButton.cell.map { $0.cellSize(forBounds: NSRect(x: 0, y: 0, width: 10_000, height: 100)).width } ?? 0
        return ceil(max(cellWidth, collectionButton.intrinsicContentSize.width)) + 8
    }

    /// Whether the pull-down's title is cut off (its tooltip then shows it).
    private(set) var isCollectionTitleTruncated = false

    @objc private func chooseCollection(_ sender: NSMenuItem) {
        onChooseCollection?(folders.indices.contains(sender.tag) ? folders[sender.tag] : nil)
    }

    @objc private func manageCollection(_ sender: Any?) {
        onManageCollection?()
    }

    @objc private func sliderMoved(_ sender: NSSlider) {
        onSize?(sender.doubleValue)
    }

    override func layout() {
        super.layout()
        let height = bounds.height
        let sliderWidth: CGFloat = min(140, max(60, bounds.width / 4))
        let largeSide: CGFloat = 18, smallSide: CGFloat = 12
        largeSymbol.frame = NSRect(x: bounds.width - Self.padding - largeSide, y: ((height - largeSide) / 2).rounded(), width: largeSide, height: largeSide)
        let sliderHeight = max(Self.controlHeight, ceil(slider.intrinsicContentSize.height))
        slider.frame = NSRect(x: largeSymbol.frame.minX - 6 - sliderWidth, y: ((height - sliderHeight) / 2).rounded(), width: sliderWidth, height: sliderHeight)
        smallSymbol.frame = NSRect(x: slider.frame.minX - 6 - smallSide, y: ((height - smallSide) / 2).rounded(), width: smallSide, height: smallSide)
        // The pull-down takes what its title needs, up to the space left of the slider.
        let buttonHeight = max(Self.controlHeight, ceil(collectionButton.intrinsicContentSize.height))
        let available = max(0, smallSymbol.frame.minX - 12 - (Self.padding - 4))
        let needed = collectionButtonNeededWidth
        collectionButton.frame = NSRect(x: Self.padding - 4, y: ((height - buttonHeight) / 2).rounded(), width: min(needed, available), height: buttonHeight)
        isCollectionTitleTruncated = needed > available
        collectionButton.toolTip = isCollectionTitleTruncated ? collectionTitle : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.contentBackground.setFill()
        bounds.fill()
        palette.separator.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }

    override func accessibilityChildren() -> [Any]? { [collectionButton, slider] }
}
