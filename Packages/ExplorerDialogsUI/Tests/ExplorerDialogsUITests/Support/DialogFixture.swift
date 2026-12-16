import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerPreview
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import ExplorerDialogsUI

// MARK: - Fakes

/// An accessibility source with settable values.
@MainActor
final class FakeAccessibilitySource: AccessibilityEnvironment.Source {
    var current: AccessibilityEnvironment.Snapshot
    private var handler: (@MainActor () -> Void)?

    init(_ snapshot: AccessibilityEnvironment.Snapshot = .standard) {
        current = snapshot
    }

    func snapshot() -> AccessibilityEnvironment.Snapshot { current }

    func observeChanges(_ handler: @escaping @MainActor () -> Void) -> AnyObject {
        self.handler = handler
        return self
    }

    func change(_ update: (inout AccessibilityEnvironment.Snapshot) -> Void) {
        update(&current)
        handler?()
    }
}

/// Test images.
nonisolated enum TestImages {
    static func solid(pixels: Int = 32, gray: CGFloat = 0.5) -> CGImage {
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(CGColor(gray: gray, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: pixels, height: pixels))
        guard let image = context?.makeImage() else { preconditionFailure("bitmap context") }
        return image
    }
}

/// An image provider that returns solid images and counts requests.
final class FakeImageProvider: ItemImageProviding, @unchecked Sendable {
    struct Counts: Sendable {
        var icons = 0
        var thumbnails = 0
        var thumbnailURLs: [URL] = []
    }

    let image = TestImages.solid(gray: 0.4)
    private let counts = Mutex(Counts())

    var snapshot: Counts { counts.withLock { $0 } }

    func placeholderIcon(for request: IconRequest) -> IconImage? {
        IconImage(cgImage: image, pointSize: request.pointSize, scale: request.scale)
    }

    func icon(for request: IconRequest) async -> IconImage? {
        counts.withLock { $0.icons += 1 }
        return IconImage(cgImage: image, pointSize: request.pointSize, scale: request.scale)
    }

    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? { nil }

    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome {
        counts.withLock {
            $0.thumbnails += 1
            $0.thumbnailURLs.append(request.url)
        }
        return .thumbnail(ThumbnailImage(cgImage: image, scale: request.scale, source: .quickLook))
    }

    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? { nil }

    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? { nil }
}

/// A `FileOperationRunning` whose updates the test sends directly (any progress snapshot).
nonisolated final class ScriptedOperationRunner: FileOperationRunning, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var continuations: [AsyncStream<OperationUpdate>.Continuation] = []
    private var controls: [(String, UUID?)] = []
    private var jobs: [UUID: OperationProgress] = [:]

    func updates() -> AsyncStream<OperationUpdate> {
        let (stream, continuation) = AsyncStream.makeStream(of: OperationUpdate.self)
        lock.withLock { continuations.append(continuation) }
        return stream
    }

    func send(_ update: OperationUpdate) {
        let targets = lock.withLock { continuations }
        for continuation in targets { continuation.yield(update) }
    }

    func submit(_ job: any OperationJob) async -> UUID {
        let id = UUID()
        var progress = job.initialProgress
        progress.id = id
        lock.withLock { jobs[id] = progress }
        send(.submitted(progress))
        return id
    }

    func outcome(of id: UUID) async throws -> OperationOutcome { OperationOutcome() }
    func pause(_ id: UUID) async { lock.withLock { controls.append(("pause", id)) } }
    func resume(_ id: UUID) async { lock.withLock { controls.append(("resume", id)) } }
    func cancel(_ id: UUID) async { lock.withLock { controls.append(("cancel", id)) } }
    func cancelAll() async { lock.withLock { controls.append(("cancelAll", nil)) } }
    func startNow(_ id: UUID) async { lock.withLock { controls.append(("startNow", id)) } }

    var controlCalls: [(String, UUID?)] { lock.withLock { controls } }
}

/// A job with a scripted initial progress.
nonisolated struct ScriptedJob: OperationJob {
    var kind: FileOperationKind
    var initialProgress: OperationProgress
    var involvedVolumeURLs: [URL] = []

    func run(in context: any OperationContext) async throws -> OperationOutcome { OperationOutcome() }
}

/// A report destination that returns a fixed URL.
final class FixedReportDestination: ReportDestinationChoosing {
    let url: URL?
    private(set) var suggestedNames: [String] = []

    init(url: URL?) {
        self.url = url
    }

    func chooseReportDestination(suggestedName: String, for window: NSWindow?) async -> URL? {
        suggestedNames.append(suggestedName)
        return url
    }
}

// MARK: - Fixture

/// An app model over the Model's fakes (a scripted operation runner), a dialog environment, a
/// recording host and recording system actions. Nothing is shown on screen.
@MainActor
final class DialogFixture {
    let temp: TemporaryDirectory
    let testPasteboard: TestPasteboard
    let fakes: FakeServices
    let runner: ScriptedOperationRunner
    let app: AppModel
    let accessibilitySource: FakeAccessibilitySource
    let accessibility: AccessibilityEnvironment
    let images: FakeImageProvider
    let systemActions = RecordingDialogSystemActions()
    let host = RecordingDialogHost()
    let environment: DialogEnvironment
    var announcements: [(String, AnnouncementPriority)] = []
    /// The navigation announcements of dialogs (tab names, result counts, A11Y-G020).
    var navigationAnnouncements: [(String, AnnouncementPriority)] = []
    /// The refused actions with their messages (A11Y-G121).
    var refusals: [String] = []
    var alertSounds = 0
    var openedFolders: [URL] = []
    var openedItems: [URL] = []
    var shownItems: [[URL]] = []
    var isActive = true
    var lacksFullDiskAccess = false

    private init(temp: TemporaryDirectory, testPasteboard: TestPasteboard, fakes: FakeServices, runner: ScriptedOperationRunner, app: AppModel,
                 source: FakeAccessibilitySource) {
        self.temp = temp
        self.testPasteboard = testPasteboard
        self.fakes = fakes
        self.runner = runner
        self.app = app
        accessibilitySource = source
        accessibility = AccessibilityEnvironment(source: source)
        images = FakeImageProvider()
        environment = DialogEnvironment(app: app, accessibility: accessibility, imageProvider: images, systemActions: systemActions,
                                        pasteboard: testPasteboard.pasteboard)
        environment.announce = { [weak self] text, priority in self?.announcements.append((text, priority)) }
        environment.announceNavigation = { [weak self] text, priority in self?.navigationAnnouncements.append((text, priority)) }
        environment.reportRefusal = { [weak self] message in self?.refusals.append(message) }
        environment.playAlertSound = { [weak self] in self?.alertSounds += 1 }
        environment.isApplicationActive = { [weak self] in self?.isActive ?? true }
        environment.lacksFullDiskAccess = { [weak self] in self?.lacksFullDiskAccess ?? false }
    }

    isolated deinit {
        app.tearDown()
    }

    /// A fixture; `settings` are stored before the model starts, `managed` are forced by a
    /// configuration profile.
    static func make(settings: [String: SettingValue] = [:], managed: [String: SettingValue] = [:], finder: [String: SettingValue] = [:],
                     accessibility: AccessibilityEnvironment.Snapshot = .standard,
                     configure: (TemporaryDirectory, FakeServices) throws -> Void = { _, _ in }) async throws -> DialogFixture {
        let temp = try TemporaryDirectory(prefix: "ExplorerDialogsUITests")
        let pasteboard = TestPasteboard()
        let home = try temp.createFolder("Users/alex")
        let fakes = FakeServices(homeDirectory: home, pasteboard: pasteboard.pasteboard)
        try configure(temp, fakes)
        let runner = ScriptedOperationRunner()
        var services = fakes.makeAppServices()
        services.operations = runner
        let stores = managed.isEmpty && finder.isEmpty
            ? await ModelTestHarness.makeStores(directory: temp.url("store"), homeDirectory: home, settings: settings)
            : await makeManagedStores(directory: temp.url("store"), homeDirectory: home, settings: settings, managed: managed, finder: finder)
        let app = AppModel(services: services, stores: stores)
        return DialogFixture(temp: temp, testPasteboard: pasteboard, fakes: fakes, runner: runner, app: app, source: FakeAccessibilitySource(accessibility))
    }

    /// Stores like `ModelTestHarness.makeStores` with managed preferences.
    private static func makeManagedStores(directory: URL, homeDirectory: URL, settings: [String: SettingValue],
                                          managed: [String: SettingValue], finder: [String: SettingValue] = [:]) async -> StoreSet {
        let environment = StoreEnvironment(directory: StoreDirectory(url: directory), homeDirectory: homeDirectory, coalescingInterval: .milliseconds(10))
        let options = StoreSet.Options(
            settings: SettingsStore.Options(storage: InMemorySettingsStorage(), managedPreferences: StaticManagedPreferences(managed), launchArguments: [],
                                            finderPreferences: FinderPreferencesReader(domains: StaticPreferenceDomains([FinderPreferencesReader.finderDomain: finder])),
                                            seedsFromFinder: false, coalescingInterval: .milliseconds(10)),
            quickAccess: .defaults(inHome: homeDirectory),
            recentItems: RecentItemsStore.Options(excludedRoots: []),
            session: SessionStore.Options(coalescingInterval: .milliseconds(10)),
            tagColorResolver: StaticTagColorResolver(),
            savedSearchDirectory: directory.appending(component: "Saved Searches", directoryHint: .isDirectory)
        )
        let stores = await StoreSet.open(environment, options: options)
        if !settings.isEmpty {
            _ = stores.settings.update { document in
                for (key, value) in settings { _ = document.setStoredValue(value, forKey: key) }
            }
        }
        return stores
    }

    var scheduler: ManualScheduler { fakes.scheduler }
    var center: FileOperationCenter { app.operations }

    /// Changes a setting and waits until the model mirrors it.
    func set<Value: Equatable>(_ value: Value, for key: SettingKey<Value>) async throws {
        _ = app.stores.settings.set(value, for: key)
        try await eventuallyOnMain("setting \(key.name) propagates") { self.app.settings[key] == value }
    }

    /// Installs the navigation closures (as a later round will).
    func installNavigation() {
        environment.openFolder = { [weak self] in self?.openedFolders.append($0) }
        environment.openItem = { [weak self] in self?.openedItems.append($0) }
        environment.showItems = { [weak self] in self?.shownItems.append($0) }
    }

    /// Submits a job with `progress` and waits until the center shows it.
    @discardableResult
    func submit(_ progress: OperationProgress, destination: URL? = nil) async throws -> UUID {
        let id = await center.submit(job: ScriptedJob(kind: progress.kind, initialProgress: progress), origin: .none, destination: destination,
                                     itemCount: progress.totalItems)
        try await eventuallyOnMain { self.center.job(id) != nil }
        return id
    }

    /// Sends a progress snapshot of job `id` and waits until the center has it.
    func report(_ id: UUID, _ update: (inout OperationProgress) -> Void, detail: OperationStatusDetail? = nil) async throws {
        guard var progress = center.job(id)?.progress else { throw FixtureError.missingJob }
        update(&progress)
        progress.id = id
        runner.send(.progress(progress, detail: detail))
        let expected = progress
        try await eventuallyOnMain { self.center.job(id)?.progress == expected }
    }

    /// Finishes job `id`.
    func finish(_ id: UUID, outcome: OperationOutcome = OperationOutcome()) async throws {
        guard var progress = center.job(id)?.progress else { throw FixtureError.missingJob }
        progress.phase = outcome.wasCancelled ? .cancelled : .finished
        runner.send(.finished(progress, outcome))
        try await eventuallyOnMain { self.center.job(id)?.isFinished == true }
    }

    /// Fails job `id`.
    func fail(_ id: UUID, failure: OperationFailure) async throws {
        guard var progress = center.job(id)?.progress else { throw FixtureError.missingJob }
        progress.phase = .failed
        runner.send(.failed(progress, failure))
        try await eventuallyOnMain { self.center.job(id)?.isFinished == true }
    }

    /// Waits a few main-actor turns.
    func settle() async {
        for _ in 0..<5 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(20))
        for _ in 0..<5 { await Task.yield() }
    }

    /// Waits until the host shows `count` windows (visible, not dismissed).
    func waitForPresentation(count: Int = 1) async throws -> RecordingDialogHost.Presentation {
        try await eventuallyOnMain("\(count) dialog(s) presented") { self.host.visible.count >= count }
        guard let presentation = host.visible.last else { throw FixtureError.missingDialog }
        return presentation
    }

    /// A URL under the fake home.
    func url(_ path: String) -> URL { temp.url("Users/alex/" + path) }

    /// Opens a key browser window at a folder under the fake home (added to the fake file
    /// system) and waits until its view is resolved.
    @discardableResult
    func openWindow(at relativePath: String) async throws -> WindowModel {
        let folder = url(relativePath)
        fakes.fileSystem.addFolder(folder.path(percentEncoded: false))
        return try await openWindow(at: .folder(folder))
    }

    /// Opens a key browser window at a location and waits until it loaded (folders: until
    /// their view is resolved).
    @discardableResult
    func openWindow(at location: Location) async throws -> WindowModel {
        let window = await app.openWindow(at: location)
        app.keyWindowID = window.id
        if let tab = window.activeTab { try await waitUntilResolved(tab) }
        return window
    }

    /// Waits until a tab finished navigating; a folder tab also until its view is resolved.
    func waitUntilResolved(_ tab: TabModel) async throws {
        try await eventuallyOnMain("\(tab.location) loads") {
            guard !tab.isNavigating else { return false }
            if case .folder = tab.location { return tab.resolvedView.resolution != nil }
            return true
        }
    }
}

enum FixtureError: Error {
    case missingJob
    case missingDialog
    case missingView
}

// MARK: - Events and views

/// A key-down event.
@MainActor
func keyEvent(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], window: NSWindow? = nil) -> NSEvent {
    guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                       windowNumber: window?.windowNumber ?? 0, context: nil, characters: characters,
                                       charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode) else {
        preconditionFailure("key event")
    }
    return event
}

/// Common keys.
@MainActor
enum Keys {
    static var returnKey: NSEvent { keyEvent("\r", keyCode: 36) }
    static var escape: NSEvent { keyEvent("\u{1b}", keyCode: 53) }
    static var commandPeriod: NSEvent { keyEvent(".", keyCode: 47, modifiers: .command) }
    static var space: NSEvent { keyEvent(" ", keyCode: 49) }
    static var left: NSEvent { keyEvent(String(UnicodeScalar(UInt16(NSLeftArrowFunctionKey)) ?? " "), keyCode: 123) }
    static var right: NSEvent { keyEvent(String(UnicodeScalar(UInt16(NSRightArrowFunctionKey)) ?? " "), keyCode: 124) }
    static func command(_ character: String, keyCode: UInt16) -> NSEvent { keyEvent(character, keyCode: keyCode, modifiers: .command) }
    static var commandR: NSEvent { command("r", keyCode: 15) }
    static var commandS: NSEvent { command("s", keyCode: 1) }
    static var commandL: NSEvent { command("l", keyCode: 37) }
    static var commandT: NSEvent { command("t", keyCode: 17) }
}

/// Delivers a key-down event to a presented dialog window like AppKit does in the app: the
/// dialog key monitor first (⎋ and ⌘. of alerts), then the window's key equivalents.
@MainActor
@discardableResult
func deliver(_ event: NSEvent, to window: NSWindow) -> Bool {
    if DialogKeyMonitor.shared.handle(event, in: window) { return true }
    return window.performKeyEquivalent(with: event)
}

extension NSView {
    /// Every descendant (depth first).
    var allSubviews: [NSView] { subviews + subviews.flatMap(\.allSubviews) }
}

extension NSWindow {
    /// The descendant with an accessibility identifier.
    func view(identifier: String) -> NSView? {
        contentView?.allSubviews.first { $0.accessibilityIdentifier() == identifier }
    }

    /// The button with an accessibility identifier.
    func button(identifier: String) -> NSButton? {
        view(identifier: identifier) as? NSButton
    }

    /// The visible text of every label.
    var allLabelTexts: [String] {
        (contentView?.allSubviews ?? []).compactMap { ($0 as? NSTextField)?.stringValue }.filter { !$0.isEmpty }
    }
}

/// Runs `body` in a forced language.
@MainActor
func inLanguage<T>(_ language: String, _ body: () async throws -> T) async rethrows -> T {
    try await LocalizationOverride.$language.withValue(language) { try await body() }
}

/// A job progress snapshot.
nonisolated func progress(_ kind: FileOperationKind = .copy, source: String? = "Documents", destination: String? = "Downloads", items: Int? = 3,
                          bytes: Int64? = nil, done: Int = 0, doneBytes: Int64 = 0, phase: OperationProgress.Phase = .running,
                          current: String? = nil, started: Date = Date(timeIntervalSinceReferenceDate: 800_000_000), updated: Date? = nil,
                          speed: Double? = nil, samples: [OperationProgress.SpeedSample] = []) -> OperationProgress {
    OperationProgress(kind: kind, phase: phase, sourceName: source, destinationName: destination, totalItems: items, totalBytes: bytes,
                      completedItems: done, completedBytes: doneBytes, currentItemName: current, startedAt: started, updatedAt: updated,
                      bytesPerSecond: speed, speedSamples: samples)
}

/// A file conflict.
nonisolated func conflict(_ name: String, kind: ConflictResolution.Kind = .fileOntoFile, sourceSize: Int64? = 1_024, destinationSize: Int64? = 2_048,
                          sourceDate: Date? = Date(timeIntervalSinceReferenceDate: 800_000_000),
                          destinationDate: Date? = Date(timeIntervalSinceReferenceDate: 790_000_000),
                          remaining: Int = 0, fat: Bool = false) -> FileConflict {
    FileConflict(kind: kind, source: URL(filePath: "/Users/alex/Documents/\(name)"), destination: URL(filePath: "/Users/alex/Downloads/\(name)"),
                 sourceSize: sourceSize, sourceDateModified: sourceDate, destinationSize: destinationSize, destinationDateModified: destinationDate,
                 remainingConflictsOfSameKind: remaining, destinationHasCoarseTimestamps: fat)
}
