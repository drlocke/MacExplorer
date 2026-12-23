#if !DISTRIBUTION
import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerSearch
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

// The off-screen dialog host of `--snapshot-dialog` (MAC-G088, PANE-165). The snapshot mode is
// compiled only without DISTRIBUTION, like every launch argument for tests; it uses these small
// types instead of ExplorerDialogsUI's test-support doubles, which no app build links.

/// A ``DialogPresentationHost`` that keeps the presented windows off screen: the snapshot reads
/// each dialog's texts and picture and closes it.
@MainActor
final class SnapshotDialogHost: DialogPresentationHost {
    /// One presentation.
    struct Presentation {
        /// The window.
        let window: NSWindow
        /// Where it would have been shown.
        let placement: DialogPlacement
    }

    /// Every presentation in order.
    private(set) var presentations: [Presentation] = []
    private var dismissedWindows: [ObjectIdentifier] = []

    func present(_ window: NSWindow, placement: DialogPlacement) {
        presentations.append(Presentation(window: window, placement: placement))
    }

    func dismiss(_ window: NSWindow) {
        dismissedWindows.append(ObjectIdentifier(window))
    }

    /// The presentations that were not dismissed yet, oldest first.
    var visible: [Presentation] {
        presentations.filter { !dismissedWindows.contains(ObjectIdentifier($0.window)) }
    }
}

/// A ``WindowPresenting`` that only tracks visibility (the File Operations window of a snapshot
/// is never ordered front).
@MainActor
final class SnapshotWindowPresenter: WindowPresenting {
    private var visible: Set<ObjectIdentifier> = []

    func orderFront(_ window: NSWindow, makeKey: Bool) { visible.insert(ObjectIdentifier(window)) }
    func orderOut(_ window: NSWindow) { visible.remove(ObjectIdentifier(window)) }
    func isVisible(_ window: NSWindow) -> Bool { visible.contains(ObjectIdentifier(window)) }
}

/// ``SettingsSystemServicing`` of the snapshot's Settings review: fixed answers, and nothing
/// reaches macOS (no login item, no default-app change, no System Settings link, no sound).
@MainActor
final class SnapshotSettingsSystemServices: SettingsSystemServicing {
    func loginItemStatus() async -> LoginItemStatus { .disabled }
    func setOpenAtLogin(_ enabled: Bool) async throws(ExplorerError) {}
    func defaultFileManagerStatus() async -> DefaultFileViewerStatus {
        DefaultFileViewerStatus(folderHandler: .finder, fileViewer: nil, fileViewerIsMacExplorer: false)
    }
    func makeDefaultFileViewer() async throws(ExplorerError) {}
    func restoreFinderAsDefault() async throws(ExplorerError) {}
    func open(_ pane: SystemSettingsPane) {}
    func openLanguageSettings() {}
    func openSystemSettings(_ url: URL) {}
    func openFinderSettings() {}
    var removesOldTrashItems: Bool { false }
    var finderSearchScope: AppSettings.SearchDefaultScope? { nil }
    func systemSoundNames() -> [String] { ["Basso", "Pop", "Tink"] }
    func playSound(_ settingValue: String) {}
    var playsUserInterfaceSounds: Bool { true }
    var appleIntelligence: AIModelAvailability { .available }
    func indexStatus(of mountPoint: URL, isLocal: Bool) async -> IndexStatus { isLocal ? .enabled : .serverSearch }
    func rebuildIndex(of mountPoint: URL) async throws(ExplorerError) {}
    var thumbnailCacheUsage: Int64? { nil }
    func clearThumbnailCache() async {}
    func application(bundleIdentifier: String) async -> ApplicationInfo? { nil }
    func applications(for contentType: UTType) async -> [ApplicationInfo] { [] }
    func relaunch() {}
}
#endif
