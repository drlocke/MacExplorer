import Foundation

/// Window placement across displays: applies stored records, rescues off-screen windows and
/// enforces the reachable-window invariant (TABS-G2, TAB-053, TABS-G7). Pure: the app target
/// supplies `ScreenSnapshot`s and applies the returned frames before showing the window.
///
/// **Invariant.** (a) The title band (the top 38 pt with the traffic lights and the tab strip)
/// lies vertically inside one screen's visible frame, never under the menu bar or the notch and
/// never below the Dock; (b) at least `min(width, max(160 pt, width / 3))` of that band is
/// horizontally on that screen; (c) width and height are finite, at least `minSize` (or the
/// whole visible frame when `minSize` exceeds it) and pixel-aligned.
///
/// With "Displays have separate Spaces" off (`NSScreen.screensHaveSeparateSpaces == false`,
/// TABS-G8) a window may straddle displays: (b) then counts the band's horizontal part on the
/// union of every display's visible frame, while (a) still requires the band to sit vertically on
/// one display. Every entry point takes `screensHaveSeparateSpaces` (default `true`, the macOS
/// default); the app passes the system value.
public enum WindowPlacer {
    /// The height of the title band that must stay reachable.
    public static let titleBandHeight: Double = 38
    /// The minimum horizontally visible part of the title band.
    public static let minimumVisibleBandWidth: Double = 160
    /// The first-run window size (TAB-053).
    public static let defaultSize = Size(width: 1100, height: 700)
    /// The cascade step for coinciding frames (TAB-053, TAB-081).
    public static let cascadeOffset: Double = 20

    /// Why a window is placed.
    public enum Purpose: Hashable, Sendable {
        /// A new window: without its display, it opens on the key window's screen, else the
        /// screen under the pointer.
        case newWindow(keyWindowScreenUUID: String?, pointerScreenUUID: String?)
        /// A restored window: without its display, it opens on the primary screen.
        case sessionRestore
    }

    /// The result of placing a window.
    public struct Placement: Hashable, Sendable {
        /// The frame to set before the window is shown.
        public var frame: Rect
        /// The display the window was placed on.
        public var screenUUID: String
        /// Zoom after showing (the frame is the user frame, TABS-G7).
        public var isZoomed: Bool
        /// Enter full screen after showing.
        public var isFullScreen: Bool
        /// Minimize after showing.
        public var isMiniaturized: Bool
        /// The saved frame was kept unchanged (matching arrangement, invariant satisfied).
        public var keptSavedFrame: Bool
    }

    // MARK: Placement

    /// Places a window from its record (or with the defaults when there is none).
    ///
    /// - Parameters:
    ///   - record: the stored record for the current arrangement (after the TABS-G3 lookup).
    ///   - arrangementMatches: the record belongs to exactly the current display arrangement; then
    ///     a saved frame that satisfies the invariant is kept even when it is half off-screen.
    ///   - existingFrames: frames of open windows; a coinciding new window is cascaded.
    ///   - keyWindowFrame: the key window's frame, the cascade origin.
    ///   - screensHaveSeparateSpaces: `NSScreen.screensHaveSeparateSpaces`; when `false` a kept
    ///     saved frame may straddle displays (TABS-G8).
    public static func place(
        record: PlacementRecord?,
        screens: [ScreenSnapshot],
        minSize: Size,
        purpose: Purpose,
        arrangementMatches: Bool = false,
        existingFrames: [Rect] = [],
        keyWindowFrame: Rect? = nil,
        screensHaveSeparateSpaces: Bool = true
    ) -> Placement {
        guard let fallbackScreen = primaryScreen(in: screens) else {
            let size = sanitizedMinSize(minSize, maximum: defaultSize)
            return Placement(frame: Rect(origin: .zero, size: Size(width: max(defaultSize.width, size.width), height: max(defaultSize.height, size.height))),
                             screenUUID: "", isZoomed: false, isFullScreen: false, isMiniaturized: false, keptSavedFrame: false)
        }
        guard let record, record.isValid else {
            let screen = defaultScreen(for: purpose, screens: screens) ?? fallbackScreen
            var frame = centered(size: defaultSize, on: screen, minSize: minSize)
            if case .newWindow = purpose { frame = cascade(frame, existingFrames: existingFrames, keyWindowFrame: keyWindowFrame, screens: screens, minSize: minSize) }
            return Placement(frame: frame, screenUUID: screen.uuid, isZoomed: false, isFullScreen: false, isMiniaturized: false, keptSavedFrame: false)
        }

        let screen = targetScreen(for: record, screens: screens, purpose: purpose) ?? fallbackScreen
        let sameDisplay = screen.uuid == record.displayUUID
        let relative = record.userFrame
        var frame: Rect
        if sameDisplay {
            frame = relative.frame(in: screen.visibleFrame)
        } else {
            // Another display: keep the size (shrunk to fit), scale the offset proportionally.
            let saved = record.visibleFrameSizeAtSave
            let sx = saved.width > 0 ? screen.visibleFrame.width / saved.width : 1
            let sy = saved.height > 0 ? screen.visibleFrame.height / saved.height : 1
            let offset = Point(x: relative.topLeftOffset.x * sx, y: relative.topLeftOffset.y * sy)
            frame = PlacementRecord.RelativeFrame(topLeftOffset: offset, size: relative.size).frame(in: screen.visibleFrame)
        }
        frame = aligned(frame, scale: screen.backingScale)
        var kept = false
        if arrangementMatches, sameDisplay,
           satisfiesInvariant(frame, screens: screens, minSize: minSize, screensHaveSeparateSpaces: screensHaveSeparateSpaces) {
            kept = true
        } else {
            frame = fit(frame, on: screen, minSize: minSize)
        }
        if case .newWindow = purpose {
            let cascaded = cascade(frame, existingFrames: existingFrames, keyWindowFrame: keyWindowFrame, screens: screens, minSize: minSize)
            if cascaded != frame {
                frame = cascaded
                kept = false
            }
        }
        return Placement(
            frame: frame,
            screenUUID: screen.uuid,
            isZoomed: record.isZoomed,
            isFullScreen: record.isFullScreen,
            isMiniaturized: record.isMiniaturized,
            keptSavedFrame: kept
        )
    }

    /// The screen a record's window goes to (TABS-G2 rule 1): the recorded display; else a
    /// display with the same name and pixel size; else the key window's screen or the screen
    /// under the pointer (new windows) or the primary screen (session restore).
    public static func targetScreen(for record: PlacementRecord?, screens: [ScreenSnapshot], purpose: Purpose) -> ScreenSnapshot? {
        if let record {
            if let exact = screens.first(where: { $0.uuid == record.displayUUID }) { return exact }
            if let twin = screens.first(where: { $0.name == record.displayName && pixelSizeMatches($0, record) }) { return twin }
        }
        return defaultScreen(for: purpose, screens: screens) ?? primaryScreen(in: screens)
    }

    private static func pixelSizeMatches(_ screen: ScreenSnapshot, _ record: PlacementRecord) -> Bool {
        if let pixels = record.displayPixelSize { return screen.pixelSize == pixels }
        let saved = record.visibleFrameSizeAtSave
        return abs(screen.visibleFrame.width - saved.width) < 1 && abs(screen.visibleFrame.height - saved.height) < 60
    }

    private static func defaultScreen(for purpose: Purpose, screens: [ScreenSnapshot]) -> ScreenSnapshot? {
        switch purpose {
        case .newWindow(let key, let pointer):
            if let key, let screen = screens.first(where: { $0.uuid == key }) { return screen }
            if let pointer, let screen = screens.first(where: { $0.uuid == pointer }) { return screen }
            return primaryScreen(in: screens)
        case .sessionRestore:
            return primaryScreen(in: screens)
        }
    }

    /// The primary screen (the one with the menu bar), else the first.
    public static func primaryScreen(in screens: [ScreenSnapshot]) -> ScreenSnapshot? {
        screens.first(where: \.isPrimary) ?? screens.first
    }

    // MARK: Invariant

    /// The title band of a frame.
    public static func titleBand(of frame: Rect) -> Rect {
        Rect(x: frame.minX, y: frame.maxY - titleBandHeight, width: frame.width, height: min(titleBandHeight, frame.height))
    }

    /// The part of the title band that must be horizontally on screen.
    public static func requiredVisibleBandWidth(forWindowWidth width: Double) -> Double {
        min(width, max(minimumVisibleBandWidth, width / 3))
    }

    /// Whether `frame` satisfies the reachable-window invariant on one of `screens`. With
    /// `screensHaveSeparateSpaces` off, rule (b) counts the band's part on every display
    /// (``horizontalCoverage(of:screens:)``) instead of the part on the band's own display.
    public static func satisfiesInvariant(_ frame: Rect, screens: [ScreenSnapshot], minSize: Size, screensHaveSeparateSpaces: Bool = true) -> Bool {
        guard frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite,
              frame.width > 0, frame.height > 0 else { return false }
        let band = titleBand(of: frame)
        let required = requiredVisibleBandWidth(forWindowWidth: frame.width)
        let spanningCoverage = screensHaveSeparateSpaces ? 0 : horizontalCoverage(of: band, screens: screens)
        return screens.contains { screen in
            let visible = screen.visibleFrame
            let tolerance = 1 / screen.backingScale
            guard band.maxY <= screen.usableTop + tolerance, band.minY >= visible.minY - tolerance else { return false }
            let overlap = screensHaveSeparateSpaces ? min(band.maxX, visible.maxX) - max(band.minX, visible.minX) : spanningCoverage
            guard overlap + tolerance >= required else { return false }
            let minimum = effectiveMinSize(minSize, on: screen)
            guard frame.width + tolerance >= minimum.width, frame.height + tolerance >= minimum.height else { return false }
            return isAligned(frame, scale: screen.backingScale)
        }
    }

    /// The horizontal length of `band` that lies on some display when displays share one Space
    /// (TABS-G8): the union of the band's horizontal overlaps with the visible frames of the
    /// displays whose visible frame reaches the band's height. Gaps between displays and parts
    /// beyond the outer edges do not count.
    public static func horizontalCoverage(of band: Rect, screens: [ScreenSnapshot]) -> Double {
        var intervals: [(Double, Double)] = []
        for screen in screens {
            let visible = screen.visibleFrame
            guard visible.minY < band.maxY, visible.maxY > band.minY else { continue }
            let start = max(band.minX, visible.minX), end = min(band.maxX, visible.maxX)
            if end > start { intervals.append((start, end)) }
        }
        intervals.sort { $0.0 < $1.0 }
        var total = 0.0
        var current: (Double, Double)?
        for interval in intervals {
            if let open = current, interval.0 <= open.1 {
                current = (open.0, max(open.1, interval.1))
            } else {
                if let open = current { total += open.1 - open.0 }
                current = interval
            }
        }
        if let open = current { total += open.1 - open.0 }
        return total
    }

    // MARK: Clamping

    /// Moves (and if necessary grows to `minSize`) a frame so that it satisfies the invariant,
    /// changing it as little as possible. Used by `constrainFrameRect(_:to:)` and after display
    /// changes, wake and de-miniaturizing. With `screensHaveSeparateSpaces` off, a window that
    /// straddles displays keeps its horizontal position and width whenever the band is on screen
    /// across the displays (TABS-G8); only its vertical position is corrected.
    public static func clamp(_ frame: Rect, screens: [ScreenSnapshot], minSize: Size, screensHaveSeparateSpaces: Bool = true) -> Rect {
        guard let fallback = primaryScreen(in: screens) else { return frame }
        guard frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite,
              frame.width > 0, frame.height > 0,
              frame.width < PlacementRecord.maximumDimension, frame.height < PlacementRecord.maximumDimension else {
            return centered(size: defaultSize, on: fallback, minSize: minSize)
        }
        if satisfiesInvariant(frame, screens: screens, minSize: minSize, screensHaveSeparateSpaces: screensHaveSeparateSpaces) { return frame }
        let screen = bestScreen(for: frame, screens: screens) ?? fallback
        let visible = screen.visibleFrame
        let minimum = effectiveMinSize(minSize, on: screen)
        var result = frame
        result.size.width = max(result.width, minimum.width)
        result.size.height = max(result.height, minimum.height)
        if !screensHaveSeparateSpaces {
            // Displays share one Space: keep a straddling window's horizontal placement when its
            // band is on screen across the displays once it sits on the display vertically.
            var spanning = result
            spanning.origin.y = verticallyClampedTop(spanning, on: screen) - spanning.height
            spanning = alignedInside(spanning, screen: screen)
            if satisfiesInvariant(spanning, screens: screens, minSize: minSize, screensHaveSeparateSpaces: false) { return spanning }
        }
        // A band wider than three screens could never show a third of itself: cap the width.
        if requiredVisibleBandWidth(forWindowWidth: result.width) > visible.width {
            result.size.width = max(min(result.width, visible.width * 2.5), minimum.width)
        }
        result.origin.y = verticallyClampedTop(result, on: screen) - result.height
        let required = requiredVisibleBandWidth(forWindowWidth: result.width)
        let minX = visible.minX + required - result.width
        let maxX = visible.maxX - required
        result.origin.x = min(max(result.minX, minX), maxX)
        return alignedInside(result, screen: screen)
    }

    /// Fits a frame fully inside the screen's visible frame: shrunk to it (never below `minSize`,
    /// or the whole visible frame when `minSize` exceeds it) and moved inside.
    public static func fit(_ frame: Rect, on screen: ScreenSnapshot, minSize: Size) -> Rect {
        let visible = usableVisibleFrame(of: screen)
        let minimum = effectiveMinSize(minSize, on: screen)
        var size = Size(width: frame.width.isFinite ? frame.width : defaultSize.width, height: frame.height.isFinite ? frame.height : defaultSize.height)
        size.width = min(max(size.width, minimum.width), visible.width)
        size.height = min(max(size.height, minimum.height), visible.height)
        var origin = Point(x: frame.minX.isFinite ? frame.minX : visible.minX, y: frame.minY.isFinite ? frame.minY : visible.minY)
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)
        return alignedInside(Rect(origin: origin, size: size), screen: screen)
    }

    /// A frame of `size` centred in the screen's visible frame (fitted).
    public static func centered(size: Size, on screen: ScreenSnapshot, minSize: Size) -> Rect {
        let visible = usableVisibleFrame(of: screen)
        let frame = Rect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2, width: size.width, height: size.height)
        return fit(frame, on: screen, minSize: minSize)
    }

    /// Offsets a new window by 20 pt down and right from the key window (or the frame it
    /// coincides with) until it coincides with no open window; the result is fitted on screen.
    public static func cascade(_ frame: Rect, existingFrames: [Rect], keyWindowFrame: Rect?, screens: [ScreenSnapshot], minSize: Size) -> Rect {
        guard existingFrames.contains(where: { coincides($0, frame) }) else { return frame }
        let screen = bestScreen(for: frame, screens: screens) ?? primaryScreen(in: screens)
        var result = keyWindowFrame.map { Rect(origin: $0.origin, size: frame.size) } ?? frame
        for _ in 0..<64 {
            result.origin.x += cascadeOffset
            result.origin.y -= cascadeOffset
            if let screen {
                let visible = usableVisibleFrame(of: screen)
                if result.maxX > visible.maxX || result.minY < visible.minY {
                    // Wrap to the top-left corner of the visible frame, like AppKit's cascading.
                    result.origin = Point(x: visible.minX, y: visible.maxY - result.height)
                }
                result = fit(result, on: screen, minSize: minSize)
            }
            if !existingFrames.contains(where: { coincides($0, result) }) { break }
        }
        return result
    }

    /// Whether two frames coincide (every edge within 2 pt).
    public static func coincides(_ a: Rect, _ b: Rect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.maxY - b.maxY) <= 2 && abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
    }

    // MARK: Helpers

    /// The top edge that puts the title band of `frame` vertically inside the screen's visible
    /// frame (below the menu bar and the notch, above the Dock), as close to the current one as
    /// possible.
    private static func verticallyClampedTop(_ frame: Rect, on screen: ScreenSnapshot) -> Double {
        min(max(frame.maxY, screen.visibleFrame.minY + min(titleBandHeight, frame.height)), screen.usableTop)
    }

    private static func usableVisibleFrame(of screen: ScreenSnapshot) -> Rect {
        var visible = screen.visibleFrame
        let top = screen.usableTop
        if top < visible.maxY { visible.size.height = max(top - visible.minY, 0) }
        return visible
    }

    private static func sanitizedMinSize(_ minSize: Size, maximum: Size) -> Size {
        Size(
            width: minSize.width.isFinite ? max(minSize.width, 0) : 0,
            height: minSize.height.isFinite ? max(minSize.height, 0) : 0
        )
    }

    /// `minSize`, or the visible frame when `minSize` exceeds it (TABS-G2 rule 2).
    static func effectiveMinSize(_ minSize: Size, on screen: ScreenSnapshot) -> Size {
        let visible = usableVisibleFrame(of: screen)
        let sanitized = sanitizedMinSize(minSize, maximum: visible.size)
        return Size(width: min(sanitized.width, visible.width), height: min(sanitized.height, visible.height))
    }

    private static func bestScreen(for frame: Rect, screens: [ScreenSnapshot]) -> ScreenSnapshot? {
        let band = titleBand(of: frame)
        let center = Point(x: band.midX, y: band.midY)
        if let containing = screens.first(where: { $0.visibleFrame.contains(center) }) { return containing }
        let intersecting = screens
            .compactMap { screen in screen.frame.intersection(frame).map { (screen, $0) } }
            .max { $0.1.width * $0.1.height < $1.1.width * $1.1.height }
        if let intersecting { return intersecting.0 }
        return screens.min { distance(center, $0.visibleFrame) < distance(center, $1.visibleFrame) }
    }

    private static func distance(_ point: Point, _ rect: Rect) -> Double {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Rounds a frame to the pixel grid of `scale`.
    public static func aligned(_ frame: Rect, scale: Double) -> Rect {
        let scale = scale > 0 && scale.isFinite ? scale : 1
        func round(_ value: Double) -> Double { (value * scale).rounded() / scale }
        let minX = round(frame.minX), minY = round(frame.minY)
        let maxX = round(frame.maxX), maxY = round(frame.maxY)
        return Rect(x: minX, y: minY, width: max(maxX - minX, 1 / scale), height: max(maxY - minY, 1 / scale))
    }

    private static func alignedInside(_ frame: Rect, screen: ScreenSnapshot) -> Rect {
        let scale = screen.backingScale
        var result = aligned(frame, scale: scale)
        // Rounding can push the band a fraction above the usable top; pull it back on the grid.
        let top = (screen.usableTop * scale).rounded(.down) / scale
        if result.maxY > top { result.origin.y -= result.maxY - top }
        return result
    }

    static func isAligned(_ frame: Rect, scale: Double) -> Bool {
        func onGrid(_ value: Double) -> Bool { abs((value * scale) - (value * scale).rounded()) < 0.01 }
        return onGrid(frame.minX) && onGrid(frame.minY) && onGrid(frame.width) && onGrid(frame.height)
    }
}
