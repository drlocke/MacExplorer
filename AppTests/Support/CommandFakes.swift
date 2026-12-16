import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerOperations
import ExplorerPreview
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import MacExplorer

/// Drive services that never touch a real disk: ejects, burns and images are recorded and
/// answered with "nothing happened" (no volume of the machine is ever ejected), and the burner
/// probe answers what the test sets (CMD-282).
nonisolated final class RecordingDriveServices: DriveServicing {
    private struct State {
        var hasBurner = false
        var ejected: [VolumeID] = []
    }

    private let state = Mutex(State())

    /// A recorder; `hasBurner` is what ``hasDiscBurner()`` reports.
    init(hasBurner: Bool = false) {
        state.withLock { $0.hasBurner = hasBurner }
    }

    /// Changes whether a disc burner is connected.
    func setHasBurner(_ value: Bool) {
        state.withLock { $0.hasBurner = value }
    }

    /// The volumes an eject was asked for, in order (none is ejected).
    var ejectedVolumes: [VolumeID] { state.withLock { $0.ejected } }

    func hasDiscBurner() async -> Bool { state.withLock { $0.hasBurner } }

    func ejectPlan(for volume: VolumeRecord, in list: VolumeList) -> EjectPlan {
        EjectPlan(volume: volume, otherVolumesOnDisk: [], method: .unmountOnly)
    }

    func eject(_ plan: EjectPlan, scope: EjectScope, force: Bool, notifiesWhenRemovable: Bool) async throws(EjectFailure) -> [VolumeID] {
        state.withLock { $0.ejected.append(plan.volume.id) }
        return []
    }

    func trashSummary(of volume: VolumeRecord) async -> VolumeTrashSummary? { nil }

    func attachDiskImage(_ image: URL, options: DiskImageAttachOptions) async throws(ExplorerError) -> DiskImageAttachResult {
        throw ExplorerError(.unsupported, url: image)
    }

    func verifyDiskImage(_ image: URL) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, url: image)
    }

    func sourceImage(of volume: VolumeRecord) async -> URL? { nil }

    func createDiskImage(fromFolder folder: URL, options: DiskImageCreationOptions,
                         progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) -> URL {
        throw ExplorerError(.unsupported, url: folder)
    }

    func burnImage(_ image: URL, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, url: image)
    }

    func burnFiles(_ items: [URL], title: String, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, itemName: title)
    }

    func eraseDisc(quick: Bool) async throws(ExplorerError) {
        throw ExplorerError(.unsupported)
    }

    func mountDisk(bsdName: String) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, itemName: bsdName)
    }

    func checkVolume(_ volume: VolumeRecord, repair: Bool) async throws(ExplorerError) -> VolumeCheckReport {
        throw ExplorerError(.unsupported, url: volume.mountPoint)
    }
}

/// Records slide shows instead of showing one (`media.slideShow`).
final class RecordingSlideShow: SlideShowPresenting {
    private(set) var started: [(items: [URL], startIndex: Int)] = []

    func startSlideShow(of items: [URL], startIndex: Int) {
        started.append((items, startIndex))
    }
}

/// Visual Look Up's analysis without VisionKit: supported, no subjects found.
final class FakeImageLookUp: ImageLookUpAnalyzing {
    private(set) var analyzed = 0

    var isSupported: Bool { true }

    func analyze(_ image: CGImage) async throws -> ImageLookUpResult {
        analyzed += 1
        return ImageLookUpResult(hasLookUpSubjects: false)
    }
}

/// On-device AI that reports itself available and answers nothing (the Ask panel and
/// Summarize are enabled without Apple Intelligence on the test machine).
nonisolated final class AvailableAI: AIServicing {
    var availability: AIModelAvailability { .available }

    func summarize(_ url: URL, languageCode: String) -> AsyncThrowingStream<SummaryEvent, any Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func answer(_ question: String, about url: URL, languageCode: String) async throws(ExplorerError) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

/// Default apps of a fixed table that never changes a Launch Services default.
nonisolated final class FixedDefaultApps: DefaultAppsProviding {
    private let application: ApplicationInfo?
    private let changes = Mutex<[String]>([])

    /// Every type and scheme opens with `application`.
    init(application: ApplicationInfo?) {
        self.application = application
    }

    /// The defaults the sheet tried to change (none is changed).
    var requestedChanges: [String] { changes.withLock { $0 } }

    func defaultApplication(for contentType: UTType) async -> ApplicationInfo? { application }
    func applications(for contentType: UTType) async -> [ApplicationInfo] { application.map { [$0] } ?? [] }
    func defaultApplication(forURLScheme scheme: String) async -> ApplicationInfo? { application }
    func applications(forURLScheme scheme: String) async -> [ApplicationInfo] { application.map { [$0] } ?? [] }

    func setDefaultApplication(_ applicationURL: URL, for contentType: UTType) async throws(ExplorerError) {
        changes.withLock { $0.append(contentType.identifier) }
    }

    func setDefaultApplication(_ applicationURL: URL, forURLScheme scheme: String) async throws(ExplorerError) {
        changes.withLock { $0.append(scheme) }
    }
}

/// The parts of the real dialog coordinator the hosted tests drive: dialogs are built for real
/// and recorded by the host instead of being shown (no app-modal session, nothing on screen).
@MainActor
final class DialogHarness {
    let fixture: AppTestFixture
    let host: RecordingDialogHost
    let presenter: RecordingWindowPresenter

    private init(fixture: AppTestFixture, host: RecordingDialogHost, presenter: RecordingWindowPresenter) {
        self.fixture = fixture
        self.host = host
        self.presenter = presenter
    }

    /// A fixture whose `AppModel.dialogs` is ExplorerDialogsUI's coordinator over a recording
    /// host; with `hooks` its operation engine runs with I/O hooks; `settingsSystem` replaces the
    /// live login-item and default-app services (nothing of the Mac is read or changed);
    /// `configure` adjusts the configuration further.
    static func make(hooks: IOHooks? = nil, settingsSystem: (any SettingsSystemServicing)? = nil,
                     configure: (inout AppConfiguration) -> Void = { _ in }) async throws -> DialogHarness {
        let host = RecordingDialogHost()
        let presenter = RecordingWindowPresenter()
        let setUp: (inout AppConfiguration) -> Void = { configuration in
            configuration.makeDialogs = { environment in
                DialogPresenterFactory.make(for: environment, host: host, windowPresenter: presenter, settingsSystem: settingsSystem)
            }
            configure(&configuration)
        }
        let fixture = if let hooks {
            try await AppTestFixture.make(hooks: hooks, configure: setUp)
        } else {
            try await AppTestFixture.make(configure: setUp)
        }
        return DialogHarness(fixture: fixture, host: host, presenter: presenter)
    }

    /// The coordinator.
    var coordinator: DialogCoordinator {
        get throws { try #require(fixture.app.dialogs as? DialogCoordinator, "the fixture uses the dialog coordinator") }
    }

    /// Waits until more than `count` dialogs were presented and returns the newest window.
    func waitForPresentation(after count: Int, _ what: String) async throws -> NSWindow {
        try await eventuallyOnMain(timeout: .seconds(10), "\(what) is presented") { self.host.presentations.count > count }
        return try #require(host.presentations.last).window
    }

    /// Tears the fixture down.
    func tearDown() {
        for presentation in host.visible { presentation.window.close() }
        fixture.tearDown()
    }
}

/// A process runner that records its requests and runs nothing (`diskutil`, `hdiutil` …): every
/// tool "succeeds" without output.
nonisolated final class RecordingProcessRunner: ProcessRunning {
    private let recorded = Mutex<[ProcessRequest]>([])

    /// The requests in order.
    var requests: [ProcessRequest] { recorded.withLock { $0 } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        recorded.withLock { $0.append(request) }
        return ProcessResult(exitStatus: 0)
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        recorded.withLock { $0.append(request) }
        return AsyncThrowingStream { continuation in
            continuation.yield(.exited(status: 0, terminatedBySignal: false))
            continuation.finish()
        }
    }
}

/// The versions of one cloud item: the current one and one conflict from another Mac; the
/// resolver's actions are recorded, nothing touches `NSFileVersion`.
nonisolated final class ScriptedVersionStore: CloudVersionStoring {
    private let state: Mutex<(versions: [CloudFileVersion], actions: [String])>

    /// A store with these versions.
    init(versions: [CloudFileVersion]) {
        state = Mutex((versions, []))
    }

    /// The actions in order ("replace v2", "copy v2", "resolve v2", "removeOthers").
    var actions: [String] { state.withLock { $0.actions } }

    func versions(of url: URL) throws -> [CloudFileVersion] { state.withLock { $0.versions } }
    func replaceItem(at url: URL, with versionID: String) throws { state.withLock { $0.actions.append("replace \(versionID)") } }
    func copyVersion(_ versionID: String, of url: URL, to destination: URL) throws {
        state.withLock { $0.actions.append("copy \(versionID)") }
        try Data("conflict".utf8).write(to: destination)
    }
    func markResolved(_ versionIDs: [String], of url: URL) throws {
        state.withLock { $0.actions.append("resolve \(versionIDs.joined(separator: ","))") }
        state.withLock { state in state.versions.removeAll { versionIDs.contains($0.id) } }
    }
    func removeOtherVersions(of url: URL) throws { state.withLock { $0.actions.append("removeOthers") } }
}

/// An on-device model that answers every prompt with a fixed text (no Foundation Models).
nonisolated final class ScriptedLanguageModel: LanguageModelProviding {
    /// The answer of every prompt.
    let answer: String

    init(answer: String) {
        self.answer = answer
    }

    var availability: AIModelAvailability { .available }
    func supportsLanguage(_ languageCode: String) -> Bool { true }
    var contextSize: Int { 4096 }
    func tokenCount(for text: String) async -> Int? { text.count / 4 }
    func makeSession(instructions: String) -> any LanguageModelSessioning { Session(answer: answer) }

    struct Session: LanguageModelSessioning {
        let answer: String
        func respond(to prompt: String) async throws -> String { answer }
        func streamResponse(to prompt: String) -> AsyncThrowingStream<String, any Error> {
            AsyncThrowingStream { continuation in
                continuation.yield(answer)
                continuation.finish()
            }
        }
    }
}

/// Tool services whose Finder sidebar reader answers what the test sets: an import, or nothing
/// (the reader failed: no Full Disk Access, an unreadable list or the 2-second timeout). Every
/// other tool refuses, so nothing reaches the Dock, Gatekeeper or the uninstaller.
nonisolated final class ScriptedFinderSidebarTools: ToolServicing {
    private let sidebar: FinderSidebarImport?
    private let reads = Mutex(0)

    /// Tools whose reader returns `sidebar`.
    init(sidebar: FinderSidebarImport?) {
        self.sidebar = sidebar
    }

    /// How often the sidebar was read.
    var readCount: Int { reads.withLock { $0 } }

    var folderActionsSetupURL: URL? { nil }

    func addToDock(_ url: URL) async throws(ExplorerError) -> DockIntegration.Outcome { throw ExplorerError(.unsupported, url: url) }
    func assessSecurity(of url: URL) async -> SecurityReport {
        SecurityReport(url: url, signature: .unsigned, isNotarized: nil, gatekeeper: .notAssessed, origin: nil)
    }
    func openUsingRosetta(_ application: URL) async throws(ExplorerError) { throw ExplorerError(.unsupported, url: application) }
    func isValidFont(_ url: URL) async -> Bool { false }
    func openFolderActionsSetup(for folder: URL) async throws(ExplorerError) { throw ExplorerError(.unsupported, url: folder) }

    func finderSidebarFavorites() async -> [FinderFavorite]? {
        await finderSidebarImport()?.favorites
    }

    func finderSidebarImport() async -> FinderSidebarImport? {
        reads.withLock { $0 += 1 }
        return sidebar
    }

    func uninstall(_ options: IntegrationResetOptions) async -> IntegrationResetReport { IntegrationResetReport() }
}
