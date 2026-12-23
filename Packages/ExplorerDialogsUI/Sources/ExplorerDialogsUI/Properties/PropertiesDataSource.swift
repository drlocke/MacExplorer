import AppKit
import CoreServices
import Darwin
import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerSearch
import ExplorerSystem
import Foundation
import IOKit
import SystemConfiguration
import UniformTypeIdentifiers

// MARK: - Value types

/// A local user or group account for the Security tab's principal picker (PANE-121).
public nonisolated struct PropertiesAccount: Hashable, Sendable, Identifiable {
    /// The principal written into ACL entries.
    public var principal: PermissionPrincipal
    /// The short name ("alex", "staff").
    public var name: String
    /// The full name of a user ("Alex Example"), when known.
    public var fullName: String?

    /// An account.
    public init(principal: PermissionPrincipal, name: String, fullName: String? = nil) {
        self.principal = principal
        self.name = name
        self.fullName = fullName
    }

    public var id: String { "\(principal.kind.rawValue):\(principal.id)" }

    /// Whether the account is a group.
    public var isGroup: Bool { principal.kind == .group }
}

/// The local accounts and the current user (PANE-121, PANE-124).
public nonisolated struct PropertiesAccounts: Hashable, Sendable {
    /// Users with a login (UID ≥ 500) plus root.
    public var users: [PropertiesAccount]
    /// Groups (system groups included; `everyone` first).
    public var groups: [PropertiesAccount]
    /// The current user's UID.
    public var currentUserID: UInt32
    /// The groups the current user belongs to.
    public var currentUserGroups: Set<UInt32>

    /// Accounts.
    public init(users: [PropertiesAccount], groups: [PropertiesAccount], currentUserID: UInt32, currentUserGroups: Set<UInt32>) {
        self.users = users
        self.groups = groups
        self.currentUserID = currentUserID
        self.currentUserGroups = currentUserGroups
    }

    /// The account of a principal.
    public func account(for principal: PermissionPrincipal) -> PropertiesAccount? {
        (principal.kind == .user ? users : groups).first { $0.principal == principal }
    }
}

/// What the alias tab knows about an alias (PANE-154, DEV-177).
public nonisolated struct AliasFacts: Hashable, Sendable {
    /// The resolved original, `nil` when broken or on an unmounted volume.
    public var original: URL?
    /// The recorded facts (path, volume, server).
    public var info: LinkResolver.AliasTargetInfo
    /// Whether the original's volume must be mounted first.
    public var needsMount: Bool

    /// Facts.
    public init(original: URL?, info: LinkResolver.AliasTargetInfo, needsMount: Bool) {
        self.original = original
        self.info = info
        self.needsMount = needsMount
    }
}

/// The facts of This Mac's Properties (PANE-162, `tools.aboutThisMac`).
public nonisolated struct MacSystemFacts: Hashable, Sendable {
    /// The computer name.
    public var computerName: String?
    /// The model identifier ("Mac16,10").
    public var modelIdentifier: String?
    /// The marketing name ("MacBook Pro (14-inch, 2024)"), when System Information knows it.
    public var modelName: String?
    /// The chip ("Apple M4 Pro").
    public var chip: String?
    /// The physical memory in bytes.
    public var memory: UInt64
    /// The serial number.
    public var serialNumber: String?
    /// The startup disk's name.
    public var startupDisk: String?
    /// The time since the last boot.
    public var uptime: TimeInterval
    /// The macOS version ("26.1").
    public var systemVersion: String
    /// The build ("25B78").
    public var systemBuild: String?

    /// Facts.
    public init(computerName: String?, modelIdentifier: String?, modelName: String?, chip: String?, memory: UInt64, serialNumber: String?,
                startupDisk: String?, uptime: TimeInterval, systemVersion: String, systemBuild: String?) {
        self.computerName = computerName
        self.modelIdentifier = modelIdentifier
        self.modelName = modelName
        self.chip = chip
        self.memory = memory
        self.serialNumber = serialNumber
        self.startupDisk = startupDisk
        self.uptime = uptime
        self.systemVersion = systemVersion
        self.systemBuild = systemBuild
    }
}

// MARK: - The data source

/// Everything the Properties windows, Choose Application and the other dialogs of this round
/// read or change outside the ``FileOperationCenter``: attributes, live folder sizes, Launch
/// Services defaults, previous versions, signatures, link facts, accounts and system facts.
///
/// Writes to items (renames, attributes, tags, properties, permissions, icons) never go through
/// this protocol; they are ``FileOperationIntent``s submitted to the operation center, so they
/// get progress, errors, the administrator path and undo. The exceptions are the actions that
/// Windows and Finder apply at once: default apps (PANE-110), version restores (PANE-130) and
/// volume labels (PANE-144).
///
/// ``LivePropertiesDataSource`` implements it with the service packages; tests use fakes.
/// Every method may block and runs off the main actor.
public nonisolated protocol PropertiesDataSource: Sendable {
    /// The attributes of an item (flags, owner, group, mode, ACL, quarantine, where from).
    func attributes(of url: URL) async throws -> ItemAttributes
    /// Live sizes of a folder or package (≤ 10 snapshots per second, PANE-135); the stream ends
    /// with a complete snapshot or when the consumer stops iterating.
    func folderSizes(of url: URL) -> AsyncStream<FolderSizeSnapshot>
    /// The spoken description of a picture (A11Y-G122), `nil` without one.
    func imageDescription(of url: URL) async -> String?
    /// The fields the property writers can change for this file (PANE-128).
    func writableFields(for url: URL) async -> Set<PropertyField>
    /// The fields "Remove Properties" can remove (PANE-129).
    func removableFields(for url: URL) async -> Set<PropertyField>
    /// Whether the item has a custom icon (Restore Default, PANE-140).
    func hasCustomIcon(_ url: URL) async -> Bool
    /// Whether transparent compression is possible and active (PANE-116).
    func compression(of url: URL) async -> (isSupported: Bool, isCompressed: Bool)
    /// The current user's access (`access(2)`, PANE-124).
    func currentUserAccess(to url: URL) async -> EffectiveAccess
    /// The computed access of another account (PANE-124).
    func effectiveAccess(to url: URL, for account: PermissionPrincipal, groups: Set<UInt32>) async -> EffectiveAccess?
    /// The ACL entries with their origin (PANE-123).
    func accessControlEntries(of url: URL) async -> [ACLEntryInfo]
    /// The local accounts (PANE-121).
    func accounts() async -> PropertiesAccounts
    /// The group memberships of an account (Effective Access for another user).
    func groupMemberships(of principal: PermissionPrincipal) async -> Set<UInt32>

    /// The default app of a file (its per-file default when one is set).
    func defaultApplication(for url: URL) async -> ApplicationInfo?
    /// Every app able to open a file, default first.
    func applications(for url: URL) async -> [ApplicationInfo]
    /// Every installed app (*All apps*, CMD-202).
    func installedApplications() async -> [ApplicationInfo]
    /// The metadata of an app bundle the user picked with Browse… / Other….
    func applicationInfo(at url: URL) async -> ApplicationInfo
    /// Makes an app the default for the file's type; falls back to this file when macOS refuses.
    func setDefaultApplication(_ application: URL, forContentTypeOf url: URL, fallsBackToFile: Bool) async throws(ExplorerError) -> DefaultApplicationChange
    /// Makes an app the default of one file (Finder's per-file choice).
    func setDefaultApplication(_ application: URL, forFile url: URL) async throws(ExplorerError)

    /// Previous versions (document versions, Time Machine, snapshots; PANE-130).
    func versions(of url: URL) async -> FileVersionList
    /// A read-only copy of a version (Open).
    func openReadOnlyCopy(of version: FileVersion) async throws(ExplorerError) -> URL
    /// Replaces the item with a version (Restore); returns where the replaced current version
    /// went in the Trash (the undo puts it back), `nil` when there was none.
    func restore(_ version: FileVersion) async throws(ExplorerError) -> URL?
    /// Undoes a Restore: the replaced version comes back from the Trash in place of the item.
    func undoRestore(of item: URL, replacedVersion: URL) async throws(ExplorerError)
    /// Copies a version into a folder (Restore To…) under `name` (the version's name by
    /// default); an existing item of that name throws `alreadyExists` unless `replacing`, which
    /// moves it to the Trash first (OPS-059).
    func restore(_ version: FileVersion, to folder: URL, name: String?, replacing: Bool) async throws(ExplorerError) -> URL

    /// Whether the Signature tab applies (apps, Mach-O files, packages, disk images; PANE-132).
    func showsSignatureTab(for url: URL) async -> Bool
    /// The signature details.
    func signatureDetails(of url: URL) async -> CodeSignatureDetails

    /// The original of an alias (PANE-154).
    func aliasFacts(of url: URL) async -> AliasFacts
    /// The target text of a symbolic link.
    func symbolicLinkDestination(of url: URL) async -> String?
    /// The address of an internet shortcut (PANE-158).
    func internetShortcut(at url: URL) async -> InternetShortcutReader.Shortcut?
    /// The fields of a Windows shortcut (`.lnk`, PANE-154).
    func shellLink(at url: URL) async -> ShellLinkParser.ShellLink?

    /// Renames a volume and returns the name written (PANE-144).
    func renameVolume(_ volume: VolumeRecord, to name: String) async throws -> String
    /// The physical disks behind a volume (Hardware and Tools tabs, PANE-148, PANE-149); empty
    /// for network volumes.
    func disks(of volume: VolumeRecord) async -> [VolumeDiskFacts]
    /// The Spotlight indexing state of a volume (`mdutil -s`, PANE-146), `nil` when unknown.
    func indexingStatus(of volume: VolumeRecord) async -> SpotlightIndexingStatus?
    /// Turns "Ignore ownership on this volume" on or off (administrator, DEV-171).
    func setIgnoresOwnership(_ ignores: Bool, on volume: VolumeRecord) async throws
    /// The network sharing state of a folder or volume root (PANE-137).
    func sharingState(of folder: URL) async -> FolderSharingState
    /// Shares a folder over SMB under a share name (`sharing -a`, administrator, DEV-056).
    func share(_ folder: URL, name: String) async throws
    /// Stops sharing a folder (`sharing -r`, administrator).
    func stopSharing(_ folder: URL) async throws
    /// Every Spotlight attribute of an item (Details ▸ More (Spotlight), PANE-127); empty when
    /// the item is not indexed.
    func spotlightAttributes(of url: URL) async -> [SpotlightAttribute]
    /// PNG data of an image file chosen as an icon (PANE-140), `nil` when it cannot be read.
    func iconImageData(from url: URL) async -> Data?
    /// This Mac's facts (PANE-162).
    func systemFacts() async -> MacSystemFacts
    /// The APFS quota and reserve of a volume (`diskutil apfs list -plist`, PANE-150, DEV-023),
    /// `nil` when neither is set or the volume is not APFS.
    func quotaAndReserve(of volume: VolumeRecord) async -> VolumeQuotaReserve?
    /// The custom properties of an Office document (`docProps/custom.xml`, PANE-134); empty for
    /// other files.
    func customDocumentProperties(of url: URL) async -> [CustomDocumentProperty]
    /// The icon of a web site (`/favicon.ico`) for [Load Icon] of an Internet shortcut
    /// (PANE-158); the only network request of Properties, made only on the user's click.
    func favicon(for site: URL) async -> Data?
    /// The FileVault state of the startup volume (`fdesetup status`, DEV-024), `nil` when
    /// unknown.
    func fileVaultStatus() async -> FileVaultStatus?
    /// The image file a mounted disk-image volume comes from (`hdiutil info`, DEV-036), `nil`
    /// for other volumes.
    func diskImageSource(of volume: VolumeRecord) async -> URL?
}

public extension PropertiesDataSource {
    /// Without the APFS listing no quota is shown.
    func quotaAndReserve(of volume: VolumeRecord) async -> VolumeQuotaReserve? { nil }

    /// Without the Office reader no custom properties are shown.
    func customDocumentProperties(of url: URL) async -> [CustomDocumentProperty] { [] }

    /// Without a network client no icon is loaded.
    func favicon(for site: URL) async -> Data? { nil }

    /// Without `fdesetup` the FileVault state is unknown.
    func fileVaultStatus() async -> FileVaultStatus? { nil }

    /// Without `hdiutil` no image file is known.
    func diskImageSource(of volume: VolumeRecord) async -> URL? { nil }
}

/// The APFS quota and reserve of a volume (PANE-150, DEV-023), each `nil` when not set.
public nonisolated struct VolumeQuotaReserve: Hashable, Sendable {
    /// The most the volume may use, in bytes.
    public var quota: Int64?
    /// The space the container keeps for the volume, in bytes.
    public var reserve: Int64?

    /// Quota and reserve; `nil` when neither is set.
    public init?(quota: Int64?, reserve: Int64?) {
        let quota = quota.flatMap { $0 > 0 ? $0 : nil }
        let reserve = reserve.flatMap { $0 > 0 ? $0 : nil }
        guard quota != nil || reserve != nil else { return nil }
        self.quota = quota
        self.reserve = reserve
    }
}

// MARK: - Live implementation

/// The production ``PropertiesDataSource`` over ExplorerFileSystem, ExplorerOperations and
/// ExplorerSystem. Blocking calls run on private serial queues (INSIGHTS: global queues do not
/// overcommit).
public nonisolated final class LivePropertiesDataSource: PropertiesDataSource {
    private let fileSystem: any FileSystemAccess
    private let sizes: FolderSizeCalculator
    private let applicationService: ApplicationService
    private let versionService: FileVersionService
    private let security: SecurityAssessment
    private let volumeService: VolumeService
    private let processRunner: any ProcessRunning
    private let sharing: FileSharingService
    private let diskArbitration: any DiskArbitrationProviding
    private let mediaProbe: any IOMediaProbing
    private let computerName: String?
    private let metadata: MetadataProvider
    private let queue = DispatchQueue(label: "de.macexplorer.dialogs.properties", qos: .userInitiated)
    private let accountQueue = DispatchQueue(label: "de.macexplorer.dialogs.accounts", qos: .userInitiated)

    /// A data source.
    ///
    /// - Parameters:
    ///   - fileSystem: the app's file-system access (Windows shortcut bytes).
    ///   - sizes: the folder size calculator (shared with the details pane).
    ///   - applications: Launch Services.
    ///   - versions: previous versions (restore, Restore To…, undo of a restore; the service
    ///     moves replaced items to its own injected trash).
    ///   - security: code signatures.
    ///   - volumes: volume renames.
    ///   - processRunner: `system_profiler` (marketing name, TRIM) and `diskutil info`.
    ///   - sharing: network sharing (`sharing -l|-a|-r`); `nil` builds one over `processRunner`
    ///     and `administrator`.
    ///   - administrator: the administrator path for sharing, when `sharing` is `nil`.
    ///   - diskArbitration: disk descriptions for the Hardware tab (the app's shared session).
    ///   - mediaProbe: IORegistry medium types and physical disks.
    ///   - computerName: This Mac's name.
    ///   - metadata: the Office reader of the Custom section (PANE-134); `nil` builds a small one.
    public init(fileSystem: any FileSystemAccess, sizes: FolderSizeCalculator = FolderSizeCalculator(),
                applications: ApplicationService = ApplicationService(), versions: FileVersionService = FileVersionService(),
                security: SecurityAssessment = SecurityAssessment(),
                volumes: VolumeService = VolumeService(dependencies: VolumeService.Dependencies(diskArbitration: DiskArbitrationSession())),
                processRunner: any ProcessRunning = ProcessRunner(), sharing: FileSharingService? = nil,
                administrator: (any AdministratorCommandRunning)? = nil,
                diskArbitration: any DiskArbitrationProviding = DiskArbitrationSession(), mediaProbe: any IOMediaProbing = IOMediaRegistry(),
                computerName: String? = Host.current().localizedName, metadata: MetadataProvider? = nil) {
        self.fileSystem = fileSystem
        self.sizes = sizes
        applicationService = applications
        versionService = versions
        self.security = security
        volumeService = volumes
        self.processRunner = processRunner
        self.sharing = sharing ?? FileSharingService(runner: processRunner, administrator: administrator)
        self.diskArbitration = diskArbitration
        self.mediaProbe = mediaProbe
        self.computerName = computerName
        self.metadata = metadata ?? MetadataProvider(cacheLimit: 16, parallelism: 1)
    }

    /// Runs a blocking read on the private queue. Opening Properties downloads nothing (DEV-067).
    private func run<T: Sendable>(policy: DatalessIOPolicy = .doNotMaterialize, _ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: withIOPolicy(policy) { work() }) }
        }
    }

    private func runThrowing<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do { continuation.resume(returning: try work()) } catch { continuation.resume(throwing: error) }
            }
        }
    }

    public func attributes(of url: URL) async throws -> ItemAttributes {
        try await ItemAttributes.read(at: url, scheduler: .shared)
    }

    public func folderSizes(of url: URL) -> AsyncStream<FolderSizeSnapshot> { sizes.sizes(of: url) }

    public func writableFields(for url: URL) async -> Set<PropertyField> { await run { PropertyWriter.writableFields(for: url) } }

    public func removableFields(for url: URL) async -> Set<PropertyField> { await run { RemovePropertiesJob.removableFields(for: url) } }

    public func hasCustomIcon(_ url: URL) async -> Bool { await run { CustomIconJob.hasCustomIcon(url) } }

    public func compression(of url: URL) async -> (isSupported: Bool, isCompressed: Bool) {
        await run { (FileCompressionJob.isSupported(on: url), FileCompressionJob.isCompressed(url)) }
    }

    public func currentUserAccess(to url: URL) async -> EffectiveAccess { await run { EffectiveAccess.currentUser(url) } }

    public func effectiveAccess(to url: URL, for account: PermissionPrincipal, groups: Set<UInt32>) async -> EffectiveAccess? {
        guard account.kind == .user else { return nil }
        return await run { try? EffectiveAccess.evaluate(url, uid: account.id, groups: groups) }
    }

    public func accessControlEntries(of url: URL) async -> [ACLEntryInfo] { (try? await AccessControlReader.entries(of: url)) ?? [] }

    public func accounts() async -> PropertiesAccounts {
        await withCheckedContinuation { continuation in
            accountQueue.async { continuation.resume(returning: Self.readAccounts()) }
        }
    }

    public func groupMemberships(of principal: PermissionPrincipal) async -> Set<UInt32> {
        guard principal.kind == .user else { return [principal.id] }
        return await withCheckedContinuation { continuation in
            accountQueue.async { continuation.resume(returning: Self.groups(ofUser: principal.id)) }
        }
    }

    /// Reads users and groups with `getpwent`/`getgrent` (not thread-safe, one private queue).
    private static func readAccounts() -> PropertiesAccounts {
        var users: [PropertiesAccount] = []
        setpwent()
        while let entry = getpwent() {
            let uid = entry.pointee.pw_uid
            let name = String(cString: entry.pointee.pw_name)
            guard uid == 0 || (uid >= 500 && uid < 65_534), !name.hasPrefix("_") else { continue }
            let gecos = entry.pointee.pw_gecos.map { String(cString: $0) }
            users.append(PropertiesAccount(principal: PermissionPrincipal(kind: .user, id: uid), name: name,
                                           fullName: gecos?.isEmpty == false ? gecos : nil))
        }
        endpwent()
        var groups: [PropertiesAccount] = []
        setgrent()
        while let entry = getgrent() {
            let name = String(cString: entry.pointee.gr_name)
            guard !name.hasPrefix("_") else { continue }
            groups.append(PropertiesAccount(principal: PermissionPrincipal(kind: .group, id: entry.pointee.gr_gid), name: name))
        }
        endgrent()
        let uniqueUsers = Dictionary(users.map { ($0.principal, $0) }, uniquingKeysWith: { first, _ in first }).values
        let uniqueGroups = Dictionary(groups.map { ($0.principal, $0) }, uniquingKeysWith: { first, _ in first }).values
        let sortedUsers = uniqueUsers.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let sortedGroups = uniqueGroups.sorted { lhs, rhs in
            if lhs.principal == .everyone { return true }
            if rhs.principal == .everyone { return false }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return PropertiesAccounts(users: sortedUsers, groups: sortedGroups, currentUserID: getuid(), currentUserGroups: Self.groups(ofUser: getuid()))
    }

    private static func groups(ofUser uid: UInt32) -> Set<UInt32> {
        guard let entry = getpwuid(uid) else { return [] }
        let name = entry.pointee.pw_name
        let primary = entry.pointee.pw_gid
        var count: Int32 = 64
        var list = [Int32](repeating: 0, count: Int(count))
        if getgrouplist(name, Int32(bitPattern: primary), &list, &count) < 0 {
            list = [Int32](repeating: 0, count: Int(count))
            _ = getgrouplist(name, Int32(bitPattern: primary), &list, &count)
        }
        var result = Set(list.prefix(Int(max(0, count))).map { UInt32(bitPattern: $0) })
        result.insert(primary)
        result.insert(12)
        return result
    }

    public func defaultApplication(for url: URL) async -> ApplicationInfo? { await applicationService.defaultApplication(for: url) }

    public func applications(for url: URL) async -> [ApplicationInfo] { await applicationService.applications(for: url) }

    public func installedApplications() async -> [ApplicationInfo] { await applicationService.installedApplications() }

    public func applicationInfo(at url: URL) async -> ApplicationInfo { await run { ApplicationMetadataReader().info(for: url) } }

    public func setDefaultApplication(_ application: URL, forContentTypeOf url: URL, fallsBackToFile: Bool) async throws(ExplorerError) -> DefaultApplicationChange {
        try await applicationService.setDefaultApplication(application, forContentTypeOf: url, fallsBackToFile: fallsBackToFile)
    }

    public func setDefaultApplication(_ application: URL, forFile url: URL) async throws(ExplorerError) {
        try await applicationService.setDefaultApplication(application, forFile: url)
    }

    public func versions(of url: URL) async -> FileVersionList { await versionService.versions(of: url) }

    public func openReadOnlyCopy(of version: FileVersion) async throws(ExplorerError) -> URL { try await versionService.openReadOnlyCopy(of: version) }

    public func restore(_ version: FileVersion) async throws(ExplorerError) -> URL? {
        try await versionService.restore(version).replacedVersionInTrash
    }

    /// Undoes a version restore through the version service: the replaced version comes back
    /// from the Trash in one atomic replace (NAV-G001: no direct file-system call here).
    public func undoRestore(of item: URL, replacedVersion: URL) async throws(ExplorerError) {
        try await versionService.undoRestore(of: item, replacedVersion: replacedVersion)
    }

    /// Restore To…: the version service copies the version into `folder` under the display
    /// name `name` (converted with `FileNameCodec`); with `replacing` the item of that name goes
    /// to the Trash first through the service's injected trash (undoable from there).
    public func restore(_ version: FileVersion, to folder: URL, name: String?, replacing: Bool) async throws(ExplorerError) -> URL {
        try await versionService.restore(version, to: folder, name: name, replacing: replacing)
    }

    public func showsSignatureTab(for url: URL) async -> Bool { await security.showsSignatureTab(for: url) }

    public func signatureDetails(of url: URL) async -> CodeSignatureDetails { await security.signatureDetails(of: url) }

    public func aliasFacts(of url: URL) async -> AliasFacts {
        let facts: AliasFacts = await run {
            let resolver = LinkResolver()
            switch resolver.resolveAliasForDisplay(at: url) {
            case .resolved(let target, _):
                return AliasFacts(original: target, info: LinkResolver.targetInfo(ofAliasAt: url), needsMount: false)
            case .needsMount(let info):
                return AliasFacts(original: nil, info: info, needsMount: true)
            case .broken(let info):
                return AliasFacts(original: nil, info: info, needsMount: false)
            }
        }
        // An original below a folder that is only in the cloud is not missing: it cannot be
        // resolved without loading that folder.
        guard facts.original == nil, !facts.needsMount, let path = facts.info.targetPath else { return facts }
        let recorded = URL(filePath: path)
        do {
            _ = try await fileSystem.item(at: recorded)
        } catch {
            guard (error as? ExplorerError)?.kind == .notDownloaded else { return facts }
            return AliasFacts(original: recorded, info: facts.info, needsMount: false)
        }
        return facts
    }

    public func symbolicLinkDestination(of url: URL) async -> String? { try? await fileSystem.destinationOfSymbolicLink(at: url) }

    public func internetShortcut(at url: URL) async -> InternetShortcutReader.Shortcut? {
        await run { try? InternetShortcutReader.read(at: url) }
    }

    public func shellLink(at url: URL) async -> ShellLinkParser.ShellLink? {
        guard let data = try? await fileSystem.readBytes(of: url, in: 0..<(1 << 20)) else { return nil }
        return try? ShellLinkParser.parse(data)
    }

    public func renameVolume(_ volume: VolumeRecord, to name: String) async throws -> String {
        try await volumeService.rename(volume, to: name)
    }

    public func disks(of volume: VolumeRecord) async -> [VolumeDiskFacts] {
        guard !volume.isNetworkVolume else { return [] }
        let probe = mediaProbe
        let arbitration = diskArbitration
        let names: [String] = await run {
            let candidates = [volume.physicalWholeDiskBSDName, volume.bsdName.flatMap { probe.physicalWholeDisk(bsdName: $0) },
                              volume.wholeDiskBSDName, volume.bsdName.flatMap(VolumeHardwareReader.wholeDiskName(of:))]
            return candidates.compactMap { $0 }.first.map { [$0] } ?? []
        }
        guard !names.isEmpty else { return [] }
        var infos: [String: DiskutilInfo] = [:]
        for name in names {
            let request = ProcessRequest(executable: VolumeHardwareReader.diskutil, arguments: ["info", "-plist", name], timeout: .seconds(10))
            if let result = try? await processRunner.run(request), result.succeeded {
                infos[name] = VolumeHardwareReader.diskutilInfo(from: result.standardOutput)
            }
        }
        let descriptions: [String: DiskDescription] = await run {
            Dictionary(names.compactMap { name in arbitration.description(bsdName: name).map { (name, $0) } }, uniquingKeysWith: { first, _ in first })
        }
        let mediumTypes: [String: MediumType] = await run { Dictionary(uniqueKeysWithValues: names.map { ($0, probe.mediumType(bsdName: $0)) }) }
        // System Information knows TRIM only for NVMe and SATA devices; it is not asked for disk images.
        let needsTRIM = names.contains { descriptions[$0]?.isDiskImage != true && descriptions[$0]?.deviceProtocol != "USB" }
        var trim: [String: Bool] = [:]
        if needsTRIM {
            let request = ProcessRequest(executable: VolumeHardwareReader.systemProfiler, arguments: ["SPNVMeDataType", "SPSerialATADataType", "-json"],
                                         timeout: .seconds(20))
            if let result = try? await processRunner.run(request), result.succeeded {
                trim = VolumeHardwareReader.trimSupport(fromSystemProfilerJSON: result.standardOutput)
            }
        }
        return names.map { name in
            VolumeHardwareReader.facts(bsdName: name, description: descriptions[name], info: infos[name], mediumType: mediumTypes[name] ?? .unknown,
                                       trim: trim[name])
        }
    }

    public func indexingStatus(of volume: VolumeRecord) async -> SpotlightIndexingStatus? { await volumeService.indexingStatus(of: volume) }

    public func setIgnoresOwnership(_ ignores: Bool, on volume: VolumeRecord) async throws {
        try await volumeService.setIgnoresOwnership(ignores, on: volume)
    }

    public func sharingState(of folder: URL) async -> FolderSharingState {
        async let isOn = sharing.isFileSharingOn()
        async let point = sharing.sharePoint(for: folder)
        let host = await run { SCDynamicStoreCopyLocalHostName(nil) as String? }
        return FolderSharingState(isFileSharingOn: await isOn, sharePoint: await point, localHostName: host)
    }

    public func share(_ folder: URL, name: String) async throws { try await sharing.share(folder, name: name) }

    public func stopSharing(_ folder: URL) async throws { try await sharing.stopSharing(folder) }

    public func spotlightAttributes(of url: URL) async -> [SpotlightAttribute] {
        await run {
            guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
                  let names = MDItemCopyAttributeNames(item) as? [String] else { return [] }
            return names.compactMap { name -> SpotlightAttribute? in
                guard let raw = MDItemCopyAttribute(item, name as CFString), let value = Self.spotlightValue(raw) else { return nil }
                return SpotlightAttribute(name: name, value: value)
            }
        }
    }

    /// Converts a CoreFoundation value of an `MDItem` attribute.
    static func spotlightValue(_ raw: Any) -> SpotlightRawValue? {
        let object = raw as CFTypeRef
        if CFGetTypeID(object) == CFBooleanGetTypeID(), let flag = raw as? Bool { return .flag(flag) }
        switch raw {
        case let text as String: return text.isEmpty ? nil : .text(text)
        case let number as NSNumber: return .number(number.doubleValue)
        case let date as Date: return .date(date)
        case let values as [Any]:
            let converted = values.compactMap(spotlightValue)
            return converted.isEmpty ? nil : .list(converted)
        default: return nil
        }
    }

    public func iconImageData(from url: URL) async -> Data? {
        // The user chose this image, so it may be downloaded.
        await run(policy: .materialize) {
            // The chosen image is converted to PNG here, off the main actor (PANE-140).
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else { return nil }
            let index = CGImageSourceGetPrimaryImageIndex(source)
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, nil)
            return CGImageDestinationFinalize(destination) ? data as Data : nil
        }
    }

    public func quotaAndReserve(of volume: VolumeRecord) async -> VolumeQuotaReserve? {
        guard !volume.isNetworkVolume, let info = await volumeService.apfsVolumeInfo(of: volume) else { return nil }
        return VolumeQuotaReserve(quota: info.quota, reserve: info.reserve)
    }

    public func fileVaultStatus() async -> FileVaultStatus? {
        let status = await VolumeEncryptionService(runner: processRunner).fileVaultStatus()
        return status == .unknown ? nil : status
    }

    public func diskImageSource(of volume: VolumeRecord) async -> URL? {
        guard volume.isDiskImage else { return nil }
        return await DiskImageService(runner: processRunner).sourceImage(of: volume)
    }

    public func customDocumentProperties(of url: URL) async -> [CustomDocumentProperty] {
        await metadata.customDocumentProperties(of: url)
    }

    public func favicon(for site: URL) async -> Data? {
        guard var components = URLComponents(url: site, resolvingAgainstBaseURL: false), components.host != nil else { return nil }
        components.path = "/favicon.ico"
        components.query = nil
        components.fragment = nil
        guard let iconURL = components.url else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(from: iconURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), !data.isEmpty else { return nil }
            return data
        } catch {
            Log.ui.notice("Loading the site icon failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return nil
        }
    }

    public func systemFacts() async -> MacSystemFacts {
        let base = await run { [computerName] in Self.readSystemFacts(computerName: computerName) }
        var facts = base
        facts.modelName = await marketingName()
        return facts
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func readSystemFacts(computerName: String?) -> MacSystemFacts {
        let process = ProcessInfo.processInfo
        let version = process.operatingSystemVersion
        let versionText = version.patchVersion > 0 ? "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
            : "\(version.majorVersion).\(version.minorVersion)"
        return MacSystemFacts(
            computerName: computerName,
            modelIdentifier: sysctlString("hw.model"),
            modelName: nil,
            chip: sysctlString("machdep.cpu.brand_string"),
            memory: process.physicalMemory,
            serialNumber: serialNumber(),
            startupDisk: nil,
            uptime: process.systemUptime,
            systemVersion: versionText,
            systemBuild: sysctlString("kern.osversion")
        )
    }

    private static func serialNumber() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "IOPlatformSerialNumber" as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? String
    }

    /// The marketing name from `system_profiler SPHardwareDataType -json` (`machine_name`).
    private func marketingName() async -> String? {
        let tool = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        guard let result = try? await processRunner.run(ProcessRequest(executable: tool, arguments: ["SPHardwareDataType", "-json"], timeout: .seconds(10))),
              result.succeeded,
              let object = try? JSONSerialization.jsonObject(with: result.standardOutput) as? [String: Any],
              let hardware = (object["SPHardwareDataType"] as? [[String: Any]])?.first else { return nil }
        return hardware["machine_name"] as? String
    }
}
