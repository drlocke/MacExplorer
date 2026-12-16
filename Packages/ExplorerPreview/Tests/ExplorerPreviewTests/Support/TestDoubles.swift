import AppKit
import CoreGraphics
import ExplorerCore
import Foundation
import Quartz
import Synchronization
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// A thumbnail generator that records requests, can delay and fail, and tracks concurrency.
final class FakeThumbnailGenerator: ThumbnailGenerating {
    struct State {
        var calls: [ThumbnailRequest] = []
        var running = 0
        var peak = 0
        var runningPerVolume: [String: Int] = [:]
        var peakPerVolume: [String: Int] = [:]
        var finished = 0
    }

    let delay: Duration
    let result: @Sendable (ThumbnailRequest) throws -> ThumbnailImage
    private let state = Mutex(State())

    init(delay: Duration = .zero, result: (@Sendable (ThumbnailRequest) throws -> ThumbnailImage)? = nil) {
        self.delay = delay
        self.result = result ?? { request in
            ThumbnailImage(cgImage: TestImages.solid(width: request.pixelSize, height: request.pixelSize), scale: request.scale, source: .imageIO)
        }
    }

    var calls: [ThumbnailRequest] { state.withLock { $0.calls } }
    var callCount: Int { state.withLock { $0.calls.count } }
    var peakConcurrency: Int { state.withLock { $0.peak } }
    var finished: Int { state.withLock { $0.finished } }
    func peak(forVolume volume: String) -> Int { state.withLock { $0.peakPerVolume[volume] ?? 0 } }

    func makeThumbnail(for request: ThumbnailRequest) async throws -> ThumbnailImage {
        let volume = request.volumeID ?? "local"
        state.withLock { state in
            state.calls.append(request)
            state.running += 1
            state.peak = max(state.peak, state.running)
            state.runningPerVolume[volume, default: 0] += 1
            state.peakPerVolume[volume] = max(state.peakPerVolume[volume] ?? 0, state.runningPerVolume[volume] ?? 0)
        }
        defer {
            state.withLock { state in
                state.running -= 1
                state.runningPerVolume[volume, default: 1] -= 1
                state.finished += 1
            }
        }
        if delay > .zero { try await Task.sleep(for: delay) }
        try Task.checkCancellation()
        return try result(request)
    }
}

/// A Quick Look thumbnailer that returns nothing or a fixed image (File Provider simulation).
struct FakeQuickLookThumbnailer: QuickLookThumbnailing {
    var image: CGImage?
    let counter = Counter()

    func thumbnail(for url: URL, pointSize: CGFloat, scale: CGFloat, iconMode: Bool) async throws -> (CGImage, isLowQuality: Bool)? {
        counter.increment()
        return image.map { ($0, false) }
    }
}

/// A thread-safe counter.
final class Counter: Sendable {
    private let value = Atomic<Int>(0)
    func increment() { value.add(1, ordering: .relaxed) }
    var count: Int { value.load(ordering: .relaxed) }
}

/// An icon source that counts calls.
final class CountingIconSource: IconSource, @unchecked Sendable {
    private let lock = NSLock()
    private var typeCalls: [String] = []
    private var fileCalls: [String] = []
    private var mainThreadFileCalls = 0

    var typeIconCalls: [String] { lock.withLock { typeCalls } }
    var fileIconCalls: [String] { lock.withLock { fileCalls } }
    /// File icon reads that happened on the main thread (TAB-020: must stay 0).
    var fileIconCallsOnMainThread: Int { lock.withLock { mainThreadFileCalls } }

    func typeIcon(for type: UTType) -> NSImage {
        lock.withLock { typeCalls.append(type.identifier) }
        return TestImages.nsImage(color: .systemBlue)
    }

    func fileIcon(forPath path: String) -> NSImage {
        let onMain = Thread.isMainThread
        lock.withLock {
            fileCalls.append(path)
            if onMain { mainThreadFileCalls += 1 }
        }
        return TestImages.nsImage(color: .systemGreen)
    }

    func defaultApplication(for type: UTType) -> URL? { nil }
}

/// A folder listing that counts enumerations.
final class CountingFolderListing: FolderChildListing {
    let enumerations = Counter()
    let base = FileManagerFolderChildListing()

    func firstChildren(of folder: URL, budget: Duration, limit: Int) async -> [URL] {
        enumerations.increment()
        return await base.firstChildren(of: folder, budget: budget, limit: limit)
    }
}

/// An archive listing with fixed contents.
struct FakeArchiveListing: ArchiveListing {
    var contents: ArchiveContents?
    var error: ExplorerError?

    func contents(of archive: URL, password: ArchivePassword?) async throws -> ArchiveContents {
        if let error { throw error }
        return contents ?? ArchiveContents(archiveURL: archive, format: .zip, entries: [])
    }

    func entryData(_ entryPath: String, in archive: URL, password: ArchivePassword?, maximumSize: Int64?) -> AsyncThrowingStream<Data, any Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

/// A font installer that records installs instead of changing the machine's fonts.
final class FakeFontInstaller: FontInstalling, @unchecked Sendable {
    private let lock = NSLock()
    private var installedNames: Set<String> = []
    private var urls: [URL] = []
    var installedURLs: [URL] { lock.withLock { urls } }
    var names: [String] = []

    func isInstalled(postScriptNames: [String]) -> Bool {
        lock.withLock { !postScriptNames.isEmpty && postScriptNames.allSatisfy(installedNames.contains) }
    }

    func install(_ url: URL) async throws {
        let faces = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] ?? []).map {
            CTFontCopyPostScriptName(CTFontCreateWithFontDescriptor($0, 12, nil)) as String
        }
        lock.withLock {
            urls.append(url)
            installedNames.formUnion(faces)
        }
    }
}

/// A display sleep preventer that records its state.
final class FakeSleepPreventer: DisplaySleepPreventing, @unchecked Sendable {
    private let lock = NSLock()
    private var active = false
    private var begins = 0
    var beginCount: Int { lock.withLock { begins } }
    func begin() { lock.withLock { if !active { begins += 1 }; active = true } }
    func end() { lock.withLock { active = false } }
    var isActive: Bool { lock.withLock { active } }
}

/// A preview provider for registry tests.
struct FakeProvider: PreviewProvider {
    var id: PreviewProviderID = PreviewProviderID("fake")
    var displayName: String = "Fake"
    var isRichPreview: Bool = true
    var matches: @Sendable (PreviewItem) -> Bool = { _ in true }
    var active = false
    var delay: Duration = .zero
    var error: (any Error & Sendable)?
    /// Holds the render until the test opens it (timing-independent loading states).
    var gate: Gate?
    let calls = Counter()

    func canPreview(_ item: PreviewItem) -> Bool { matches(item) }
    func isActiveContent(_ item: PreviewItem) -> Bool { active }

    func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        calls.increment()
        if let gate { await gate.wait() }
        if delay > .zero { try await Task.sleep(for: delay) }
        if let error { throw error }
        return FakeContent(providerID: id, item: item)
    }
}

/// Content of the fake provider.
struct FakeContent: PreviewContent {
    var providerID: PreviewProviderID
    var item: PreviewItem
    var media = false

    @MainActor
    func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        FakeContentViewController(content: self, context: context)
    }
}

@MainActor
final class FakeContentViewController: PreviewContentViewController {
    let content: FakeContent
    private(set) var tornDown = false
    private(set) var paused = 0
    private(set) var toggles = 0
    let focusView = FocusableView()

    init(content: FakeContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        container.addSubview(focusView)
        focusView.frame = container.bounds
        view = container
    }

    override func tearDown() { tornDown = true }
    override var mediaURL: URL? { content.media ? content.item.url : nil }
    override func pauseMedia() { paused += 1 }
    override func togglePlayback() -> Bool {
        guard content.media else { return false }
        toggles += 1
        return true
    }
    override var preferredFocusView: NSView? { focusView }
}

/// A view that accepts first responder.
@MainActor
final class FocusableView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

/// Records the pane's delegate calls.
@MainActor
final class RecordingPaneDelegate: PreviewPaneDelegate {
    var opened: [URL] = []
    var revealed: [URL] = []
    var downloads: [PreviewItem] = []
    var privacy = 0
    var extracted: [URL] = []
    var external: [URL] = []
    var returns = 0

    func previewPane(_ pane: PreviewPaneViewController, open url: URL) { opened.append(url) }
    func previewPane(_ pane: PreviewPaneViewController, revealOriginalOf url: URL) { revealed.append(url) }
    func previewPane(_ pane: PreviewPaneViewController, download item: PreviewItem) { downloads.append(item) }
    func previewPaneOpenPrivacySettings(_ pane: PreviewPaneViewController) { privacy += 1 }
    func previewPane(_ pane: PreviewPaneViewController, extractAll archiveURL: URL) { extracted.append(archiveURL) }
    func previewPane(_ pane: PreviewPaneViewController, openExternal url: URL) { external.append(url) }
    func previewPaneReturnFocusToItemList(_ pane: PreviewPaneViewController) { returns += 1 }
}

/// A Quick Look panel stand-in.
@MainActor
final class FakeQuickLookPanel: QuickLookPanelProtocol {
    var isVisible = false
    var dataSource: (any QLPreviewPanelDataSource)?
    var delegate: (any QLPreviewPanelDelegate)?
    var displayState: Any?
    var isInFullScreenMode = false
    var onCurrentIndexChange: ((Bool) -> Void)?
    var reloads = 0
    var refreshes = 0
    var controllerUpdates = 0
    /// What `updateController()` does (another surface may take control).
    var onUpdateController: (() -> Void)?
    private var index = 0

    var currentPreviewItemIndex: Int {
        get { index }
        set {
            guard newValue != index else { return }
            onCurrentIndexChange?(true)
            index = newValue
            onCurrentIndexChange?(false)
        }
    }

    func reloadData() { reloads += 1 }
    func refreshCurrentPreviewItem() { refreshes += 1 }
    func updateController() {
        controllerUpdates += 1
        onUpdateController?()
    }
    func makeKeyAndOrderFront(_ sender: Any?) { isVisible = true }
    func orderOut(_ sender: Any?) {
        isVisible = false
        isInFullScreenMode = false
    }
    func enterFullScreen() -> Bool {
        isVisible = true
        isInFullScreenMode = true
        return true
    }
    func exitFullScreen() { isInFullScreenMode = false }
    /// The window that stands in for the panel's own window (key events, MAC-G005).
    var window: NSWindow?
    func isPanelWindow(_ window: NSWindow?) -> Bool { window != nil && window === self.window }

    /// The number of items the data source reports.
    var itemCount: Int { dataSource?.numberOfPreviewItems(in: nil) ?? 0 }

    /// The entry at an index.
    func entry(at index: Int) -> PreviewEntry? { dataSource?.previewPanel(nil, previewItemAt: index) as? PreviewEntry }
}

/// Records a Quick Look host's calls.
@MainActor
final class RecordingQuickLookHost: QuickLookPanelHost {
    var shown: [(QuickLookItem, Int)] = []
    var closed: [QuickLookItem?] = []
    var frame = NSRect(x: 10, y: 20, width: 32, height: 32)
    var handledKeys: [UInt16] = []

    func quickLookPanel(_ controller: QuickLookPanelController, didShow item: QuickLookItem, at index: Int) { shown.append((item, index)) }
    func quickLookPanel(_ controller: QuickLookPanelController, handle event: NSEvent) -> Bool {
        handledKeys.append(event.keyCode)
        return true
    }
    func quickLookPanel(_ controller: QuickLookPanelController, sourceFrameOnScreenFor item: QuickLookItem) -> NSRect { frame }
    func quickLookPanelDidClose(_ controller: QuickLookPanelController, lastItem: QuickLookItem?) { closed.append(lastItem) }
}

/// Seeded random numbers (shuffle tests).
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state
    }
}

/// Test conditions.
extension PreviewSystemConditions {
    static func testing(reduceMotion: Bool = false, animatedImages: Bool = true, thermal: ProcessInfo.ThermalState = .nominal,
                        processors: Int = 8, memory: UInt64 = 8 << 30) -> PreviewSystemConditions {
        PreviewSystemConditions(thermalState: { thermal }, physicalMemory: memory, processorCount: processors,
                                reduceMotion: { reduceMotion }, animatedImagesEnabled: { animatedImages })
    }
}

/// A one-shot gate: `wait()` suspends until `open()` was called.
final class Gate: Sendable {
    private struct State {
        var isOpen = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumeNow = state.withLock { state -> Bool in
                if state.isOpen { return true }
                state.waiters.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    func open() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.isOpen = true
            defer { state.waiters = [] }
            return state.waiters
        }
        for waiter in waiters { waiter.resume() }
    }
}

/// The target of a test menu item; counts how often its action ran.
@MainActor
final class MenuActionRecorder: NSObject {
    private(set) var count = 0
    var onRecord: (() -> Void)?

    @objc func record(_ sender: Any?) {
        count += 1
        onRecord?()
    }
}
