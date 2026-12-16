import ExplorerCore
import ExplorerFileSystem
import ExplorerSystem
import Foundation

// The drive services of the `drive.*` commands (DEV-009 … DEV-040, DEVICES-G7, DEVICES-G12):
// ejecting volumes, the Trash summary of a removable drive, disk images and optical discs. The
// protocol is nonisolated and Sendable, so the jobs that burn, verify and create images run it
// off the main actor; tests inject a recording fake.

/// Ejecting volumes, disk images and optical discs (ExplorerSystem's `VolumeEjector`,
/// `VolumeTrashInspector`, `DiskImageService` and `BurnService`).
public nonisolated protocol DriveServicing: Sendable {
    /// How ejecting `volume` works in the current volume list (the scope question when the
    /// disk has more volumes, DEV-014).
    func ejectPlan(for volume: VolumeRecord, in list: VolumeList) -> EjectPlan
    /// Ejects according to a plan; returns the unmounted volumes. A busy volume reports its
    /// blocking processes.
    func eject(_ plan: EjectPlan, scope: EjectScope, force: Bool, notifiesWhenRemovable: Bool) async throws(EjectFailure) -> [VolumeID]
    /// The items in the volume's Trash (DEVICES-G7); `nil` when they cannot be counted.
    func trashSummary(of volume: VolumeRecord) async -> VolumeTrashSummary?
    /// Attaches a disk image (DEV-033 … DEV-035).
    func attachDiskImage(_ image: URL, options: DiskImageAttachOptions) async throws(ExplorerError) -> DiskImageAttachResult
    /// Verifies an image's checksums (`drive.verifyImage`).
    func verifyDiskImage(_ image: URL) async throws(ExplorerError)
    /// The image file behind a mounted disk-image volume (Show Disk Image, DEV-036).
    func sourceImage(of volume: VolumeRecord) async -> URL?
    /// Whether macOS can mount an image (DEV-034): dynamic and differencing VHDs and every VHDX
    /// cannot; reads the footer of `.vhd` files. Default: by the extension alone.
    func diskImageSupport(of image: URL) async -> DiskImageSupport
    /// Creates an image from a folder (DEV-039); returns the new image.
    func createDiskImage(fromFolder folder: URL, options: DiskImageCreationOptions,
                         progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) -> URL
    /// Burns a disc image (DEV-037) on the first burner.
    func burnImage(_ image: URL, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError)
    /// Burns a disc image on `device`, the ``OpticalDrive/id`` chosen in the Burn Disc Image
    /// sheet (`nil`: the first burner). Default: ``burnImage(_:options:progress:)``.
    func burnImage(_ image: URL, device: String?, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError)
    /// Masters and burns items onto a disc (Burn to Disc…, Finish Burning; DEV-038) on the first
    /// burner.
    func burnFiles(_ items: [URL], title: String, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError)
    /// Masters and burns items onto the disc in `device`, an ``OpticalDrive/id`` (the drive of
    /// the burn folder, or the burner with a blank disc; `nil`: the first burner). Default:
    /// ``burnFiles(_:title:options:progress:)``.
    func burnFiles(_ items: [URL], title: String, device: String?, options: BurnOptions,
                   progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError)
    /// Erases rewritable media (DEV-040) in the drive drutil picks.
    func eraseDisc(quick: Bool) async throws(ExplorerError)
    /// Erases the rewritable medium in `drive`, an ``OpticalDrive/id`` (the drive that holds the
    /// disc; `nil`: the drive drutil picks). Default: ``eraseDisc(quick:)``.
    func eraseDisc(quick: Bool, drive: String?) async throws(ExplorerError)
    /// Whether a drive that writes discs is connected (Burn Disc Image… and Burn to Disc… are
    /// offered only then, CMD-282). Default: none.
    func hasDiscBurner() async -> Bool
    /// The connected drives that write discs (the burner pop-up of Burn Disc Image…, DEV-037).
    /// Default: none.
    func discBurners() async -> [OpticalDrive]
    /// Ejects the medium of an optical drive or opens the tray of an empty one (⌘E on an empty
    /// drive, DEV-040; `drutil eject`). Default: unsupported.
    func ejectOpticalDrive(id: String) async throws(ExplorerError)
    /// Mounts a present but unmounted disk (`diskutil mount`, DEV-005).
    func mountDisk(bsdName: String) async throws(ExplorerError)
    /// Ejects a present disk that has no mounted volume (an unreadable disk, DEV-011:
    /// `diskutil eject <whole disk>`). Default: unsupported.
    func ejectDisk(bsdName: String) async throws(ExplorerError)
    /// Check for Errors… (First Aid, DEV-019): verifies a volume's file system, or repairs it,
    /// and returns the tool's raw output. Throws only when the check could not run.
    func checkVolume(_ volume: VolumeRecord, repair: Bool) async throws(ExplorerError) -> VolumeCheckReport
    /// Renames a volume (Rename Volume…, DEV-016) and returns the name written (FAT names in
    /// upper case); the startup volume is renamed through `administrator` (`diskutil rename`
    /// after the system authentication). Default: unsupported.
    func renameVolume(_ volume: VolumeRecord, to name: String, administrator: (any AdministratorCommandRunning)?) async throws(ExplorerError) -> String
    /// Encrypts an unencrypted APFS volume (DEV-024): the conversion continues in the background;
    /// the password goes to `diskutil` on standard input only. Default: unsupported.
    func encryptVolume(bsdName: String, password: DiskPassword, hint: String?) async throws(ExplorerError)
    /// Decrypts an encrypted APFS volume. A wrong password throws `accessDenied`.
    func decryptVolume(bsdName: String, password: DiskPassword) async throws(ExplorerError)
    /// Unlocks and mounts a locked APFS volume. A wrong password throws `accessDenied`.
    func unlockVolume(bsdName: String, password: DiskPassword) async throws(ExplorerError)
    /// Changes the password of an encrypted APFS volume (and its hint when one is given).
    func changeVolumePassword(bsdName: String, old: DiskPassword, new: DiskPassword, hint: String?) async throws(ExplorerError)
    /// The password stored for a volume with "Remember this password in my keychain", `nil`
    /// without one.
    func rememberedVolumePassword(bsdName: String) async -> DiskPassword?
    /// Stores a volume's password in the login keychain (service `….volume`, account = the
    /// volume UUID).
    func rememberVolumePassword(_ password: DiskPassword, bsdName: String, volumeName: String) async throws(ExplorerError)
}

public extension DriveServicing {
    func burnImage(_ image: URL, device: String?, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        try await burnImage(image, options: options, progress: progress)
    }

    func burnFiles(_ items: [URL], title: String, device: String?, options: BurnOptions,
                   progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        try await burnFiles(items, title: title, options: options, progress: progress)
    }

    func eraseDisc(quick: Bool, drive: String?) async throws(ExplorerError) {
        try await eraseDisc(quick: quick)
    }

    func ejectDisk(bsdName: String) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, itemName: bsdName)
    }

    func hasDiscBurner() async -> Bool { false }

    func discBurners() async -> [OpticalDrive] { [] }

    func ejectOpticalDrive(id: String) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, itemName: id)
    }

    func renameVolume(_ volume: VolumeRecord, to name: String, administrator: (any AdministratorCommandRunning)?) async throws(ExplorerError) -> String {
        throw ExplorerError(.unsupported, url: volume.mountPoint, itemName: VolumeNaming.displayName(for: volume))
    }

    func diskImageSupport(of image: URL) async -> DiskImageSupport {
        DiskImageFormat(url: image) == .vhdx ? .unsupportedVirtualDisk : .supported
    }

    func encryptVolume(bsdName: String, password: DiskPassword, hint: String?) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, itemName: bsdName)
    }

    func decryptVolume(bsdName: String, password: DiskPassword) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, itemName: bsdName)
    }

    func unlockVolume(bsdName: String, password: DiskPassword) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, itemName: bsdName)
    }

    func changeVolumePassword(bsdName: String, old: DiskPassword, new: DiskPassword, hint: String?) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, itemName: bsdName)
    }

    func rememberedVolumePassword(bsdName: String) async -> DiskPassword? { nil }

    func rememberVolumePassword(_ password: DiskPassword, bsdName: String, volumeName: String) async throws(ExplorerError) {
        throw ExplorerError(.unsupported, itemName: volumeName)
    }
}

/// The outcome of First Aid on a volume (DEV-019, PANE-147).
public nonisolated struct VolumeCheckReport: Hashable, Sendable {
    /// Whether the check found problems (or a repair failed).
    public var foundProblems: Bool
    /// Whether the report is the result of a repair.
    public var isRepair: Bool
    /// The raw `diskutil` output ([Show Details]).
    public var log: String

    /// A report.
    public init(foundProblems: Bool, isRepair: Bool, log: String) {
        self.foundProblems = foundProblems
        self.isRepair = isRepair
        self.log = log
    }
}

/// The production ``DriveServicing`` over ExplorerSystem.
public nonisolated final class LiveDriveServices: DriveServicing {
    private let ejector: VolumeEjector
    private let trashInspector: VolumeTrashInspector
    private let diskImages: DiskImageService
    private let burner: BurnService
    private let workDirectory: URL
    private let runner: any ProcessRunning
    private let releaser: (any VolumeReleasing)?
    private let notifier: (any DeviceNotificationPosting)?
    private let opticalDrives: any OpticalDriveProviding

    /// The services over the system's DiskArbitration session and process runner.
    ///
    /// - Parameters:
    ///   - runner: Runs `diskutil`, `hdiutil` and `drutil`.
    ///   - releaser: Releases MacExplorer's own handles before an eject (the app's `VolumeMonitor`).
    ///   - notifier: Posts "can now be safely removed" (`nil`: no notification).
    ///   - workDirectory: Where Burn to Disc stages its image (a folder in the temporary directory).
    ///   - opticalDrives: The optical drives (DiscRecording; tests inject a fixed list).
    public init(runner: any ProcessRunning = ProcessRunner(), releaser: (any VolumeReleasing)? = nil,
                notifier: (any DeviceNotificationPosting)? = nil,
                workDirectory: URL = FileManager.default.temporaryDirectory.appending(components: "MacExplorer", "Burn", directoryHint: .isDirectory),
                opticalDrives: any OpticalDriveProviding = DiscRecordingDrives()) {
        ejector = VolumeEjector(diskArbitration: DiskArbitrationSession(), unmounter: SystemVolumeUnmounter(runner: runner),
                                blockingProcesses: SystemBlockingProcessFinder(runner: runner), releaser: releaser, notifier: notifier)
        trashInspector = VolumeTrashInspector()
        diskImages = DiskImageService(runner: runner, passwords: KeychainPasswordStore())
        burner = BurnService(drives: opticalDrives, runner: runner)
        self.opticalDrives = opticalDrives
        self.workDirectory = workDirectory
        self.runner = runner
        self.releaser = releaser
        self.notifier = notifier
    }

    /// Whether ejects release MacExplorer's own handles first (a releaser was given).
    public var releasesVolumesBeforeEject: Bool { releaser != nil }

    /// The same services with a releaser (the app model's volume monitor, DEVICES-G10).
    public func releasing(with releaser: any VolumeReleasing) -> LiveDriveServices {
        LiveDriveServices(runner: runner, releaser: releaser, notifier: notifier, workDirectory: workDirectory, opticalDrives: opticalDrives)
    }

    public func ejectPlan(for volume: VolumeRecord, in list: VolumeList) -> EjectPlan {
        ejector.plan(for: volume, in: list)
    }

    public func eject(_ plan: EjectPlan, scope: EjectScope, force: Bool, notifiesWhenRemovable: Bool) async throws(EjectFailure) -> [VolumeID] {
        try await ejector.eject(plan, scope: scope, force: force, notifiesWhenRemovable: notifiesWhenRemovable).unmountedVolumes.map(\.id)
    }

    public func trashSummary(of volume: VolumeRecord) async -> VolumeTrashSummary? {
        await trashInspector.summary(of: volume)
    }

    public func attachDiskImage(_ image: URL, options: DiskImageAttachOptions) async throws(ExplorerError) -> DiskImageAttachResult {
        do {
            return try await diskImages.attach(image, options: options)
        } catch {
            throw error.asExplorerError
        }
    }

    public func verifyDiskImage(_ image: URL) async throws(ExplorerError) {
        do {
            try await diskImages.verify(image)
        } catch {
            throw error.asExplorerError
        }
    }

    public func sourceImage(of volume: VolumeRecord) async -> URL? {
        await diskImages.sourceImage(of: volume)
    }

    public func diskImageSupport(of image: URL) async -> DiskImageSupport {
        await diskImages.support(of: image)
    }

    // MARK: Encryption (DEV-024)

    /// The keychain calls run on this queue (they may block on a keychain prompt).
    private static let keychainQueue = DispatchQueue(label: "de.macexplorer.commands.volumePasswords")

    private var encryption: VolumeEncryptionService { VolumeEncryptionService(runner: runner) }

    private static func run(_ work: () async throws -> Void) async throws(ExplorerError) {
        do {
            try await work()
        } catch {
            throw error.asExplorerError
        }
    }

    public func encryptVolume(bsdName: String, password: DiskPassword, hint: String?) async throws(ExplorerError) {
        let service = encryption
        try await Self.run { try await service.encrypt(bsdName: bsdName, password: password, hint: hint) }
    }

    public func decryptVolume(bsdName: String, password: DiskPassword) async throws(ExplorerError) {
        let service = encryption
        try await Self.run { try await service.decrypt(bsdName: bsdName, password: password) }
    }

    public func unlockVolume(bsdName: String, password: DiskPassword) async throws(ExplorerError) {
        let service = encryption
        try await Self.run { try await service.unlock(bsdName: bsdName, password: password) }
    }

    public func changeVolumePassword(bsdName: String, old: DiskPassword, new: DiskPassword, hint: String?) async throws(ExplorerError) {
        let service = encryption
        try await Self.run {
            try await service.changePassword(bsdName: bsdName, old: old, new: new)
            if let hint = hint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty {
                _ = try await self.runner.run(ProcessRequest(executable: URL(fileURLWithPath: "/usr/sbin/diskutil"),
                                                             arguments: ["apfs", "setPassphraseHint", bsdName, "-user", "disk", "-hint", hint],
                                                             timeout: .seconds(60))).checked(tool: "diskutil")
            }
        }
    }

    /// The keychain account of a volume: its APFS volume UUID.
    private func keychainAccount(bsdName: String) async -> String? {
        guard let volumes = try? await encryption.apfsVolumes() else { return nil }
        return volumes.first { $0.bsdName == bsdName }?.uuid
    }

    public func rememberedVolumePassword(bsdName: String) async -> DiskPassword? {
        guard let account = await keychainAccount(bsdName: bsdName) else { return nil }
        return await withCheckedContinuation { continuation in
            Self.keychainQueue.async {
                continuation.resume(returning: try? KeychainPasswordStore().password(service: DevicePasswordKeys.volumeService, account: account))
            }
        }
    }

    public func rememberVolumePassword(_ password: DiskPassword, bsdName: String, volumeName: String) async throws(ExplorerError) {
        guard let account = await keychainAccount(bsdName: bsdName) else { throw ExplorerError(.notFound, itemName: volumeName) }
        let result: Result<Void, ExplorerError> = await withCheckedContinuation { continuation in
            Self.keychainQueue.async {
                do {
                    try KeychainPasswordStore().setPassword(password, service: DevicePasswordKeys.volumeService, account: account, label: volumeName)
                    continuation.resume(returning: .success(()))
                } catch {
                    continuation.resume(returning: .failure(error.asExplorerError))
                }
            }
        }
        try result.get()
    }

    public func renameVolume(_ volume: VolumeRecord, to name: String, administrator: (any AdministratorCommandRunning)?) async throws(ExplorerError) -> String {
        let service = VolumeService(dependencies: VolumeService.Dependencies(diskArbitration: DiskArbitrationSession(), processRunner: runner,
                                                                             administrator: administrator))
        do {
            return try await service.rename(volume, to: name)
        } catch {
            throw error.asExplorerError
        }
    }

    public func createDiskImage(fromFolder folder: URL, options: DiskImageCreationOptions,
                                progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) -> URL {
        do {
            return try await diskImages.createImage(fromFolder: folder, options: options, progress: progress)
        } catch {
            throw error.asExplorerError
        }
    }

    public func burnImage(_ image: URL, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        try await burnImage(image, device: nil, options: options, progress: progress)
    }

    /// `hdiutil burn -device <id>` on the chosen burner; a burner disconnected meanwhile throws
    /// `deviceGone`.
    public func burnImage(_ image: URL, device: String?, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        do {
            try await burner.burnImage(image, device: device, options: options, progress: progress)
        } catch {
            throw error.asExplorerError
        }
    }

    public func burnFiles(_ items: [URL], title: String, options: BurnOptions, progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        try await burnFiles(items, title: title, device: nil, options: options, progress: progress)
    }

    /// Masters the items and burns them with `hdiutil burn -device <id>`; a burner disconnected
    /// meanwhile throws `deviceGone` before anything is copied.
    public func burnFiles(_ items: [URL], title: String, device: String?, options: BurnOptions,
                          progress: @escaping @Sendable (Double?) -> Void) async throws(ExplorerError) {
        let folder = workDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory) // posix-name: generated UUID
        do {
            try await burner.burnFiles(items, title: title, workDirectory: folder, device: device, options: options, progress: progress)
        } catch {
            throw error.asExplorerError
        }
    }

    public func hasDiscBurner() async -> Bool {
        !(await burner.burners()).isEmpty
    }

    public func discBurners() async -> [OpticalDrive] {
        await burner.burners()
    }

    /// `drutil -drive <n> eject` on the drive `id` (DEV-040: the drive of the clicked item, also
    /// on a Mac with several optical drives).
    public func ejectOpticalDrive(id: String) async throws(ExplorerError) {
        do {
            try await burner.ejectDrive(id: id)
        } catch {
            Log.system.error("Ejecting the optical drive \(id, privacy: .public) failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            throw error.asExplorerError
        }
    }

    public func eraseDisc(quick: Bool) async throws(ExplorerError) {
        try await eraseDisc(quick: quick, drive: nil)
    }

    /// `drutil -drive <n> erase quick|full` on the drive that holds the disc; a drive that is
    /// gone runs nothing (`deviceGone`).
    public func eraseDisc(quick: Bool, drive: String?) async throws(ExplorerError) {
        do {
            try await burner.eraseDisc(quick: quick, drive: drive)
        } catch {
            throw error.asExplorerError
        }
    }

    public func mountDisk(bsdName: String) async throws(ExplorerError) {
        let request = ProcessRequest(executable: URL(filePath: "/usr/sbin/diskutil"), arguments: ["mount", bsdName], timeout: .seconds(60))
        do {
            _ = try await runner.run(request).checked(tool: "diskutil")
        } catch {
            throw error.asExplorerError
        }
    }

    public func ejectDisk(bsdName: String) async throws(ExplorerError) {
        let request = ProcessRequest(executable: URL(filePath: "/usr/sbin/diskutil"), arguments: ["eject", bsdName], timeout: .seconds(60))
        do {
            _ = try await runner.run(request).checked(tool: "diskutil")
        } catch {
            throw error.asExplorerError
        }
    }

    /// The longest a First Aid run may take (large disks).
    static let checkTimeout: Duration = .seconds(4 * 3600)

    public func checkVolume(_ volume: VolumeRecord, repair: Bool) async throws(ExplorerError) -> VolumeCheckReport {
        let request = Self.checkRequest(for: volume, repair: repair)
        do {
            return Self.report(of: try await runner.run(request), repair: repair)
        } catch {
            throw error.asExplorerError
        }
    }

    /// `diskutil verifyVolume|repairVolume <mount point>`.
    static func checkRequest(for volume: VolumeRecord, repair: Bool) -> ProcessRequest {
        ProcessRequest(executable: URL(filePath: "/usr/sbin/diskutil"),
                       arguments: [repair ? "repairVolume" : "verifyVolume", volume.mountPoint.commandPath], timeout: checkTimeout)
    }

    /// The report of a finished run: a non-zero exit (diskutil's "error -69845: File system
    /// verify or repair failed") means problems.
    static func report(of result: ProcessResult, repair: Bool) -> VolumeCheckReport {
        let log = [result.standardOutputText, result.standardErrorText].filter { !$0.isEmpty }.joined(separator: "\n")
        return VolumeCheckReport(foundProblems: !result.succeeded, isRepair: repair, log: log)
    }
}

// MARK: - Archive name encodings (DEV-089)

/// The code page of an archive's names without the UTF-8 flag (ExplorerFileSystem's
/// `ArchiveReader`, which the app's location services hold).
public nonisolated protocol ArchiveNameEncodingControlling: Sendable {
    /// The code page used for the archive.
    func nameEncoding(for archive: URL) -> ZipFormat.NameEncoding
    /// Chooses the code page for the rest of the session (`nil`: the default of the system language).
    func setNameEncoding(_ encoding: ZipFormat.NameEncoding?, for archive: URL)
}

nonisolated extension ArchiveReader: ArchiveNameEncodingControlling {}
