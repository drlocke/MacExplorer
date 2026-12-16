import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The Dock tile as the progress controller sees it (`NSDockTile` in production, a recorder in
/// tests).
@MainActor
public protocol DockTileHosting: AnyObject {
    /// The custom tile view (`nil` = the app icon).
    var contentView: NSView? { get set }
    /// The badge text (`nil` = no badge).
    var badgeLabel: String? { get set }
    /// Redraws the tile.
    func display()
}

extension NSDockTile: DockTileHosting {}

/// What the Dock tile shows while operations run (OPS-045).
public nonisolated struct DockProgressState: Hashable, Sendable {
    /// The bar colour.
    public enum Tint: String, Hashable, Sendable {
        /// Running.
        case accent
        /// Every running job is paused.
        case paused
        /// A job waits for a decision (conflict, error, question).
        case attention
    }

    /// Whether the bar is shown (any job runs).
    public var isVisible: Bool
    /// The overall progress 0…1 (weighted by bytes where known).
    public var fraction: Double
    /// The colour.
    public var tint: Tint
    /// The number of jobs waiting for input (the badge).
    public var waitingCount: Int

    /// The state of `jobs`.
    public init(jobs: [OperationJobState]) {
        let active = jobs.filter { !$0.isFinished }
        isVisible = !active.isEmpty
        fraction = OperationProgress.overallFraction(of: active.map(\.progress))
        waitingCount = active.count { $0.isWaitingForUser || $0.progress.phase == .waitingForDecision }
        if waitingCount > 0 {
            tint = .attention
        } else if !active.isEmpty, active.allSatisfy({ $0.progress.phase == .paused }) {
            tint = .paused
        } else {
            tint = .accent
        }
    }

    /// The badge text.
    public var badge: String? { waitingCount > 0 ? waitingCount.formatted(.number.locale(LocalizationOverride.formattingLocale)) : nil }
}

/// The Dock tile view: the app icon with a progress bar along the bottom edge.
public final class DockProgressView: NSView {
    /// The state drawn.
    public var state: DockProgressState {
        didSet { if state != oldValue { needsDisplay = true } }
    }
    /// The app icon.
    public var icon: NSImage?

    /// A view.
    public init(state: DockProgressState, icon: NSImage?) {
        self.state = state
        self.icon = icon
        super.init(frame: NSRect(x: 0, y: 0, width: 128, height: 128))
        hideFromAccessibility()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// The bar's track rectangle in `bounds`.
    public static func barRect(in bounds: NSRect) -> NSRect {
        let inset = bounds.width * 0.1
        let height = max(bounds.height * 0.1, 6)
        return NSRect(x: bounds.minX + inset, y: bounds.minY + bounds.height * 0.08, width: bounds.width - 2 * inset, height: height)
    }

    /// The bar colour of a tint.
    public static func color(for tint: DockProgressState.Tint) -> NSColor {
        switch tint {
        case .accent: .controlAccentColor
        case .paused: .systemOrange
        case .attention: .systemRed
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        icon?.draw(in: bounds)
        guard state.isVisible else { return }
        let track = Self.barRect(in: bounds)
        let radius = track.height / 2
        Theme.mediaBadgeBackground.setFill()
        NSBezierPath(roundedRect: track.insetBy(dx: -1, dy: -1), xRadius: radius + 1, yRadius: radius + 1).fill()
        Theme.mediaBadgeText.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius).fill()
        let fill = NSRect(x: track.minX, y: track.minY, width: track.width * CGFloat(min(max(state.fraction, 0), 1)), height: track.height)
        Self.color(for: state.tint).setFill()
        NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
    }
}

/// Keeps the Dock tile in step with the operations (OPS-045): the bar with the overall progress
/// (accent / orange when every job is paused / red while a job waits for a decision), the badge
/// with the number of jobs waiting for input, redraws at most twice per second, and one Dock
/// bounce (`requestUserAttention(.informationalRequest)`) when a job starts waiting while
/// MacExplorer is not active.
///
/// The main-actor isolation is spelled out: with only the package's default isolation, the
/// App's Release (x86_64) build rejected the `isolated deinit` of the imported class.
@MainActor
public final class DockProgressController {
    /// The shortest interval between two tile redraws.
    public static let minimumDisplayInterval: TimeInterval = 0.5

    /// The state shown.
    public private(set) var state = DockProgressState(jobs: [])
    /// The number of tile redraws (tests).
    public private(set) var displayCount = 0
    /// The number of Dock bounces (tests).
    public private(set) var attentionRequestCount = 0

    private let center: FileOperationCenter
    private let environment: DialogEnvironment
    private let tile: any DockTileHosting
    private let requestAttention: () -> Void
    private let view: DockProgressView
    private var tracker: ObservationTracker?
    private var lastDisplay: TimeInterval?
    private var pendingDisplay: ScheduledWork?
    private var waitingJobs: Set<UUID> = []

    /// A controller over `center` drawing on `tile`.
    public init(center: FileOperationCenter, environment: DialogEnvironment, tile: any DockTileHosting,
                applicationIcon: NSImage?, requestAttention: @escaping () -> Void) {
        self.center = center
        self.environment = environment
        self.tile = tile
        self.requestAttention = requestAttention
        view = DockProgressView(state: state, icon: applicationIcon)
        tracker = ObservationTracker.track { [weak self] in self?.update() }
    }

    /// The production controller on `NSApp.dockTile`.
    public convenience init(center: FileOperationCenter, environment: DialogEnvironment) {
        self.init(center: center, environment: environment, tile: NSApp.dockTile, applicationIcon: NSApp.applicationIconImage,
                  requestAttention: { NSApp.requestUserAttention(.informationalRequest) })
    }

    isolated deinit {
        tracker?.invalidate()
        pendingDisplay?.cancel()
    }

    /// Recomputes the state; called on every change of the center.
    public func update() {
        let jobs = center.jobs
        let newState = DockProgressState(jobs: jobs)
        let waiting = Set(jobs.filter { !$0.isFinished && ($0.isWaitingForUser || $0.progress.phase == .waitingForDecision) }.map(\.id))
        let newlyWaiting = waiting.subtracting(waitingJobs)
        waitingJobs = waiting
        if !newlyWaiting.isEmpty, !environment.isApplicationActive() {
            attentionRequestCount += 1
            requestAttention()
        }
        guard newState != state else { return }
        let wasVisible = state.isVisible
        state = newState
        view.state = newState
        tile.badgeLabel = newState.badge
        if newState.isVisible, !wasVisible { tile.contentView = view }
        if !newState.isVisible {
            tile.contentView = nil
            pendingDisplay?.cancel()
            pendingDisplay = nil
            displayNow()
            return
        }
        scheduleDisplay()
    }

    private func scheduleDisplay() {
        let now = environment.scheduler.now
        guard let last = lastDisplay else {
            displayNow()
            return
        }
        let wait = Self.minimumDisplayInterval - (now - last)
        if wait <= 0 {
            pendingDisplay?.cancel()
            pendingDisplay = nil
            displayNow()
        } else if pendingDisplay == nil {
            pendingDisplay = environment.scheduler.schedule(after: wait) { [weak self] in
                self?.pendingDisplay = nil
                self?.displayNow()
            }
        }
    }

    private func displayNow() {
        lastDisplay = environment.scheduler.now
        displayCount += 1
        tile.display()
    }
}
