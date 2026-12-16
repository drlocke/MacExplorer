import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// Drags of tabs (TAB-016, TAB-017, TAB-018, TAB-082): reordering inside the strip, tearing a
/// tab out into a new window that follows the pointer, merging into another window's strip and
/// the press-and-hold folder-reference drag to other apps.
///
/// The drag is a manual tracking loop (not an `NSDraggingSession`) so the strip animates at
/// display rate and merge detection keeps working while the floating window follows the pointer.
/// The loop feeds the step functions ``begin(tabID:screenPoint:pointInTab:onIcon:time:)``,
/// ``move(to:time:)``, ``finish(at:)`` and ``cancel()``, which tests call directly with scripted
/// pointer positions.
@MainActor
final class TabDragController {
    /// The phase of a drag.
    enum Phase: Equatable {
        /// Pressed, not moved beyond 3 pt.
        case pending
        /// Reordering inside the source strip.
        case reordering
        /// Torn out: the tab's window follows the pointer (a new window, or the source window
        /// itself when it has one tab).
        case detached
        /// A folder-reference drag to other apps took over (TAB-082).
        case proxy
    }

    /// One drag.
    struct Session {
        var tabID: UUID
        var phase: Phase
        var startPoint: NSPoint
        var startTime: TimeInterval
        var pointInTab: NSPoint
        var startedOnIcon: Bool
        var originalIndex: Int
        var sourceWindow: WindowModel
        var lastPoint: NSPoint
        /// The window that follows the pointer.
        weak var floatingWindow: NSWindow?
        /// The source window itself moves (its only tab was dragged).
        var movesSourceWindow: Bool
        var originalFrame: NSRect?
        /// The grab point relative to the floating window's top-left corner.
        var grabOffset: NSPoint
        /// The strip that shows an insertion gap.
        weak var mergeTarget: TabStripView?
        var holdElapsed = false
    }

    unowned let strip: TabStripView
    /// The current drag.
    private(set) var session: Session?
    /// The strips a detached tab can merge into (tests override).
    var mergeCandidates: (NSWindow?) -> [TabStripView] = { TabStripRegistry.mergeCandidates(excluding: $0) }
    /// The window of a window model (the app's controller; tests override).
    var windowForModel: (WindowModel) -> NSWindow? = { ExplorerWindowController.controller(for: $0)?.window }
    /// The press duration on the icon that starts a folder-reference drag (D-67).
    var holdDelay: TimeInterval = 0.5

    init(strip: TabStripView) {
        self.strip = strip
    }

    // MARK: Event loop

    /// Tracks a press on a tab until the mouse goes up; returns whether a drag happened.
    func track(mouseDown event: NSEvent, on tab: TabView) -> Bool {
        guard let window = strip.window else { return false }
        let pointInTab = tab.convert(event.locationInWindow, from: nil)
        begin(tabID: tab.tabID, screenPoint: window.convertPoint(toScreen: event.locationInWindow), pointInTab: pointInTab,
              onIcon: tab.iconFrame.contains(pointInTab), time: event.timestamp)
        var dragged = false
        while let current = session {
            let next = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown], until: Date(timeIntervalSinceNow: 1.0 / 30),
                                       inMode: .eventTracking, dequeue: true)
            guard let next else {
                tick(time: ProcessInfo.processInfo.systemUptime)
                continue
            }
            switch next.type {
            case .leftMouseDragged:
                let point = NSEvent.mouseLocation
                if current.phase == .pending, current.holdElapsed, current.startedOnIcon, distance(point, current.startPoint) > CGFloat(TabStripMetrics.dragThreshold) {
                    startProxyDrag(event: next)
                    session = nil
                    return true
                }
                move(to: point, time: next.timestamp)
                if session?.phase != .pending { dragged = true }
            case .leftMouseUp:
                finish(at: NSEvent.mouseLocation)
            case .keyDown:
                if next.keyCode == ChromeKeyCode.escape { cancel() }
            default:
                break
            }
        }
        return dragged
    }

    // MARK: Steps

    /// A press on a tab.
    func begin(tabID: UUID, screenPoint: NSPoint, pointInTab: NSPoint, onIcon: Bool, time: TimeInterval) {
        let window = strip.windowModel
        let index = window.tabs.firstIndex { $0.id == tabID } ?? 0
        session = Session(tabID: tabID, phase: .pending, startPoint: screenPoint, startTime: time, pointInTab: pointInTab, startedOnIcon: onIcon,
                          originalIndex: index, sourceWindow: window, lastPoint: screenPoint, floatingWindow: nil, movesSourceWindow: false,
                          originalFrame: nil, grabOffset: .zero, mergeTarget: nil)
    }

    /// A timer tick while the button is held: the press-and-hold interval (TAB-082) and
    /// auto-scrolling near an overflowed edge (TAB-016).
    func tick(time: TimeInterval) {
        guard var current = session else { return }
        if current.phase == .pending, !current.holdElapsed, time - current.startTime >= holdDelay {
            current.holdElapsed = true
            session = current
        }
        if current.phase == .reordering, let x = contentX(ofScreenPoint: current.lastPoint) {
            if strip.autoScrollIfNeeded(atContainerX: x) {
                strip.updateReorder(contentX: x - current.pointInTab.x)
            }
        }
    }

    /// The pointer moved (screen coordinates).
    func move(to point: NSPoint, time: TimeInterval) {
        guard var current = session else { return }
        current.lastPoint = point
        session = current
        switch current.phase {
        case .pending:
            guard distance(point, current.startPoint) > CGFloat(TabStripMetrics.dragThreshold) else { return }
            if current.sourceWindow.tabs.count <= 1 {
                detachSourceWindow()
            } else {
                startReorder()
            }
            move(to: point, time: time)
        case .reordering:
            if isOutsideStripVertically(point) {
                tearOut(at: point)
                return
            }
            if let x = contentX(ofScreenPoint: point) { strip.updateReorder(contentX: x - current.pointInTab.x) }
        case .detached:
            followPointer(point)
            updateMergeTarget(at: point)
        case .proxy:
            break
        }
    }

    /// The button went up.
    func finish(at point: NSPoint) {
        guard let current = session else { return }
        session = nil
        switch current.phase {
        case .pending, .proxy:
            break
        case .reordering:
            strip.endReorder(commit: true)
        case .detached:
            if let target = current.mergeTarget, let tab = strip.app.tab(withID: current.tabID) {
                let index = target.externalGapIndex ?? target.insertionIndex(forScreenPoint: point)
                target.showExternalGap(at: nil)
                strip.app.move(tab, to: target.windowModel, at: index)
                target.window?.makeKeyAndOrderFront(nil)
            } else if let floating = current.floatingWindow {
                placeReleased(floating)
            }
        }
        strip.suppressesToolTips = false
    }

    /// Ends a tear-out in its floating window: opaque again, clamped onto a current screen
    /// (with "Displays have separate Spaces" off a window straddling the displays stays where it
    /// is when its title band is on screen across them, TABS-G8) and made key.
    private func placeReleased(_ floating: NSWindow) {
        floating.alphaValue = 1
        let screens = strip.dependencies.screens
        let clamped = WindowPlacer.clamp(WindowPlacer.Rect(floating.frame), screens: screens.screens,
                                         minSize: WindowPlacer.Size(width: floating.minSize.width, height: floating.minSize.height),
                                         screensHaveSeparateSpaces: screens.screensHaveSeparateSpaces)
        if clamped.cgRect != floating.frame { floating.setFrame(clamped.cgRect, display: true) }
        floating.makeKeyAndOrderFront(nil)
    }

    /// The display configuration changed during a drag (TABS-G4): the drag ends where it is.
    /// A reorder keeps the tab at its gap; a torn-out tab stays in its floating window, which
    /// is clamped onto a current screen (never merged on a vanished target).
    func endForDisplayChange() {
        guard let current = session else { return }
        session = nil
        switch current.phase {
        case .pending, .proxy:
            break
        case .reordering:
            strip.endReorder(commit: true)
        case .detached:
            current.mergeTarget?.showExternalGap(at: nil)
            if let floating = current.floatingWindow { placeReleased(floating) }
        }
        strip.suppressesToolTips = false
    }

    /// ⎋ during the drag: the original order and window come back.
    func cancel() {
        guard let current = session else { return }
        session = nil
        switch current.phase {
        case .pending, .proxy:
            break
        case .reordering:
            strip.endReorder(commit: false)
        case .detached:
            current.mergeTarget?.showExternalGap(at: nil)
            if current.movesSourceWindow {
                if let frame = current.originalFrame { current.floatingWindow?.setFrame(frame, display: true) }
                current.floatingWindow?.alphaValue = 1
            } else if let tab = strip.app.tab(withID: current.tabID) {
                strip.app.move(tab, to: current.sourceWindow, at: current.originalIndex)
                windowForModel(current.sourceWindow)?.makeKeyAndOrderFront(nil)
            }
        }
        strip.suppressesToolTips = false
    }

    // MARK: Reorder (TAB-016)

    private func startReorder() {
        guard var current = session, let x = contentX(ofScreenPoint: current.lastPoint) else { return }
        current.phase = .reordering
        session = current
        strip.beginReorder(tabID: current.tabID, contentX: x - current.pointInTab.x)
    }

    private func isOutsideStripVertically(_ point: NSPoint) -> Bool {
        guard let frame = strip.screenFrame else { return false }
        let limit = CGFloat(TabStripMetrics.tearOutDistance)
        return point.y > frame.maxY + limit || point.y < frame.minY - limit
    }

    private func contentX(ofScreenPoint point: NSPoint) -> CGFloat? {
        guard let window = strip.window else { return nil }
        let inWindow = window.convertPoint(fromScreen: point)
        return strip.logicalContentX(ofContainerPoint: strip.container.convert(inWindow, from: nil))
    }

    // MARK: Tear-out (TAB-017)

    private func tearOut(at point: NSPoint) {
        guard var current = session, let tab = current.sourceWindow.tab(withID: current.tabID) else { return }
        strip.endReorder(commit: false)
        let sourceFrame = windowForModel(current.sourceWindow)?.frame ?? strip.window?.frame
        let snapshot = ExplorerWindowController.controller(for: current.sourceWindow)?.bodySplitViewController.view.snapshotImage()
        guard let newModel = current.sourceWindow.moveTabToNewWindow(tab) else { return }
        if let snapshot { ExplorerWindowController.controller(for: newModel)?.showContentSnapshot(snapshot) }
        current.phase = .detached
        current.grabOffset = grabOffset()
        if let floating = windowForModel(newModel) {
            if let sourceFrame {
                var frame = floating.frame
                frame.size = sourceFrame.size
                floating.setFrame(frame, display: false)
            }
            floating.alphaValue = 1
            floating.orderFront(nil)
            current.floatingWindow = floating
        }
        session = current
        followPointer(point)
    }

    /// Drags the source window itself (its only tab).
    private func detachSourceWindow() {
        guard var current = session else { return }
        current.phase = .detached
        current.movesSourceWindow = true
        let window = windowForModel(current.sourceWindow) ?? strip.window
        current.floatingWindow = window
        current.originalFrame = window?.frame
        if let window, !window.styleMask.contains(.fullScreen) {
            current.grabOffset = NSPoint(x: current.startPoint.x - window.frame.minX, y: window.frame.maxY - current.startPoint.y)
        } else {
            current.floatingWindow = nil
        }
        session = current
    }

    /// The grab point relative to a new window's top-left corner: the dragged tab becomes the
    /// first tab of the new window's strip, under the pointer.
    private func grabOffset() -> NSPoint {
        guard let current = session, let window = strip.window else { return .zero }
        let stripTop = window.frame.maxY - (strip.screenFrame?.maxY ?? window.frame.maxY)
        let tabY = (strip.bounds.height - strip.tabHeight) / 2
        let x = strip.leadingInset + CGFloat(TabStripMetrics.padding) + current.pointInTab.x
        return NSPoint(x: x, y: stripTop + tabY + current.pointInTab.y)
    }

    private func followPointer(_ point: NSPoint) {
        guard let current = session, let window = current.floatingWindow else { return }
        let origin = NSPoint(x: point.x - current.grabOffset.x, y: point.y + current.grabOffset.y - window.frame.height)
        window.setFrameOrigin(origin)
    }

    // MARK: Merge (TAB-018)

    private func updateMergeTarget(at point: NSPoint) {
        guard var current = session else { return }
        let candidates = mergeCandidates(current.floatingWindow)
        let target = candidates.first { strip in
            guard strip.windowModel !== strip.app.tab(withID: current.tabID)?.window else { return false }
            return strip.screenFrame?.contains(point) ?? false
        }
        if target !== current.mergeTarget {
            current.mergeTarget?.showExternalGap(at: nil)
            current.mergeTarget = target
        }
        if let target {
            target.showExternalGap(at: target.insertionIndex(forScreenPoint: point))
            current.floatingWindow?.alphaValue = 0
        } else {
            current.floatingWindow?.alphaValue = 1
        }
        session = current
    }

    // MARK: Folder-reference drag (TAB-082)

    private func startProxyDrag(event: NSEvent) {
        guard let current = session, let tab = strip.windowModel.tab(withID: current.tabID), let view = strip.view(for: current.tabID),
              let url = tab.location.fileReferenceURL else { return }
        let item = TabProxyDrag.pasteboardItem(url: url, tabID: current.tabID)
        let dragging = NSDraggingItem(pasteboardWriter: item)
        dragging.setDraggingFrame(view.bounds, contents: view.snapshotImage())
        view.beginDraggingSession(with: [dragging], event: event, source: TabProxyDrag.source)
    }

    private func distance(_ a: NSPoint, _ b: NSPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}

/// The folder-reference drag of a tab (TAB-082): a file URL, the POSIX path as text, the
/// folder-reference marker and the Model's tab type (`DragPasteboard.tabType`, which MacExplorer's
/// own drop targets refuse); copy and link only, so no drop can move or delete the folder.
@MainActor
enum TabProxyDrag {
    /// The pasteboard item of a tab's folder.
    static func pasteboardItem(url: URL, tabID: UUID) -> NSPasteboardItem {
        DragPasteboard.folderReferenceItem(for: url, tabID: tabID)
    }

    /// The dragging source.
    static let source = TabProxyDragSource()
}

/// The source of folder-reference drags: copy and link, never move or delete.
final class TabProxyDragSource: NSObject, NSDraggingSource {
    /// The operations of folder-reference drags (TAB-082, NAV-011, NAV-020): copy and link.
    static let operationMask: NSDragOperation = [.copy, .link]

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        Self.operationMask
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {}
}

extension NSView {
    /// A bitmap of the view (drag images, the first frame of a torn-out window).
    func snapshotImage() -> NSImage {
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return NSImage(size: bounds.size) }
        cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }
}
