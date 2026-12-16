import DiscRecording
import ExplorerCore
import Foundation

/// An optical drive (DEV-037, DEV-038, DEV-040).
public struct OpticalDrive: Sendable, Hashable, Identifiable {
    /// What is in the drive.
    public enum MediaState: String, Sendable, Hashable {
        case none
        case inTransition
        case present
    }

    /// The IORegistry path (stable while connected).
    public var id: String
    /// "HL-DT-ST DVDRW GX50N".
    public var name: String
    /// The drive writes CDs.
    public var canWriteCD: Bool
    /// The drive writes DVDs.
    public var canWriteDVD: Bool
    /// The drive writes Blu-ray discs.
    public var canWriteBD: Bool
    /// Whether a medium is inserted.
    public var mediaState: MediaState
    /// The inserted medium is blank (Burn to Disc… collects files).
    public var isBlank: Bool
    /// The inserted medium is rewritable (Erase Disc… is offered).
    public var isErasable: Bool
    /// The BSD name of the medium, when present.
    public var mediaBSDName: String?

    public init(id: String, name: String, canWriteCD: Bool = false, canWriteDVD: Bool = false, canWriteBD: Bool = false,
                mediaState: MediaState = .none, isBlank: Bool = false, isErasable: Bool = false, mediaBSDName: String? = nil) {
        self.id = id
        self.name = name
        self.canWriteCD = canWriteCD
        self.canWriteDVD = canWriteDVD
        self.canWriteBD = canWriteBD
        self.mediaState = mediaState
        self.isBlank = isBlank
        self.isErasable = isErasable
        self.mediaBSDName = mediaBSDName
    }

    /// Whether the drive writes discs (Burn Disc Image… is shown only then).
    public var isBurner: Bool { canWriteCD || canWriteDVD || canWriteBD }

    /// An empty drive (listed only with `view.hideEmptyDrives` = false).
    public var isEmpty: Bool { mediaState == .none }
}

/// Lists optical drives. Production: ``DiscRecordingDrives`` (`DRDevice.devices()`); tests
/// inject fixed drives ("fake DRDevice").
public protocol OpticalDriveProviding: Sendable {
    func drives() -> [OpticalDrive]
}

/// `DRDevice.devices()` with `info()` and `status()`.
public struct DiscRecordingDrives: OpticalDriveProviding {
    public init() {}

    public func drives() -> [OpticalDrive] {
        let devices = (DRDevice.devices() as? [DRDevice]) ?? []
        return devices.map { device in
            let info = device.info() as? [String: Any] ?? [:]
            let status = device.status() as? [String: Any] ?? [:]
            let write = info[DRDeviceWriteCapabilitiesKey] as? [String: Any] ?? [:]
            func flag(_ dictionary: [String: Any], _ key: String) -> Bool { (dictionary[key] as? NSNumber)?.boolValue ?? false }
            let media = status[DRDeviceMediaInfoKey] as? [String: Any] ?? [:]
            let stateValue = status[DRDeviceMediaStateKey] as? String
            let state: OpticalDrive.MediaState = stateValue == DRDeviceMediaStateMediaPresent ? .present
                : (stateValue == DRDeviceMediaStateInTransition ? .inTransition : .none)
            let name = [info[DRDeviceVendorNameKey] as? String, info[DRDeviceProductNameKey] as? String]
                .compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
            return OpticalDrive(
                id: info[DRDeviceIORegistryEntryPathKey] as? String ?? name, name: name,
                canWriteCD: flag(write, DRDeviceCanWriteCDKey), canWriteDVD: flag(write, DRDeviceCanWriteDVDKey),
                canWriteBD: flag(write, DRDeviceCanWriteBDKey), mediaState: state, isBlank: flag(media, DRDeviceMediaIsBlankKey),
                isErasable: flag(media, DRDeviceMediaIsErasableKey), mediaBSDName: media[DRDeviceMediaBSDNameKey] as? String
            )
        }
    }
}

/// Options of a burn (DEV-037, DEV-038).
public struct BurnOptions: Sendable, Hashable {
    /// [x] Verify disc after burning (default on).
    public var verifies: Bool
    /// [x] Eject when done (default on).
    public var ejects: Bool

    public init(verifies: Bool = true, ejects: Bool = true) {
        self.verifies = verifies
        self.ejects = ejects
    }
}

/// Burning, erasing and ejecting optical media (DEV-037, DEV-038, DEV-040): `hdiutil burn` for
/// images, `hdiutil makehybrid` (ISO 9660 + Joliet + UDF) for "Files Ready to Be Written to
/// the Disc", `drutil erase` and `drutil eject`. Live File System discs are not supported.
/// Every call takes the drive it acts on as an ``OpticalDrive/id``, so a Mac with several
/// optical drives burns, erases and ejects the one the user chose.
public final class BurnService: Sendable {
    static let hdiutil = URL(fileURLWithPath: "/usr/bin/hdiutil")
    static let drutil = URL(fileURLWithPath: "/usr/bin/drutil")
    static let ditto = URL(fileURLWithPath: "/usr/bin/ditto")

    private let drives: any OpticalDriveProviding
    private let runner: any ProcessRunning
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.optical")

    public init(drives: any OpticalDriveProviding = DiscRecordingDrives(), runner: any ProcessRunning) {
        self.drives = drives
        self.runner = runner
    }

    /// Every optical drive.
    public func opticalDrives() async -> [OpticalDrive] {
        let drives = drives
        return await queue.perform { drives.drives() }
    }

    /// The drives that write discs (Burn Disc Image… is hidden without one).
    public func burners() async -> [OpticalDrive] { await opticalDrives().filter(\.isBurner) }

    /// Burns a disc image (`hdiutil burn <image> [-device <id>] -verifyburn|-noverifyburn
    /// -eject|-noeject -puppetstrings`) on `device`, an ``OpticalDrive/id`` (the burner chosen in
    /// the Burn Disc Image sheet); `nil` lets hdiutil take the first burner. Reports the completed
    /// fraction. Throws `deviceGone` when the burner was disconnected and `unsupported` when the
    /// drive does not write discs.
    public func burnImage(_ image: URL, device: String? = nil, options: BurnOptions = BurnOptions(),
                          progress: @escaping @Sendable (Double?) -> Void = { _ in }) async throws {
        if let device { try await requireBurner(device) }
        try await run(Self.burnRequest(image: image, device: device, options: options), progress: progress)
    }

    static func burnRequest(image: URL, device: String? = nil, options: BurnOptions) -> ProcessRequest {
        var arguments = ["burn", image.path]
        // `-device` takes the IORegistry path that `hdiutil burn -list` prints, which is the
        // drive's DiscRecording `DRDeviceIORegistryEntryPathKey` (OpticalDrive.id).
        if let device { arguments += ["-device", device] }
        arguments += [options.verifies ? "-verifyburn" : "-noverifyburn", options.ejects ? "-eject" : "-noeject", "-puppetstrings"]
        return ProcessRequest(executable: hdiutil, arguments: arguments, timeout: nil)
    }

    /// Masters and burns the collected items (Finish Burning) on `device` (an
    /// ``OpticalDrive/id``; `nil`: the first burner): the items are copied into a staging folder,
    /// made into a hybrid ISO 9660/Joliet/UDF image titled `title`, burned, and the temporary
    /// files are removed.
    public func burnFiles(_ items: [URL], title: String, workDirectory: URL, device: String? = nil, options: BurnOptions = BurnOptions(),
                          progress: @escaping @Sendable (Double?) -> Void = { _ in }) async throws {
        // A missing burner fails before anything is copied.
        if let device { try await requireBurner(device) }
        let staging = workDirectory.appendingPathComponent("Staging", isDirectory: true)
        let image = workDirectory.appendingPathComponent("Disc.iso", isDirectory: false)
        try await queue.run { try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true) }
        do {
            for item in items {
                let request = ProcessRequest(executable: Self.ditto,
                                             arguments: [item.path, staging.appendingPathComponent(item.lastPathComponent).path], timeout: nil) // posix-name: the item's on-disk name
                _ = try await runner.run(request).checked(tool: "ditto")
            }
            _ = try await runner.run(Self.makeHybridRequest(folder: staging, title: title, output: image)).checked(tool: "hdiutil")
            try await burnImage(image, device: device, options: options, progress: progress)
        } catch {
            await removeTemporaryItems([staging, image])
            throw error
        }
        await removeTemporaryItems([staging, image])
    }

    private func removeTemporaryItems(_ items: [URL]) async {
        await queue.perform {
            for item in items { try? FileManager.default.removeItem(at: item) }
        }
    }

    static func makeHybridRequest(folder: URL, title: String, output: URL) -> ProcessRequest {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? loc("burn.defaultTitle") : title
        return ProcessRequest(executable: hdiutil, arguments: ["makehybrid", "-iso", "-joliet", "-udf", "-default-volume-name", name,
                                                               "-o", output.path, folder.path], timeout: nil)
    }

    /// Erases the rewritable medium in `drive` (an ``OpticalDrive/id``; `nil`: the drive drutil
    /// picks) with `drutil [-drive <n>] erase quick|full`. Throws `deviceGone` when the drive was
    /// disconnected and `unsupported` when it does not write discs; drutil does not run then.
    public func eraseDisc(quick: Bool, drive: String? = nil) async throws {
        let selection = try await driveSelection(drive, requiresBurner: true)
        let request = ProcessRequest(executable: Self.drutil, arguments: selection + ["erase", quick ? "quick" : "full"], timeout: nil)
        _ = try await runner.run(request).checked(tool: "drutil")
    }

    /// Ejects the medium of the drive `id` (an ``OpticalDrive/id``) or opens the tray of an empty
    /// one (`drutil -drive <n> eject`, DEV-040); `nil` ejects the drive drutil picks. Throws
    /// `deviceGone` when the drive was disconnected.
    public func ejectDrive(id: String? = nil) async throws {
        let selection = try await driveSelection(id)
        let request = ProcessRequest(executable: Self.drutil, arguments: selection + ["eject"], timeout: .seconds(60))
        _ = try await runner.run(request).checked(tool: "drutil")
    }

    /// The `-drive <n>` arguments that select the drive `id`: drutil numbers the attached
    /// drives from 1 in the order of `DRDevice.devices()`, the order ``opticalDrives()`` lists
    /// them in. `nil` selects nothing (drutil's default drive). With `requiresBurner`, a drive
    /// that does not write discs throws `unsupported`.
    func driveSelection(_ id: String?, requiresBurner: Bool = false) async throws -> [String] {
        guard let id else { return [] }
        let drives = await opticalDrives()
        guard let index = drives.firstIndex(where: { $0.id == id }) else { throw Self.driveGone(id) }
        if requiresBurner, !drives[index].isBurner { throw Self.notABurner(drives[index]) }
        return ["-drive", String(index + 1)]
    }

    /// Throws unless the drive `id` is connected and writes discs.
    private func requireBurner(_ id: String) async throws {
        guard let drive = await opticalDrives().first(where: { $0.id == id }) else { throw Self.driveGone(id) }
        guard drive.isBurner else { throw Self.notABurner(drive) }
    }

    /// The error of a drive that is no longer connected; the IORegistry path is shown only in
    /// More details.
    static func driveGone(_ id: String) -> ExplorerError {
        ExplorerError(.deviceGone, underlyingDescription: id)
    }

    /// The error of a drive that reads but does not write discs (burning, erasing).
    static func notABurner(_ drive: OpticalDrive) -> ExplorerError {
        ExplorerError(.unsupported, itemName: drive.name, underlyingDescription: drive.id)
    }

    private func run(_ request: ProcessRequest, progress: @escaping @Sendable (Double?) -> Void) async throws {
        var buffer = ""
        var errorText = ""
        var status: Int32 = 0
        for try await chunk in runner.stream(request) {
            switch chunk {
            case .standardOutput(let data):
                buffer += String(decoding: data, as: UTF8.self)
                while let newline = buffer.firstIndex(where: \.isNewline) {
                    let line = String(buffer[..<newline])
                    buffer.removeSubrange(...newline)
                    if case .progress(let fraction) = DiskImageService.puppetStringsLine(line) { progress(fraction) }
                }
            case .standardError(let data):
                errorText += String(decoding: data, as: UTF8.self)
            case .exited(let exitStatus, _):
                status = exitStatus
            }
        }
        try Task.checkCancellation()
        guard status == 0 else {
            throw ExplorerError(.processFailed(exitStatus: status), itemName: request.executable.lastPathComponent,
                                domain: "de.macexplorer.Process", code: Int(status),
                                underlyingDescription: errorText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        progress(1)
    }

    // MARK: Texts

    /// "Burn Disc Image…".
    public static var burnImageTitle: String { loc("burn.image.title") }
    /// "Burn to Disc…".
    public static var burnToDiscTitle: String { loc("burn.files.title") }
    /// "Finish Burning…".
    public static var finishBurningTitle: String { loc("burn.finish.title") }
    /// "Erase Disc…".
    public static var eraseDiscTitle: String { loc("burn.erase.title") }
    /// The Quick choice of Erase Disc….
    public static var quickEraseTitle: String { loc("burn.erase.quick") }
    /// The Full choice of Erase Disc….
    public static var fullEraseTitle: String { loc("burn.erase.full") }
    /// "Verify disc after burning".
    public static var verifyTitle: String { loc("burn.option.verify") }
    /// "Eject when done".
    public static var ejectWhenDoneTitle: String { loc("burn.option.eject") }
    /// "Close after burning".
    public static var closeAfterBurningTitle: String { loc("burn.option.close") }
    /// The virtual folder of collected items.
    public static var stagingFolderName: String { loc("burn.staging.name") }
}
