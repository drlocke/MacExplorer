import AppKit
import CoreGraphics
import ExplorerCore
import Foundation

/// Why the display arrangement may have changed (TABS-G4).
public enum DisplayChangeTrigger: String, Sendable, Hashable, CaseIterable {
    /// `CGDisplayRegisterReconfigurationCallback` with the begin flag: capture the pre-change
    /// placement now.
    case reconfigurationBegan
    /// `CGDisplayRegisterReconfigurationCallback` (add, remove, set mode, moved, set main,
    /// mirror, desktop shape).
    case reconfigured
    /// `NSApplication.didChangeScreenParametersNotification`.
    case screenParameters
    /// `NSWorkspace.didWakeNotification`.
    case wake
    /// App activation (Dock and menu-bar changes may not post the screen notification).
    case appActivated
}

/// A source of display change triggers. Production: ``SystemDisplayChangeSource``; tests inject
/// triggers ("injected callbacks").
public protocol DisplayChangeSource: Sendable {
    func triggers() -> AsyncStream<DisplayChangeTrigger>
}

/// Reads the screens. Production: ``SystemScreenProvider`` (`NSScreen`); tests inject fixtures.
public protocol ScreenProviding: Sendable {
    func screens() async -> [WindowPlacer.ScreenSnapshot]
}

/// `NSScreen.screens` as ``WindowPlacer/ScreenSnapshot``s (read on the main actor).
public struct SystemScreenProvider: ScreenProviding {
    public init() {}

    public func screens() async -> [WindowPlacer.ScreenSnapshot] {
        await MainActor.run {
            NSScreen.screens.enumerated().map { index, screen in Self.snapshot(screen, isPrimary: index == 0) }
        }
    }

    @MainActor
    static func snapshot(_ screen: NSScreen, isPrimary: Bool) -> WindowPlacer.ScreenSnapshot {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        let displayID = CGDirectDisplayID(number?.uint32Value ?? 0)
        var uuid = "display-\(displayID)"
        if let reference = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
           let string = CFUUIDCreateString(kCFAllocatorDefault, reference) as String? {
            uuid = string
        }
        func rect(_ value: NSRect) -> WindowPlacer.Rect {
            WindowPlacer.Rect(x: value.origin.x, y: value.origin.y, width: value.width, height: value.height)
        }
        let insets = screen.safeAreaInsets
        return WindowPlacer.ScreenSnapshot(
            uuid: uuid, name: screen.localizedName, frame: rect(screen.frame), visibleFrame: rect(screen.visibleFrame),
            safeAreaInsets: .init(top: insets.top, left: insets.left, bottom: insets.bottom, right: insets.right),
            backingScale: screen.backingScaleFactor, isPrimary: isPrimary
        )
    }
}

/// `CGDisplayRegisterReconfigurationCallback`, the screen-parameters, wake and activation
/// notifications. The C callback and the observer blocks are built outside any actor.
public final class SystemDisplayChangeSource: DisplayChangeSource {
    public init() {}

    public func triggers() -> AsyncStream<DisplayChangeTrigger> {
        let (stream, continuation) = AsyncStream.makeStream(of: DisplayChangeTrigger.self, bufferingPolicy: .bufferingNewest(64))
        let box = DisplayCallbackBox(continuation: continuation)
        let context = Unmanaged.passRetained(box).toOpaque()
        CGDisplayRegisterReconfigurationCallback(displayReconfigurationCallback, context)
        let center = NotificationCenter.default
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let appBag = ObserverBag(center: center)
        let workspaceBag = ObserverBag(center: workspaceCenter)
        appBag.add(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: nil) { @Sendable _ in
            continuation.yield(.screenParameters)
        })
        appBag.add(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { @Sendable _ in
            continuation.yield(.appActivated)
        })
        workspaceBag.add(workspaceCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { @Sendable _ in
            continuation.yield(.wake)
        })
        continuation.onTermination = { @Sendable _ in
            let pointer = Unmanaged.passUnretained(box).toOpaque()
            CGDisplayRemoveReconfigurationCallback(displayReconfigurationCallback, pointer)
            Unmanaged<DisplayCallbackBox>.fromOpaque(pointer).release()
            appBag.removeAll()
            workspaceBag.removeAll()
        }
        return stream
    }
}

/// The continuation the C callback yields to.
private final class DisplayCallbackBox: Sendable {
    let continuation: AsyncStream<DisplayChangeTrigger>.Continuation

    init(continuation: AsyncStream<DisplayChangeTrigger>.Continuation) {
        self.continuation = continuation
    }
}

private let displayReconfigurationCallback: CGDisplayReconfigurationCallBack = { _, flags, context in
    guard let context else { return }
    let box = Unmanaged<DisplayCallbackBox>.fromOpaque(context).takeUnretainedValue()
    box.continuation.yield(flags.contains(.beginConfigurationFlag) ? .reconfigurationBegan : .reconfigured)
}

/// An event of the display monitor.
public enum DisplayEvent: Sendable, Hashable {
    /// A reconfiguration burst started: the arrangement before the change (capture the
    /// placement of every window under it).
    case willChange([WindowPlacer.ScreenSnapshot])
    /// The burst ended (500 ms after the last event) and the arrangement differs: run one
    /// placement pass.
    case didChange(old: [WindowPlacer.ScreenSnapshot], new: [WindowPlacer.ScreenSnapshot])
}

/// Publishes stable display arrangements (TABS-G4): bursts of reconfiguration events (docking
/// takes 1–2 s) are handled once, 500 ms after the last event, and only real changes are
/// published.
public actor DisplayMonitor {
    /// The quiet time that ends a burst.
    public static let debounce: Duration = .milliseconds(500)

    private let provider: any ScreenProviding
    private let source: any DisplayChangeSource
    private let clock: any MonitoringClock
    private let hub = DeviceEventHub<DisplayEvent>()
    private var current: [WindowPlacer.ScreenSnapshot] = []
    private var burstStart: [WindowPlacer.ScreenSnapshot]?
    private var pending: Task<Void, Never>?
    private var observer: Task<Void, Never>?
    private var generation = 0

    public init(provider: any ScreenProviding = SystemScreenProvider(), source: any DisplayChangeSource = SystemDisplayChangeSource(),
                clock: any MonitoringClock = SystemMonitoringClock()) {
        self.provider = provider
        self.source = source
        self.clock = clock
    }

    /// Events from now on.
    public nonisolated func events() -> AsyncStream<DisplayEvent> { hub.subscribe() }

    /// The current arrangement.
    public var screens: [WindowPlacer.ScreenSnapshot] { current }

    /// The signature of the current arrangement (TABS-G3).
    public var signature: ConfigSignature { ConfigSignature(screens: current) }

    /// Reads the screens and starts observing.
    @discardableResult
    public func start() async -> [WindowPlacer.ScreenSnapshot] {
        current = await provider.screens()
        guard observer == nil else { return current }
        let stream = source.triggers()
        observer = Task { [weak self] in
            for await trigger in stream {
                await self?.handle(trigger)
            }
        }
        return current
    }

    /// Stops observing.
    public func stop() {
        observer?.cancel()
        observer = nil
        pending?.cancel()
        pending = nil
        burstStart = nil
    }

    /// Handles one trigger (public for injected callbacks in tests).
    public func handle(_ trigger: DisplayChangeTrigger) {
        if burstStart == nil {
            burstStart = current
            hub.publish(.willChange(current))
        }
        pending?.cancel()
        generation += 1
        let token = generation
        let clock = clock
        pending = Task { [weak self] in
            do { try await clock.sleep(for: Self.debounce) } catch { return }
            await self?.settle(token)
        }
    }

    private func settle(_ token: Int) async {
        guard token == generation else { return }
        let old = burstStart ?? current
        let new = await provider.screens()
        guard token == generation else { return }
        burstStart = nil
        pending = nil
        current = new
        if new != old { hub.publish(.didChange(old: old, new: new)) }
    }
}
