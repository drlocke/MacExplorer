import AppKit
import ExplorerCore
import Foundation

/// Spring-loading rules and the non-timed alternative (A11Y-G064, NAV-G014, PANE-027, TAB-029).
///
/// - **Which targets spring**: tabs (hover switches the tab) and navigation-pane nodes (hover
///   expands the node) always; folders, breadcrumb segments, navigation-pane items that navigate
///   and the Back/Forward/Up buttons only with *Open folders while dragging over them*
///   (`files.drag.springLoadedFolders`, default off).
/// - **The trigger** (`accessibility.springLoading`): *followSystem* opens after the system
///   spring-loading delay (never hard-coded, AppKit reads `com.apple.springing.delay`);
///   *spaceBarOnly* never opens on hover (`NSSpringLoadingOptions.noHover`), only with Space or
///   a Force Click; *off* never opens during a drag.
/// - **Space** over a spring-loadable target opens it immediately (Finder convention); the
///   controller watches key events while a drag is over a target it tracks.
/// - With Reduce Motion the blinking flash before opening is one static highlight.
@MainActor
public final class SpringLoadingController {
    /// A kind of spring-loading target.
    public enum TargetKind: String, Hashable, Sendable, CaseIterable {
        /// A tab of the tab strip (hover switches the tab).
        case tab
        /// A navigation-pane node that expands.
        case navigationNode
        /// A folder in the content area.
        case folder
        /// A breadcrumb segment.
        case breadcrumbSegment
        /// A navigation-pane item that navigates (pins, folders).
        case navigationItem
        /// Back, Forward and Up.
        case navigationButton
        /// A collapsed folder row of Details that expands in place (VIEWS-G236).
        case disclosureRow

        /// Whether the kind springs regardless of `files.drag.springLoadedFolders`: targets that
        /// switch or expand without navigating.
        public var alwaysSprings: Bool { self == .tab || self == .navigationNode || self == .disclosureRow }
    }

    /// The settings the rules depend on.
    public struct Configuration: Hashable, Sendable {
        /// `accessibility.springLoading`.
        public var trigger: AppSettings.SpringLoading
        /// `files.drag.springLoadedFolders`.
        public var springLoadedFolders: Bool
        /// Reduce Motion (static highlight instead of the flash).
        public var reducesMotion: Bool

        /// A configuration; the defaults are those of Appendix B.
        public init(trigger: AppSettings.SpringLoading = .followSystem, springLoadedFolders: Bool = false, reducesMotion: Bool = false) {
            self.trigger = trigger
            self.springLoadedFolders = springLoadedFolders
            self.reducesMotion = reducesMotion
        }

        /// The configuration of the settings and the accessibility environment.
        public init(settings: AppSettings, environment: AccessibilityEnvironment) {
            self.init(trigger: settings.accessibility.springLoading, springLoadedFolders: settings.files.dragSpringLoadedFolders,
                      reducesMotion: environment.reducesMotion)
        }
    }

    /// The configuration.
    public var configuration: Configuration

    /// A controller.
    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    isolated deinit {
        removeMonitor()
    }

    // MARK: Rules

    /// Whether a target of `kind` springs at all.
    public func springs(_ kind: TargetKind) -> Bool {
        guard configuration.trigger != .off else { return false }
        return kind.alwaysSprings || configuration.springLoadedFolders
    }

    /// The `NSSpringLoadingDestination` options of a target: `.enabled` (+ `.noHover` with
    /// *spaceBarOnly*, + `.continuousActivation` where a Force Click should open), or none.
    public func options(for kind: TargetKind, forceClickActivates: Bool = true) -> NSSpringLoadingOptions {
        guard springs(kind) else { return [] }
        var options: NSSpringLoadingOptions = [.enabled]
        if configuration.trigger == .spaceBarOnly { options.insert(.noHover) }
        if forceClickActivates { options.insert(.continuousActivation) }
        return options
    }

    /// Whether resting the pointer opens a target of `kind` (after the system delay).
    public func opensOnHover(_ kind: TargetKind) -> Bool {
        springs(kind) && configuration.trigger == .followSystem
    }

    /// Whether Space during a drag opens a target of `kind` at once.
    public func opensOnSpace(_ kind: TargetKind) -> Bool {
        springs(kind)
    }

    /// The pre-open highlight: the blinking flash, or one static highlight with Reduce Motion.
    public var highlightBehavior: Motion.Behavior {
        Motion.springLoadingFlash.behavior(at: configuration.reducesMotion ? .reduced : .full)
    }

    // MARK: Space during a drag

    /// The target under the pointer during the current drag, with its activation.
    private var current: (kind: TargetKind, activate: @MainActor () -> Void)?
    private var monitor: Any?

    /// Whether a drag hovers a target the controller tracks.
    public var hasHoveredTarget: Bool { current != nil }

    /// Call from `draggingEntered`/`springLoadingEntered` of a target: Space now opens it.
    public func dragEntered(_ kind: TargetKind, activate: @escaping @MainActor () -> Void) {
        guard opensOnSpace(kind) else {
            dragExited()
            return
        }
        current = (kind, activate)
        installMonitor()
    }

    /// Call from `draggingExited`, `draggingEnded` and `concludeDragOperation`.
    public func dragExited() {
        current = nil
        removeMonitor()
    }

    /// Handles a key event during the drag; returns `true` when Space opened the target.
    @discardableResult
    public func handleKeyDown(_ event: NSEvent) -> Bool {
        handleKey(keyCode: event.keyCode, isRepeat: event.isARepeat)
    }

    /// Handles a key press by key code; returns `true` when Space opened the target.
    @discardableResult
    public func handleKey(keyCode: UInt16, isRepeat: Bool) -> Bool {
        guard keyCode == Self.spaceKeyCode, !isRepeat, let current else { return false }
        self.current = nil
        removeMonitor()
        current.activate()
        return true
    }

    /// The virtual key code of the space bar.
    public static let spaceKeyCode: UInt16 = 0x31

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: Self.makeMonitorHandler(WeakControllerBox(self)))
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private nonisolated static func makeMonitorHandler(_ box: WeakControllerBox) -> (NSEvent) -> NSEvent? {
        { event in
            guard Thread.isMainThread else { return event }
            let keyCode = event.keyCode, isRepeat = event.isARepeat
            let handled = MainActor.assumeIsolated { box.controller?.handleKey(keyCode: keyCode, isRepeat: isRepeat) ?? false }
            return handled ? nil : event
        }
    }
}

/// A weak reference to the controller for the event monitor block.
private nonisolated final class WeakControllerBox: @unchecked Sendable {
    // Only dereferenced on the main thread.
    weak var controller: SpringLoadingController?

    @MainActor
    init(_ controller: SpringLoadingController) {
        self.controller = controller
    }
}
