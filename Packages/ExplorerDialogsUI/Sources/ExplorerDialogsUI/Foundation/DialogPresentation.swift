import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// Where a dialog window appears (§5.4).
public enum DialogPlacement: Equatable {
    /// A window-modal sheet on `parent` (browser window or the File Operations window).
    case sheet(parent: NSWindow)
    /// An app-modal alert or dialog (no window to attach to).
    case applicationModal
    /// A separate, non-modal window.
    case window

    /// The parent window of a sheet.
    public var parent: NSWindow? {
        if case .sheet(let parent) = self { return parent }
        return nil
    }
}

/// Shows and removes dialog windows. Controllers never call `beginSheet` or `runModal`
/// themselves, so every controller runs off-screen in tests with `RecordingDialogHost` (ExplorerDialogsUITestSupport).
@MainActor
public protocol DialogPresentationHost: AnyObject {
    /// Shows `window` at `placement`. Sheets on a parent that already shows one are queued.
    func present(_ window: NSWindow, placement: DialogPlacement)
    /// Removes `window` (also a queued sheet that was never shown).
    func dismiss(_ window: NSWindow)
}

/// The production host: sheets through `beginSheet(_:completionHandler:)` with an own queue per
/// parent (a queued sheet can be withdrawn when its job is cancelled), app-modal dialogs through
/// `NSApp.runModal(for:)` started on the next main-queue turn (no Swift task is blocked), and
/// separate windows ordered front.
public final class AppKitDialogHost: DialogPresentationHost {
    private struct Queue {
        var current: NSWindow?
        var pending: [NSWindow] = []
    }

    private var queues: [ObjectIdentifier: (parent: NSWindow, queue: Queue)] = [:]
    private var modalWindows: [NSWindow] = []
    private var pendingModal: [NSWindow] = []
    private var standaloneWindows: [NSWindow] = []

    /// A host.
    public init() {}

    public func present(_ window: NSWindow, placement: DialogPlacement) {
        switch placement {
        case .sheet(let parent):
            let key = ObjectIdentifier(parent)
            var entry = queues[key] ?? (parent, Queue())
            if entry.queue.current == nil {
                entry.queue.current = window
                queues[key] = entry
                parent.beginSheet(window, completionHandler: nil)
            } else {
                entry.queue.pending.append(window)
                queues[key] = entry
            }
        case .applicationModal:
            pendingModal.append(window)
            window.center()
            DispatchQueue.main.async { [weak self, weak window] in
                MainActor.assumeIsolated {
                    guard let self, let window, let index = self.pendingModal.firstIndex(of: window) else { return }
                    self.pendingModal.remove(at: index)
                    self.modalWindows.append(window)
                    _ = NSApp.runModal(for: window)
                }
            }
        case .window:
            standaloneWindows.append(window)
            window.center()
            window.makeKeyAndOrderFront(nil)
        }
    }

    public func dismiss(_ window: NSWindow) {
        if let index = pendingModal.firstIndex(of: window) {
            pendingModal.remove(at: index)
            return
        }
        if let index = modalWindows.firstIndex(of: window) {
            modalWindows.remove(at: index)
            if NSApp.modalWindow === window { NSApp.stopModal() }
            window.orderOut(nil)
            return
        }
        if let index = standaloneWindows.firstIndex(of: window) {
            standaloneWindows.remove(at: index)
            window.orderOut(nil)
            return
        }
        for (key, entry) in queues {
            if let index = entry.queue.pending.firstIndex(of: window) {
                var updated = entry
                updated.queue.pending.remove(at: index)
                queues[key] = updated
                return
            }
            if entry.queue.current === window {
                entry.parent.endSheet(window)
                var updated = entry
                if updated.queue.pending.isEmpty {
                    queues[key] = nil
                } else {
                    let next = updated.queue.pending.removeFirst()
                    updated.queue.current = next
                    queues[key] = updated
                    entry.parent.beginSheet(next, completionHandler: nil)
                }
                return
            }
        }
        window.orderOut(nil)
    }
}

/// Decides where a dialog appears for a ``DialogAnchor`` (§5.4, OPS-059, A11Y-G013):
///
/// - Job dialogs (conflicts, errors, questions; `anchor.jobID` set) are sheets on the File
///   Operations window while it is visible, else on the browser window that started the job
///   ("or the browser window when the job is fast"), else on the File Operations window, which
///   is shown first.
/// - Other dialogs are sheets on the anchor's browser window, else app-modal.
@MainActor
public final class DialogPlacementResolver {
    /// The browser window of a window identifier (installed by the composition root).
    public var browserWindow: (UUID) -> NSWindow?
    /// The File Operations window: its visibility and a way to show it (``FileOperationsWindowController``).
    public weak var operationsWindow: (any OperationsWindowProviding)?

    /// A resolver.
    public init(browserWindow: @escaping (UUID) -> NSWindow? = { _ in nil }, operationsWindow: (any OperationsWindowProviding)? = nil) {
        self.browserWindow = browserWindow
        self.operationsWindow = operationsWindow
    }

    /// The placement of a dialog for `anchor`.
    public func placement(for anchor: DialogAnchor) -> DialogPlacement {
        let browser = anchor.windowID.flatMap(browserWindow).flatMap { $0.isVisible ? $0 : nil }
        guard anchor.jobID != nil else {
            return browser.map { .sheet(parent: $0) } ?? .applicationModal
        }
        if let operations = operationsWindow, operations.isOperationsWindowVisible {
            return .sheet(parent: operations.operationsWindow)
        }
        if let browser { return .sheet(parent: browser) }
        if let operations = operationsWindow {
            operations.showOperationsWindowForDecision()
            return .sheet(parent: operations.operationsWindow)
        }
        return .applicationModal
    }
}

/// The File Operations window as a sheet parent (implemented by ``FileOperationsWindowController``).
@MainActor
public protocol OperationsWindowProviding: AnyObject {
    /// The window.
    var operationsWindow: NSWindow { get }
    /// Whether it is on screen.
    var isOperationsWindowVisible: Bool { get }
    /// Shows it so a decision sheet can attach (brings it forward when MacExplorer is active).
    func showOperationsWindowForDecision()
}
