import Foundation

extension WindowPlacer {
    /// A display as the placer sees it (TABS-G2): a `Sendable` copy of the `NSScreen` values that
    /// placement needs, in global AppKit coordinates (origin at the bottom left of the primary
    /// display). `DisplayMonitor` (ExplorerSystem) publishes them; tests inject fixtures.
    public struct ScreenSnapshot: Hashable, Codable, Sendable {
        /// Insets of the unobscured area (the notch on MacBook displays).
        public struct Insets: Hashable, Codable, Sendable {
            /// Insets in points.
            public var top: Double
            /// The left inset in points.
            public var left: Double
            /// The bottom inset in points.
            public var bottom: Double
            /// The right inset in points.
            public var right: Double

            /// Insets.
            public init(top: Double = 0, left: Double = 0, bottom: Double = 0, right: Double = 0) {
                self.top = top
                self.left = left
                self.bottom = bottom
                self.right = right
            }

            /// No insets.
            public static let zero = Insets()
        }

        /// The display UUID (`CGDisplayCreateUUIDFromDisplayID`); a `CGDirectDisplayID` is never
        /// stored because it changes across restarts.
        public var uuid: String
        /// `NSScreen.localizedName`, the secondary key.
        public var name: String
        /// The display frame.
        public var frame: Rect
        /// The frame without the menu bar and the Dock.
        public var visibleFrame: Rect
        /// `NSScreen.safeAreaInsets` (the notch).
        public var safeAreaInsets: Insets
        /// The backing scale factor (pixels per point).
        public var backingScale: Double
        /// The screen with the menu bar (`NSScreen.screens.first`).
        public var isPrimary: Bool

        /// A display snapshot; the visible frame defaults to the frame.
        public init(
            uuid: String,
            name: String,
            frame: Rect,
            visibleFrame: Rect? = nil,
            safeAreaInsets: Insets = .zero,
            backingScale: Double = 2,
            isPrimary: Bool = false
        ) {
            self.uuid = uuid
            self.name = name
            self.frame = frame
            self.visibleFrame = visibleFrame ?? frame
            self.safeAreaInsets = safeAreaInsets
            self.backingScale = backingScale > 0 && backingScale.isFinite ? backingScale : 1
            self.isPrimary = isPrimary
        }

        /// The size in pixels.
        public var pixelSize: Size {
            Size(width: (frame.width * backingScale).rounded(), height: (frame.height * backingScale).rounded())
        }

        /// The highest point a window's title band may reach: below the menu bar (the visible
        /// frame) and below the notch.
        public var usableTop: Double {
            min(visibleFrame.maxY, frame.maxY - safeAreaInsets.top)
        }
    }
}

/// A window frame stored relative to the display it was on (TABS-G1), never as raw global
/// coordinates, so a change of the primary display cannot push restored windows off-screen.
///
/// The frame is anchored at the top-left corner of the display's visible frame (below the menu
/// bar and the notch), so the tab strip and traffic lights stay reachable. On apply:
/// `origin.x = visibleFrame.minX + offset.x`, `origin.y = visibleFrame.maxY − offset.y − height`.
/// Corrupt values (NaN, ∞, negative or zero sizes, sizes ≥ 100,000 pt) are rejected on decode.
public struct PlacementRecord: Hashable, Sendable {
    /// The geometry types of the placer.
    public typealias Rect = WindowPlacer.Rect
    /// A point of the placer.
    public typealias Point = WindowPlacer.Point
    /// A size of the placer.
    public typealias Size = WindowPlacer.Size

    /// A frame relative to the top-left corner of the visible frame (pre-zoom and pre-full-screen
    /// frames use the same anchoring).
    public struct RelativeFrame: Hashable, Codable, Sendable {
        /// The offset of the window's top-left corner from the visible frame's top-left corner.
        public var topLeftOffset: Point
        /// The window size.
        public var size: Size

        /// A relative frame.
        public init(topLeftOffset: Point, size: Size) {
            self.topLeftOffset = topLeftOffset
            self.size = size
        }

        /// The frame of `frame` relative to `visibleFrame`.
        public init(frame: Rect, visibleFrame: Rect) {
            topLeftOffset = Point(x: frame.minX - visibleFrame.minX, y: visibleFrame.maxY - frame.maxY)
            size = frame.size
        }

        /// The global frame on a display with `visibleFrame`.
        public func frame(in visibleFrame: Rect) -> Rect {
            Rect(
                x: visibleFrame.minX + topLeftOffset.x,
                y: visibleFrame.maxY - topLeftOffset.y - size.height,
                width: size.width,
                height: size.height
            )
        }

        /// Whether all values are finite and the size is positive and below 100,000 pt.
        public var isValid: Bool {
            PlacementRecord.isValidSize(size) && topLeftOffset.x.isFinite && topLeftOffset.y.isFinite
                && abs(topLeftOffset.x) < PlacementRecord.maximumDimension && abs(topLeftOffset.y) < PlacementRecord.maximumDimension
        }
    }

    /// The largest accepted dimension in points.
    public static let maximumDimension: Double = 100_000

    /// The display UUID (never a `CGDirectDisplayID`).
    public var displayUUID: String
    /// `NSScreen.localizedName`, the secondary key.
    public var displayName: String
    /// The display's pixel size (to find a display with the same name and pixel size, TABS-G2).
    public var displayPixelSize: Size?
    /// The offset of the window's top-left corner from the top-left corner of the visible frame.
    public var topLeftOffset: Point
    /// The window size.
    public var size: Size
    /// The visible frame size when the record was saved (to scale the offset on another display).
    public var visibleFrameSizeAtSave: Size
    /// The backing scale factor of the display when the record was saved.
    public var backingScale: Double
    /// The window was zoomed (it is zoomed again after placement).
    public var isZoomed: Bool
    /// The user frame before zooming (TABS-G7).
    public var userFrameBeforeZoom: RelativeFrame?
    /// The window was in full screen.
    public var isFullScreen: Bool
    /// The normal frame captured when entering full screen (TABS-G7).
    public var frameBeforeFullScreen: RelativeFrame?
    /// The window was minimized.
    public var isMiniaturized: Bool

    /// A record; the display pixel size, the flags and the saved frames are optional.
    public init(
        displayUUID: String,
        displayName: String,
        displayPixelSize: Size? = nil,
        topLeftOffset: Point,
        size: Size,
        visibleFrameSizeAtSave: Size,
        backingScale: Double = 2,
        isZoomed: Bool = false,
        userFrameBeforeZoom: RelativeFrame? = nil,
        isFullScreen: Bool = false,
        frameBeforeFullScreen: RelativeFrame? = nil,
        isMiniaturized: Bool = false
    ) {
        self.displayUUID = displayUUID
        self.displayName = displayName
        self.displayPixelSize = displayPixelSize
        self.topLeftOffset = topLeftOffset
        self.size = size
        self.visibleFrameSizeAtSave = visibleFrameSizeAtSave
        self.backingScale = backingScale
        self.isZoomed = isZoomed
        self.userFrameBeforeZoom = userFrameBeforeZoom
        self.isFullScreen = isFullScreen
        self.frameBeforeFullScreen = frameBeforeFullScreen
        self.isMiniaturized = isMiniaturized
    }

    /// A record of a window frame on `screen`.
    public init(
        frame: Rect,
        on screen: WindowPlacer.ScreenSnapshot,
        isZoomed: Bool = false,
        userFrameBeforeZoom: Rect? = nil,
        isFullScreen: Bool = false,
        frameBeforeFullScreen: Rect? = nil,
        isMiniaturized: Bool = false
    ) {
        let relative = RelativeFrame(frame: frame, visibleFrame: screen.visibleFrame)
        self.init(
            displayUUID: screen.uuid,
            displayName: screen.name,
            displayPixelSize: screen.pixelSize,
            topLeftOffset: relative.topLeftOffset,
            size: relative.size,
            visibleFrameSizeAtSave: screen.visibleFrame.size,
            backingScale: screen.backingScale,
            isZoomed: isZoomed,
            userFrameBeforeZoom: userFrameBeforeZoom.map { RelativeFrame(frame: $0, visibleFrame: screen.visibleFrame) },
            isFullScreen: isFullScreen,
            frameBeforeFullScreen: frameBeforeFullScreen.map { RelativeFrame(frame: $0, visibleFrame: screen.visibleFrame) },
            isMiniaturized: isMiniaturized
        )
    }

    /// The saved frame applied literally on `screen` (same offset, same size).
    public func frame(on screen: WindowPlacer.ScreenSnapshot) -> Rect {
        RelativeFrame(topLeftOffset: topLeftOffset, size: size).frame(in: screen.visibleFrame)
    }

    /// The frame the window gets before zooming or entering full screen again: the user frame
    /// (pre-zoom, pre-full-screen), else the saved frame.
    public var userFrame: RelativeFrame {
        if isFullScreen, let frame = frameBeforeFullScreen, frame.isValid { return frame }
        if isZoomed, let frame = userFrameBeforeZoom, frame.isValid { return frame }
        return RelativeFrame(topLeftOffset: topLeftOffset, size: size)
    }

    static func isValidSize(_ size: Size) -> Bool {
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
            && size.width < maximumDimension && size.height < maximumDimension
    }

    /// Whether every value is finite and in range (TABS-G1).
    public var isValid: Bool {
        !displayUUID.isEmpty && Self.isValidSize(size) && Self.isValidSize(visibleFrameSizeAtSave)
            && topLeftOffset.x.isFinite && topLeftOffset.y.isFinite
            && abs(topLeftOffset.x) < Self.maximumDimension && abs(topLeftOffset.y) < Self.maximumDimension
            && backingScale.isFinite && backingScale > 0
            && (userFrameBeforeZoom?.isValid ?? true) && (frameBeforeFullScreen?.isValid ?? true)
    }
}

extension PlacementRecord: Codable {
    private enum CodingKeys: String, CodingKey {
        case displayUUID, displayName, displayPixelSize, topLeftOffset, size, visibleFrameSizeAtSave, backingScale,
             isZoomed, userFrameBeforeZoom, isFullScreen, frameBeforeFullScreen, isMiniaturized
    }

    /// Decodes and validates; corrupt records throw, so containers that decode placements
    /// tolerantly drop them and the default placement is used.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            displayUUID: try c.decode(String.self, forKey: .displayUUID),
            displayName: try c.decodeIfPresent(String.self, forKey: .displayName) ?? "",
            displayPixelSize: try c.decodeIfPresent(Size.self, forKey: .displayPixelSize),
            topLeftOffset: try c.decode(Point.self, forKey: .topLeftOffset),
            size: try c.decode(Size.self, forKey: .size),
            visibleFrameSizeAtSave: try c.decode(Size.self, forKey: .visibleFrameSizeAtSave),
            backingScale: try c.decodeIfPresent(Double.self, forKey: .backingScale) ?? 2,
            isZoomed: try c.decodeIfPresent(Bool.self, forKey: .isZoomed) ?? false,
            userFrameBeforeZoom: try c.decodeIfPresent(RelativeFrame.self, forKey: .userFrameBeforeZoom),
            isFullScreen: try c.decodeIfPresent(Bool.self, forKey: .isFullScreen) ?? false,
            frameBeforeFullScreen: try c.decodeIfPresent(RelativeFrame.self, forKey: .frameBeforeFullScreen),
            isMiniaturized: try c.decodeIfPresent(Bool.self, forKey: .isMiniaturized) ?? false
        )
        guard isValid else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid window placement"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(displayUUID, forKey: .displayUUID)
        try c.encode(displayName, forKey: .displayName)
        try c.encodeIfPresent(displayPixelSize, forKey: .displayPixelSize)
        try c.encode(topLeftOffset, forKey: .topLeftOffset)
        try c.encode(size, forKey: .size)
        try c.encode(visibleFrameSizeAtSave, forKey: .visibleFrameSizeAtSave)
        try c.encode(backingScale, forKey: .backingScale)
        try c.encode(isZoomed, forKey: .isZoomed)
        try c.encodeIfPresent(userFrameBeforeZoom, forKey: .userFrameBeforeZoom)
        try c.encode(isFullScreen, forKey: .isFullScreen)
        try c.encodeIfPresent(frameBeforeFullScreen, forKey: .frameBeforeFullScreen)
        try c.encode(isMiniaturized, forKey: .isMiniaturized)
    }
}
