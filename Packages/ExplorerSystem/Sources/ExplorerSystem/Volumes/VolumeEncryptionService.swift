import ExplorerCore
import Foundation
import Synchronization

/// A password handed to a disk tool. It reaches the tool only through standard input and never
/// appears in descriptions, logs or process arguments (DEV-024, DEV-035, DEV-039).
public struct DiskPassword: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible {
    /// The password text.
    public let value: String

    public init(_ value: String) { self.value = value }

    public var description: String { "••••" }
    public var debugDescription: String { "DiskPassword(••••)" }

    /// The bytes written to the tool's standard input (no trailing newline).
    var standardInput: Data { Data(value.utf8) }
}

/// The FileVault state of the startup volume (`fdesetup status`, DEV-024).
public enum FileVaultStatus: Sendable, Hashable {
    case on
    case off
    /// Encryption in progress with the completed percentage.
    case encrypting(percent: Int?)
    /// Decryption in progress with the completed percentage.
    case decrypting(percent: Int?)
    case unknown

    /// Parses `fdesetup status` output.
    public init(fdesetupOutput output: String) {
        let text = output.lowercased()
        func percent() -> Int? {
            guard let range = text.range(of: "percent completed = ") else { return nil }
            return Int(text[range.upperBound...].prefix { $0.isNumber })
        }
        if text.contains("encryption in progress") { self = .encrypting(percent: percent()) }
        else if text.contains("decryption in progress") { self = .decrypting(percent: percent()) }
        else if text.contains("filevault is on") { self = .on }
        else if text.contains("filevault is off") { self = .off }
        else { self = .unknown }
    }

    /// The Properties line ("FileVault: On").
    public var localizedDescription: String {
        switch self {
        case .on: loc("volume.fileVault.on")
        case .off: loc("volume.fileVault.off")
        case .encrypting(let percent):
            percent.map { loc("volume.fileVault.encryptingPercent \($0)") } ?? loc("volume.fileVault.encrypting")
        case .decrypting(let percent):
            percent.map { loc("volume.fileVault.decryptingPercent \($0)") } ?? loc("volume.fileVault.decrypting")
        case .unknown: loc("volume.fileVault.unknown")
        }
    }

    /// The deep link of [FileVault Settings…].
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?FileVault")!
}

/// One APFS volume from `diskutil apfs list -plist`.
public struct APFSVolumeInfo: Sendable, Hashable {
    /// The volume's BSD name ("disk13s1").
    public var bsdName: String
    /// The volume UUID in upper case.
    public var uuid: String
    /// The volume name.
    public var name: String
    /// The APFS roles ("System", "Data", "Preboot" …).
    public var roles: [String]
    /// The volume is locked (needs its password).
    public var isLocked: Bool
    /// The volume is encrypted.
    public var isEncrypted: Bool
    /// FileVault is on for the volume.
    public var isFileVault: Bool
    /// The quota in bytes (0 = none, DEV-023).
    public var quota: Int64
    /// The reserve in bytes (0 = none, DEV-023).
    public var reserve: Int64
    /// The bytes the volume uses.
    public var capacityInUse: Int64
    /// The container ("disk3").
    public var containerBSDName: String
    /// The physical stores of the container ("disk0s2").
    public var physicalStores: [String]

    public init(
        bsdName: String, uuid: String, name: String, roles: [String] = [], isLocked: Bool = false, isEncrypted: Bool = false,
        isFileVault: Bool = false, quota: Int64 = 0, reserve: Int64 = 0, capacityInUse: Int64 = 0, containerBSDName: String = "",
        physicalStores: [String] = []
    ) {
        self.bsdName = bsdName
        self.uuid = uuid
        self.name = name
        self.roles = roles
        self.isLocked = isLocked
        self.isEncrypted = isEncrypted
        self.isFileVault = isFileVault
        self.quota = quota
        self.reserve = reserve
        self.capacityInUse = capacityInUse
        self.containerBSDName = containerBSDName
        self.physicalStores = physicalStores
    }

    /// The quota in bytes, `nil` when the volume has none (DEV-023).
    public var quotaBytes: Int64? { quota > 0 ? quota : nil }

    /// The reserve in bytes, `nil` when the volume has none (DEV-023).
    public var reserveBytes: Int64? { reserve > 0 ? reserve : nil }

    /// The entry of `volume` in a list: by volume UUID, otherwise by BSD name.
    public static func matching(_ volume: VolumeRecord, in volumes: [APFSVolumeInfo]) -> APFSVolumeInfo? {
        if let uuid = volume.uuid?.uppercased(), let match = volumes.first(where: { $0.uuid == uuid }) { return match }
        guard let bsdName = volume.bsdName else { return nil }
        return volumes.first { $0.bsdName == bsdName }
    }

    /// Parses the property list of `diskutil apfs list -plist`.
    public static func parse(_ data: Data) -> [APFSVolumeInfo] {
        guard let root = DeviceSupport.propertyList(in: data) as? [String: Any],
              let containers = root["Containers"] as? [[String: Any]] else { return [] }
        var volumes: [APFSVolumeInfo] = []
        for container in containers {
            let reference = container["ContainerReference"] as? String ?? ""
            let stores = (container["PhysicalStores"] as? [[String: Any]] ?? []).compactMap { $0["DeviceIdentifier"] as? String }
            for volume in container["Volumes"] as? [[String: Any]] ?? [] {
                guard let identifier = volume["DeviceIdentifier"] as? String else { continue }
                func int64(_ key: String) -> Int64 { (volume[key] as? NSNumber)?.int64Value ?? 0 }
                volumes.append(APFSVolumeInfo(
                    bsdName: identifier, uuid: (volume["APFSVolumeUUID"] as? String ?? "").uppercased(),
                    name: volume["Name"] as? String ?? "", roles: volume["Roles"] as? [String] ?? [],
                    isLocked: volume["Locked"] as? Bool ?? false, isEncrypted: volume["Encryption"] as? Bool ?? false,
                    isFileVault: volume["FileVault"] as? Bool ?? false, quota: int64("CapacityQuota"),
                    reserve: int64("CapacityReserve"), capacityInUse: int64("CapacityInUse"), containerBSDName: reference,
                    physicalStores: stores
                ))
            }
        }
        return volumes
    }
}

/// FileVault and APFS encryption (DEV-024): status, encrypt, decrypt, unlock, change password.
///
/// Passwords are passed only on standard input (`-stdinpassphrase`); they never appear in
/// process arguments. External volumes owned by the console user need no administrator rights.
public final class VolumeEncryptionService: Sendable {
    private let runner: any ProcessRunning
    private let cacheLifetime: Duration
    private let lockedCache = Mutex<(time: ContinuousClock.Instant, uuids: Set<String>)?>(nil)

    static let diskutil = URL(fileURLWithPath: "/usr/sbin/diskutil")
    static let fdesetup = URL(fileURLWithPath: "/usr/bin/fdesetup")

    /// - Parameters:
    ///   - runner: Runs `diskutil` and `fdesetup`.
    ///   - cacheLifetime: How long the list of locked volumes is reused.
    public init(runner: any ProcessRunning, cacheLifetime: Duration = .seconds(5)) {
        self.runner = runner
        self.cacheLifetime = cacheLifetime
    }

    /// The FileVault state (`fdesetup status`, no root needed).
    public func fileVaultStatus() async -> FileVaultStatus {
        let request = ProcessRequest(executable: Self.fdesetup, arguments: ["status"], timeout: .seconds(15))
        guard let result = try? await runner.run(request), result.succeeded else { return .unknown }
        return FileVaultStatus(fdesetupOutput: result.standardOutputText)
    }

    /// Every APFS volume (`diskutil apfs list -plist`).
    public func apfsVolumes() async throws -> [APFSVolumeInfo] {
        let request = ProcessRequest(executable: Self.diskutil, arguments: ["apfs", "list", "-plist"], timeout: .seconds(30))
        let result = try await runner.run(request).checked(tool: "diskutil")
        return APFSVolumeInfo.parse(result.standardOutput)
    }

    /// The UUIDs (upper case) of locked encrypted APFS volumes, reused for a few seconds.
    public func lockedVolumeUUIDs() async -> Set<String> {
        let clock = ContinuousClock()
        if let cached = lockedCache.withLock({ $0 }), clock.now - cached.time < cacheLifetime { return cached.uuids }
        let uuids = Set(((try? await apfsVolumes()) ?? []).filter(\.isLocked).map(\.uuid))
        lockedCache.withLock { $0 = (clock.now, uuids) }
        return uuids
    }

    /// Forgets the cached locked-volume list (after an unlock or a mount event).
    public func invalidateCache() {
        lockedCache.withLock { $0 = nil }
    }

    /// Encrypts an unencrypted APFS volume in the background (`diskutil apfs encryptVolume
    /// <disk> -user disk -stdinpassphrase`), then sets the hint when one is given.
    public func encrypt(bsdName: String, password: DiskPassword, hint: String?) async throws {
        _ = try await runner.run(Self.encryptRequest(bsdName: bsdName, password: password)).checked(tool: "diskutil")
        if let hint = hint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty {
            _ = try await runner.run(Self.hintRequest(bsdName: bsdName, hint: hint)).checked(tool: "diskutil")
        }
    }

    /// Decrypts an encrypted APFS volume (`diskutil apfs decryptVolume <disk> -user disk
    /// -stdinpassphrase`).
    public func decrypt(bsdName: String, password: DiskPassword) async throws {
        let request = ProcessRequest(executable: Self.diskutil, arguments: ["apfs", "decryptVolume", bsdName, "-user", "disk", "-stdinpassphrase"],
                                     standardInput: password.standardInput, timeout: .seconds(120))
        do {
            _ = try await runner.run(request).checked(tool: "diskutil")
        } catch let error as ExplorerError {
            throw Self.passwordError(error, volume: bsdName)
        }
    }

    /// Unlocks a locked APFS volume and mounts it (`diskutil apfs unlockVolume <disk>
    /// -stdinpassphrase`). A wrong password throws ``ExplorerError/Kind/accessDenied``.
    ///
    /// - Parameter mounts: Mount the volume after unlocking (`false` adds `-nomount`).
    public func unlock(bsdName: String, password: DiskPassword, mounts: Bool = true) async throws {
        var arguments = ["apfs", "unlockVolume", bsdName, "-stdinpassphrase"]
        if !mounts { arguments.append("-nomount") }
        let request = ProcessRequest(executable: Self.diskutil, arguments: arguments, standardInput: password.standardInput,
                                     timeout: .seconds(120))
        do {
            _ = try await runner.run(request).checked(tool: "diskutil")
            invalidateCache()
        } catch let error as ExplorerError {
            throw Self.passwordError(error, volume: bsdName)
        }
    }

    /// Changes the password of the Disk user (`diskutil apfs changePassphrase <disk> -user disk
    /// -oldStdinpassphrase -newStdinpassphrase`; old and new password on separate stdin lines).
    public func changePassword(bsdName: String, old: DiskPassword, new: DiskPassword) async throws {
        var input = old.standardInput
        input.append(0x0A)
        input.append(new.standardInput)
        input.append(0x0A)
        let request = ProcessRequest(
            executable: Self.diskutil,
            arguments: ["apfs", "changePassphrase", bsdName, "-user", "disk", "-oldStdinpassphrase", "-newStdinpassphrase"],
            standardInput: input, timeout: .seconds(120)
        )
        do {
            _ = try await runner.run(request).checked(tool: "diskutil")
        } catch let error as ExplorerError {
            throw Self.passwordError(error, volume: bsdName)
        }
    }

    static func encryptRequest(bsdName: String, password: DiskPassword) -> ProcessRequest {
        ProcessRequest(executable: diskutil, arguments: ["apfs", "encryptVolume", bsdName, "-user", "disk", "-stdinpassphrase"],
                       standardInput: password.standardInput, timeout: .seconds(300))
    }

    static func hintRequest(bsdName: String, hint: String) -> ProcessRequest {
        ProcessRequest(executable: diskutil, arguments: ["apfs", "setPassphraseHint", bsdName, "-user", "disk", "-hint", hint],
                       timeout: .seconds(60))
    }

    /// A failed password check is reported as "access denied" (wrong password).
    static func passwordError(_ error: ExplorerError, volume: String) -> ExplorerError {
        guard case .processFailed = error.kind else { return error }
        let text = (error.underlyingDescription ?? "").lowercased()
        if text.contains("passphrase") || text.contains("password") || text.contains("-69749") || text.contains("-69808") {
            return ExplorerError(.accessDenied, itemName: volume, domain: error.domain, code: error.code,
                                 underlyingDescription: error.underlyingDescription)
        }
        return error
    }

    // MARK: Texts

    /// "Enter the password to unlock “NAME”." (DEV-024).
    public static func unlockPrompt(volumeName: String) -> String { loc("volume.unlock.prompt \(volumeName)") }

    /// "“NAME” must be erased as APFS (Encrypted) first." (HFS+, DEV-024).
    public static func requiresEraseMessage(volumeName: String) -> String { loc("volume.encrypt.requiresErase \(volumeName)") }

    /// "Encrypt “NAME”…".
    public static func encryptTitle(volumeName: String) -> String { loc("volume.encrypt.title \(volumeName)") }

    /// "Decrypt “NAME”…".
    public static func decryptTitle(volumeName: String) -> String { loc("volume.decrypt.title \(volumeName)") }

    /// "Unlock “NAME”…".
    public static func unlockTitle(volumeName: String) -> String { loc("volume.unlock.title \(volumeName)") }

    /// "Change Password…".
    public static var changePasswordTitle: String { loc("volume.changePassword.title") }

    /// "Remember this password in my keychain".
    public static var rememberPasswordLabel: String { loc("volume.password.remember") }
}
