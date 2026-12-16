import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Quartz
import Testing
@testable import ExplorerChromeUI

// MARK: - Events

@MainActor
extension Events {
    /// A middle-button event (button 2) at a window location: the factory's mouse event with the
    /// button number of its `CGEvent` set, so `locationInWindow` and the window stay intact.
    static func middle(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow?) -> NSEvent {
        let base = mouse(type, at: point, in: window)
        guard let copy = base.cgEvent?.copy() else { return base }
        copy.setIntegerValueField(.mouseEventButtonNumber, value: 2)
        return NSEvent(cgEvent: copy) ?? base
    }

    /// The window location of a view's centre.
    static func center(of view: NSView) -> NSPoint {
        view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    }
}

// MARK: - Quick Look

/// A Quick Look panel that records what it shows (MAC-G001).
@MainActor
final class FakeQuickLookPanel: QuickLookPanelProtocol {
    var isVisible = false
    var dataSource: (any QLPreviewPanelDataSource)?
    var delegate: (any QLPreviewPanelDelegate)?
    var currentPreviewItemIndex = 0
    var displayState: Any?
    var isInFullScreenMode = false
    var onCurrentIndexChange: ((Bool) -> Void)?
    private(set) var reloadCount = 0
    private(set) var updateControllerCount = 0

    func reloadData() { reloadCount += 1 }
    func refreshCurrentPreviewItem() {}
    func updateController() { updateControllerCount += 1 }
    func makeKeyAndOrderFront(_ sender: Any?) { isVisible = true }
    func orderOut(_ sender: Any?) { isVisible = false }
    func enterFullScreen() -> Bool {
        isVisible = true
        isInFullScreenMode = true
        return true
    }
    func exitFullScreen() { isInFullScreenMode = false }

    /// The URLs of the items the panel's data source offers.
    var shownURLs: [URL] {
        guard let source = dataSource as? QuickLookDataSource, let snapshot = source.snapshot else { return [] }
        return snapshot.items.compactMap(\.url)
    }
}

// MARK: - Git

/// A Git provider whose summary can change and that reports repository changes (DEV-127).
final class ChangingGitSummaries: GitSummaryProviding {
    var summary: GitSummary?
    private(set) var requests: [URL] = []
    private var continuations: [AsyncStream<Void>.Continuation] = []

    func summary(for folder: URL) async -> GitSummary? {
        requests.append(folder)
        return summary
    }

    func changes(for folder: URL) -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        continuations.append(continuation)
        return stream
    }

    /// The number of subscribers.
    var subscriberCount: Int { continuations.count }

    /// The repository changed on disk.
    func sendChange() {
        for continuation in continuations { continuation.yield() }
    }
}

// MARK: - Natural language

/// An interpreter with a scripted answer (SRCH-065).
nonisolated final class ScriptedQueryInterpreter: NaturalLanguageInterpreting, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var storedOutcome: Result<NaturalLanguageInterpretation, ExplorerError> = .success(NaturalLanguageInterpretation())
    private var storedAvailable = true

    var outcome: Result<NaturalLanguageInterpretation, ExplorerError> {
        get { lock.withLock { storedOutcome } }
        set { lock.withLock { storedOutcome = newValue } }
    }

    var available: Bool {
        get { lock.withLock { storedAvailable } }
        set { lock.withLock { storedAvailable = newValue } }
    }

    var isAvailable: Bool { available }

    func interpret(_ text: String) async throws -> NaturalLanguageInterpretation {
        try outcome.get()
    }
}

// MARK: - Commands

/// Records `file.rename` with the drive commands' Rename Volume… rule (DEV-016, PANE-031): a
/// volume row of a local, writable volume can be renamed, network volume rows cannot.
@MainActor
final class VolumeRenameRecorder {
    struct Call {
        var payload: CommandPayload?
        var surface: CommandSurface
        var targetKind: ContextMenuLayout.TargetKind?
        var clickedItem: FileItem?
    }

    private(set) var calls: [Call] = []

    init(app: AppModel) {
        let handler = BlockCommandHandler([.fileRename], state: { _, context in
            switch context.targetKind {
            case .navigationNetworkVolume?, .networkVolume?: return CommandState(isEnabled: false, title: .selection(.variant(.renameVolume)))
            case .navigationInternalVolume?, .navigationRemovableVolume?, .internalVolume?, .removableVolume?:
                return CommandState(isEnabled: true, title: .selection(.variant(.renameVolume)))
            default: return context.items.isEmpty ? .disabled : .enabled
            }
        }, perform: { [weak self] _, context in
            self?.calls.append(Call(payload: context.payload, surface: context.surface, targetKind: context.targetKind, clickedItem: context.clickedItem))
            return .performed
        })
        app.commands.register(handler)
    }
}
