import DiskArbitration
import ExplorerCore
import Foundation
import Synchronization

/// The DiskArbitration description of a disk or partition (`DADiskCopyDescription`).
///
/// Descriptions come from the `diskarbitrationd` cache over IPC and never cause device I/O, so
/// they are safe to read for sleeping disks (VIEWS-G260).
public struct DiskDescription: Sendable, Hashable, Codable {
    /// `kDADiskDescriptionMediaBSDNameKey` ("disk4s1").
    public var bsdName: String
    /// The BSD name of the whole disk ("disk4").
    public var wholeDiskBSDName: String?
    /// `kDADiskDescriptionMediaWholeKey`.
    public var isWholeDisk: Bool
    /// `kDADiskDescriptionDeviceProtocolKey` ("USB", "Thunderbolt", "PCI-Express", "SATA",
    /// "Secure Digital", "Virtual Interface", "Apple Fabric").
    public var deviceProtocol: String?
    /// `kDADiskDescriptionDeviceModelKey` ("Disk Image", "Cruzer Blade").
    public var deviceModel: String?
    /// `kDADiskDescriptionDeviceVendorKey`.
    public var deviceVendor: String?
    /// `kDADiskDescriptionDeviceInternalKey`.
    public var isInternal: Bool
    /// `kDADiskDescriptionMediaNameKey`.
    public var mediaName: String?
    /// `kDADiskDescriptionMediaKindKey` ("IOMedia", "IOCDMedia", "IODVDMedia", "IOBDMedia").
    public var mediaKind: String?
    /// `kDADiskDescriptionMediaContentKey`: partition type name or GUID.
    public var mediaContent: String?
    /// `kDADiskDescriptionMediaRemovableKey`.
    public var isRemovable: Bool
    /// `kDADiskDescriptionMediaEjectableKey`.
    public var isEjectable: Bool
    /// `kDADiskDescriptionMediaWritableKey`.
    public var isWritable: Bool
    /// `kDADiskDescriptionMediaEncryptedKey`.
    public var isEncrypted: Bool
    /// `kDADiskDescriptionMediaSizeKey` in bytes.
    public var mediaSize: Int64?
    /// `kDADiskDescriptionVolumeKindKey` ("apfs", "msdos", "exfat", "hfs", "ntfs"); `nil` when
    /// no file system was recognized.
    public var volumeKind: String?
    /// `kDADiskDescriptionVolumeNameKey`.
    public var volumeName: String?
    /// `kDADiskDescriptionVolumeTypeKey` ("APFS (Encrypted)").
    public var volumeType: String?
    /// `kDADiskDescriptionVolumeMountableKey`.
    public var isMountable: Bool
    /// `kDADiskDescriptionVolumePathKey`: the mount point when mounted.
    public var volumePath: URL?
    /// `kDADiskDescriptionVolumeUUIDKey`.
    public var volumeUUID: String?
    /// `kDADiskDescriptionVolumeNetworkKey`.
    public var isNetwork: Bool
    /// `kDADiskDescriptionBusNameKey`.
    public var busName: String?

    public init(
        bsdName: String, wholeDiskBSDName: String? = nil, isWholeDisk: Bool = false, deviceProtocol: String? = nil,
        deviceModel: String? = nil, deviceVendor: String? = nil, isInternal: Bool = false, mediaName: String? = nil,
        mediaKind: String? = "IOMedia", mediaContent: String? = nil, isRemovable: Bool = false, isEjectable: Bool = false,
        isWritable: Bool = true, isEncrypted: Bool = false, mediaSize: Int64? = nil, volumeKind: String? = nil,
        volumeName: String? = nil, volumeType: String? = nil, isMountable: Bool = false, volumePath: URL? = nil,
        volumeUUID: String? = nil, isNetwork: Bool = false, busName: String? = nil
    ) {
        self.bsdName = bsdName
        self.wholeDiskBSDName = wholeDiskBSDName
        self.isWholeDisk = isWholeDisk
        self.deviceProtocol = deviceProtocol
        self.deviceModel = deviceModel
        self.deviceVendor = deviceVendor
        self.isInternal = isInternal
        self.mediaName = mediaName
        self.mediaKind = mediaKind
        self.mediaContent = mediaContent
        self.isRemovable = isRemovable
        self.isEjectable = isEjectable
        self.isWritable = isWritable
        self.isEncrypted = isEncrypted
        self.mediaSize = mediaSize
        self.volumeKind = volumeKind
        self.volumeName = volumeName
        self.volumeType = volumeType
        self.isMountable = isMountable
        self.volumePath = volumePath
        self.volumeUUID = volumeUUID
        self.isNetwork = isNetwork
        self.busName = busName
    }

    /// Whether the disk is an attached disk image (DA protocol "Virtual Interface" and model
    /// "Disk Image", DEV-036, DEVICES-G6).
    public var isDiskImage: Bool {
        deviceProtocol == "Virtual Interface" && (deviceModel ?? "").localizedCaseInsensitiveContains("Disk Image")
    }

    /// Whether the medium is a memory card (DA protocol "Secure Digital" or a card media name,
    /// DEV-027, DEV-025).
    public var isMemoryCard: Bool {
        if deviceProtocol == "Secure Digital" { return true }
        let names = [mediaName, deviceModel].compactMap { $0 }
        return names.contains { name in
            let words = name.uppercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            return words.contains("SD") || words.contains("SDXC") || words.contains("SDHC") || words.contains("CARD")
                || name.localizedCaseInsensitiveContains("card reader")
        }
    }

    /// The optical media kind, `nil` for non-optical media.
    public var opticalMedia: OpticalMediaKind? {
        switch mediaKind {
        case "IOCDMedia": .cd
        case "IODVDMedia": .dvd
        case "IOBDMedia": .bluRay
        default: nil
        }
    }

    /// The bus-level class of the device.
    public var isVirtual: Bool { deviceProtocol == "Virtual Interface" }
}

/// The kind of optical medium (DEV-040).
public enum OpticalMediaKind: String, Sendable, Hashable, Codable, CaseIterable {
    case cd
    case dvd
    case bluRay
}

/// The result of a DiskArbitration request (`DADissenter`).
public struct DiskArbitrationFailure: Error, Sendable, Hashable {
    /// `DADissenterGetStatus` (`DAReturn`).
    public var status: Int32
    /// `DADissenterGetStatusString`, when the dissenting process gave one.
    public var statusString: String?

    public init(status: Int32, statusString: String? = nil) {
        self.status = status
        self.statusString = statusString
    }

    /// The POSIX error number packed into the status (`unix_err`: 0xC000 | errno), if any.
    public var posixCode: Int32? {
        let value = UInt32(bitPattern: status)
        if value & 0xFFFF_C000 == 0x0000_C000 { return Int32(value & 0x3FFF) }
        return nil
    }

    /// Whether the disk is busy (`kDAReturnBusy` or `EBUSY`).
    public var isBusy: Bool {
        UInt32(bitPattern: status) == UInt32(bitPattern: Int32(bitPattern: 0xF8DA_0002)) || posixCode == EBUSY
    }

    /// Whether the request was refused for lack of privileges (`kDAReturnNotPermitted`, `EPERM`, `EACCES`).
    public var isNotPermitted: Bool {
        let value = UInt32(bitPattern: status)
        return value == 0xF8DA_0009 || value == 0xF8DA_000A || posixCode == EPERM || posixCode == EACCES
    }

    /// The failure as an ``ExplorerError`` for the volume `name`.
    public func explorerError(volumeName: String?, url: URL?) -> ExplorerError {
        if isBusy {
            return ExplorerError(.fileInUse, url: url, itemName: volumeName, domain: "DADissenter", code: Int(status),
                                 posixCode: EBUSY, underlyingDescription: statusString)
        }
        if isNotPermitted {
            return ExplorerError(.accessDenied, url: url, itemName: volumeName, domain: "DADissenter", code: Int(status),
                                 posixCode: posixCode, underlyingDescription: statusString)
        }
        if let posixCode {
            var error = ExplorerError.posix(posixCode, url: url, itemName: volumeName)
            error.underlyingDescription = statusString ?? error.underlyingDescription
            return error
        }
        return ExplorerError(.deviceError, url: url, itemName: volumeName, domain: "DADissenter", code: Int(status),
                             underlyingDescription: statusString)
    }
}

/// Options of an unmount request.
public struct DiskUnmountOptions: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Unmount every volume of the whole disk (`kDADiskUnmountOptionWhole`).
    public static let whole = DiskUnmountOptions(rawValue: 1 << 0)
    /// Unmount even when files are open (`kDADiskUnmountOptionForce`).
    public static let force = DiskUnmountOptions(rawValue: 1 << 1)
}

/// A disk event of the DiskArbitration session.
public enum DiskArbitrationEvent: Sendable, Hashable {
    case appeared(DiskDescription)
    case disappeared(bsdName: String)
    case descriptionChanged(DiskDescription)
}

/// DiskArbitration access. Production: ``DiskArbitrationSession``; tests inject fakes with
/// recorded descriptions ("fake DA descriptions", DEV-011).
public protocol DiskArbitrationProviding: Sendable {
    /// The description of a disk by BSD name, `nil` when the disk is unknown.
    func description(bsdName: String) -> DiskDescription?
    /// The description of the disk that holds a mounted volume.
    func description(volumePath: URL) -> DiskDescription?
    /// Every disk known to DiskArbitration (whole disks and partitions).
    func allDisks() -> [DiskDescription]
    /// Mounts a disk (`DADiskMount`) and returns its mount point.
    func mount(bsdName: String) async throws -> URL?
    /// Unmounts a volume or the whole disk (`DADiskUnmount`).
    func unmount(bsdName: String, options: DiskUnmountOptions) async throws
    /// Ejects a whole disk (`DADiskEject`); disk images are detached, optical trays open.
    func eject(wholeDiskBSDName: String) async throws
    /// Renames a volume (`DADiskRename`).
    func rename(bsdName: String, to name: String) async throws
    /// Disk appeared, disappeared and description-changed events.
    func events() -> AsyncStream<DiskArbitrationEvent>
}

/// The production DiskArbitration session.
///
/// The session is scheduled on a private serial queue; every DiskArbitration call and callback
/// happens on that queue, and the callbacks are C function pointers built without actor
/// isolation. MacExplorer never registers approval callbacks (`DARegisterDiskUnmountApprovalCallback`,
/// `DARegisterDiskEjectApprovalCallback`): ejects started elsewhere are never intercepted
/// (DEVICES-G7).
public final class DiskArbitrationSession: DiskArbitrationProviding, @unchecked Sendable {
    // @unchecked: `session` is a CoreFoundation object that is created once, never mutated and
    // only used on `queue`; the continuation registry is guarded by a Mutex.
    private let session: DASession?
    private let queue = DispatchQueue(label: "de.macexplorer.system.diskarbitration")
    private let subscribers = Mutex<[UUID: AsyncStream<DiskArbitrationEvent>.Continuation]>([:])
    private let callbacksRegistered = Mutex(false)

    public init() {
        session = DASessionCreate(kCFAllocatorDefault)
        if let session { DASessionSetDispatchQueue(session, queue) }
        if session == nil { Log.system.error("DASessionCreate failed; disk details are unavailable") }
    }

    deinit {
        guard let session else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let registered = callbacksRegistered.withLock { $0 }
        // The callbacks run on `queue`: unregistering there guarantees that none is running or
        // follows while the session is deallocated.
        queue.sync {
            if registered {
                DAUnregisterCallback(session, unsafeBitCast(diskArbitrationAppearedCallback, to: UnsafeMutableRawPointer.self), context)
                DAUnregisterCallback(session, unsafeBitCast(diskArbitrationDisappearedCallback, to: UnsafeMutableRawPointer.self), context)
                DAUnregisterCallback(session, unsafeBitCast(diskArbitrationChangedCallback, to: UnsafeMutableRawPointer.self), context)
            }
            DASessionSetDispatchQueue(session, nil)
        }
        for continuation in subscribers.withLock({ Array($0.values) }) { continuation.finish() }
    }

    public func description(bsdName: String) -> DiskDescription? {
        guard let session, let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName) else { return nil }
        return Self.describe(disk)
    }

    public func description(volumePath: URL) -> DiskDescription? {
        guard let session, let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, volumePath as CFURL) else { return nil }
        return Self.describe(disk)
    }

    public func allDisks() -> [DiskDescription] {
        // DiskArbitration has no enumeration call; the disks are the IOMedia objects of the
        // IORegistry, looked up by BSD name.
        IOMediaRegistry.bsdNames().compactMap { description(bsdName: $0) }
    }

    public func mount(bsdName: String) async throws -> URL? {
        guard let session, let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName) else {
            throw ExplorerError(.deviceGone, itemName: bsdName)
        }
        try await perform { context in
            DADiskMount(disk, nil, DADiskMountOptions(kDADiskMountOptionDefault), diskArbitrationCompletionCallback, context)
        }
        return description(bsdName: bsdName)?.volumePath
    }

    public func unmount(bsdName: String, options: DiskUnmountOptions) async throws {
        guard let session, let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName) else {
            throw ExplorerError(.deviceGone, itemName: bsdName)
        }
        var flags = kDADiskUnmountOptionDefault
        if options.contains(.whole) { flags |= kDADiskUnmountOptionWhole }
        if options.contains(.force) { flags |= kDADiskUnmountOptionForce }
        let unmountOptions = DADiskUnmountOptions(flags)
        try await perform { context in
            DADiskUnmount(disk, unmountOptions, diskArbitrationCompletionCallback, context)
        }
    }

    public func eject(wholeDiskBSDName: String) async throws {
        guard let session, let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, wholeDiskBSDName) else {
            throw ExplorerError(.deviceGone, itemName: wholeDiskBSDName)
        }
        try await perform { context in
            DADiskEject(disk, DADiskEjectOptions(kDADiskEjectOptionDefault), diskArbitrationCompletionCallback, context)
        }
    }

    public func rename(bsdName: String, to name: String) async throws {
        guard let session, let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName) else {
            throw ExplorerError(.deviceGone, itemName: bsdName)
        }
        try await perform { context in
            DADiskRename(disk, name as CFString, DADiskRenameOptions(kDADiskRenameOptionDefault), diskArbitrationCompletionCallback, context)
        }
    }

    public func events() -> AsyncStream<DiskArbitrationEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: DiskArbitrationEvent.self, bufferingPolicy: .bufferingNewest(256))
        let id = UUID()
        subscribers.withLock { $0[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            _ = self?.subscribers.withLock { $0.removeValue(forKey: id) }
        }
        registerCallbacksIfNeeded()
        return stream
    }

    // MARK: Callbacks

    fileprivate func publish(_ event: DiskArbitrationEvent) {
        let continuations = subscribers.withLock { Array($0.values) }
        for continuation in continuations { continuation.yield(event) }
    }

    private func registerCallbacksIfNeeded() {
        guard let session else { return }
        let register = callbacksRegistered.withLock { registered -> Bool in
            defer { registered = true }
            return !registered
        }
        guard register else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        DARegisterDiskAppearedCallback(session, nil, diskArbitrationAppearedCallback, context)
        DARegisterDiskDisappearedCallback(session, nil, diskArbitrationDisappearedCallback, context)
        DARegisterDiskDescriptionChangedCallback(session, nil, nil, diskArbitrationChangedCallback, context)
    }

    /// Runs one DiskArbitration request with a completion callback and waits for the result.
    private func perform(_ start: (UnsafeMutableRawPointer) -> Void) async throws {
        let box = DiskArbitrationCompletionBox()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            box.continuation = continuation
            let context = Unmanaged.passRetained(box).toOpaque()
            start(context)
        }
    }

    static func describe(_ disk: DADisk) -> DiskDescription? {
        guard let raw = DADiskCopyDescription(disk) as? [String: Any] else { return nil }
        var description = DiskDescriptionDecoder.decode(raw)
        if description.wholeDiskBSDName == nil, let whole = DADiskCopyWholeDisk(disk), let name = DADiskGetBSDName(whole) {
            description.wholeDiskBSDName = String(cString: name)
        }
        return description
    }
}

/// Converts a raw DiskArbitration description dictionary into a ``DiskDescription``.
enum DiskDescriptionDecoder {
    static func decode(_ raw: [String: Any]) -> DiskDescription {
        func string(_ key: CFString) -> String? {
            guard let value = raw[key as String] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : trimmed
        }
        func bool(_ key: CFString) -> Bool { (raw[key as String] as? Bool) ?? ((raw[key as String] as? NSNumber)?.boolValue ?? false) }
        func uuidString(_ key: CFString) -> String? {
            guard let value = raw[key as String] else { return nil }
            let object = value as CFTypeRef
            if CFGetTypeID(object) == CFUUIDGetTypeID() {
                // The value was checked to be a CFUUID above.
                let uuid = unsafeDowncast(object, to: CFUUID.self)
                return CFUUIDCreateString(kCFAllocatorDefault, uuid) as String?
            }
            return value as? String
        }
        let bsdName = string(kDADiskDescriptionMediaBSDNameKey) ?? ""
        let isWhole = bool(kDADiskDescriptionMediaWholeKey)
        return DiskDescription(
            bsdName: bsdName,
            wholeDiskBSDName: isWhole ? bsdName : wholeDiskName(of: bsdName),
            isWholeDisk: isWhole,
            deviceProtocol: string(kDADiskDescriptionDeviceProtocolKey),
            deviceModel: string(kDADiskDescriptionDeviceModelKey),
            deviceVendor: string(kDADiskDescriptionDeviceVendorKey),
            isInternal: bool(kDADiskDescriptionDeviceInternalKey),
            mediaName: string(kDADiskDescriptionMediaNameKey),
            mediaKind: string(kDADiskDescriptionMediaKindKey),
            mediaContent: string(kDADiskDescriptionMediaContentKey),
            isRemovable: bool(kDADiskDescriptionMediaRemovableKey),
            isEjectable: bool(kDADiskDescriptionMediaEjectableKey),
            isWritable: bool(kDADiskDescriptionMediaWritableKey),
            isEncrypted: bool(kDADiskDescriptionMediaEncryptedKey),
            mediaSize: (raw[kDADiskDescriptionMediaSizeKey as String] as? NSNumber)?.int64Value,
            volumeKind: string(kDADiskDescriptionVolumeKindKey),
            volumeName: string(kDADiskDescriptionVolumeNameKey),
            volumeType: string(kDADiskDescriptionVolumeTypeKey),
            isMountable: bool(kDADiskDescriptionVolumeMountableKey),
            volumePath: raw[kDADiskDescriptionVolumePathKey as String] as? URL,
            volumeUUID: uuidString(kDADiskDescriptionVolumeUUIDKey),
            isNetwork: bool(kDADiskDescriptionVolumeNetworkKey),
            busName: string(kDADiskDescriptionBusNameKey)
        )
    }

    /// "disk4s1" → "disk4", "disk3s5s1" → "disk3"; `nil` when the name has no "diskN" prefix.
    static func wholeDiskName(of bsdName: String) -> String? {
        guard bsdName.hasPrefix("disk") else { return nil }
        let digits = bsdName.dropFirst(4).prefix(while: \.isNumber)
        guard !digits.isEmpty else { return nil }
        return "disk" + digits
    }
}

/// Holds the continuation of one DiskArbitration request until its callback fires.
private final class DiskArbitrationCompletionBox: @unchecked Sendable {
    // @unchecked: written once before the request starts, read once in the callback.
    var continuation: CheckedContinuation<Void, any Error>?
}

private let diskArbitrationCompletionCallback: DADiskUnmountCallback = { _, dissenter, context in
    guard let context else { return }
    let box = Unmanaged<DiskArbitrationCompletionBox>.fromOpaque(context).takeRetainedValue()
    if let dissenter {
        let status = DADissenterGetStatus(dissenter)
        let text = DADissenterGetStatusString(dissenter) as String?
        box.continuation?.resume(throwing: DiskArbitrationFailure(status: status, statusString: text))
    } else {
        box.continuation?.resume()
    }
}

private let diskArbitrationAppearedCallback: DADiskAppearedCallback = { disk, context in
    guard let context else { return }
    let session = Unmanaged<DiskArbitrationSession>.fromOpaque(context).takeUnretainedValue()
    if let description = DiskArbitrationSession.describe(disk) { session.publish(.appeared(description)) }
}

private let diskArbitrationDisappearedCallback: DADiskDisappearedCallback = { disk, context in
    guard let context, let name = DADiskGetBSDName(disk) else { return }
    let session = Unmanaged<DiskArbitrationSession>.fromOpaque(context).takeUnretainedValue()
    session.publish(.disappeared(bsdName: String(cString: name)))
}

private let diskArbitrationChangedCallback: DADiskDescriptionChangedCallback = { disk, _, context in
    guard let context else { return }
    let session = Unmanaged<DiskArbitrationSession>.fromOpaque(context).takeUnretainedValue()
    if let description = DiskArbitrationSession.describe(disk) { session.publish(.descriptionChanged(description)) }
}
