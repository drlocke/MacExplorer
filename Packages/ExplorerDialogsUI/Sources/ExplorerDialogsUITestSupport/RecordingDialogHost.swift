import AppKit
import ExplorerDialogsUI
import Foundation

// Test-support API of ExplorerDialogsUI (also for the later rounds' tests and the App's hosted
// tests): a host that never shows windows and system actions that only record.

/// A ``DialogPresentationHost`` that records presentations instead of showing windows, so every
/// dialog runs off-screen. Tests answer through the controller, a key event on the window or
/// ``onPresent``.
public final class RecordingDialogHost: DialogPresentationHost {
    /// One presentation.
    public struct Presentation {
        /// The window.
        public let window: NSWindow
        /// Where it was shown.
        public let placement: DialogPlacement
    }

    /// Every presentation in order.
    public private(set) var presentations: [Presentation] = []
    /// The dismissed windows in order.
    public private(set) var dismissedWindows: [NSWindow] = []
    /// Called after each presentation (tests answer synchronously here).
    public var onPresent: ((Presentation) -> Void)?

    /// A host.
    public init() {}

    public func present(_ window: NSWindow, placement: DialogPlacement) {
        let presentation = Presentation(window: window, placement: placement)
        presentations.append(presentation)
        onPresent?(presentation)
    }

    public func dismiss(_ window: NSWindow) {
        dismissedWindows.append(window)
    }

    /// The presentations that were not dismissed yet, oldest first.
    public var visible: [Presentation] {
        presentations.filter { presentation in !dismissedWindows.contains { $0 === presentation.window } }
    }

    /// The most recent presentation that is still visible.
    public var current: Presentation? { visible.last }
}

/// ``DialogSystemActions`` that record what would have been opened.
public final class RecordingDialogSystemActions: DialogSystemActions {
    /// One opened place.
    public enum Action: Hashable, Sendable {
        case privacySettings(fullDiskAccess: Bool)
        case storageSettings
        case diskUtility
        case fileProviderSettings
        case providerApplication(String?, managesStorage: Bool)
        case showInProvider(URL?, String?)
        case appManagementSettings
    }

    /// The recorded actions in order.
    public private(set) var actions: [Action] = []

    /// A recorder.
    public init() {}

    public func openPrivacySettings(fullDiskAccess: Bool) { actions.append(.privacySettings(fullDiskAccess: fullDiskAccess)) }
    public func openStorageSettings() { actions.append(.storageSettings) }
    public func openDiskUtility() { actions.append(.diskUtility) }
    public func openFileProviderSettings() { actions.append(.fileProviderSettings) }
    public func openProviderApplication(providerName: String?, managesStorage: Bool) {
        actions.append(.providerApplication(providerName, managesStorage: managesStorage))
    }
    public func showInProvider(_ item: URL?, providerName: String?) { actions.append(.showInProvider(item, providerName)) }
    public func openAppManagementSettings() { actions.append(.appManagementSettings) }
}

/// A Dock tile that records what it was given (tests and previews).
public final class RecordingDockTile: DockTileHosting {
    public var contentView: NSView?
    public var badgeLabel: String?
    /// The number of redraws.
    public private(set) var displayCount = 0

    /// A tile.
    public init() {}

    public func display() { displayCount += 1 }
}

/// A ``WindowPresenting`` that tracks visibility without showing windows.
public final class RecordingWindowPresenter: WindowPresenting {
    /// One call.
    public enum Call: Equatable {
        case orderFront(makeKey: Bool)
        case orderOut
    }

    /// The calls in order.
    public private(set) var calls: [Call] = []
    private var visible: Set<ObjectIdentifier> = []

    /// A presenter.
    public init() {}

    public func orderFront(_ window: NSWindow, makeKey: Bool) {
        calls.append(.orderFront(makeKey: makeKey))
        visible.insert(ObjectIdentifier(window))
    }

    public func orderOut(_ window: NSWindow) {
        calls.append(.orderOut)
        visible.remove(ObjectIdentifier(window))
    }

    public func isVisible(_ window: NSWindow) -> Bool { visible.contains(ObjectIdentifier(window)) }
}
