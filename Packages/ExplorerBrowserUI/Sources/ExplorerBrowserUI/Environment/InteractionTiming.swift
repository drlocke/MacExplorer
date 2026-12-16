import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// The timed interactions of the item views in one place (A11Y-G065, A11Y-G112): every interval a
/// browser view waits for comes from here, never from a literal in the views.
///
/// | Timed behaviour | Source |
/// |---|---|
/// | Double-click to open | the system double-click interval |
/// | Slow-click rename | a second click between the double-click interval and 1.5 s later |
/// | Type-ahead buffer | `accessibility.typeAheadDelay`, at least 3 × the key-repeat delay, ≥ 3 s with Slow Keys |
/// | Hover selection in single-click mode | 400 ms (VIEW-092) |
/// | Info tips | the system tool-tip delay (pointer), 1 s (keyboard focus, InfoTipPolicy) |
/// | Loading announcement | once after 1 s (A11Y-G018) |
/// | Access re-check of a restricted folder | every 5 s (NAV-G023) |
///
/// The system values are read through closures so tests inject fixed values.
public struct InteractionTiming {
    /// The system double-click interval (`NSEvent.doubleClickInterval`).
    public var doubleClickInterval: () -> TimeInterval
    /// The system key-repeat delay (`NSEvent.keyRepeatDelay`).
    public var keyRepeatDelay: () -> TimeInterval
    /// The system tool-tip delay (`NSInitialToolTipDelay`, 1 s when not set).
    public var toolTipDelay: () -> TimeInterval

    /// How long after the double-click interval a second click still starts a rename.
    public static let slowClickWindow: TimeInterval = 1.5
    /// The hover delay that selects an item in single-click mode (VIEW-092).
    public static let hoverSelectionDelay: TimeInterval = 0.4
    /// The distance the pointer moves before a press becomes a drag (OPS-037: Windows 4 px).
    public static let dragThreshold: CGFloat = 4
    /// The interval of the access re-check of a restricted folder (NAV-G023).
    public static let accessRecheckInterval: TimeInterval = 5
    /// The delay of the "Loading …" announcement (A11Y-G018).
    public static let loadingAnnouncementDelay: TimeInterval = 1
    /// The keyboard info-tip delay (A11Y-G046).
    public static var keyboardInfoTipDelay: TimeInterval {
        let components = InfoTipPolicy.keyboardDelay.components
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }

    /// The timing of the running system.
    public init(
        doubleClickInterval: @escaping () -> TimeInterval = { NSEvent.doubleClickInterval },
        keyRepeatDelay: @escaping () -> TimeInterval = { NSEvent.keyRepeatDelay },
        toolTipDelay: @escaping () -> TimeInterval = InteractionTiming.systemToolTipDelay
    ) {
        self.doubleClickInterval = doubleClickInterval
        self.keyRepeatDelay = keyRepeatDelay
        self.toolTipDelay = toolTipDelay
    }

    /// The system tool-tip delay in seconds (`NSInitialToolTipDelay` is stored in milliseconds).
    public nonisolated static func systemToolTipDelay() -> TimeInterval {
        let milliseconds = UserDefaults.standard.double(forKey: "NSInitialToolTipDelay")
        return milliseconds > 0 ? milliseconds / 1000 : 1
    }

    /// The type-ahead buffer timeout (A11Y-G112): the Design rule over the setting, the system
    /// key-repeat delay and the Slow Keys state.
    @MainActor
    public func typeAheadTimeout(settings: AppSettings, environment: AccessibilityEnvironment) -> TimeInterval {
        environment.typeAheadTimeout(delaySetting: settings[AppSettings.Keys.accessibilityTypeAheadDelay], keyRepeatDelay: keyRepeatDelay())
    }

    /// Whether a second click `elapsed` seconds after the first one starts a slow-click rename
    /// (between the double-click interval and 1.5 s later).
    public func isSlowClick(elapsed: TimeInterval) -> Bool {
        let interval = doubleClickInterval()
        return elapsed >= interval && elapsed <= interval + Self.slowClickWindow
    }

    /// Whether the pointer moved far enough from `start` to begin a drag or a rubber band.
    public static func exceedsDragThreshold(from start: NSPoint, to point: NSPoint) -> Bool {
        hypot(point.x - start.x, point.y - start.y) >= dragThreshold
    }
}
