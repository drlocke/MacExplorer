import ExplorerCore
import Foundation

/// The disk image formats MacExplorer mounts (DEV-033, DEV-034, DEV-035).
public enum DiskImageFormat: String, Sendable, Hashable, CaseIterable {
    case dmg
    case sparseImage
    case sparseBundle
    case cdr
    case iso
    case img
    case vhd
    case vhdx

    /// The format of a file name, `nil` for other files.
    public init?(url: URL) {
        switch url.pathExtension.lowercased() {
        case "dmg": self = .dmg
        case "sparseimage": self = .sparseImage
        case "sparsebundle": self = .sparseBundle
        case "cdr": self = .cdr
        case "iso", "toast": self = .iso
        case "img": self = .img
        case "vhd": self = .vhd
        case "vhdx": self = .vhdx
        default: return nil
        }
    }

    /// Raw images that need `-imagekey diskimage-class=CRawDiskImage`.
    var isRaw: Bool { self == .img || self == .vhd }

    /// ISO 9660/UDF images mount read-only.
    var mountsReadOnly: Bool { self == .iso }
}

/// The kind of a Microsoft VHD image from its footer (DEV-034).
public enum VHDKind: String, Sendable, Hashable, CaseIterable {
    case fixed
    case dynamic
    case differencing

    /// The footer cookie.
    static let cookie = Data("conectix".utf8)

    /// Reads the kind from the 512-byte footer (or the 511-byte footer of old images): cookie
    /// "conectix", disk type (big-endian UInt32 at offset 60) 2 = fixed, 3 = dynamic,
    /// 4 = differencing.
    public init?(footer: Data) {
        let bytes = [UInt8](footer)
        guard let start = Self.cookieOffset(in: bytes), bytes.count >= start + 64 else { return nil }
        let type = bytes[start + 60 ..< start + 64].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        switch type {
        case 2: self = .fixed
        case 3: self = .dynamic
        case 4: self = .differencing
        default: return nil
        }
    }

    private static func cookieOffset(in bytes: [UInt8]) -> Int? {
        let cookie = [UInt8](Self.cookie)
        guard bytes.count >= cookie.count else { return nil }
        for offset in 0...(bytes.count - cookie.count) where Array(bytes[offset ..< offset + cookie.count]) == cookie {
            return offset
        }
        return nil
    }
}

/// Whether an image can be mounted (DEV-034).
public enum DiskImageSupport: Sendable, Hashable {
    case supported
    /// Dynamic or differencing VHD and every VHDX: "macOS cannot mount VHD images".
    case unsupportedVirtualDisk

    /// The tooltip of the disabled Mount command (Appendix A §5.10).
    public static var unsupportedTooltip: String { loc("diskImage.vhd.tooltip") }

    /// "This disk image format isn't supported on macOS."
    public static var unsupportedMessage: String { loc("diskImage.unsupportedFormat") }
}

/// A disk image that is attached (`hdiutil info -plist`, `system-entities`).
public struct AttachedDiskImage: Sendable, Hashable {
    /// One device node of the image.
    public struct Entity: Sendable, Hashable {
        /// "disk16", "disk16s1" (without "/dev/").
        public var bsdName: String
        /// The partition or content type ("Apple_APFS", "GUID_partition_scheme").
        public var contentHint: String?
        /// Where the entity is mounted.
        public var mountPoint: URL?
        /// The volume name of a mounted entity.
        public var volumeName: String?

        public init(bsdName: String, contentHint: String? = nil, mountPoint: URL? = nil, volumeName: String? = nil) {
            self.bsdName = bsdName
            self.contentHint = contentHint
            self.mountPoint = mountPoint
            self.volumeName = volumeName
        }
    }

    /// The image file (`image-path`).
    public var imageURL: URL
    /// The device nodes (whole disk, partitions, APFS containers and volumes).
    public var entities: [Entity]
    /// The image is encrypted.
    public var isEncrypted: Bool
    /// The image is attached writable.
    public var isWritable: Bool

    public init(imageURL: URL, entities: [Entity], isEncrypted: Bool = false, isWritable: Bool = true) {
        self.imageURL = imageURL
        self.entities = entities
        self.isEncrypted = isEncrypted
        self.isWritable = isWritable
    }

    /// The whole disk of the image (the entity without a partition suffix).
    public var wholeDiskBSDName: String? {
        entities.map(\.bsdName).filter { name in DiskDescriptionDecoder.wholeDiskName(of: name) == name }
            .min { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The mount points of the image's volumes.
    public var mountPoints: [URL] { entities.compactMap(\.mountPoint) }

    /// Parses the `system-entities` of `hdiutil attach -plist` / `diskutil image attach --plist`.
    static func parseEntities(_ plist: Any?) -> [Entity] {
        guard let root = plist as? [String: Any], let entities = root["system-entities"] as? [[String: Any]] else { return [] }
        return entities.compactMap(parseEntity)
    }

    static func parseEntity(_ entity: [String: Any]) -> Entity? {
        guard var device = entity["dev-entry"] as? String else { return nil }
        if device.hasPrefix("/dev/") { device.removeFirst("/dev/".count) }
        let mountPoint = (entity["mount-point"] as? String).map { URL(fileURLWithPath: $0, isDirectory: true) }
        return Entity(bsdName: device, contentHint: entity["content-hint"] as? String, mountPoint: mountPoint,
                      volumeName: entity["volume-name"] as? String)
    }

    /// Parses `hdiutil info -plist`.
    public static func parseInfo(_ data: Data) -> [AttachedDiskImage] {
        guard let root = DeviceSupport.propertyList(in: data) as? [String: Any], let images = root["images"] as? [[String: Any]] else {
            return []
        }
        return images.compactMap { image in
            guard let path = image["image-path"] as? String else { return nil }
            let entities = (image["system-entities"] as? [[String: Any]] ?? []).compactMap(parseEntity)
            return AttachedDiskImage(imageURL: URL(fileURLWithPath: path), entities: entities,
                                     isEncrypted: image["image-encrypted"] as? Bool ?? false, isWritable: image["writeable"] as? Bool ?? true)
        }
    }
}

/// Options of an attach (DEV-033, DEV-035).
public struct DiskImageAttachOptions: Sendable, Hashable {
    /// Attach read-only (ISO images always are).
    public var readOnly: Bool
    /// `files.diskImages.verify`: verify checksums before mounting.
    public var verify: Bool
    /// The password of an encrypted image (passed on standard input only).
    public var password: DiskPassword?
    /// Save the password in the Keychain after a successful attach.
    public var remembersPassword: Bool
    /// The user agreed to the image's license agreement.
    public var acceptsLicense: Bool
    /// A custom mount point, used by tests: the volume is then attached with `nobrowse` and
    /// stays invisible to Finder and This Mac. Production never sets it (images stay visible).
    public var mountPoint: URL?

    public init(readOnly: Bool = false, verify: Bool = true, password: DiskPassword? = nil, remembersPassword: Bool = false,
                acceptsLicense: Bool = false, mountPoint: URL? = nil) {
        self.readOnly = readOnly
        self.verify = verify
        self.password = password
        self.remembersPassword = remembersPassword
        self.acceptsLicense = acceptsLicense
        self.mountPoint = mountPoint
    }

    /// The options of the current settings.
    public init(settings: AppSettings) {
        self.init(verify: settings.files.diskImagesVerify)
    }
}

/// The outcome of an attach request.
public enum DiskImageAttachResult: Sendable, Hashable {
    /// The image is attached (or was already).
    case attached(AttachedDiskImage, wasAlreadyAttached: Bool)
    /// The image is encrypted and no (saved) password is known: show the password sheet.
    case needsPassword
    /// The image has a license agreement: show the text with [Agree] [Disagree].
    case needsLicenseAgreement(text: String)
}

/// Formats of New Disk Image from Folder (DEV-039).
public enum DiskImageCreationFormat: String, Sendable, Hashable, CaseIterable {
    /// Compressed (zlib), the default.
    case compressed = "UDZO"
    /// Compressed (LZFSE).
    case compressedLZFSE = "ULFO"
    /// Compressed (LZMA).
    case compressedLZMA = "ULMO"
    /// Compressed (bzip2).
    case compressedBzip2 = "UDBZ"
    /// Read-only.
    case readOnly = "UDRO"
    /// Read/write.
    case readWrite = "UDRW"
    /// Sparse image (`.sparseimage`).
    case sparse = "UDSP"

    /// The file extension of the created image.
    public var fileExtension: String { self == .sparse ? "sparseimage" : "dmg" }

    /// The pop-up title.
    public var localizedTitle: String {
        switch self {
        case .compressed: loc("diskImage.format.udzo")
        case .compressedLZFSE: loc("diskImage.format.ulfo")
        case .compressedLZMA: loc("diskImage.format.ulmo")
        case .compressedBzip2: loc("diskImage.format.udbz")
        case .readOnly: loc("diskImage.format.udro")
        case .readWrite: loc("diskImage.format.udrw")
        case .sparse: loc("diskImage.format.udsp")
        }
    }
}

/// Encryption of New Disk Image from Folder (DEV-039).
public enum DiskImageEncryption: String, Sendable, Hashable, CaseIterable {
    case none
    case aes128 = "AES-128"
    case aes256 = "AES-256"

    /// The pop-up title.
    public var localizedTitle: String {
        switch self {
        case .none: loc("diskImage.encryption.none")
        case .aes128: loc("diskImage.encryption.aes128")
        case .aes256: loc("diskImage.encryption.aes256")
        }
    }
}

/// Options of New Disk Image from Folder (DEV-039).
public struct DiskImageCreationOptions: Sendable, Hashable {
    /// The image and volume name (default: the folder name).
    public var name: String
    /// The image format (default: compressed UDZO).
    public var format: DiskImageCreationFormat
    /// The encryption.
    public var encryption: DiskImageEncryption
    /// The password for an encrypted image.
    public var password: DiskPassword?
    /// The folder the image is written to (default: the source folder's parent).
    public var destination: URL?
    /// The unique-name style (`files.copyNaming`): "Folder (2).dmg" or "Folder 2.dmg".
    public var namingStyle: NameGenerator.Style

    public init(name: String, format: DiskImageCreationFormat = .compressed, encryption: DiskImageEncryption = .none,
                password: DiskPassword? = nil, destination: URL? = nil, namingStyle: NameGenerator.Style = .windows) {
        self.name = name
        self.format = format
        self.encryption = encryption
        self.password = password
        self.destination = destination
        self.namingStyle = namingStyle
    }
}

/// Disk images: attach, detach, source lookup, verify and create (DEV-033 … DEV-036, DEV-039).
///
/// Every tool runs through ``ProcessRunning`` with argument arrays; passwords go to standard
/// input only (`-stdinpass`, `--stdinpassphrase`), never into arguments. Images are attached
/// without `-nobrowse`, so their volumes appear in This Mac, and never through DiskImageMounter
/// (it would open a Finder window). On macOS 27, which deprecates `hdiutil attach`,
/// `diskutil image attach` is used unless a license agreement must be answered on stdin.
public final class DiskImageService: Sendable {
    static let hdiutil = URL(fileURLWithPath: "/usr/bin/hdiutil")
    static let diskutil = URL(fileURLWithPath: "/usr/sbin/diskutil")

    private let runner: any ProcessRunning
    private let passwords: (any DevicePasswordStoring)?
    private let usesDiskutilImage: Bool
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.diskimages")

    /// - Parameters:
    ///   - runner: Runs `hdiutil` and `diskutil`.
    ///   - passwords: The Keychain store for "Remember password" (`nil`: never saved).
    ///   - usesDiskutilImage: Attach with `diskutil image attach`; `nil` decides by the system
    ///     (macOS 27 and later).
    public init(runner: any ProcessRunning, passwords: (any DevicePasswordStoring)? = nil, usesDiskutilImage: Bool? = nil) {
        self.runner = runner
        self.passwords = passwords
        self.usesDiskutilImage = usesDiskutilImage ?? (DeviceSupport.operatingSystemMajorVersion >= 27)
    }

    // MARK: Inspection

    /// Whether an image can be mounted; reads the VHD footer of `.vhd` files (DEV-034).
    public func support(of url: URL) async -> DiskImageSupport {
        switch DiskImageFormat(url: url) {
        case .vhdx: return .unsupportedVirtualDisk
        case .vhd:
            let kind = await queue.perform { Self.readVHDKind(url) }
            return kind == .fixed ? .supported : .unsupportedVirtualDisk
        default: return .supported
        }
    }

    static func readVHDKind(_ url: URL) -> VHDKind? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size >= 512 else { return nil }
        try? handle.seek(toOffset: size - 512)
        guard let footer = try? handle.read(upToCount: 512) else { return nil }
        return VHDKind(footer: footer)
    }

    /// The attached images (`hdiutil info -plist`).
    public func attachedImages() async throws -> [AttachedDiskImage] {
        let request = ProcessRequest(executable: Self.hdiutil, arguments: ["info", "-plist"], timeout: .seconds(30))
        let result = try await runner.run(request).checked(tool: "hdiutil")
        return AttachedDiskImage.parseInfo(result.standardOutput)
    }

    /// The attached image of a file, if it is attached (an image is never attached twice).
    public func attachedImage(for url: URL) async -> AttachedDiskImage? {
        let target = url.standardizedFileURL.resolvingSymlinksInPath().path
        let images = (try? await attachedImages()) ?? []
        return images.first { $0.imageURL.standardizedFileURL.resolvingSymlinksInPath().path == target }
    }

    /// The image file behind a disk or volume BSD name ("disk16s1"), for "Disk image:
    /// /path/file.dmg" and Show Disk Image (DEV-036).
    public func sourceImage(ofBSDName bsdName: String) async -> URL? {
        let whole = DiskDescriptionDecoder.wholeDiskName(of: bsdName) ?? bsdName
        let images = (try? await attachedImages()) ?? []
        return images.first { image in image.entities.contains { $0.bsdName == bsdName || $0.bsdName == whole } }?.imageURL
    }

    /// The image file behind a mounted disk-image volume (DEV-036).
    public func sourceImage(of volume: VolumeRecord) async -> URL? {
        guard volume.isDiskImage else { return nil }
        let images = (try? await attachedImages()) ?? []
        let mountPath = DeviceSupport.normalizedPath(volume.mountPoint)
        if let match = images.first(where: { $0.mountPoints.contains { DeviceSupport.normalizedPath($0) == mountPath } }) {
            return match.imageURL
        }
        let names = [volume.bsdName, volume.wholeDiskBSDName, volume.physicalWholeDiskBSDName].compactMap { $0 }
        return images.first { image in image.entities.contains { names.contains($0.bsdName) } }?.imageURL
    }

    /// Whether an image is encrypted (`hdiutil isencrypted -plist`; the tool fails for
    /// unencrypted images, which counts as "not encrypted").
    public func isEncrypted(_ url: URL) async -> Bool {
        let request = ProcessRequest(executable: Self.hdiutil, arguments: ["isencrypted", "-plist", url.path], timeout: .seconds(30))
        guard let result = try? await runner.run(request), result.succeeded,
              let plist = DeviceSupport.propertyList(in: result.standardOutput) as? [String: Any] else { return false }
        return plist["encrypted"] as? Bool ?? false
    }

    /// Whether an unencrypted image (or an encrypted one with its password) has a software
    /// license agreement (`hdiutil imageinfo -plist`, Properties ▸ Software License Agreement).
    public func hasLicenseAgreement(_ url: URL, password: DiskPassword? = nil) async -> Bool {
        var arguments = ["imageinfo", "-plist"]
        if password != nil { arguments.append("-stdinpass") }
        arguments.append(url.path)
        let request = ProcessRequest(executable: Self.hdiutil, arguments: arguments, standardInput: password?.standardInput,
                                     timeout: .seconds(60))
        guard let result = try? await runner.run(request), result.succeeded,
              let plist = DeviceSupport.propertyList(in: result.standardOutput) as? [String: Any],
              let properties = plist["Properties"] as? [String: Any] else { return false }
        return properties["Software License Agreement"] as? Bool ?? false
    }

    /// The text of an image's license agreement: `hdiutil attach` prints it and waits for Y/N;
    /// MacExplorer answers "N" and keeps the text (DEV-035).
    public func licenseAgreementText(_ url: URL, password: DiskPassword? = nil) async throws -> String {
        var arguments = ["attach", "-noverify", "-nobrowse", "-nomount"]
        var input = Data()
        if let password {
            arguments.append("-stdinpass")
            input.append(password.standardInput)
            // `-stdinpass` reads up to a NUL byte or the end of input; a newline would become
            // part of the passphrase.
            input.append(0x00)
        }
        input.append(Data("N\n".utf8))
        arguments.append(url.path)
        let request = ProcessRequest(executable: Self.hdiutil, arguments: arguments, standardInput: input, timeout: .seconds(120))
        let result = try await runner.run(request)
        return Self.licenseText(fromAttachOutput: result.standardOutputText)
    }

    /// The agreement text without the trailing "Agree Y/N?" prompt.
    static func licenseText(fromAttachOutput output: String) -> String {
        var lines = output.components(separatedBy: .newlines)
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty || last.contains("Y/N") || last.contains("J/N") {
            lines.removeLast()
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Attach and detach

    /// Attaches an image (DEV-033, DEV-035). An image that is already attached is returned
    /// without a second attach; when none of its volumes is mounted, they are mounted on the
    /// existing attachment (``mountVolumes(of:imageURL:options:)``), so its volume can open.
    public func attach(_ url: URL, options: DiskImageAttachOptions = DiskImageAttachOptions()) async throws -> DiskImageAttachResult {
        let existing = await attachedImage(for: url)
        if let existing, !existing.mountPoints.isEmpty {
            return .attached(existing, wasAlreadyAttached: true)
        }
        let format = DiskImageFormat(url: url)
        if await support(of: url) == .unsupportedVirtualDisk {
            throw ExplorerError(.unsupported, url: url, itemName: url.lastPathComponent)
        }
        if let existing {
            return .attached(try await mountVolumes(of: existing, imageURL: url, options: options), wasAlreadyAttached: true)
        }
        let encrypted = await isEncrypted(url)
        var password = options.password
        var savedPasswordUsed = false
        if encrypted, password == nil {
            if let saved = try? passwords?.password(service: DevicePasswordKeys.diskImageService,
                                                    account: DevicePasswordKeys.diskImageAccount(for: url)) {
                password = saved
                savedPasswordUsed = true
            } else {
                return .needsPassword
            }
        }
        let hasLicense = await hasLicenseAgreement(url, password: encrypted ? password : nil)
        if hasLicense, !options.acceptsLicense {
            return .needsLicenseAgreement(text: try await licenseAgreementText(url, password: encrypted ? password : nil))
        }
        let readOnly = options.readOnly || format?.mountsReadOnly == true
        let request = attachRequest(url: url, format: format, readOnly: readOnly, verify: options.verify,
                                    password: encrypted ? password : nil, answersLicense: hasLicense, mountPoint: options.mountPoint)
        let result: ProcessResult
        do {
            result = try await runner.run(request)
        } catch {
            throw ExplorerError(error, url: url)
        }
        guard result.succeeded else {
            let failure = Self.attachError(result, url: url, encrypted: encrypted)
            if savedPasswordUsed, failure.kind == .accessDenied {
                // The saved password no longer works: forget it and ask.
                try? passwords?.deletePassword(service: DevicePasswordKeys.diskImageService,
                                               account: DevicePasswordKeys.diskImageAccount(for: url))
                return .needsPassword
            }
            throw failure
        }
        let entities = AttachedDiskImage.parseEntities(DeviceSupport.propertyList(in: result.standardOutput))
        if encrypted, options.remembersPassword, let password, let passwords {
            do {
                try passwords.setPassword(password, service: DevicePasswordKeys.diskImageService,
                                          account: DevicePasswordKeys.diskImageAccount(for: url), label: url.lastPathComponent)
            } catch {
                Log.system.error("Saving the disk image password failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        }
        let image = AttachedDiskImage(imageURL: url, entities: entities, isEncrypted: encrypted, isWritable: !readOnly)
        return .attached(image, wasAlreadyAttached: false)
    }

    /// Mounts the volumes of an image that is attached without a mounted file system: by
    /// `hdiutil imageinfo` (which attaches the image while it reads it), by another app's
    /// `-nomount` attach, or after its volume was unmounted in Disk Utility. `hdiutil attach`
    /// reuses such an attachment and mounts its volumes, whereas `diskutil image attach` would
    /// attach the image a second time, so this always runs `hdiutil`. The attachment is already
    /// unlocked and was already verified: no password, no verification, and no `-readonly`,
    /// which could make `hdiutil` attach a second, read-only copy. A failure is "couldn't be
    /// mounted" with the tool's reason.
    func mountVolumes(of existing: AttachedDiskImage, imageURL url: URL, options: DiskImageAttachOptions) async throws -> AttachedDiskImage {
        let request = mountRequest(url: url, format: DiskImageFormat(url: url), mountPoint: options.mountPoint)
        let result: ProcessResult
        do {
            result = try await runner.run(request)
        } catch {
            throw ExplorerError(error, url: url)
        }
        guard result.succeeded else { throw Self.attachError(result, url: url, encrypted: existing.isEncrypted) }
        let entities = AttachedDiskImage.parseEntities(DeviceSupport.propertyList(in: result.standardOutput))
        return AttachedDiskImage(imageURL: url, entities: entities.isEmpty ? existing.entities : entities,
                                 isEncrypted: existing.isEncrypted, isWritable: existing.isWritable)
    }

    /// The command that mounts the volumes of an attached image (``mountVolumes(of:imageURL:options:)``):
    /// `hdiutil attach -plist -noverify …` without a password or `-readonly`.
    func mountRequest(url: URL, format: DiskImageFormat?, mountPoint: URL?) -> ProcessRequest {
        var arguments = ["attach", "-plist", "-noverify"]
        if format?.isRaw == true { arguments += ["-imagekey", "diskimage-class=CRawDiskImage"] }
        if let mountPoint { arguments += ["-nobrowse", "-mountpoint", mountPoint.path] }
        arguments.append(url.path)
        return ProcessRequest(executable: Self.hdiutil, arguments: arguments, timeout: .seconds(600))
    }

    /// The attach command: `diskutil image attach --plist …` on macOS 27, otherwise (and for
    /// license agreements) `hdiutil attach -plist …`.
    func attachRequest(url: URL, format: DiskImageFormat?, readOnly: Bool, verify: Bool, password: DiskPassword?,
                       answersLicense: Bool, mountPoint: URL?) -> ProcessRequest {
        var input = Data()
        if let password {
            input.append(password.standardInput)
            // More input follows (the license answer): end the passphrase with NUL, never with a
            // newline, which `-stdinpass` would read as part of the passphrase.
            if answersLicense { input.append(0x00) }
        }
        if usesDiskutilImage, !answersLicense, format?.isRaw != true {
            var arguments = ["image", "attach", "--plist"]
            if password != nil { arguments.append("--stdinpassphrase") }
            if readOnly { arguments.append("--readOnly") }
            if let mountPoint { arguments += ["--nobrowse", "--mountPoint", mountPoint.path] }
            arguments.append(url.path)
            return ProcessRequest(executable: Self.diskutil, arguments: arguments, standardInput: input.isEmpty ? nil : input,
                                  timeout: .seconds(600))
        }
        var arguments = ["attach", "-plist"]
        if readOnly { arguments.append("-readonly") }
        if !verify { arguments.append("-noverify") }
        if password != nil { arguments.append("-stdinpass") }
        if format?.isRaw == true { arguments += ["-imagekey", "diskimage-class=CRawDiskImage"] }
        if let mountPoint { arguments += ["-nobrowse", "-mountpoint", mountPoint.path] }
        arguments.append(url.path)
        if answersLicense { input.append(Data("Y\n".utf8)) }
        return ProcessRequest(executable: Self.hdiutil, arguments: arguments, standardInput: input.isEmpty ? nil : input,
                              timeout: .seconds(600))
    }

    /// Maps a failed attach: a wrong password is "access denied"; everything else keeps the
    /// tool's message for "“NAME” couldn't be mounted.".
    static func attachError(_ result: ProcessResult, url: URL, encrypted: Bool) -> ExplorerError {
        let text = result.standardErrorText + result.standardOutputText
        let lower = text.lowercased()
        if encrypted, lower.contains("passphrase") || lower.contains("authentication") || lower.contains("authentifizierung")
            || lower.contains("passwort") || lower.contains("password") {
            return ExplorerError(.accessDenied, url: url, itemName: url.lastPathComponent, domain: "de.macexplorer.Process",
                                 code: Int(result.exitStatus), underlyingDescription: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if lower.contains("not recognized") || lower.contains("nicht erkannt") || lower.contains("corrupt") || lower.contains("beschädigt") {
            return ExplorerError(.corrupt, url: url, itemName: url.lastPathComponent, domain: "de.macexplorer.Process",
                                 code: Int(result.exitStatus), underlyingDescription: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return ExplorerError(.processFailed(exitStatus: result.exitStatus), url: url, itemName: url.lastPathComponent,
                             domain: "de.macexplorer.Process", code: Int(result.exitStatus),
                             underlyingDescription: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Detaches an attached image by its whole disk ("disk16"); `force` detaches with open files.
    public func detach(wholeDiskBSDName: String, force: Bool = false) async throws {
        let request: ProcessRequest = if force {
            ProcessRequest(executable: Self.hdiutil, arguments: ["detach", "-force", "/dev/" + wholeDiskBSDName], timeout: .seconds(60))
        } else {
            ProcessRequest(executable: Self.diskutil, arguments: ["eject", wholeDiskBSDName], timeout: .seconds(60))
        }
        let result = try await runner.run(request)
        guard result.succeeded else {
            let text = (result.standardErrorText + result.standardOutputText).lowercased()
            let kind: ExplorerError.Kind = text.contains("busy") || text.contains("in use") || text.contains("dissented")
                ? .fileInUse : .processFailed(exitStatus: result.exitStatus)
            throw ExplorerError(kind, itemName: wholeDiskBSDName, domain: "de.macexplorer.Process", code: Int(result.exitStatus),
                                underlyingDescription: result.standardErrorText)
        }
    }

    /// Verifies an image's checksums (`drive.verifyImage`, `hdiutil verify`).
    public func verify(_ url: URL, password: DiskPassword? = nil) async throws {
        var arguments = ["verify"]
        if password != nil { arguments.append("-stdinpass") }
        arguments.append(url.path)
        let request = ProcessRequest(executable: Self.hdiutil, arguments: arguments, standardInput: password?.standardInput,
                                     timeout: .seconds(3600))
        let result = try await runner.run(request)
        guard result.succeeded else {
            throw ExplorerError(.corrupt, url: url, itemName: url.lastPathComponent, domain: "de.macexplorer.Process",
                                code: Int(result.exitStatus), underlyingDescription: result.standardErrorText)
        }
    }

    // MARK: Create (DEV-039)

    /// The unique image URL for `options` ("Folder.dmg", then "Folder (2).dmg").
    public func destinationURL(forFolder folder: URL, options: DiskImageCreationOptions) async -> URL {
        let directory = options.destination ?? folder.deletingLastPathComponent()
        let generator = NameGenerator(style: options.namingStyle)
        let fileName = Self.imageFileName(options.name, format: options.format)
        let unique = await queue.perform {
            generator.uniqueName(for: fileName, isFolder: false, strategy: .numbered) { candidate in
                FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate).path) // posix-name: numbered from the codec-converted image name
            }
        }
        return directory.appendingPathComponent(unique, isDirectory: false) // posix-name: numbered from the codec-converted image name
    }

    /// Creates an image from a folder (`hdiutil create -srcfolder … -puppetstrings`), reporting
    /// the completed fraction; cancellation terminates `hdiutil` and removes the partial image.
    public func createImage(fromFolder folder: URL, options: DiskImageCreationOptions,
                            progress: @escaping @Sendable (Double?) -> Void = { _ in }) async throws -> URL {
        if options.encryption != .none, options.password == nil {
            throw ExplorerError(.invalidName, url: folder, itemName: options.name)
        }
        let output = await destinationURL(forFolder: folder, options: options)
        let request = Self.createRequest(folder: folder, output: output, options: options)
        var buffer = ""
        var errorText = ""
        var status: Int32 = 0
        do {
            for try await chunk in runner.stream(request) {
                switch chunk {
                case .standardOutput(let data):
                    buffer += String(decoding: data, as: UTF8.self)
                    while let newline = buffer.firstIndex(where: \.isNewline) {
                        let line = String(buffer[..<newline])
                        buffer.removeSubrange(...newline)
                        if case .progress(let fraction) = Self.puppetStringsLine(line) { progress(fraction) }
                    }
                case .standardError(let data):
                    errorText += String(decoding: data, as: UTF8.self)
                case .exited(let exitStatus, _):
                    status = exitStatus
                }
            }
            try Task.checkCancellation()
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw ExplorerError(error, url: folder)
        }
        guard status == 0 else {
            try? FileManager.default.removeItem(at: output)
            Log.system.error("hdiutil create failed (\(status, privacy: .public)): \(errorText, privacy: .private)")
            throw ExplorerError(.processFailed(exitStatus: status), url: folder, itemName: options.name, domain: "de.macexplorer.Process",
                                code: Int(status), underlyingDescription: errorText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        progress(1)
        return output
    }

    static func createRequest(folder: URL, output: URL, options: DiskImageCreationOptions) -> ProcessRequest {
        var arguments = ["create", "-srcfolder", folder.path, "-format", options.format.rawValue, "-volname", sanitizedName(options.name),
                         "-puppetstrings"]
        if options.encryption != .none {
            arguments += ["-encryption", options.encryption.rawValue, "-stdinpass"]
        }
        arguments.append(output.path)
        return ProcessRequest(executable: hdiutil, arguments: arguments,
                              standardInput: options.encryption == .none ? nil : options.password?.standardInput, timeout: nil)
    }

    /// A line of `-puppetstrings` output.
    enum PuppetStringsLine: Equatable {
        /// "PERCENT:42.5" → 0.425; "PERCENT:-1" → indeterminate (`nil`).
        case progress(Double?)
        case other
    }

    /// Parses a `-puppetstrings` output line.
    static func puppetStringsLine(_ line: String) -> PuppetStringsLine {
        guard line.hasPrefix("PERCENT:"), let value = Double(line.dropFirst("PERCENT:".count).trimmingCharacters(in: .whitespaces)) else {
            return .other
        }
        return .progress(value < 0 ? nil : min(1, max(0, value / 100)))
    }

    /// The on-disk image file name for the display name `name` ("AC/DC" → "AC:DC.dmg", shown
    /// as "AC/DC.dmg", NAV-G001); a `:`, which no display name contains, becomes "-", and an
    /// empty name falls back to "Disk Image".
    static func imageFileName(_ name: String, format: DiskImageCreationFormat) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ":", with: "-")
        let base = trimmed.isEmpty ? loc("volume.fallback.diskImage") : trimmed
        return FileNameCodec.posix(fromDisplay: base) + "." + format.fileExtension
    }

    /// A volume name without path separators (`hdiutil create -volname`).
    static func sanitizedName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return trimmed.isEmpty ? loc("volume.fallback.diskImage") : trimmed
    }

    // MARK: Texts

    /// "Mounting “NAME”…" (the HUD, DEV-033).
    public static func mountingText(_ name: String) -> String { loc("diskImage.mounting \(name)") }
    /// "Verifying…".
    public static var verifyingText: String { loc("diskImage.verifying") }
    /// "“NAME” couldn't be mounted."
    public static func mountFailedMessage(_ name: String) -> String { loc("diskImage.mountFailed \(name)") }
    /// "Enter a password to access “NAME”." (DEV-035).
    public static func passwordPrompt(_ name: String) -> String { loc("diskImage.password.prompt \(name)") }
    /// "Remember password in my keychain".
    public static var rememberPasswordLabel: String { loc("diskImage.password.remember") }
    /// [Agree] / [Disagree].
    public static var agreeButtonTitle: String { loc("diskImage.license.agree") }
    /// [Disagree].
    public static var disagreeButtonTitle: String { loc("diskImage.license.disagree") }
    /// "Disk image: /path/file.dmg" (Properties, DEV-036).
    public static func sourceLine(_ path: String) -> String { loc("diskImage.source \(path)") }
    /// "Show Disk Image" (`file.openFileLocation` on an image volume).
    public static var showDiskImageTitle: String { loc("diskImage.show") }
    /// "New Disk Image from “Folder”…" (DEV-039).
    public static func newImageTitle(folderName: String) -> String { loc("diskImage.new.title \(folderName)") }
}
