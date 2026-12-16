import Accessibility
import AppKit
import ExplorerCore
import Foundation
import Observation

/// The system accessibility state every design component reacts to (A11Y-G063, A11Y-G090,
/// A11Y-G091, A11Y-G092, A11Y-G100, A11Y-G110), combined with the MacExplorer settings that
/// modify it (`accessibility.reduceMotion`, `accessibility.increaseTextContrast`).
///
/// One instance per app is created by the composition root and injected into the UI packages.
/// It reads the `NSWorkspace` display options, Switch Control, VoiceOver, keyboard navigation
/// and the macOS 26.1+/26.4+ settings (Show Borders, Reduce Highlighting Effects, the action
/// slider alternative) through an injectable ``Source``, and refreshes itself live when the
/// system posts a change. Values that only ExplorerSystem can read (the pointer size, the system
/// text size and Slow Keys, all private preferences) are pushed by the Model with
/// ``update(pointerSizeFactor:)``, ``update(systemTextScale:)`` and ``update(slowKeysEnabled:)``
/// on launch and on every app activation, because ExplorerDesign must not import ExplorerSystem.
///
/// It is `@Observable`: AppKit views subscribe through ``ObservationTracker``, SwiftUI views
/// read it directly.
@Observable
@MainActor
public final class AccessibilityEnvironment {
    /// The system values at one moment.
    public struct Snapshot: Hashable, Sendable {
        /// Display ▸ Reduce motion.
        public var reduceMotion: Bool
        /// Display ▸ Reduce transparency.
        public var reduceTransparency: Bool
        /// Display ▸ Increase contrast.
        public var increaseContrast: Bool
        /// Display ▸ Differentiate without colour.
        public var differentiateWithoutColor: Bool
        /// Display ▸ Invert colours.
        public var invertColors: Bool
        /// VoiceOver is running.
        public var voiceOverEnabled: Bool
        /// Switch Control is running.
        public var switchControlEnabled: Bool
        /// Keyboard navigation (System Settings ▸ Keyboard, `NSApp.isFullKeyboardAccessEnabled`).
        public var fullKeyboardAccessEnabled: Bool
        /// Display ▸ Show borders (macOS 26.1+; false before).
        public var showBorders: Bool
        /// Display ▸ Reduce highlighting effects (macOS 26.4+; false before).
        public var reduceHighlightingEffects: Bool
        /// "Prefer non-swipe alternatives" (`prefersActionSliderAlternative`, macOS 26.1+).
        public var prefersActionSliderAlternative: Bool

        /// A snapshot; the defaults describe a system without accessibility options.
        public init(
            reduceMotion: Bool = false, reduceTransparency: Bool = false, increaseContrast: Bool = false,
            differentiateWithoutColor: Bool = false, invertColors: Bool = false, voiceOverEnabled: Bool = false,
            switchControlEnabled: Bool = false, fullKeyboardAccessEnabled: Bool = false, showBorders: Bool = false,
            reduceHighlightingEffects: Bool = false, prefersActionSliderAlternative: Bool = false
        ) {
            self.reduceMotion = reduceMotion
            self.reduceTransparency = reduceTransparency
            self.increaseContrast = increaseContrast
            self.differentiateWithoutColor = differentiateWithoutColor
            self.invertColors = invertColors
            self.voiceOverEnabled = voiceOverEnabled
            self.switchControlEnabled = switchControlEnabled
            self.fullKeyboardAccessEnabled = fullKeyboardAccessEnabled
            self.showBorders = showBorders
            self.reduceHighlightingEffects = reduceHighlightingEffects
            self.prefersActionSliderAlternative = prefersActionSliderAlternative
        }

        /// A system without accessibility options.
        public static let standard = Snapshot()
    }

    /// Where the system values come from. Tests inject a fake; production uses ``SystemSource``.
    @MainActor
    public protocol Source: AnyObject {
        /// The current values.
        func snapshot() -> Snapshot
        /// Starts calling `handler` whenever a value may have changed. The returned token keeps
        /// the observation alive; releasing it ends the observation.
        func observeChanges(_ handler: @escaping @MainActor () -> Void) -> AnyObject
    }

    /// The system values right now.
    public private(set) var snapshot: Snapshot
    /// `accessibility.reduceMotion`: `always` forces reduced motion regardless of the system.
    public var reduceMotionSetting: AppSettings.ReduceMotion
    /// `accessibility.increaseTextContrast` (A11Y-G093).
    public var increaseTextContrastSetting: AppSettings.IncreaseTextContrast
    /// `accessibility.dragLabelSize` (A11Y-G110).
    public var dragLabelSize: AppSettings.DragLabelSize
    /// The pointer size factor read by ExplorerSystem's `AccessibilityPreferencesReader`
    /// (1 = normal pointer; clamped to 1…4).
    public private(set) var pointerSizeFactor: Double = 1
    /// The system per-app text size (A11Y-G080) read by ExplorerSystem (1 = 100 %).
    public private(set) var systemTextScale: Double = 1
    /// Slow Keys (System Settings ▸ Accessibility ▸ Keyboard) as read by ExplorerSystem's
    /// `AccessibilityPreferencesReader.isSlowKeysEnabled()` (A11Y-G112); `false` until pushed.
    public private(set) var slowKeysEnabled = false

    private let source: any Source
    @ObservationIgnored private var observation: AnyObject?

    /// Creates the environment and starts observing the system.
    ///
    /// - Parameters:
    ///   - source: the system reader (``SystemSource`` by default).
    ///   - reduceMotionSetting: `accessibility.reduceMotion`.
    ///   - increaseTextContrastSetting: `accessibility.increaseTextContrast`.
    ///   - dragLabelSize: `accessibility.dragLabelSize`.
    public init(
        source: (any Source)? = nil,
        reduceMotionSetting: AppSettings.ReduceMotion = .followSystem,
        increaseTextContrastSetting: AppSettings.IncreaseTextContrast = .automatic,
        dragLabelSize: AppSettings.DragLabelSize = .followPointerSize
    ) {
        let resolved = source ?? SystemSource()
        self.source = resolved
        self.snapshot = resolved.snapshot()
        self.reduceMotionSetting = reduceMotionSetting
        self.increaseTextContrastSetting = increaseTextContrastSetting
        self.dragLabelSize = dragLabelSize
        observation = resolved.observeChanges { [weak self] in self?.refresh() }
    }

    /// The environment shared by the app's windows. The composition root may inject its own
    /// instance everywhere instead; tests always create their own with a fake ``Source``.
    public static let shared = AccessibilityEnvironment()

    /// Applies the settings that modify the system values.
    public func apply(settings: AppSettings) {
        reduceMotionSetting = settings.accessibility.reduceMotion
        increaseTextContrastSetting = settings.accessibility.increaseTextContrast
        dragLabelSize = settings.accessibility.dragLabelSize
    }

    /// Re-reads the system values (called on every system change notification and on app activation).
    public func refresh() {
        let current = source.snapshot()
        if current != snapshot { snapshot = current }
    }

    /// Stores the pointer size factor read by ExplorerSystem (re-read on app activation). A
    /// non-finite or non-positive value means "unknown" and yields 1.
    public func update(pointerSizeFactor factor: Double) {
        let value = factor.isFinite && factor > 0 ? min(max(factor, 1), 4) : 1
        if value != pointerSizeFactor { pointerSizeFactor = value }
    }

    /// Stores the system text scale read by ExplorerSystem (clamped to 85–225 %).
    public func update(systemTextScale scale: Double) {
        let value = scale.isFinite ? TextScale.clamped(scale) : 1
        if value != systemTextScale { systemTextScale = value }
    }

    /// Stores the Slow Keys state read by ExplorerSystem (re-read on app activation, A11Y-G112).
    public func update(slowKeysEnabled enabled: Bool) {
        if enabled != slowKeysEnabled { slowKeysEnabled = enabled }
    }

    // MARK: Timing (A11Y-G112)

    /// The shortest type-ahead buffer timeout while Slow Keys is on.
    public nonisolated static let slowKeysMinimumTypeAheadTimeout: TimeInterval = 3
    /// The range of `accessibility.typeAheadDelay` (Appendix B).
    public nonisolated static let typeAheadDelayRange: ClosedRange<Double> = 0.5 ... 5.0

    /// The type-ahead buffer timeout (A11Y-G112, VIEW-187, NAV-093): the larger of
    /// `accessibility.typeAheadDelay` (clamped to 0.5–5.0 s; non-finite values count as the
    /// 1-s default) and 3 × the system key-repeat delay, and at least 3 s while Slow Keys is on.
    /// BrowserUI's type-select and InteractionTiming read it from here.
    ///
    /// - Parameters:
    ///   - delaySetting: `accessibility.typeAheadDelay` in seconds.
    ///   - keyRepeatDelay: `NSEvent.keyRepeatDelay` (injectable for tests).
    public func typeAheadTimeout(delaySetting: Double, keyRepeatDelay: TimeInterval = NSEvent.keyRepeatDelay) -> TimeInterval {
        Self.typeAheadTimeout(delaySetting: delaySetting, keyRepeatDelay: keyRepeatDelay, slowKeysEnabled: slowKeysEnabled)
    }

    /// The type-ahead buffer timeout for explicit inputs (see ``typeAheadTimeout(delaySetting:keyRepeatDelay:)``).
    public nonisolated static func typeAheadTimeout(delaySetting: Double, keyRepeatDelay: TimeInterval, slowKeysEnabled: Bool) -> TimeInterval {
        let setting = delaySetting.isFinite ? min(max(delaySetting, typeAheadDelayRange.lowerBound), typeAheadDelayRange.upperBound) : 1
        let repeatBound = keyRepeatDelay.isFinite && keyRepeatDelay > 0 ? 3 * keyRepeatDelay : 0
        let timeout = max(setting, repeatBound)
        return slowKeysEnabled ? max(timeout, slowKeysMinimumTypeAheadTimeout) : timeout
    }

    // MARK: Derived values

    /// Motion is reduced: the system setting or `accessibility.reduceMotion = always` (A11Y-G100).
    public var reducesMotion: Bool { snapshot.reduceMotion || reduceMotionSetting == .always }
    /// Translucent surfaces become opaque (A11Y-G091): Reduce Transparency, and Increase
    /// Contrast (glass chrome becomes solid, A11Y-G090).
    public var usesOpaqueSurfaces: Bool { snapshot.reduceTransparency || snapshot.increaseContrast }
    /// Increase Contrast is on.
    public var increasesContrast: Bool { snapshot.increaseContrast }
    /// Secondary text uses the high-contrast token (A11Y-G093 fix a).
    public var increasesTextContrast: Bool {
        switch increaseTextContrastSetting {
        case .always: true
        case .never: false
        case .automatic: snapshot.increaseContrast
        }
    }
    /// Colour-only signals get their shape or text badge (A11Y-G092): Differentiate Without
    /// Colour or Increase Contrast.
    public var showsNonColorBadges: Bool { snapshot.differentiateWithoutColor || snapshot.increaseContrast }
    /// Differentiate Without Colour is on (tag dot shapes, VIEW-210).
    public var differentiatesWithoutColor: Bool { snapshot.differentiateWithoutColor }
    /// Custom icon-only buttons draw a visible border (A11Y-G091, macOS 26.1+).
    public var showsButtonBorders: Bool { snapshot.showBorders }
    /// Glow and specular highlights are off (A11Y-G091, macOS 26.4+).
    public var reducesHighlightingEffects: Bool { snapshot.reduceHighlightingEffects }
    /// Hover-only affordances stay visible everywhere: Switch Control or keyboard navigation
    /// (A11Y-G046, A11Y-G063).
    public var showsHoverAffordancesPermanently: Bool { snapshot.switchControlEnabled || snapshot.fullKeyboardAccessEnabled }
    /// Slow-click rename is off while Switch Control runs (A11Y-G063, A11Y-G112).
    public var allowsSlowClickRename: Bool { !snapshot.switchControlEnabled }
    /// The factor that scales drag labels and badges: the pointer factor, or 2.5 with
    /// `accessibility.dragLabelSize = large` (A11Y-G110).
    public var dragLabelFactor: Double { dragLabelSize == .large ? DropDescriptionHUDLayout.maximumScale : pointerSizeFactor }
}

// MARK: - System source

extension AccessibilityEnvironment {
    /// Reads the live system values from `NSWorkspace`, `NSApplication` and the Accessibility
    /// framework and observes their change notifications.
    @MainActor
    public final class SystemSource: Source {
        /// The production source.
        public init() {}

        public func snapshot() -> Snapshot {
            let workspace = NSWorkspace.shared
            var snapshot = Snapshot(
                reduceMotion: workspace.accessibilityDisplayShouldReduceMotion,
                reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency,
                increaseContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
                differentiateWithoutColor: workspace.accessibilityDisplayShouldDifferentiateWithoutColor,
                invertColors: workspace.accessibilityDisplayShouldInvertColors,
                voiceOverEnabled: workspace.isVoiceOverEnabled,
                switchControlEnabled: workspace.isSwitchControlEnabled,
                fullKeyboardAccessEnabled: NSApp?.isFullKeyboardAccessEnabled ?? false
            )
            if #available(macOS 26.1, *) {
                snapshot.showBorders = AccessibilitySettings.showBordersEnabled
                snapshot.prefersActionSliderAlternative = AccessibilitySettings.prefersActionSliderAlternative
            }
            if #available(macOS 26.4, *) {
                snapshot.reduceHighlightingEffects = AccessibilitySettings.isReduceHighlightingEffectsEnabled
            }
            return snapshot
        }

        public func observeChanges(_ handler: @escaping @MainActor () -> Void) -> AnyObject {
            SystemObservation(handler: handler)
        }
    }

    /// The notification and key-value observations of ``SystemSource``; removed on deinit.
    @MainActor
    final class SystemObservation {
        private var tokens: [(NotificationCenter, any NSObjectProtocol)] = []
        private var keyValueObservations: [NSKeyValueObservation] = []

        init(handler: @escaping @MainActor () -> Void) {
            let deliver = Self.makeDelivery(handler)
            let workspaceCenter = NSWorkspace.shared.notificationCenter
            tokens.append((workspaceCenter, workspaceCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main, using: deliver
            )))
            var names: [Notification.Name] = [NSApplication.didBecomeActiveNotification]
            if #available(macOS 26.1, *) {
                names.append(AccessibilitySettings.showBordersEnabledStatusDidChangeNotification)
                names.append(AccessibilitySettings.prefersActionSliderAlternativeDidChangeNotification)
            }
            if #available(macOS 26.4, *) {
                names.append(AccessibilitySettings.reduceHighlightingEffectsEnabledDidChangeNotification)
            }
            for name in names {
                tokens.append((NotificationCenter.default, NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: deliver)))
            }
            keyValueObservations.append(Self.observe(\.isVoiceOverEnabled, handler: handler))
            keyValueObservations.append(Self.observe(\.isSwitchControlEnabled, handler: handler))
        }

        isolated deinit {
            for (center, token) in tokens { center.removeObserver(token) }
            keyValueObservations.forEach { $0.invalidate() }
        }

        /// The notification block, built outside the main actor so that no isolation check is
        /// inserted into a closure the notification center may call on another thread.
        nonisolated static func makeDelivery(_ handler: @escaping @MainActor () -> Void) -> @Sendable (Notification) -> Void {
            let box = HandlerBox(handler)
            return { _ in box.deliverOnMain() }
        }

        nonisolated static func observe(_ keyPath: KeyPath<NSWorkspace, Bool>, handler: @escaping @MainActor () -> Void) -> NSKeyValueObservation {
            let box = HandlerBox(handler)
            return NSWorkspace.shared.observe(keyPath, options: [.new]) { _, _ in box.deliverOnMain() }
        }
    }
}

/// A main-actor callback that can be handed to system callbacks running on any thread.
nonisolated final class HandlerBox: @unchecked Sendable {
    // The handler is only called on the main actor; the box itself is immutable.
    private let handler: @MainActor () -> Void

    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    /// Calls the handler on the main actor: synchronously when already there, else on the next
    /// main-queue turn.
    func deliverOnMain() {
        if Thread.isMainThread {
            MainActor.assumeIsolated { handler() }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { self.handler() } }
        }
    }
}
