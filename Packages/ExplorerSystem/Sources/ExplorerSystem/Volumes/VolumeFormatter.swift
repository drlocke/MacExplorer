import ExplorerCore
import Foundation

/// The file systems of the Format sheet, in pop-up order (DEV-017).
public enum FormatFileSystem: String, Sendable, Hashable, CaseIterable {
    case apfs
    case apfsCaseSensitive
    case apfsEncrypted
    case exfat
    case fat32
    case hfsJournaled
    case hfsCaseSensitiveJournaled

    /// The `diskutil` personality.
    public var personality: String {
        switch self {
        case .apfs, .apfsEncrypted: "APFS"
        case .apfsCaseSensitive: "Case-sensitive APFS"
        case .exfat: "ExFAT"
        case .fat32: "MS-DOS FAT32"
        case .hfsJournaled: "JHFS+"
        case .hfsCaseSensitiveJournaled: "Case-sensitive JHFS+"
        }
    }

    /// The `volumeTypeName` the label is validated against (DEV-016 rules).
    public var volumeTypeName: String {
        switch self {
        case .apfs, .apfsCaseSensitive, .apfsEncrypted: "apfs"
        case .exfat: "exfat"
        case .fat32: "msdos"
        case .hfsJournaled, .hfsCaseSensitiveJournaled: "hfs"
        }
    }

    /// Whether an allocation unit size can be chosen (FAT and ExFAT only).
    public var supportsAllocationUnitSize: Bool { self == .exfat || self == .fat32 }

    /// The pop-up title (technical names, localized where the system localizes them).
    public var localizedTitle: String {
        switch self {
        case .apfs: loc("format.fs.apfs")
        case .apfsCaseSensitive: loc("format.fs.apfsCaseSensitive")
        case .apfsEncrypted: loc("format.fs.apfsEncrypted")
        case .exfat: loc("format.fs.exfat")
        case .fat32: loc("format.fs.fat32")
        case .hfsJournaled: loc("format.fs.hfsJournaled")
        case .hfsCaseSensitiveJournaled: loc("format.fs.hfsCaseSensitiveJournaled")
        }
    }
}

/// The partition scheme of a whole-disk format (DEV-017).
public enum PartitionScheme: String, Sendable, Hashable, CaseIterable {
    case guid = "GPT"
    case masterBootRecord = "MBR"

    /// The pop-up title.
    public var localizedTitle: String {
        switch self {
        case .guid: loc("format.scheme.gpt")
        case .masterBootRecord: loc("format.scheme.mbr")
        }
    }
}

/// What is formatted: a mounted volume, an unmounted partition or a whole disk.
public struct FormatTarget: Sendable, Hashable {
    /// The partition or whole disk ("disk5s1", "disk5").
    public var bsdName: String
    /// The name shown in the sheet title and the confirmation.
    public var displayName: String
    /// The whole disk is erased (a partition scheme applies).
    public var isWholeDisk: Bool
    /// The capacity in bytes (read-only field).
    public var capacity: Int64
    /// Removable media (USB sticks, cards): FAT32 up to 32 GB, ExFAT above.
    public var isRemovable: Bool
    /// Internal disks are formatted through the administrator helper (DEV-204).
    public var isInternal: Bool
    /// Solid-state media: a full format is not offered.
    public var isSolidState: Bool
    /// The startup volume, its container or the Recovery container (hard block).
    public var isProtected: Bool

    public init(bsdName: String, displayName: String, isWholeDisk: Bool, capacity: Int64, isRemovable: Bool, isInternal: Bool = false,
                isSolidState: Bool = true, isProtected: Bool = false) {
        self.bsdName = bsdName
        self.displayName = displayName
        self.isWholeDisk = isWholeDisk
        self.capacity = capacity
        self.isRemovable = isRemovable
        self.isInternal = isInternal
        self.isSolidState = isSolidState
        self.isProtected = isProtected
    }

    /// The target of a mounted volume.
    public init(volume: VolumeRecord, mediumType: MediumType = .unknown, startupContainer: String? = nil) {
        self.init(
            bsdName: volume.bsdName ?? "", displayName: VolumeNaming.displayName(for: volume), isWholeDisk: false,
            capacity: volume.capacity?.total ?? 0, isRemovable: volume.isRemovableForDeletePolicy, isInternal: volume.isInternal,
            isSolidState: mediumType != .rotational,
            isProtected: !VolumeCapabilities(volume, startupContainer: startupContainer).isFormattable
        )
    }

    /// The target of an unmounted disk (DEV-005, DEV-011).
    public init(disk: UnmountedDisk, isWholeDisk: Bool, isRemovable: Bool, mediumType: MediumType = .unknown) {
        self.init(bsdName: disk.bsdName, displayName: VolumeNaming.displayName(for: disk), isWholeDisk: isWholeDisk,
                  capacity: disk.mediaSize ?? 0, isRemovable: isRemovable, isSolidState: mediumType != .rotational)
    }
}

/// A format request from the Format sheet (DEV-017).
public struct FormatRequest: Sendable, Hashable {
    /// What is formatted.
    public var target: FormatTarget
    /// The new file system.
    public var fileSystem: FormatFileSystem
    /// The volume label (validated with the target file system's rules).
    public var label: String
    /// The allocation unit size in bytes (FAT/ExFAT only); `nil` = default.
    public var allocationUnitSize: Int?
    /// The partition scheme (whole disks only).
    public var scheme: PartitionScheme
    /// [x] Quick Format (a full format is offered on HDDs only).
    public var quickFormat: Bool
    /// The password of APFS (Encrypted), passed on standard input only.
    public var password: DiskPassword?

    public init(target: FormatTarget, fileSystem: FormatFileSystem, label: String, allocationUnitSize: Int? = nil,
                scheme: PartitionScheme = .guid, quickFormat: Bool = true, password: DiskPassword? = nil) {
        self.target = target
        self.fileSystem = fileSystem
        self.label = label
        self.allocationUnitSize = allocationUnitSize
        self.scheme = scheme
        self.quickFormat = quickFormat
        self.password = password
    }
}

/// Formats drives with `diskutil` (DEV-017).
///
/// External disks owned by the console user are erased without root; internal disks go through
/// the administrator helper (DEV-204). Passwords of APFS (Encrypted) reach `diskutil` only on
/// standard input. The startup volume, its container and the Recovery container are never
/// formatted.
public final class VolumeFormatter: Sendable {
    static let diskutil = URL(fileURLWithPath: "/usr/sbin/diskutil")

    private let runner: any ProcessRunning
    private let administrator: (any AdministratorCommandRunning)?

    public init(runner: any ProcessRunning, administrator: (any AdministratorCommandRunning)? = nil) {
        self.runner = runner
        self.administrator = administrator
    }

    /// 32 GB: removable media up to this size default to FAT32, larger ones to ExFAT.
    public static let fat32DefaultLimit: Int64 = 32 * 1_000_000_000

    /// The default file system: MS-DOS (FAT32) for removable media up to 32 GB, ExFAT above,
    /// APFS for internal and external SSDs and HDDs ([Restore Device Defaults]).
    public static func defaultFileSystem(for target: FormatTarget) -> FormatFileSystem {
        guard target.isRemovable else { return .apfs }
        return target.capacity <= fat32DefaultLimit ? .fat32 : .exfat
    }

    /// The valid allocation unit sizes in bytes (`nil` stands for "Default allocation size").
    public static func allocationUnitSizes(for fileSystem: FormatFileSystem, capacity: Int64) -> [Int] {
        switch fileSystem {
        case .fat32: [512, 1024, 2048, 4096, 8192, 16384, 32768]
        case .exfat:
            [512, 1024, 2048, 4096, 8192, 16384, 32768, 65536, 131_072, 262_144, 524_288, 1_048_576, 2_097_152, 4_194_304,
             8_388_608, 16_777_216, 33_554_432].filter { Int64($0) * 16 <= max(capacity, 1_048_576) }
        default: []
        }
    }

    /// Whether Quick Format can be unchecked (a full format is not offered on SSDs).
    public static func allowsFullFormat(_ target: FormatTarget) -> Bool { !target.isSolidState }

    /// Validates the label for the chosen file system (FAT labels become upper case).
    public static func validatedLabel(_ label: String, fileSystem: FormatFileSystem) -> NameValidator.VolumeNameValidation {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? loc("format.defaultLabel") : trimmed
        return NameValidator.validateVolumeName(name, fileSystem: fileSystem.volumeTypeName)
    }

    /// The commands of a request, in order (pure, used by the tests' argument capture).
    public func commands(for request: FormatRequest) throws -> [ProcessRequest] {
        guard !request.target.isProtected else {
            throw ExplorerError(.protectedBySystem, itemName: request.target.displayName)
        }
        guard !request.target.bsdName.isEmpty else { throw ExplorerError(.deviceGone, itemName: request.target.displayName) }
        let label: String
        switch Self.validatedLabel(request.label, fileSystem: request.fileSystem) {
        case .valid(let valid): label = valid
        case .tooLong: throw ExplorerError(.nameTooLong, itemName: request.label)
        case .empty, .invalidCharacters, .cannotRename: throw ExplorerError(.invalidName, itemName: request.label)
        }
        if request.fileSystem == .apfsEncrypted, request.password == nil {
            throw ExplorerError(.invalidName, itemName: request.target.displayName)
        }
        let disk = request.target.bsdName
        var commands: [ProcessRequest] = []
        if !request.quickFormat, Self.allowsFullFormat(request.target), request.target.isWholeDisk {
            commands.append(ProcessRequest(executable: Self.diskutil, arguments: ["secureErase", "0", disk], timeout: nil))
        }
        let usesCustomAllocation = request.fileSystem.supportsAllocationUnitSize && request.allocationUnitSize != nil
        // With a custom allocation size the partition gets its type but no file system
        // (`%noformat%`); newfs_msdos/newfs_exfat then format it.
        let personality = request.fileSystem.personality
        if request.target.isWholeDisk {
            commands.append(ProcessRequest(executable: Self.diskutil,
                                           arguments: ["eraseDisk", personality, usesCustomAllocation ? "%noformat%" : label,
                                                       request.scheme.rawValue, disk], timeout: nil))
        } else {
            commands.append(ProcessRequest(executable: Self.diskutil,
                                           arguments: ["eraseVolume", personality, usesCustomAllocation ? "%noformat%" : label, disk],
                                           timeout: nil))
        }
        if usesCustomAllocation, let size = request.allocationUnitSize {
            let partition = request.target.isWholeDisk ? disk + "s1" : disk
            let raw = "/dev/r" + partition
            if request.fileSystem == .fat32 {
                let sectorsPerCluster = max(1, size / 512)
                commands.append(ProcessRequest(executable: URL(fileURLWithPath: "/sbin/newfs_msdos"),
                                               arguments: ["-F", "32", "-c", String(sectorsPerCluster), "-v", label, raw], timeout: nil))
            } else {
                commands.append(ProcessRequest(executable: URL(fileURLWithPath: "/sbin/newfs_exfat"),
                                               arguments: ["-b", String(size), "-v", label, raw], timeout: nil))
            }
            commands.append(ProcessRequest(executable: Self.diskutil, arguments: ["mount", partition], timeout: .seconds(60)))
        }
        if !request.quickFormat, Self.allowsFullFormat(request.target), !request.target.isWholeDisk {
            commands.append(ProcessRequest(executable: Self.diskutil, arguments: ["secureErase", "freespace", "0", disk], timeout: nil))
        }
        return commands
    }

    /// Formats the target and reports progress (0…1, `nil` while indeterminate). APFS
    /// (Encrypted) erases as APFS and then encrypts the new volume with the password on stdin.
    public func format(_ request: FormatRequest, progress: @escaping @Sendable (Double?) -> Void = { _ in }) async throws {
        let commands = try commands(for: request)
        for command in commands {
            try await run(command, asAdministrator: request.target.isInternal, progress: progress)
        }
        if request.fileSystem == .apfsEncrypted, let password = request.password {
            let encryption = VolumeEncryptionService(runner: runner)
            guard let volume = try await newAPFSVolume(for: request.target, label: Self.labelText(request), encryption: encryption) else {
                throw ExplorerError(.deviceGone, itemName: request.target.displayName)
            }
            try await encryption.encrypt(bsdName: volume, password: password, hint: nil)
        }
        progress(1)
    }

    private static func labelText(_ request: FormatRequest) -> String {
        if case .valid(let label) = validatedLabel(request.label, fileSystem: request.fileSystem) { return label }
        return request.label
    }

    /// The APFS volume created on the target (its container's physical store is the target).
    private func newAPFSVolume(for target: FormatTarget, label: String, encryption: VolumeEncryptionService) async throws -> String? {
        let volumes = try await encryption.apfsVolumes()
        let store = target.isWholeDisk ? target.bsdName + "s2" : target.bsdName
        return volumes.first { volume in
            volume.name == label && volume.physicalStores.contains { $0 == store || DiskDescriptionDecoder.wholeDiskName(of: $0) == target.bsdName }
        }?.bsdName
    }

    private func run(_ command: ProcessRequest, asAdministrator: Bool, progress: @escaping @Sendable (Double?) -> Void) async throws {
        if asAdministrator {
            guard let administrator else { throw ExplorerError(.accessDenied, itemName: command.arguments.last) }
            _ = try await administrator.runAsAdministrator(command).checked(tool: command.executable.lastPathComponent)
            return
        }
        var status: Int32 = 0
        var errorText = ""
        for try await chunk in runner.stream(command) {
            switch chunk {
            case .standardOutput(let data):
                if let value = Self.progress(inDiskutilOutput: String(decoding: data, as: UTF8.self)) { progress(value) }
            case .standardError(let data):
                errorText += String(decoding: data, as: UTF8.self)
            case .exited(let exitStatus, _):
                status = exitStatus
            }
        }
        try Task.checkCancellation()
        guard status == 0 else {
            throw ExplorerError(.processFailed(exitStatus: status), itemName: command.executable.lastPathComponent,
                                domain: "de.macexplorer.Process", code: Int(status),
                                underlyingDescription: errorText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// The last percentage in `diskutil` progress output ("[ / 0%..10%..20%.. ]" → 0.2).
    static func progress(inDiskutilOutput text: String) -> Double? {
        var last: Double?
        var digits = ""
        for character in text {
            if character.isNumber {
                digits.append(character)
            } else {
                if character == "%", let value = Double(digits) { last = min(1, value / 100) }
                digits = ""
            }
        }
        return last
    }

    // MARK: Texts

    /// "Format “NAME”".
    public static func sheetTitle(_ name: String) -> String { loc("format.title \(name)") }
    /// "Formatting will erase all data on “NAME”."
    public static func eraseWarning(_ name: String) -> String { loc("format.eraseWarning \(name)") }
    /// [Erase] (destructive).
    public static var eraseButtonTitle: String { loc("format.erase") }
    /// "Format complete."
    public static var completeMessage: String { loc("format.complete") }
    /// "You can't format the startup disk."
    public static var startupDiskMessage: String { loc("format.startupDisk") }
    /// "A full format isn't useful on solid-state drives."
    public static var fullFormatSSDTooltip: String { loc("format.fullFormatSSD") }
    /// "Default allocation size".
    public static var defaultAllocationSizeTitle: String { loc("format.defaultAllocationSize") }
}
