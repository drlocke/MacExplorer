import ExplorerCore
import Foundation

/// Which volumes a listing includes (DEV-005, DEV-006).
public struct VolumeListingOptions: Sendable, Hashable {
    /// `navigation.thisMac.showAllVolumes`: also list helper, Time Machine and `nobrowse` mounts.
    public var showsAllVolumes: Bool
    /// `view.hideEmptyDrives`: when `false`, disks without a mounted file system are listed.
    public var hidesEmptyDrives: Bool

    public init(showsAllVolumes: Bool = false, hidesEmptyDrives: Bool = true) {
        self.showsAllVolumes = showsAllVolumes
        self.hidesEmptyDrives = hidesEmptyDrives
    }

    /// The options of the current settings.
    public init(settings: AppSettings) {
        self.init(showsAllVolumes: settings.navigation.thisMacShowAllVolumes, hidesEmptyDrives: settings.view.hideEmptyDrives)
    }
}

/// The user-relevant volumes and the unmounted disks (This Mac, PANE-007, DEV-001).
public struct VolumeList: Sendable, Hashable {
    /// Mounted volumes: the startup volume first, then by name (natural order).
    public var volumes: [VolumeRecord]
    /// Disks without a mounted file system (only when `view.hideEmptyDrives` is off).
    public var unmountedDisks: [UnmountedDisk]

    public init(volumes: [VolumeRecord] = [], unmountedDisks: [UnmountedDisk] = []) {
        self.volumes = volumes
        self.unmountedDisks = unmountedDisks
    }

    /// The startup volume.
    public var startupVolume: VolumeRecord? { volumes.first(where: \.isStartupVolume) }

    /// Local volumes (This Mac ▸ Devices and drives).
    public var localVolumes: [VolumeRecord] { volumes.filter { !$0.isNetworkVolume } }

    /// Mounted network volumes (This Mac ▸ Network locations).
    public var networkVolumes: [VolumeRecord] { volumes.filter(\.isNetworkVolume) }

    /// Removable and ejectable volumes, which also appear as top-level navigation-pane nodes
    /// (DEV-009, `navigation.pane.removableDrivesAtTopLevel`).
    public var topLevelVolumes: [VolumeRecord] { volumes.filter { !$0.isStartupVolume && $0.capabilities.isEjectable } }

    /// The volume with an identifier.
    public func volume(id: VolumeID) -> VolumeRecord? { volumes.first { $0.id == id } }

    /// The volume mounted exactly at `mountPoint`.
    public func volume(mountedAt mountPoint: URL) -> VolumeRecord? {
        let path = DeviceSupport.normalizedPath(mountPoint)
        return volumes.first { DeviceSupport.normalizedPath($0.mountPoint) == path }
    }

    /// The listed volume that contains `url` (the longest mount point that prefixes it).
    public func volume(containing url: URL) -> VolumeRecord? {
        let path = DeviceSupport.normalizedPath(url)
        return volumes
            .filter { DeviceSupport.isPath(path, inside: DeviceSupport.normalizedPath($0.mountPoint)) }
            .max { $0.mountPoint.path.count < $1.mountPoint.path.count }
    }

    /// The mounted shares for Core's network path mapping (DEV-050, NAV-049).
    public var mountedShares: [NetworkPathParser.MountedShare] {
        volumes.compactMap { volume in
            guard volume.isNetworkVolume, let url = volume.remountURL else { return nil }
            return NetworkPathParser.MountedShare(mountPoint: volume.mountPoint, remountURL: url)
        }
    }

    /// The volumes as Core's ``Location/VolumeSnapshot`` (parent rules, breadcrumbs, NAV-002).
    public func snapshot(cloudRoots: [Location.VolumeSnapshot.CloudRoot] = [], homeDirectory: String,
                         naming: VolumeNaming.Options = VolumeNaming.Options()) -> Location.VolumeSnapshot {
        Location.VolumeSnapshot(
            volumes: volumes.map { $0.snapshotVolume(displayName: VolumeNaming.displayName(for: $0, options: naming)) },
            cloudRoots: cloudRoots, homeDirectory: homeDirectory
        )
    }

    /// The display order: the startup volume first, then by name.
    static func sorted(_ volumes: [VolumeRecord]) -> [VolumeRecord] {
        volumes.sorted { lhs, rhs in
            if lhs.isStartupVolume != rhs.isStartupVolume { return lhs.isStartupVolume }
            let left = VolumeNaming.displayName(for: lhs)
            let right = VolumeNaming.displayName(for: rhs)
            let order = left.localizedStandardCompare(right)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.mountPoint.path < rhs.mountPoint.path
        }
    }
}

/// A change reported by ``VolumeService/changes()``.
public enum VolumeServiceChange: Sendable, Hashable {
    /// Records were completed or refreshed in the background (network volume details, a rename).
    case recordsUpdated
}

/// Mounted volumes and their records (DEV-003, DEV-005, DEV-006, DEV-011, DEV-012, DEV-016,
/// DEV-027, DEV-040, DEV-054, DEV-171, PANE-007, VIEW-113, VIEWS-G260, VIEWS-G264).
///
/// The list comes from kernel-cached data (`getfsstat(MNT_NOWAIT)`) and DiskArbitration
/// descriptions; each mount's resource values are read once per mount instance and cached, so an
/// idle volume receives no calls after the initial load. Network volumes are listed from the
/// mount table without touching the server; their details are read in the background with a
/// timeout, one call in flight per volume, and a dead server never blocks the list.
public actor VolumeService {
    /// Everything the service talks to; production defaults, tests inject fakes.
    public struct Dependencies: Sendable {
        /// The kernel mount table.
        public var mountTable: any MountTableReading
        /// DiskArbitration descriptions and requests.
        public var diskArbitration: any DiskArbitrationProviding
        /// Volume resource values.
        public var resourceReader: any VolumeResourceReading
        /// IORegistry medium types and physical disks.
        public var mediaProbe: any IOMediaProbing
        /// One-time reads at volume roots (`DCIM`).
        public var rootProbe: any VolumeRootProbing
        /// Runs `diskutil` and `mdutil`.
        public var processRunner: any ProcessRunning
        /// The privileged helper (`nil`: administrator actions fail).
        public var administrator: (any AdministratorCommandRunning)?
        /// The locked encrypted APFS volumes (`diskutil apfs list -plist`); `nil` skips the lookup.
        public var encryption: VolumeEncryptionService?
        /// Time limit for reading a local volume's details.
        public var localReadTimeout: Duration
        /// Time limit for reading a network volume's details.
        public var networkReadTimeout: Duration
        /// Time limit of the background retry after a local volume did not answer within
        /// ``localReadTimeout`` (a disk spinning up).
        public var localRetryTimeout: Duration

        public init(
            mountTable: any MountTableReading = SystemMountTable(),
            diskArbitration: any DiskArbitrationProviding,
            resourceReader: any VolumeResourceReading = SystemVolumeResourceReader(),
            mediaProbe: any IOMediaProbing = IOMediaRegistry(),
            rootProbe: any VolumeRootProbing = SystemVolumeRootProbe(),
            processRunner: any ProcessRunning = ProcessRunner(),
            administrator: (any AdministratorCommandRunning)? = nil,
            encryption: VolumeEncryptionService? = nil,
            localReadTimeout: Duration = .seconds(3),
            networkReadTimeout: Duration = .seconds(5),
            localRetryTimeout: Duration = .seconds(30)
        ) {
            self.mountTable = mountTable
            self.diskArbitration = diskArbitration
            self.resourceReader = resourceReader
            self.mediaProbe = mediaProbe
            self.rootProbe = rootProbe
            self.processRunner = processRunner
            self.administrator = administrator
            self.encryption = encryption
            self.localReadTimeout = localReadTimeout
            self.networkReadTimeout = networkReadTimeout
            self.localRetryTimeout = localRetryTimeout
        }
    }

    /// A cached record of one mount instance.
    private struct CachedRecord {
        var mount: MountEntry
        var record: VolumeRecord
        /// All details were read (network volumes start incomplete).
        var isComplete: Bool
    }

    private let dependencies: Dependencies
    private let listingQueue = DeviceWorkQueue(label: "de.macexplorer.system.volumes")
    private var volumeQueues: [String: DeviceWorkQueue] = [:]
    private var cache: [String: CachedRecord] = [:]
    private var enrichmentInFlight: Set<String> = []
    private var enrichmentAttempted: Set<String> = []
    /// First reads in progress, so concurrent listings read a mount only once.
    private var loading: [String: Task<VolumeRecord, Never>] = [:]
    private let hub = DeviceEventHub<VolumeServiceChange>()

    public init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    /// Background record updates (network details, renames).
    public nonisolated func changes() -> AsyncStream<VolumeServiceChange> { hub.subscribe() }

    // MARK: Listing

    /// The user-relevant volumes (and, when `hidesEmptyDrives` is off, the unmounted disks).
    public func volumes(options: VolumeListingOptions = VolumeListingOptions()) async -> VolumeList {
        let table = dependencies.mountTable
        let mounts = await listingQueue.perform { table.mounts() }
        let listed = mounts.filter { VolumeFilter.isListed($0, showsAllVolumes: options.showsAllVolumes) }
        // New mounts are read in parallel, each on its own queue, so one slow disk does not
        // delay the others.
        let records = await withTaskGroup(of: VolumeRecord.self, returning: [VolumeRecord].self) { group in
            for mount in listed {
                group.addTask { await self.record(for: mount, allMounts: mounts) }
            }
            var records: [VolumeRecord] = []
            for await record in group { records.append(record) }
            return records
        }
        pruneCache(keeping: mounts)
        var list = VolumeList(volumes: VolumeList.sorted(records))
        if !options.hidesEmptyDrives {
            list.unmountedDisks = await unmountedDisks(mounts: mounts)
        }
        return list
    }

    /// The record of the volume mounted at `mountPoint`, listed or not.
    public func volume(mountedAt mountPoint: URL) async -> VolumeRecord? {
        let table = dependencies.mountTable
        let mounts = await listingQueue.perform { table.mounts() }
        let path = DeviceSupport.normalizedPath(mountPoint)
        guard let mount = mounts.first(where: { DeviceSupport.normalizedPath($0.mountPoint) == path }) else { return nil }
        return await record(for: mount, allMounts: mounts)
    }

    /// The volume that holds `url`: the mount with the longest mount point that prefixes the
    /// path (items in the home folder belong to the startup volume). Never stats `url`.
    public func volume(containing url: URL) async -> VolumeRecord? {
        let table = dependencies.mountTable
        let mounts = await listingQueue.perform { table.mounts() }
        let path = DeviceSupport.normalizedPath(url)
        let candidates = mounts.filter { mount in
            VolumeFilter.exclusion(for: mount) != .automounter && VolumeFilter.exclusion(for: mount) != .pseudoFileSystem
                && DeviceSupport.isPath(path, inside: mount.mountPoint)
        }
        // The Data volume is firmlinked into "/": its items report the startup volume.
        let preferred = candidates.filter { !$0.isRootDataVolume && $0.mountPoint != "/System/Volumes/Data" || path.hasPrefix("/System/Volumes/Data/") }
        guard let mount = (preferred.isEmpty ? candidates : preferred).max(by: { $0.mountPoint.count < $1.mountPoint.count }) else {
            return nil
        }
        return await record(for: mount, allMounts: mounts)
    }

    /// Forgets the cached record of a mount (after a rename or when its details changed), so the
    /// next listing reads it again.
    public func invalidate(mountPoint: URL) {
        let path = DeviceSupport.normalizedPath(mountPoint)
        for (key, cached) in cache where DeviceSupport.normalizedPath(cached.mount.mountPoint) == path {
            cache.removeValue(forKey: key)
            enrichmentAttempted.remove(key)
        }
    }

    /// Forgets every cached record.
    public func invalidateAll() {
        cache.removeAll()
        enrichmentAttempted.removeAll()
    }

    /// The disks without a mounted file system (DEV-005, DEV-011, DEV-024).
    public func unmountedDisks() async -> [UnmountedDisk] {
        let table = dependencies.mountTable
        let mounts = await listingQueue.perform { table.mounts() }
        return await unmountedDisks(mounts: mounts)
    }

    private func unmountedDisks(mounts: [MountEntry]) async -> [UnmountedDisk] {
        let arbitration = dependencies.diskArbitration
        let probe = dependencies.mediaProbe
        let locked = await dependencies.encryption?.lockedVolumeUUIDs() ?? []
        let mountedNames = Set(mounts.compactMap(\.bsdName))
        return await listingQueue.perform {
            let disks = arbitration.allDisks()
            return VolumeRecordBuilder.unmountedDisks(disks, mountedBSDNames: mountedNames,
                                                      physicalWholeDisk: { probe.physicalWholeDisk(bsdName: $0) },
                                                      lockedVolumeUUIDs: locked)
        }
    }

    // MARK: Records

    private static func cacheKey(_ mount: MountEntry) -> String {
        "\(mount.mountPoint)|\(mount.fileSystemID.map(String.init).joined(separator: ","))|\(mount.mountedFrom)"
    }

    private func queue(forMountPoint path: String) -> DeviceWorkQueue {
        if let queue = volumeQueues[path] { return queue }
        let queue = DeviceWorkQueue(label: "de.macexplorer.system.volume.\(volumeQueues.count)")
        volumeQueues[path] = queue
        return queue
    }

    private func pruneCache(keeping mounts: [MountEntry]) {
        let keys = Set(mounts.map(Self.cacheKey))
        for key in cache.keys where !keys.contains(key) {
            cache.removeValue(forKey: key)
            enrichmentAttempted.remove(key)
        }
        let paths = Set(mounts.map(\.mountPoint))
        for path in volumeQueues.keys where !paths.contains(path) && !enrichmentInFlight.contains(where: { $0.hasPrefix(path + "|") }) {
            volumeQueues.removeValue(forKey: path)
        }
    }

    private func record(for mount: MountEntry, allMounts: [MountEntry]) async -> VolumeRecord {
        let key = Self.cacheKey(mount)
        if let cached = cache[key] {
            // The capacity of the mount table is refreshed on every listing (no extra I/O).
            var record = cached.record
            if mount.totalBlocks > 0 { record.capacity = VolumeCapacity(total: mount.totalBytes, available: mount.availableBytes) }
            return record
        }
        if !mount.isLocal {
            // Network volumes are listed from the mount table at once; their details follow.
            let record = VolumeRecordBuilder.record(.init(mount: mount))
            cache[key] = CachedRecord(mount: mount, record: record, isComplete: false)
            scheduleEnrichment(of: mount, key: key, allMounts: allMounts, timeout: dependencies.networkReadTimeout)
            return record
        }
        if let task = loading[key] { return await task.value }
        let task = Task { await self.loadLocalRecord(mount, key: key, allMounts: allMounts) }
        loading[key] = task
        let record = await task.value
        loading[key] = nil
        return record
    }

    /// The first read of a local mount (details within ``Dependencies/localReadTimeout``,
    /// otherwise the mount-table record, completed in the background).
    private func loadLocalRecord(_ mount: MountEntry, key: String, allMounts: [MountEntry]) async -> VolumeRecord {
        let loader = inputLoader(for: mount, allMounts: allMounts)
        do {
            let inputs = try await queue(forMountPoint: mount.mountPoint).run(timeout: dependencies.localReadTimeout, loader)
            let record = VolumeRecordBuilder.record(inputs)
            cache[key] = CachedRecord(mount: mount, record: record, isComplete: true)
            return record
        } catch {
            // A disk that is slow to answer (spinning up) is listed from the mount table and
            // completed in the background.
            Log.system.info("Reading the details of the volume at \(mount.mountPoint, privacy: .private) took too long: \(ExplorerError.logDescription(of: error), privacy: .public)")
            let record = VolumeRecordBuilder.record(.init(mount: mount))
            cache[key] = CachedRecord(mount: mount, record: record, isComplete: false)
            scheduleEnrichment(of: mount, key: key, allMounts: allMounts, timeout: dependencies.localRetryTimeout)
            return record
        }
    }

    /// The work item that gathers everything about one mount; it runs on the mount's own queue.
    private func inputLoader(for mount: MountEntry, allMounts: [MountEntry]) -> @Sendable () throws -> VolumeRecordBuilder.Inputs {
        let reader = dependencies.resourceReader
        if !mount.isLocal {
            return { VolumeRecordBuilder.Inputs(mount: mount, resources: try reader.values(forVolumeAt: mount.mountPointURL)) }
        }
        let arbitration = dependencies.diskArbitration
        let probe = dependencies.mediaProbe
        let rootProbe = dependencies.rootProbe
        let dataVolume = mount.isRootFileSystem
            ? allMounts.first(where: { $0.isRootDataVolume }) ?? allMounts.first(where: { $0.mountPoint == "/System/Volumes/Data" })
            : nil
        return {
            let bsdName = VolumeRecordBuilder.volumeBSDName(of: mount)
            let disk = bsdName.flatMap { arbitration.description(bsdName: $0) } ?? arbitration.description(volumePath: mount.mountPointURL)
            let resources = try? reader.values(forVolumeAt: mount.mountPointURL)
            var inputs = VolumeRecordBuilder.Inputs(
                mount: mount, disk: disk, resources: resources,
                mediumType: bsdName.map { probe.mediumType(bsdName: $0) } ?? .unknown,
                physicalWholeDisk: bsdName.flatMap { probe.physicalWholeDisk(bsdName: $0) }
            )
            if let dataVolume {
                inputs.dataVolume = dataVolume
                inputs.dataVolumeResources = try? reader.values(forVolumeAt: dataVolume.mountPointURL)
                inputs.dataVolumeDisk = dataVolume.bsdName.flatMap { arbitration.description(bsdName: $0) }
            }
            let kind = VolumeRecordBuilder.kind(mount: mount, disk: disk, resources: resources)
            // Camera cards are flash media: a spinning disk is never woken up for the probe.
            if kind != .startup, kind != .internalDisk, kind != .network, inputs.mediumType != .rotational {
                inputs.hasDCIMFolder = rootProbe.hasDCIMFolder(at: mount.mountPointURL)
            }
            return inputs
        }
    }

    /// Completes an incomplete record in the background: once per mount instance, one call in
    /// flight per volume; a late or failed read leaves the record as it is.
    private func scheduleEnrichment(of mount: MountEntry, key: String, allMounts: [MountEntry], timeout: Duration) {
        guard !enrichmentInFlight.contains(key), !enrichmentAttempted.contains(key) else { return }
        enrichmentInFlight.insert(key)
        enrichmentAttempted.insert(key)
        let queue = queue(forMountPoint: mount.mountPoint)
        let loader = inputLoader(for: mount, allMounts: allMounts)
        Task { [weak self] in
            let inputs: VolumeRecordBuilder.Inputs?
            do {
                inputs = try await queue.run(timeout: timeout, loader)
            } catch {
                Log.system.info("Details of the volume at \(mount.mountPoint, privacy: .private) are unavailable: \(ExplorerError.logDescription(of: error), privacy: .public)")
                inputs = nil
            }
            await self?.completeEnrichment(key: key, inputs: inputs)
        }
    }

    private func completeEnrichment(key: String, inputs: VolumeRecordBuilder.Inputs?) {
        enrichmentInFlight.remove(key)
        guard let inputs, let cached = cache[key] else { return }
        cache[key] = CachedRecord(mount: cached.mount, record: VolumeRecordBuilder.record(inputs), isComplete: true)
        hub.publish(.recordsUpdated)
    }

    /// The capabilities of a volume with the startup container rule (DEV-010, DEV-017).
    public func capabilities(of volume: VolumeRecord) async -> VolumeCapabilities {
        let startup = await startupVolume()
        return VolumeCapabilities(volume, startupContainer: startup?.wholeDiskBSDName)
    }

    /// The startup volume.
    public func startupVolume() async -> VolumeRecord? {
        await volume(mountedAt: URL(fileURLWithPath: "/"))
    }

    // MARK: Mount

    /// Mounts a disk without a mounted file system (`drive.mount`, DEV-005) and returns its mount
    /// point.
    public func mount(_ disk: UnmountedDisk) async throws -> URL? {
        do {
            let url = try await dependencies.diskArbitration.mount(bsdName: disk.bsdName)
            hub.publish(.recordsUpdated)
            return url
        } catch let failure as DiskArbitrationFailure {
            throw failure.explorerError(volumeName: VolumeNaming.displayName(for: disk), url: nil)
        }
    }

    // MARK: Rename (DEV-016)

    /// Validates a proposed volume name without renaming (the rename balloon, DEV-016).
    public nonisolated func validateName(_ proposed: String, for volume: VolumeRecord) -> NameValidator.VolumeNameValidation {
        let validation = NameValidator.validateVolumeName(proposed, fileSystem: volume.fileSystemType,
                                                          isNetworkVolume: volume.isNetworkVolume, isReadOnly: volume.isReadOnly)
        if case .valid = validation, volume.kind == .optical { return .cannotRename }
        return validation
    }

    /// Renames a volume (`file.rename` on a volume, DEV-016) and returns the name written (FAT
    /// names in upper case). Order: `setResourceValues(volumeName)`, then `DADiskRename`, then
    /// `diskutil rename`; the startup volume goes through the administrator helper (DEV-204).
    public func rename(_ volume: VolumeRecord, to proposed: String) async throws -> String {
        let name: String
        switch validateName(proposed, for: volume) {
        case .valid(let valid): name = valid
        case .empty: throw ExplorerError(.invalidName, url: volume.mountPoint, itemName: proposed)
        case .tooLong: throw ExplorerError(.nameTooLong, url: volume.mountPoint, itemName: proposed)
        case .invalidCharacters: throw ExplorerError(.invalidName, url: volume.mountPoint, itemName: proposed)
        case .cannotRename: throw ExplorerError(.unsupported, url: volume.mountPoint, itemName: VolumeNaming.displayName(for: volume))
        }
        if name == volume.name { return name }
        defer {
            invalidate(mountPoint: volume.mountPoint)
            hub.publish(.recordsUpdated)
        }
        if volume.isStartupVolume {
            guard let administrator = dependencies.administrator, let bsdName = volume.bsdName else {
                throw ExplorerError(.accessDenied, url: volume.mountPoint, itemName: VolumeNaming.displayName(for: volume))
            }
            _ = try await administrator.runAsAdministrator(Self.diskutilRenameRequest(bsdName: bsdName, name: name))
                .checked(tool: "diskutil")
            return name
        }
        let reader = dependencies.resourceReader
        let mountPoint = volume.mountPoint
        do {
            try await queue(forMountPoint: mountPoint.path).run(timeout: .seconds(10)) {
                try reader.setVolumeName(name, ofVolumeAt: mountPoint)
            }
            return name
        } catch {
            Log.system.info("setResourceValues(volumeName) failed for \(mountPoint.path, privacy: .private): \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
        guard let bsdName = volume.bsdName else {
            throw ExplorerError(.unsupported, url: mountPoint, itemName: VolumeNaming.displayName(for: volume))
        }
        do {
            try await dependencies.diskArbitration.rename(bsdName: bsdName, to: name)
            return name
        } catch {
            Log.system.info("DADiskRename failed for \(bsdName, privacy: .public): \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
        let result = try await dependencies.processRunner.run(Self.diskutilRenameRequest(bsdName: bsdName, name: name))
        _ = try result.checked(tool: "diskutil")
        return name
    }

    /// `diskutil rename <disk> <name>`.
    static func diskutilRenameRequest(bsdName: String, name: String) -> ProcessRequest {
        ProcessRequest(executable: URL(fileURLWithPath: "/usr/sbin/diskutil"), arguments: ["rename", bsdName, name], timeout: .seconds(60))
    }

    // MARK: Ownership (DEV-171)

    /// Whether "Ignore ownership on this volume" is on (`MNT_IGNORE_OWNERSHIP`).
    public nonisolated func ignoresOwnership(_ volume: VolumeRecord) -> Bool { volume.ignoresOwnership }

    /// Turns "Ignore ownership on this volume" on or off through the administrator helper
    /// (`diskutil disableOwnership|enableOwnership <mount point>`, DEV-171).
    public func setIgnoresOwnership(_ ignores: Bool, on volume: VolumeRecord) async throws {
        guard volume.capabilities.canIgnoreOwnership else {
            throw ExplorerError(.unsupported, url: volume.mountPoint, itemName: VolumeNaming.displayName(for: volume))
        }
        guard let administrator = dependencies.administrator else {
            throw ExplorerError(.accessDenied, url: volume.mountPoint, itemName: VolumeNaming.displayName(for: volume))
        }
        _ = try await administrator.runAsAdministrator(Self.ownershipRequest(ignores: ignores, mountPoint: volume.mountPoint))
            .checked(tool: "diskutil")
        invalidate(mountPoint: volume.mountPoint)
        hub.publish(.recordsUpdated)
    }

    /// `diskutil disableOwnership <mount>` (ignore) or `diskutil enableOwnership <mount>`.
    static func ownershipRequest(ignores: Bool, mountPoint: URL) -> ProcessRequest {
        ProcessRequest(executable: URL(fileURLWithPath: "/usr/sbin/diskutil"),
                       arguments: [ignores ? "disableOwnership" : "enableOwnership", mountPoint.path], timeout: .seconds(60))
    }

    // MARK: APFS space (PANE-150, DEV-023)

    /// The APFS facts of a volume from `diskutil apfs list -plist`: its quota and reserve (the
    /// read-only row of Properties ▸ General), the space it uses, its roles and container.
    /// `nil` for other file systems and when the volume is not in the list.
    public func apfsVolumeInfo(of volume: VolumeRecord) async -> APFSVolumeInfo? {
        guard volume.fileSystemType.lowercased() == "apfs" else { return nil }
        let volumes: [APFSVolumeInfo]
        if let encryption = dependencies.encryption {
            guard let listed = try? await encryption.apfsVolumes() else { return nil }
            volumes = listed
        } else {
            let request = ProcessRequest(executable: VolumeEncryptionService.diskutil, arguments: ["apfs", "list", "-plist"], timeout: .seconds(30))
            guard let result = try? await dependencies.processRunner.run(request), result.succeeded else { return nil }
            volumes = APFSVolumeInfo.parse(result.standardOutput)
        }
        return APFSVolumeInfo.matching(volume, in: volumes)
    }

    // MARK: Spotlight (DEV-018)

    /// The Spotlight indexing status of a volume (`mdutil -s <mount>`), `nil` when unknown.
    public func indexingStatus(of volume: VolumeRecord) async -> SpotlightIndexingStatus? {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/mdutil"), arguments: ["-s", volume.mountPoint.path],
                                     timeout: .seconds(10))
        guard let result = try? await dependencies.processRunner.run(request) else { return nil }
        return SpotlightIndexingStatus(mdutilOutput: result.standardOutputText + result.standardErrorText)
    }
}

/// The Spotlight indexing state of a volume (`mdutil -s`, DEV-018).
public enum SpotlightIndexingStatus: String, Sendable, Hashable, CaseIterable {
    case enabled
    case disabled
    case unavailable

    /// Parses `mdutil -s` output ("Indexing enabled." / "Indexing disabled." / "Error: …").
    public init?(mdutilOutput: String) {
        let text = mdutilOutput.lowercased()
        if text.contains("indexing enabled") { self = .enabled }
        else if text.contains("indexing disabled") { self = .disabled }
        else if text.contains("indexing and searching disabled") || text.contains("unknown indexing state")
            || text.contains("error") || text.contains("no index") { self = .unavailable }
        else { return nil }
    }

    /// The Properties text ("Indexing enabled").
    public var localizedDescription: String {
        switch self {
        case .enabled: loc("volume.spotlight.enabled")
        case .disabled: loc("volume.spotlight.disabled")
        case .unavailable: loc("volume.spotlight.unavailable")
        }
    }
}
