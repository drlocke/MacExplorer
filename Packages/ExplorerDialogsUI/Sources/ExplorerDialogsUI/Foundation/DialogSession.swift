import AppKit
import Foundation

/// Runs one dialog window: presents it through the host, suspends the caller until the dialog
/// finishes, removes the window and returns the result.
///
/// Cancellation (DialogPresenting contract): when the calling task is cancelled — the user
/// cancelled the job from its row while its sheet was shown or queued — the window is removed
/// and ``run(cancelResult:)`` returns `cancelResult`. A task that is already cancelled never
/// shows the window.
@MainActor
public final class DialogSession<Result: Sendable> {
    /// The window the session shows.
    public let window: NSWindow
    private let host: any DialogPresentationHost
    private let placement: DialogPlacement
    private var continuation: CheckedContinuation<Result, Never>?
    private var pendingResult: Result?
    private var cancelResult: Result?
    /// Whether the dialog is currently presented.
    public private(set) var isPresented = false
    /// Whether the session ended (finished or cancelled).
    public private(set) var isFinished = false
    /// Called once after the window was presented (focus, announcements).
    public var onPresented: (() -> Void)?

    /// A session for `window` at `placement`.
    public init(window: NSWindow, host: any DialogPresentationHost, placement: DialogPlacement) {
        self.window = window
        self.host = host
        self.placement = placement
    }

    /// Presents the window and waits for ``finish(_:)`` or task cancellation.
    public func run(cancelResult: Result) async -> Result {
        guard !isFinished else { return pendingResult ?? cancelResult }
        self.cancelResult = cancelResult
        if Task.isCancelled {
            isFinished = true
            return cancelResult
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Result, Never>) in
                if let pendingResult {
                    continuation.resume(returning: pendingResult)
                    return
                }
                self.continuation = continuation
                self.isPresented = true
                self.host.present(self.window, placement: self.placement)
                self.onPresented?()
            }
        } onCancel: { [weak self] in
            Task { @MainActor [weak self] in self?.cancel() }
        }
    }

    /// Ends the dialog with `result` (a button was chosen).
    public func finish(_ result: Result) {
        guard !isFinished else { return }
        isFinished = true
        if isPresented {
            isPresented = false
            host.dismiss(window)
        }
        if let continuation {
            self.continuation = nil
            continuation.resume(returning: result)
        } else {
            pendingResult = result
        }
    }

    /// Ends the dialog with the cancel result (task cancellation).
    public func cancel() {
        guard let cancelResult else { return }
        finish(cancelResult)
    }
}
