import ExplorerCore
import ExplorerModel
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers
@testable import ExplorerCommands

// Recording fakes of the round-2 service protocols of ``CommandEnvironment``. The nonisolated
// ones are `@unchecked Sendable` with every access behind a lock (INSIGHTS: fakes of Sendable
// service protocols); the answers are scriptable.

/// A lock-guarded value for the nonisolated fakes.
nonisolated final class Guarded<Value>: @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    var current: Value { lock.withLock { value } }

    @discardableResult
    func update<Result>(_ body: (inout Value) -> Result) -> Result {
        lock.withLock { body(&value) }
    }
}

// MARK: - Drives

nonisolated final class RecordingDriveServices: DriveServicing, @unchecked Sendable {
    struct State {
        var calls: [String] = []
        var ejectFailures: [EjectFailure] = []
        var trashSummaries: [VolumeID: VolumeTrashSummary] = [:]
        var attachResults: [DiskImageAttachResult] = []
        var attachOptions: [DiskImageAttachOptions] = []
        var verifyError: ExplorerError?
        var createdImage: URL?
        var sourceImage: URL?
        var forcedEjects = 0
        /// The First Aid reports, in order (verify, then repair); a missing one reports no problems.
        var checkReports: [VolumeCheckReport] = []
        var checkError: ExplorerError?
        var createOptions: [DiskImageCreationOptions] = []
        /// The mount support per image file name (default: by the extension).
        var support: [String: DiskImageSupport] = [:]
        /// The error of the next volume rename.
        var renameError: ExplorerError?
        /// The password the encrypted volumes accept (others throw `accessDenied`).
        var volumePassword = "secret"
        /// The password stored in the fake keychain per BSD name.
        var keychain: [String: String] = [:]
        /// The passwords given to `diskutil`, in order (only tests read them).
        var passwordsGiven: [String] = []
        /// Whether a drive that writes discs is connected.
        var hasBurner = false
        /// The drives that write discs (the burner pop-up).
        var burners: [OpticalDrive] = []
        /// The items of every Burn to Disc… / Finish Burning, in order.
        var burnedItems: [[URL]] = []
        /// The burner of each Burn Disc Image (`nil`: the first burner).
        var burnDevices: [String?] = []
        /// The burner of each Burn to Disc… / Finish Burning (`nil`: the first burner).
        var burnFileDevices: [String?] = []
        /// The drive of each Erase Disc… (`nil`: the drive drutil picks).
        var eraseDrives: [String?] = []
        /// The password of an encrypted image: without a password the attach asks for one, a
        /// wrong one throws `accessDenied` (`nil`: images are not encrypted).
        var imagePassword: String?
        /// The error of the next optical eject.
        var opticalEjectError: ExplorerError?
    }

    let state = Guarded(State())

    var calls: [String] { state.current.calls }

    func hasDiscBurner() async -> Bool { state.current.hasBurner }

    func discBurners() async -> [OpticalDrive] { state.current.burners }

    func ejectOpticalDrive(id: String) async throws(ExplorerError) {
        let error: ExplorerError? = state.update { state in
            state.calls.append("ejectOptical:\(id)")
            defer { state.opticalEjectError = nil }
            return state.opticalEjectError
        }
        if let error { throw error }
    }

    func ejectPlan(for volume: VolumeRecord, in list: VolumeList) -> EjectPlan {
        let others = list.volumes.filter { $0.id != volume.id && $0.wholeDiskBSDName != nil && $0.wholeDiskBSDName == volume.wholeDiskBSDName }
        let method: EjectPlan.Method = volume.isNetworkVolume ? .network : (volume.wholeDiskBSDName.map { .disk(physicalWholeDisk: $0) } ?? .unmountOnly)
        return EjectPlan(volume: volume, otherVolumesOnDisk: others, method: method)
    }

    func eject(_ plan: EjectPlan, scope: EjectScope, force: Bool, notifiesWhenRemovable: Bool) async throws(EjectFailure) -> [VolumeID] {
        let failure: EjectFailure? = state.update { state in
            state.calls.append("eject:\(plan.volume.name):\(scope.rawValue)\(force ? ":force" : "")")
            if force { state.forcedEjects += 1 }
            return state.ejectFailures.isEmpty ? nil : state.ejectFailures.removeFirst()
        }
        if let failure { throw failure }
        return scope == .allVolumesOnDisk ? [plan.volume.id] + plan.otherVolumesOnDisk.map(\.id) : [plan.volume.id]
    }

    func trashSummary(of volume: VolumeRecord) async -> VolumeTrashSummary? {
        state.update { state in
            state.calls.append("trashSummary:\(volume.name)")
            return state.trashSummaries[volume.id]
        }
    }

    func attachDiskImage(_ image: URL, options: DiskImageAttachOptions) async throws(ExplorerError) -> DiskImageAttachResult {
        let wrongPassword: Bool = state.update { state in
            guard let expected = state.imagePassword, let given = options.password else { return false }
            return given.value != expected
        }
        if wrongPassword {
            state.update { state in
                state.calls.append("attach:\(image.lastPathComponent)")
                state.attachOptions.append(options)
            }
            throw ExplorerError(.accessDenied, url: image, itemName: image.lastPathComponent)
        }
        return state.update { state in
            state.calls.append("attach:\(image.lastPathComponent)")
            state.attachOptions.append(options)
            if state.imagePassword != nil, options.password == nil { return .needsPassword }
            if state.attachResults.isEmpty {
                let entity = AttachedDiskImage.Entity(bsdName: "disk9s1", mountPoint: URL(filePath: "/Volumes/" + image.deletingPathExtension().lastPathComponent,
                                                                                               directoryHint: .isDirectory))
                return .attached(AttachedDiskImage(imageURL: image, entities: [entity]), wasAlreadyAttached: false)
            }
            return state.attachResults.removeFirst()
        }
    }

    func verifyDiskImage(_ image: URL) async throws(ExplorerError) {
        let error: ExplorerError? = state.update { state in
            state.calls.append("verify:\(image.lastPathComponent)")
            return state.verifyError
        }
        if let error { throw error }
    }

    func sourceImage(of volume: VolumeRecord) async -> URL? { state.current.sourceImage }

    func diskImageSupport(of image: URL) async -> DiskImageSupport {
        state.update { state in
            state.calls.append("support:\(image.lastPathComponent)")
            return state.support[image.lastPathComponent] ?? (image.pathExtension.lowercased() == "vhdx" ? .unsupportedVirtualDisk : .supported)
        }
    }

    func createDiskImage(fromFolder folder: URL, options: DiskImageCreationOptions,
                         progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) -> URL {
        progress(0.5)
        return state.update { state in
            state.calls.append("createImage:\(folder.lastPathComponent):\(options.name)")
            state.createOptions.append(options)
            return state.createdImage ?? folder.deletingLastPathComponent().appending(component: options.name + ".dmg")
        }
    }

    func burnImage(_ image: URL, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        try await burnImage(image, device: nil, options: options, progress: progress)
    }

    func burnImage(_ image: URL, device: String?, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        state.update { state in
            state.calls.append("burnImage:\(image.lastPathComponent):\(options.verifies):\(options.ejects)")
            state.burnDevices.append(device)
        }
    }

    func burnFiles(_ items: [URL], title: String, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        try await burnFiles(items, title: title, device: nil, options: options, progress: progress)
    }

    func burnFiles(_ items: [URL], title: String, device: String?, options: BurnOptions,
                   progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        state.update { state in
            state.calls.append("burnFiles:\(items.count):\(title)")
            state.burnedItems.append(items)
            state.burnFileDevices.append(device)
        }
    }

    func eraseDisc(quick: Bool) async throws(ExplorerError) {
        try await eraseDisc(quick: quick, drive: nil)
    }

    func eraseDisc(quick: Bool, drive: String?) async throws(ExplorerError) {
        state.update { state in
            state.calls.append("erase:\(quick ? "quick" : "full")")
            state.eraseDrives.append(drive)
        }
    }

    func mountDisk(bsdName: String) async throws(ExplorerError) {
        state.update { $0.calls.append("mountDisk:\(bsdName)") }
    }

    func ejectDisk(bsdName: String) async throws(ExplorerError) {
        state.update { $0.calls.append("ejectDisk:\(bsdName)") }
    }

    func renameVolume(_ volume: VolumeRecord, to name: String, administrator: (any AdministratorCommandRunning)?) async throws(ExplorerError) -> String {
        let error: ExplorerError? = state.update { state in
            state.calls.append("renameVolume:\(volume.name):\(name)\(administrator == nil ? "" : ":admin")")
            defer { state.renameError = nil }
            return state.renameError
        }
        if let error { throw error }
        if case .valid(let written) = NameValidator.validateVolumeName(name, fileSystem: volume.fileSystemType) { return written }
        return name
    }

    private func checkPassword(_ password: DiskPassword, call: String) throws(ExplorerError) {
        let accepted = state.update { state in
            state.calls.append(call)
            state.passwordsGiven.append(password.value)
            return password.value == state.volumePassword
        }
        if !accepted { throw ExplorerError(.accessDenied, itemName: call) }
    }

    func encryptVolume(bsdName: String, password: DiskPassword, hint: String?) async throws(ExplorerError) {
        state.update { state in
            state.calls.append("encrypt:\(bsdName):\(hint ?? "-")")
            state.passwordsGiven.append(password.value)
        }
    }

    func decryptVolume(bsdName: String, password: DiskPassword) async throws(ExplorerError) {
        try checkPassword(password, call: "decrypt:\(bsdName)")
    }

    func unlockVolume(bsdName: String, password: DiskPassword) async throws(ExplorerError) {
        try checkPassword(password, call: "unlock:\(bsdName)")
    }

    func changeVolumePassword(bsdName: String, old: DiskPassword, new: DiskPassword, hint: String?) async throws(ExplorerError) {
        try checkPassword(old, call: "changePassword:\(bsdName):\(hint ?? "-")")
        state.update { state in
            state.passwordsGiven.append(new.value)
            state.volumePassword = new.value
        }
    }

    func rememberedVolumePassword(bsdName: String) async -> DiskPassword? {
        state.current.keychain[bsdName].map(DiskPassword.init)
    }

    func rememberVolumePassword(_ password: DiskPassword, bsdName: String, volumeName: String) async throws(ExplorerError) {
        state.update { state in
            state.calls.append("remember:\(bsdName)")
            state.keychain[bsdName] = password.value
        }
    }

    func checkVolume(_ volume: VolumeRecord, repair: Bool) async throws(ExplorerError) -> VolumeCheckReport {
        let (report, error): (VolumeCheckReport, ExplorerError?) = state.update { state in
            state.calls.append("\(repair ? "repair" : "verify")Volume:\(volume.name)")
            let next = state.checkReports.isEmpty ? VolumeCheckReport(foundProblems: false, isRepair: repair, log: "appears to be OK")
                                                  : state.checkReports.removeFirst()
            return (next, state.checkError)
        }
        if let error { throw error }
        return report
    }
}

// MARK: - Network

nonisolated final class RecordingNetworkServices: NetworkServicing, FolderSharingServicing, @unchecked Sendable {
    struct State {
        var calls: [String] = []
        var disconnectFailures: [VolumeID: ExplorerError] = [:]
        var connectAsResult: [URL] = []
        var savedPasswords: Set<String> = []
        var remoteFailure: RemoteAccessFailure?
        var screenSharingURLs: [URL] = []
        var openedAddresses: [URL] = []
        var sharedFolders: Set<String> = []
    }

    let state = Guarded(State())
    var calls: [String] { state.current.calls }

    func disconnect(_ volumes: [VolumeRecord], force: Bool) async -> [VolumeID: ExplorerError] {
        state.update { state in
            state.calls.append("disconnect:\(volumes.map(\.name).joined(separator: ","))\(force ? ":force" : "")")
            var failures: [VolumeID: ExplorerError] = [:]
            for volume in volumes {
                if let failure = state.disconnectFailures[volume.id] {
                    if force { state.disconnectFailures[volume.id] = nil } else { failures[volume.id] = failure }
                }
            }
            return failures
        }
    }

    func connectAs(host: String) async throws(ExplorerError) -> [URL] {
        state.update { state in
            state.calls.append("connectAs:\(host)")
            return state.connectAsResult
        }
    }

    func hasSavedPassword(for server: URL) async -> Bool {
        state.current.savedPasswords.contains(server.absoluteString)
    }

    func forgetPassword(for server: URL) async throws(ExplorerError) -> Int {
        state.update { state in
            state.calls.append("forget:\(server.absoluteString)")
            return state.savedPasswords.remove(server.absoluteString) == nil ? 0 : 1
        }
    }

    func shareScreen(_ urls: [URL], app: AppSettings.ScreenSharingApp) async throws(RemoteAccessFailure) {
        state.update { state in
            state.calls.append("shareScreen:\(urls.count)")
            state.screenSharingURLs += urls
        }
    }

    func remoteDesktop(host: String, port: UInt16?, user: String?) async throws(RemoteAccessFailure) {
        let failure: RemoteAccessFailure? = state.update { state in
            state.calls.append("rdp:\(host)" + (port.map { ":\($0)" } ?? "") + (user.map { " as \($0)" } ?? ""))
            return state.remoteFailure
        }
        if let failure { throw failure }
    }

    func openRemoteAddress(_ url: URL, screenSharingApp: AppSettings.ScreenSharingApp) async throws(RemoteAccessFailure) {
        let failure: RemoteAccessFailure? = state.update { state in
            state.calls.append("open:\(url.absoluteString)")
            if case .noHandler? = state.remoteFailure { return state.remoteFailure }
            state.openedAddresses.append(url)
            return nil
        }
        if let failure { throw failure }
    }

    func isShared(_ folder: URL) async -> Bool { state.current.sharedFolders.contains(folder.commandPath) }

    func stopSharing(_ folder: URL) async throws(ExplorerError) {
        state.update { state in
            state.calls.append("stopSharing:\(folder.lastPathComponent)")
            state.sharedFolders.remove(folder.commandPath)
        }
    }
}

// MARK: - Cloud

nonisolated final class FakeCloudServices: CloudServicing, @unchecked Sendable {
    struct State {
        var providers: [String: CloudProvider] = [:]
        var calls: [String] = []
        var failures: [URL: ExplorerError] = [:]
        var resumeOutcomes: [CloudResumeOutcome] = []
        var versions: [CloudFileVersion] = []
    }

    let state = Guarded(State())
    var calls: [String] { state.current.calls }

    /// Declares a provider domain rooted at `root`.
    func addProvider(_ kind: CloudProviderKind, name: String, root: URL) {
        state.update { $0.providers[root.commandPath] = CloudProvider(id: name, kind: kind, providerName: name, accountName: nil, rootURL: root) }
    }

    func provider(for url: URL) -> CloudProvider? {
        let path = url.commandPath
        return state.current.providers.first { path == $0.key || path.hasPrefix($0.key + "/") }?.value
    }

    func state(of url: URL) async -> CloudItemState? { nil }

    private func record(_ name: String, _ urls: [URL]) -> CloudActionResult {
        state.update { state in
            state.calls.append(name + ":" + urls.map(\.lastPathComponent).joined(separator: ","))
            let failures = state.failures.filter { urls.contains($0.key) }
            return CloudActionResult(processed: urls.filter { failures[$0] == nil }, failures: failures)
        }
    }

    func downloadNow(_ urls: [URL]) async -> CloudActionResult { record("download", urls) }
    func setKeepOnDevice(_ keep: Bool, for urls: [URL]) async -> CloudActionResult { record(keep ? "keep" : "unkeep", urls) }
    func freeUpSpace(_ urls: [URL]) async -> CloudActionResult { record("free", urls) }
    func setExcludedFromSync(_ excluded: Bool, for urls: [URL]) async -> CloudActionResult { record(excluded ? "exclude" : "include", urls) }

    func pauseSync(_ url: URL) async throws(ExplorerError) {
        state.update { $0.calls.append("pause:\(url.lastPathComponent)") }
    }

    func resumeSync(_ url: URL, choice: CloudResumeBehavior?) async throws(ExplorerError) -> CloudResumeOutcome {
        state.update { state in
            state.calls.append("resume:\(url.lastPathComponent):\(choice?.rawValue ?? "-")")
            return state.resumeOutcomes.isEmpty ? .resumed : state.resumeOutcomes.removeFirst()
        }
    }

    func conflictVersions(of url: URL) async throws(ExplorerError) -> [CloudFileVersion] { state.current.versions }

    func keepAllVersions(of url: URL, namingStyle: NameGenerator.Style) async throws(ExplorerError) -> [URL] {
        state.update { $0.calls.append("keepAll:\(url.lastPathComponent)") }
        return []
    }

    func keepVersion(_ versionID: String, of url: URL) async throws(ExplorerError) {
        state.update { $0.calls.append("keep:\(versionID)") }
    }

    func openProviderApp(_ provider: CloudProvider) async throws(ExplorerError) {
        state.update { $0.calls.append("openApp:\(provider.appBundleIdentifier ?? "-")") }
    }
}

// MARK: - Images

nonisolated final class RecordingImageServices: ImageServicing, @unchecked Sendable {
    struct State {
        var calls: [String] = []
        var failing: Set<URL> = []
    }

    let state = Guarded(State())
    var calls: [String] { state.current.calls }

    func rotate(_ urls: [URL], direction: ImageRotationDirection,
                progress: @escaping @Sendable (Int, Int) -> Void) async -> [URL: Result<ImageRotationMethod, ExplorerError>] {
        let failing = state.update { state in
            state.calls.append("rotate:\(direction.rawValue):\(urls.map(\.lastPathComponent).joined(separator: ","))")
            return state.failing
        }
        var results: [URL: Result<ImageRotationMethod, ExplorerError>] = [:]
        for (index, url) in urls.enumerated() {
            results[url] = failing.contains(url) ? .failure(ExplorerError(.unsupported, url: url)) : .success(.orientationTag)
            progress(index + 1, urls.count)
        }
        return results
    }

    func removeBackground(from urls: [URL], naming: NameGenerator.Style,
                          progress: @escaping @Sendable (Int, Int) -> Void) async -> [URL: Result<ImageActionOutput, ExplorerError>] {
        state.update { $0.calls.append("removeBackground:\(urls.count)") }
        return Dictionary(uniqueKeysWithValues: urls.map { url in
            (url, .success(ImageActionOutput(source: url, output: url.deletingPathExtension().appendingPathExtension("png"))))
        })
    }

    func saveBlurredCopy(of url: URL, naming: NameGenerator.Style) async throws(ExplorerError) -> URL {
        state.update { $0.calls.append("blurCopy:\(url.lastPathComponent)") }
        return url
    }

    func replaceWithBlurred(_ url: URL) async throws(ExplorerError) -> ImageReplacement {
        state.update { $0.calls.append("blurReplace:\(url.lastPathComponent)") }
        return ImageReplacement(url: url, originalInTrash: url)
    }

    func setDesktopPicture(_ images: [URL], target: DesktopPictureTarget, mode: DesktopPictureMode) async throws(ExplorerError) {
        let modeName = mode == .firstImage ? "first" : "rotate"
        let targetName = target == .currentDisplay ? ":thisDisplay" : ""
        state.update { $0.calls.append("desktop:\(images.count):\(modeName)\(targetName)") }
    }

    func convert(_ urls: [URL], to format: ImageConversionFormat, naming: NameGenerator.Style,
                 progress: @escaping @Sendable (Int, Int) -> Void) async -> [URL: Result<URL, ExplorerError>] {
        state.update { $0.calls.append("convert:\(format.rawValue):\(urls.count)") }
        return Dictionary(uniqueKeysWithValues: urls.map { ($0, .success($0.deletingPathExtension().appendingPathExtension(format.pathExtension))) })
    }

    func createPDF(from urls: [URL], naming: NameGenerator.Style) async throws(ExplorerError) -> URL {
        state.update { $0.calls.append("pdf:\(urls.count)") }
        return urls[0].deletingPathExtension().appendingPathExtension("pdf")
    }

    func mailAttachmentEstimates(pictures: [URL], otherFiles: [URL]) async -> [MailPictureSize: Int64] {
        state.update { $0.calls.append("estimate:\(pictures.count):\(otherFiles.count)") }
        return Dictionary(uniqueKeysWithValues: MailPictureSize.allCases.enumerated().map { ($1, Int64(($0 + 1) * 100_000)) })
    }

    func resizeForMail(_ pictures: [URL], size: MailPictureSize) async throws(ExplorerError) -> [URL] {
        state.update { $0.calls.append("resize:\(size.rawValue):\(pictures.count)") }
        return pictures.map { URL(filePath: "/tmp/mail/" + $0.deletingPathExtension().lastPathComponent + ".jpg") }
    }
}

// MARK: - System

nonisolated final class RecordingSystemLinks: SystemLinking, @unchecked Sendable {
    let opened = Guarded<[String]>([])

    func open(_ pane: SystemSettingsPane) async -> Bool {
        opened.update { $0.append("pane:" + pane.rawValue) }
        return true
    }

    func open(_ app: SystemApp) async throws(ExplorerError) {
        opened.update { $0.append("app:" + app.rawValue) }
    }

    func open(_ urls: [URL], with app: SystemApp) async throws(ExplorerError) {
        opened.update { $0.append("app:" + app.rawValue + ":" + urls.map(\.lastPathComponent).joined(separator: ",")) }
    }
}

nonisolated final class RecordingToolServices: ToolServicing, @unchecked Sendable {
    struct State {
        var calls: [String] = []
        var invalidFonts: Set<String> = []
        var dockOutcome: DockIntegration.Outcome = .added
        var favorites: [FinderFavorite]?
        /// The whole sidebar import; `nil` falls back to `favorites`.
        var sidebarImport: FinderSidebarImport?
        var report = IntegrationResetReport()
        /// The options of each uninstall, in order.
        var uninstallOptions: [IntegrationResetOptions] = []
    }

    let state = Guarded(State())
    let folderActionsSetupURL: URL?
    var calls: [String] { state.current.calls }

    init(folderActionsSetupURL: URL? = URL(filePath: "/System/Library/CoreServices/Applications/Folder Actions Setup.app")) {
        self.folderActionsSetupURL = folderActionsSetupURL
    }

    func addToDock(_ url: URL) async throws(ExplorerError) -> DockIntegration.Outcome {
        state.update { state in
            state.calls.append("dock:\(url.lastPathComponent)")
            return state.dockOutcome
        }
    }

    func assessSecurity(of url: URL) async -> SecurityReport {
        state.update { $0.calls.append("security:\(url.lastPathComponent)") }
        return SecurityReport(url: url, signature: .unsigned, isNotarized: nil, gatekeeper: .notAssessed, origin: nil)
    }

    func openUsingRosetta(_ application: URL) async throws(ExplorerError) {
        state.update { $0.calls.append("rosetta:\(application.lastPathComponent)") }
    }

    func isValidFont(_ url: URL) async -> Bool { !state.current.invalidFonts.contains(url.lastPathComponent) }

    func openFolderActionsSetup(for folder: URL) async throws(ExplorerError) {
        state.update { $0.calls.append("folderActions:\(folder.lastPathComponent)") }
    }

    func finderSidebarFavorites() async -> [FinderFavorite]? { state.current.favorites }

    func finderSidebarImport() async -> FinderSidebarImport? {
        let current = state.current
        return current.sidebarImport ?? current.favorites.map { FinderSidebarImport(favorites: $0) }
    }

    func uninstall(_ options: IntegrationResetOptions) async -> IntegrationResetReport {
        state.update { state in
            state.calls.append("uninstall:\(options.removesUserData):\(options.movesAppToTrash)")
            state.uninstallOptions.append(options)
            return state.report
        }
    }
}

nonisolated final class RecordingQuickActions: QuickActionServicing, @unchecked Sendable {
    struct State {
        var calls: [String] = []
        var menu = QuickActionMenu()
        var failure: ExplorerError?
    }

    let state = Guarded(State())
    var calls: [String] { state.current.calls }

    func menu(for items: [URL], enabledShortcuts: [String]) async -> QuickActionMenu { state.current.menu }

    private func run(_ call: String) throws(ExplorerError) {
        let failure: ExplorerError? = state.update { state in
            state.calls.append(call)
            return state.failure
        }
        if let failure { throw failure }
    }

    func runShortcut(named name: String, with items: [URL]) async throws(ExplorerError) { try run("shortcut:\(name):\(items.count)") }
    func runWorkflow(_ workflow: AutomatorWorkflow, with items: [URL]) async throws(ExplorerError) { try run("workflow:\(workflow.name):\(items.count)") }
    func runCustomCommand(named name: String, executable: URL, arguments: [String], workingDirectory: URL) async throws(ExplorerError) {
        try run("custom:\(name):\(executable.path):\(arguments.joined(separator: " "))")
    }
}

nonisolated final class FakeAIServices: AIServicing, @unchecked Sendable {
    let availabilityState = Guarded<AIModelAvailability>(.available)
    let questions = Guarded<[String]>([])
    var availability: AIModelAvailability { availabilityState.current }

    func summarize(_ url: URL, languageCode: String) -> AsyncThrowingStream<SummaryEvent, any Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(.extractingText)
            continuation.yield(.text("Short"))
            continuation.yield(.finished("Short summary of \(url.lastPathComponent) in \(languageCode)"))
            continuation.finish()
        }
    }

    func answer(_ question: String, about url: URL, languageCode: String) async throws(ExplorerError) -> AsyncThrowingStream<String, any Error> {
        questions.update { $0.append(question) }
        return AsyncThrowingStream { continuation in
            continuation.yield("Q1")
            continuation.yield("Q1 A1")
            continuation.finish()
        }
    }
}

nonisolated final class RecordingMusic: MusicLibraryAdding, @unchecked Sendable {
    let added = Guarded<[[URL]]>([])
    let failure = Guarded<ExplorerError?>(nil)

    func addToMusic(_ urls: [URL]) async throws(ExplorerError) {
        added.update { $0.append(urls) }
        if let error = failure.current { throw error }
    }

    /// The playlists Music reports.
    let playlistNames = Guarded<[String]>([])
    /// The files added to playlists: (playlist, files).
    let addedToPlaylists = Guarded<[(playlist: String, urls: [URL])]>([])

    func playlists() async throws(ExplorerError) -> [String] {
        if let error = failure.current { throw error }
        return playlistNames.current
    }

    func add(_ urls: [URL], toPlaylist name: String) async throws(ExplorerError) {
        addedToPlaylists.update { $0.append((name, urls)) }
        if let error = failure.current { throw error }
    }
}

nonisolated final class FakeArchiveEncodings: ArchiveNameEncodingControlling, @unchecked Sendable {
    let encodings = Guarded<[String: ZipFormat.NameEncoding]>([:])

    func nameEncoding(for archive: URL) -> ZipFormat.NameEncoding { encodings.current[archive.commandPath] ?? .cp437 }
    func setNameEncoding(_ encoding: ZipFormat.NameEncoding?, for archive: URL) { encodings.update { $0[archive.commandPath] = encoding } }
}

nonisolated final class FakeEditorResolver: EditorResolving, @unchecked Sendable {
    /// The installed apps by bundle identifier (name and location).
    let installed = Guarded<[String: (url: URL, name: String)]>([
        "com.apple.TextEdit": (URL(filePath: "/System/Applications/TextEdit.app"), "TextEdit"),
        "com.apple.Preview": (URL(filePath: "/System/Applications/Preview.app"), "Preview"),
        "com.apple.QuickTimePlayerX": (URL(filePath: "/System/Applications/QuickTime Player.app"), "QuickTime Player"),
        "com.pixelmatorteam.pixelmator.x": (URL(filePath: "/Applications/Pixelmator Pro.app"), "Pixelmator Pro"),
    ])

    /// Like `PreferredApplications.editor(for:settings:)`: the bundle identifier configured for
    /// the most specific type the file conforms to; a configured app that is not installed has
    /// no editor, and a type without a configured editor has none either (the fake has no
    /// default-app lookup).
    func editor(for type: UTType, settings: AppSettings) async -> (url: URL, name: String)? {
        let candidates = settings[AppSettings.Keys.integrationsEditors].compactMap { identifier, bundle -> (UTType, String)? in
            guard let configured = UTType(identifier), type.conforms(to: configured) else { return nil }
            return (configured, bundle)
        }
        let best = candidates.min { lhs, rhs in
            if lhs.0.conforms(to: rhs.0) != rhs.0.conforms(to: lhs.0) { return lhs.0.conforms(to: rhs.0) }
            return lhs.0.identifier < rhs.0.identifier
        }
        guard let bundle = best?.1 else { return nil }
        return installed.current[bundle]
    }
}

/// Previous versions exist for every item except the listed paths.
nonisolated final class FakeVersionProbe: PreviousVersionProbing, @unchecked Sendable {
    let withoutVersions = Guarded<Set<String>>([])
    let probes = Guarded<[String]>([])

    func hasPreviousVersions(_ url: URL) async -> Bool {
        probes.update { $0.append(url.lastPathComponent) }
        return !withoutVersions.current.contains(url.commandPath)
    }
}

// MARK: - Main-actor presenters

final class RecordingSlideShow: SlideShowPresenting {
    private(set) var shows: [(items: [URL], start: Int)] = []
    func startSlideShow(of items: [URL], startIndex: Int) { shows.append((items, startIndex)) }
}

final class RecordingPanels: CommandPanelPresenting {
    private(set) var calls: [String] = []
    var isPerformanceHUDVisible = false

    func showHelp(anchor: String?) { calls.append("help:\(anchor ?? "-")") }
    func showKeyboardShortcuts() { calls.append("keyboardShortcuts") }
    func showComingFromWindows() { calls.append("comingFromWindows") }
    func showWhatsNew() { calls.append("whatsNew") }
    func showCollectDiagnostics() { calls.append("diagnostics") }
    func editTags(of items: [URL], anchor: DialogAnchor) { calls.append("editTags:\(items.count)") }
    func askAboutFile(_ url: URL, anchor: DialogAnchor) { calls.append("ask:\(url.lastPathComponent)") }
    func showVisualLookUp(for image: URL) { calls.append("lookUp:\(image.lastPathComponent)") }
    func customizeHome(anchor: DialogAnchor) { calls.append("customizeHome") }
    func manageGalleryCollection(anchor: DialogAnchor) { calls.append("manageCollection") }
    func addPhonePhotos(anchor: DialogAnchor) { calls.append("addPhonePhotos") }
    func showDefaultApps() { calls.append("defaultApps") }
    /// The answer of the Attach Files sheet, and the requests it got.
    var mailPictureSize: MailPictureSize? = .medium
    private(set) var attachFilesRequests: [AttachFilesRequest] = []
    func chooseMailPictureSize(_ request: AttachFilesRequest, anchor: DialogAnchor) async -> MailPictureSize? {
        calls.append("attachFiles")
        attachFilesRequests.append(request)
        return mailPictureSize
    }
    func setPerformanceHUDVisible(_ visible: Bool) {
        isPerformanceHUDVisible = visible
        calls.append("hud:\(visible)")
    }
    /// The answer of the New Disk Image sheet, and the requests it got.
    var diskImageChoice: NewDiskImageChoice = .unsupported
    private(set) var diskImageRequests: [NewDiskImageRequest] = []
    func chooseDiskImageOptions(_ request: NewDiskImageRequest, anchor: DialogAnchor) async -> NewDiskImageChoice {
        calls.append("newDiskImage")
        diskImageRequests.append(request)
        return diskImageChoice
    }
    /// The answer of the Import sheet, and the requests it got.
    var importChoice: ImportPicturesChoice = .unsupported
    private(set) var importRequests: [ImportPicturesRequest] = []
    func chooseImportOptions(_ request: ImportPicturesRequest, anchor: DialogAnchor) async -> ImportPicturesChoice {
        calls.append("import")
        importRequests.append(request)
        return importChoice
    }
    /// The answers of the option sheet (by request title, else `optionAnswer`), and its requests.
    var optionAnswer: OptionChoiceAnswer = .unsupported
    var optionAnswers: [String: OptionChoiceAnswer] = [:]
    private(set) var optionRequests: [OptionChoiceRequest] = []
    func chooseOption(_ request: OptionChoiceRequest, anchor: DialogAnchor) async -> OptionChoiceAnswer {
        calls.append("option")
        optionRequests.append(request)
        return optionAnswers[request.title] ?? optionAnswer
    }
    /// The answer of the checklist (`nil`: every preset row as checked), and its requests.
    var checklistAnswer: ChecklistAnswer? = .unsupported
    private(set) var checklistRequests: [ChecklistRequest] = []
    func chooseChecklist(_ request: ChecklistRequest, anchor: DialogAnchor) async -> ChecklistAnswer {
        calls.append("checklist")
        checklistRequests.append(request)
        return checklistAnswer ?? .chosen(Set(request.rows.filter(\.isChecked).map(\.id)))
    }
    /// The answers of the password sheet in order (the last repeats), and its requests.
    var passwordChoices: [VolumePasswordChoice] = [.unsupported]
    private(set) var passwordRequests: [VolumePasswordRequest] = []
    func askVolumePassword(_ request: VolumePasswordRequest, anchor: DialogAnchor) async -> VolumePasswordChoice {
        calls.append("password:\(request.purpose.rawValue)")
        passwordRequests.append(request)
        return passwordChoices.count > 1 ? passwordChoices.removeFirst() : (passwordChoices.first ?? .unsupported)
    }
    /// The sheets that do their own work (Clean Up…, Format…, the disk image password, Burn Disc
    /// Image…, Resolve Conflicts…, Blur Background, Summarize).
    var sheets = SheetScript()
    func cleanUp(volume: VolumeRecord, anchor: DialogAnchor) async -> CommandSheetOutcome {
        calls.append("cleanUp:\(volume.name)")
        sheets.cleanUpVolumes.append(volume)
        return sheets.cleanUp
    }
    func formatDrive(_ target: FormatTarget, anchor: DialogAnchor) async -> FormatDriveChoice {
        calls.append("format:\(target.displayName)")
        sheets.formatTargets.append(target)
        return sheets.format
    }
    func askDiskImagePassword(imageName: String, isRetry: Bool, anchor: DialogAnchor) async -> DiskImagePasswordChoice {
        calls.append("diskImagePassword:\(imageName)\(isRetry ? ":retry" : "")")
        sheets.diskImagePasswordRequests.append((imageName, isRetry))
        return sheets.diskImagePasswords.count > 1 ? sheets.diskImagePasswords.removeFirst() : (sheets.diskImagePasswords.first ?? .unsupported)
    }
    func chooseBurnOptions(imageName: String, burners: [OpticalDrive], anchor: DialogAnchor) async -> BurnOptionsChoice {
        calls.append("burnOptions:\(imageName)")
        sheets.burnRequests.append((imageName, burners))
        return sheets.burn
    }
    func resolveCloudConflicts(of item: URL, anchor: DialogAnchor) async -> CommandSheetOutcome {
        calls.append("resolveConflicts:\(item.lastPathComponent)")
        sheets.conflictItems.append(item)
        return sheets.cloudConflicts
    }
    func freeUpSpace(in cloud: CloudProvider, anchor: DialogAnchor) async -> CommandSheetOutcome {
        calls.append("freeUpSpace:\(cloud.id)")
        return sheets.freeUpCloud
    }
    func blurBackground(_ image: URL, anchor: DialogAnchor) async -> CommandSheetOutcome {
        calls.append("blurBackground:\(image.lastPathComponent)")
        sheets.blurredImages.append(image)
        return sheets.blurBackground
    }
    func summarize(_ document: URL, anchor: DialogAnchor) async -> CommandSheetOutcome {
        calls.append("summarize:\(document.lastPathComponent)")
        sheets.summarizedDocuments.append(document)
        return sheets.summarize
    }
    /// The answer of the New Alias wizard, and the folders it was opened for.
    var aliasWizardChoice: NewAliasWizardChoice = .unsupported
    private(set) var aliasWizardFolders: [URL] = []
    func newAliasWizard(in folder: URL, anchor: DialogAnchor) async -> NewAliasWizardChoice {
        calls.append("newAlias")
        aliasWizardFolders.append(folder)
        return aliasWizardChoice
    }
    /// Whether the progress sheet is offered; the sheets shown, with their cancel actions.
    var showsProgressSheets = false
    private(set) var progressSheets: [(request: ProgressSheetRequest, sheet: RecordingProgressSheet, cancel: @MainActor () -> Void)] = []
    func showProgress(_ request: ProgressSheetRequest, anchor: DialogAnchor, onCancel: @escaping @MainActor () -> Void) -> (any CommandProgressSheet)? {
        guard showsProgressSheets else { return nil }
        calls.append("progress")
        let sheet = RecordingProgressSheet()
        progressSheets.append((request, sheet, onCancel))
        return sheet
    }
}

extension RecordingPanels {
    /// The scripted answers and the requests of the sheets that do their own work.
    struct SheetScript {
        var cleanUp: CommandSheetOutcome = .unsupported
        var format: FormatDriveChoice = .unsupported
        /// The answers of the disk image password sheet in order (the last repeats).
        var diskImagePasswords: [DiskImagePasswordChoice] = [.unsupported]
        var burn: BurnOptionsChoice = .unsupported
        var cloudConflicts: CommandSheetOutcome = .unsupported
        var freeUpCloud: CommandSheetOutcome = .unsupported
        var blurBackground: CommandSheetOutcome = .unsupported
        var summarize: CommandSheetOutcome = .unsupported
        var cleanUpVolumes: [VolumeRecord] = []
        var formatTargets: [FormatTarget] = []
        var diskImagePasswordRequests: [(imageName: String, isRetry: Bool)] = []
        var burnRequests: [(imageName: String, burners: [OpticalDrive])] = []
        var conflictItems: [URL] = []
        var blurredImages: [URL] = []
        var summarizedDocuments: [URL] = []
    }
}

/// A progress sheet that records whether it was closed.
final class RecordingProgressSheet: CommandProgressSheet {
    private(set) var isClosed = false
    func close() { isClosed = true }
}

// MARK: - Administrator

/// Records the requests of the administrator path (the vetted allow-list of D-55); a request
/// answers with `output` or throws `error` (`cancelled` = the user dismissed the prompt).
nonisolated final class RecordingAdministrator: AdministratorCommandRunning, @unchecked Sendable {
    struct State {
        var requests: [ProcessRequest] = []
        var error: ExplorerError?
    }

    let state = Guarded(State())

    var requests: [ProcessRequest] { state.current.requests }

    func runAsAdministrator(_ request: ProcessRequest) async throws -> ProcessResult {
        let error: ExplorerError? = state.update { state in
            state.requests.append(request)
            return state.error
        }
        if let error { throw error }
        return ProcessResult(exitStatus: 0, standardOutput: Data())
    }
}

// MARK: - Spotlight index state

/// The Spotlight state of volumes by mount path; records reads and invalidations.
nonisolated final class FakeIndexStatus: VolumeIndexStatusReading, @unchecked Sendable {
    struct State {
        var statuses: [String: IndexStatus] = [:]
        var invalidated: [String] = []
    }

    let state = Guarded(State())

    init(_ statuses: [String: IndexStatus]) {
        state.update { $0.statuses = statuses }
    }

    func status(ofVolumeAt mountPoint: URL) async -> IndexStatus {
        state.current.statuses[mountPoint.path(percentEncoded: false).trimmingSuffix("/")] ?? .unknown
    }

    func invalidate(volumeAt mountPoint: URL) async {
        state.update { state in
            let path = mountPoint.path(percentEncoded: false).trimmingSuffix("/")
            state.invalidated.append(path)
            state.statuses[path] = .enabled
        }
    }
}

nonisolated extension String {
    /// The string without one trailing `suffix` (the root "/" stays).
    func trimmingSuffix(_ suffix: String) -> String {
        guard count > suffix.count, hasSuffix(suffix) else { return self }
        return String(dropLast(suffix.count))
    }
}

// MARK: - Finder's sidebar (MAC-G032)

/// Finder's sidebar for the pin mirroring: the self-test result is scripted; inserted pins are
/// recorded (nothing touches the real sidebar).
nonisolated final class RecordingFinderSidebar: FinderSidebarPinning, @unchecked Sendable {
    struct State {
        var passes: Bool
        var selfTests = 0
        var added: [URL] = []
    }

    let state: Guarded<State>

    init(passes: Bool) {
        state = Guarded(State(passes: passes))
    }

    func selfTest() async -> Bool {
        state.update { state in
            state.selfTests += 1
            return state.passes
        }
    }

    func addPin(_ folder: URL) async throws(ExplorerError) {
        state.update { $0.added.append(folder) }
    }
}

// MARK: - Processes

/// A ``ProcessRunning`` that records the requests and answers every one with exit status 0 (the
/// live services' command lines are checked without running a tool).
nonisolated final class RecordingCommandRunner: ProcessRunning, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var recorded: [ProcessRequest] = []

    /// The requests in order.
    var requests: [ProcessRequest] { lock.withLock { recorded } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        lock.withLock { recorded.append(request) }
        return ProcessResult(exitStatus: 0)
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        lock.withLock { recorded.append(request) }
        return AsyncThrowingStream { continuation in
            continuation.yield(.exited(status: 0, terminatedBySignal: false))
            continuation.finish()
        }
    }
}
