import AppKit
import CryptoKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerPreview
import ExplorerSearch
import ExplorerSystem
import Foundation
import QuickLookThumbnailing
import Synchronization
import UniformTypeIdentifiers

// Live implementations of the service protocols over the service packages.

// MARK: - File system

nonisolated extension DirectoryLister: FolderListing {}

/// ``FolderWatching`` over the app's one `DirectoryWatchHub` (TABS-G11).
public nonisolated final class DirectoryWatchHubAdapter: FolderWatching {
    /// The hub (shared with the app's `WorkspaceVolumeObserver`).
    public let hub: DirectoryWatchHub
    private let identities = Mutex<[UUID: DirectoryWatchHub.IdentityWatch]>([:])
    private let contents = Mutex<[UUID: DirectoryWatchHub.ContentWatch]>([:])

    /// An adapter over `hub`.
    public init(hub: DirectoryWatchHub) {
        self.hub = hub
    }

    public func watchIdentity(of folder: URL) async -> FolderIdentitySubscription {
        let watch = await hub.watchIdentity(of: folder)
        // The events are mapped while the subscriber pulls them: no forwarding task per
        // subscription (every restored background tab of a visible window holds one, TABS-G16).
        let source = IdentityEventSource(watch.events.makeAsyncIterator())
        let stream = AsyncStream<FolderIdentityEvent>(unfolding: { await source.next().map(Self.map) })
        let subscription = FolderIdentitySubscription(folder: watch.folder, events: stream)
        identities.withLock { $0[subscription.id] = watch }
        return subscription
    }

    public func revalidate(_ subscription: FolderIdentitySubscription) async -> FolderIdentityEvent? {
        guard let watch = identities.withLock({ $0[subscription.id] }) else { return nil }
        await hub.activate(watch)
        return await hub.revalidate(watch).map(Self.map)
    }

    public func release(_ subscription: FolderIdentitySubscription) async {
        guard let watch = identities.withLock({ $0.removeValue(forKey: subscription.id) }) else { return }
        await hub.release(watch)
    }

    public func watchContents(of folder: URL, tier: FolderWatchTier) async -> FolderContentSubscription {
        await watchContents(of: folder, tier: tier, since: nil)
    }

    public func watchContents(of folder: URL, tier: FolderWatchTier, since eventID: UInt64?) async -> FolderContentSubscription {
        let watch = await hub.watchContents(of: folder, tier: tier == .foreground ? .foreground : .warm, since: eventID)
        let subscription = FolderContentSubscription(folder: watch.folder, changes: watch.changes)
        contents.withLock { $0[subscription.id] = watch }
        return subscription
    }

    public func setTier(_ tier: FolderWatchTier, for subscription: FolderContentSubscription) async {
        guard let watch = contents.withLock({ $0[subscription.id] }) else { return }
        await hub.setTier(tier == .foreground ? .foreground : .warm, for: watch)
    }

    public func release(_ subscription: FolderContentSubscription) async {
        guard let watch = contents.withLock({ $0.removeValue(forKey: subscription.id) }) else { return }
        await hub.release(watch)
    }

    public func volumeWillUnmount(_ mountPoint: URL) async {
        await hub.volumeWillUnmount(mountPoint)
    }

    /// The hub's events of one subscription, pulled by its single consumer (`AsyncStream`
    /// calls the unfolding closure for one `next()` at a time).
    private nonisolated final class IdentityEventSource: @unchecked Sendable {
        // @unchecked: the iterator is advanced only by the stream's unfolding closure, which
        // AsyncStream never runs concurrently with itself.
        private var iterator: AsyncStream<DirectoryWatchHub.IdentityEvent>.Iterator

        init(_ iterator: AsyncStream<DirectoryWatchHub.IdentityEvent>.Iterator) {
            self.iterator = iterator
        }

        func next() async -> DirectoryWatchHub.IdentityEvent? {
            await iterator.next()
        }
    }

    static func map(_ event: DirectoryWatchHub.IdentityEvent) -> FolderIdentityEvent {
        switch event {
        case .renamed(let url): .renamed(url)
        case .deleted: .deleted
        case .volumeUnmounted: .volumeUnmounted
        }
    }
}

/// ``LinkResolving`` over ExplorerFileSystem's `LinkResolver`, run on the metadata lane.
public nonisolated struct LiveLinkResolver: LinkResolving {
    /// The resolver.
    public let resolver: ExplorerFileSystem.LinkResolver
    /// The scheduler whose metadata lane runs the blocking calls.
    public let scheduler: IOScheduler

    /// A resolver.
    public init(resolver: ExplorerFileSystem.LinkResolver = ExplorerFileSystem.LinkResolver(), scheduler: IOScheduler = .shared) {
        self.resolver = resolver
        self.scheduler = scheduler
    }

    public func openAction(for item: FileItem) async -> ExplorerFileSystem.LinkResolver.OpenAction {
        let resolver = resolver
        return (try? await scheduler.run(.metadata, for: item.url) { resolver.openAction(for: item) }) ?? .broken(rawTarget: nil)
    }

    public func resolveAliasForOpening(at url: URL, allowsMounting: Bool) async throws -> URL {
        let resolver = resolver
        return try await scheduler.run(.metadata, for: url) { try resolver.resolveAliasForOpening(at: url, allowsMounting: allowsMounting) }
    }
}

/// ``CloudRootProviding`` over ExplorerSystem's `CloudProviderDetector`.
public nonisolated struct LiveCloudRoots: CloudRootProviding {
    /// The detector.
    public let detector: CloudProviderDetector
    /// The scheduler whose metadata lane runs the blocking calls.
    public let scheduler: IOScheduler

    /// Cloud roots of the user's home folder.
    public init(homeDirectory: URL, scheduler: IOScheduler = .shared) {
        detector = CloudProviderDetector(homeDirectory: homeDirectory)
        self.scheduler = scheduler
    }

    public func cloudRoots() async -> [Location.VolumeSnapshot.CloudRoot] {
        let detector = detector
        return (try? await scheduler.run(.metadata) { detector.providers().map(\.cloudRoot) }) ?? []
    }

    public func iCloudDriveFolder() async -> URL? {
        let detector = detector
        let url = detector.iCloudDriveURL
        let exists = (try? await scheduler.run(.metadata) {
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue // lint:allow cloud root probe runs on the IOScheduler metadata lane
        }) ?? false
        return exists ? url : nil
    }

    public func iCloudSyncedHomeFolders() async -> [URL] {
        let detector = detector
        let synced = (try? await scheduler.run(.metadata) { detector.probeSyncedHomeFolders() }) ?? []
        return ICloudHomeFolder.allCases.filter(synced.contains).map(detector.url(of:))
    }
}

// MARK: - Volumes and network

nonisolated extension VolumeMonitor: VolumeEventSource {}

/// ``NetworkMounting`` over ExplorerSystem's `NetworkMounter`. An address with a user signs in with
/// the password saved for it, wherever the address comes from: the server list, a reconnect or the
/// address bar (SRV-011).
public nonisolated struct LiveNetworkMounter: NetworkMounting {
    /// The mounter.
    public let mounter: NetworkMounter
    private let passwords: ServerPasswords?

    /// A mounter; without `passwords` the system's keychain and dialog sign in.
    public init(mounter: NetworkMounter, passwords: ServerPasswords? = nil) {
        self.mounter = mounter
        self.passwords = passwords
    }

    public func mount(_ url: URL) async throws -> URL {
        try await result(of: url, usingDifferentCredentials: false).mountPoint
    }

    public func mount(_ url: URL, usingDifferentCredentials: Bool) async throws -> URL {
        try await result(of: url, usingDifferentCredentials: usingDifferentCredentials).mountPoint
    }

    public func connect(to url: URL, usingDifferentCredentials: Bool) async throws -> MountedAddress {
        let result = try await result(of: url, usingDifferentCredentials: usingDifferentCredentials)
        return MountedAddress(mountPoint: result.mountPoint, folder: result.navigationURL, refusedPassword: result.refusedPassword)
    }

    private func result(of url: URL, usingDifferentCredentials: Bool) async throws -> NetworkMountResult {
        if usingDifferentCredentials { return try await mounter.mount(url.absoluteString, mode: .forceUI) }
        return try await mounter.mount(url.absoluteString, password: passwords?.password(forAddress: url))
    }
}

// MARK: - Operations

nonisolated extension FileOperationEngine: FileOperationRunning {}

/// ``UndoExecuting`` over ExplorerOperations' `UndoExecutor`.
public nonisolated struct LiveUndoExecutor: UndoExecuting {
    /// The executor.
    public let executor: UndoExecutor

    /// An executor over the engine's services.
    public init(services: OperationServices) {
        executor = UndoExecutor(services: services)
    }

    public func validate(_ record: UndoRecord) async -> UndoRecord.Validation {
        await executor.validate(record)
    }

    public func job(for record: UndoRecord, onlyItems: [Int]?) -> any OperationJob {
        executor.job(for: record, onlyItems: onlyItems)
    }
}

// MARK: - Apps, sounds, system

nonisolated extension ApplicationService: ApplicationOpening {}
nonisolated extension SystemShortcutService: SystemShortcutProviding {}
nonisolated extension PermissionsService: PrivacyServicing {}

/// ``UISoundPlaying`` over ExplorerSystem's `UISoundPlayer` and the system alert sound.
public nonisolated struct LiveSoundPlayer: UISoundPlaying {
    /// The player.
    public let player: UISoundPlayer

    /// A player.
    public init(player: UISoundPlayer = UISoundPlayer()) {
        self.player = player
    }

    public func playNavigationClick(enabled: Bool, sound: NavigationClickSound) -> Bool {
        player.playNavigationClick(enabled: enabled, sound: sound)
    }

    public func playTrashSound(_ sound: TrashSound, enabled: Bool) -> Bool {
        player.playTrashSound(sound, enabled: enabled)
    }

    public func beep() {
        Task { @MainActor in NSSound.beep() } // lint:allow the UISoundPlaying beep behind UserFeedback
    }
}

/// ``ScreenReaderStatusProviding`` over `NSWorkspace.isVoiceOverEnabled` (observed by KVO).
public final class WorkspaceScreenReaderStatus: ScreenReaderStatusProviding {
    private var observation: NSKeyValueObservation?
    public var onChange: (() -> Void)?
    public private(set) var isVoiceOverRunning: Bool

    /// Starts observing.
    public init() {
        isVoiceOverRunning = NSWorkspace.shared.isVoiceOverEnabled
        observation = Self.observe { [weak self] value in
            Task { @MainActor in
                self?.isVoiceOverRunning = value
                self?.onChange?()
            }
        }
    }

    /// Builds the KVO handler in a nonisolated context: KVO calls it on any thread.
    private nonisolated static func observe(_ handler: @escaping @Sendable (Bool) -> Void) -> NSKeyValueObservation {
        NSWorkspace.shared.observe(\.isVoiceOverEnabled, options: [.new]) { @Sendable _, change in
            handler(change.newValue ?? false)
        }
    }
}

// MARK: - Search and metadata

nonisolated extension SearchEngine: SearchRunning {
    public func matcher(for request: SearchRequest, settings: SearchSettings, query: SearchQuery?) -> SearchMatcher {
        matcher(for: request, settings: settings, query: query, matchesContents: nil)
    }
}

nonisolated extension MetadataProvider: MetadataLoading {}

// MARK: - Quick Look

/// ``QuickLookFilePreparing`` for the app: archive entries through ExplorerFileSystem's
/// `ArchiveReader`, clones and thumbnails in `…/MacExplorer/QuickLook/<session-uuid>/`.
public nonisolated final class LiveQuickLookFiles: QuickLookFilePreparing {
    /// The session folder `<temporary>/MacExplorer/QuickLook/<session-uuid>`.
    public let sessionFolder: URL
    private let rootFolder: URL
    private let archives: ArchiveReader
    private let fileSystem: any FileSystemAccess
    private let queue = DispatchQueue(label: "de.macexplorer.model.quicklook")

    /// - Parameters:
    ///   - temporaryDirectory: the base temporary folder (tests inject their own).
    ///   - archives: the archive reader for entries.
    ///   - fileSystem: reads the quarantine attribute.
    public init(temporaryDirectory: URL, archives: ArchiveReader, fileSystem: any FileSystemAccess) {
        rootFolder = temporaryDirectory.appending(components: "MacExplorer", "QuickLook", directoryHint: .isDirectory)
        sessionFolder = rootFolder.appending(component: UUID().uuidString, directoryHint: .isDirectory) // posix-name: a generated UUID folder
        self.archives = archives
        self.fileSystem = fileSystem
    }

    /// Extracts one entry into `<session>/<archive-hash>/<entry path>` (MAC-G008): read-only,
    /// with the archive's quarantine; the session folder goes when the panel closes and at quit,
    /// older session folders at launch.
    public func extractArchiveEntry(_ entryPath: String, of archive: URL) async throws -> URL {
        try await extractArchiveEntry(entryPath, of: archive, password: nil)
    }

    /// The same with the password of an encrypted entry (DEV-085).
    public func extractArchiveEntry(_ entryPath: String, of archive: URL, password: ArchivePassword?) async throws -> URL {
        let components = entryPath.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        guard !components.isEmpty else { throw ExplorerError(.notFound, url: archive) }
        let folder = sessionFolder.appending(component: Self.folderName(for: archive), directoryHint: .isDirectory) // posix-name: a generated folder name
        let target = components.reduce(folder) { $0.appending(component: $1) } // posix-name: archive entry components
        try await run {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) // lint:allow Quick Look archive folder of the live adapter
            // A copy extracted before is read-only; it is replaced by a fresh one.
            if FileManager.default.fileExists(atPath: target.path) { // lint:allow Quick Look archive folder of the live adapter
                try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path) // lint:allow Quick Look archive folder of the live adapter
            }
        }
        let quarantine = await archives.quarantineValue(of: archive)
        _ = try await archives.extract(archive, to: folder,
                                       options: ArchiveExtractionOptions(entries: [components.joined(separator: "/")], password: password,
                                                                         quarantineValue: quarantine, replacesExistingItems: true)) { _ in }
        try await run {
            guard FileManager.default.fileExists(atPath: target.path) else { throw ExplorerError(.notFound, url: archive) } // lint:allow Quick Look archive folder of the live adapter
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory), !isDirectory.boolValue { // lint:allow Quick Look archive folder of the live adapter
                try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: target.path) // lint:allow Quick Look archive folder of the live adapter
            }
        }
        return target
    }

    /// The folder of an archive's entries inside the session folder: a short stable hash of the
    /// archive's path.
    nonisolated static func folderName(for archive: URL) -> String {
        let digest = SHA256.hash(data: Data(Location.canonicalPath(archive.modelPath).utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    public func cloneForPreview(_ url: URL) async throws -> URL {
        let folder = sessionFolder.appending(component: UUID().uuidString, directoryHint: .isDirectory) // posix-name: a generated UUID folder
        return try await run {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) // lint:allow Quick Look preview folder of the live adapter
            let target = folder.appending(component: url.lastPathComponent) // posix-name: the file’s POSIX name
            let status = copyfile(url.path, target.path, nil, copyfile_flags_t(COPYFILE_ALL | COPYFILE_CLONE | COPYFILE_RECURSIVE))
            guard status == 0 else { throw ExplorerError.posix(errno, url: url) }
            return target
        }
    }

    public func thumbnailFile(for url: URL, title: String) async -> URL? {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 512, height: 512), scale: 2, representationTypes: .thumbnail)
        guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        let image = representation.cgImage
        let folder = sessionFolder.appending(component: UUID().uuidString, directoryHint: .isDirectory) // posix-name: a generated UUID folder
        return try? await run {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) // lint:allow Quick Look preview folder of the live adapter
            let target = folder.appending(component: FileNameCodec.posix(fromDisplay: title) + ".png")
            guard let destination = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                throw ExplorerError(.writeFailed, url: target)
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw ExplorerError(.writeFailed, url: target) }
            return target
        }
    }

    public func blockedWebFilePlaceholder(for url: URL, text: String) async -> URL? {
        let typeIdentifier = UTType(filenameExtension: url.pathExtension)?.identifier ?? UTType.data.identifier
        let target = sessionFolder.appending(components: "Placeholders", "\(typeIdentifier).png") // posix-name: a generated name from the type identifier
        let png: Data? = await MainActor.run {
            let icon = NSWorkspace.shared.icon(for: UTType(typeIdentifier) ?? .data)
            let size = NSSize(width: 512, height: 384)
            let image = NSImage(size: size, flipped: false) { rect in
                NSColor.windowBackgroundColor.setFill()
                rect.fill()
                icon.draw(in: NSRect(x: (rect.width - 192) / 2, y: 150, width: 192, height: 192))
                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .center
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph,
                ]
                (text as NSString).draw(in: NSRect(x: 24, y: 60, width: rect.width - 48, height: 60), withAttributes: attributes)
                return true
            }
            guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
            return bitmap.representation(using: .png, properties: [:])
        }
        guard let png else { return nil }
        return try? await run {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true) // lint:allow Quick Look placeholder folder of the live adapter
            try png.write(to: target, options: .atomic)
            return target
        }
    }

    public func isBlockedWebFile(_ url: URL) async -> Bool {
        guard QuickLookItemResolver.isWebFileType(url) else { return false }
        return (try? await fileSystem.extendedAttribute("com.apple.quarantine", of: url)) != nil
    }

    public func removeTemporaryFiles(olderThan age: TimeInterval?) async {
        let root = rootFolder
        let session = sessionFolder
        _ = try? await run {
            let manager = FileManager.default // lint:allow cleanup of the Quick Look temporary folders
            if let age {
                let limit = Date().addingTimeInterval(-age)
                let folders = (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] // lint:allow cleanup of the Quick Look temporary folders
                for folder in folders {
                    let modified = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast // lint:allow cleanup of the Quick Look temporary folders
                    if modified < limit, folder.lastPathComponent != session.lastPathComponent { try? manager.removeItem(at: folder) }
                }
            } else {
                try? manager.removeItem(at: session)
            }
            return true
        }
    }

    private func run<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try body() }) }
        }
    }
}

// MARK: - Folder facts

/// ``FolderAccessChecking`` with `faccessat` on the metadata lane.
public nonisolated struct LiveFolderAccess: FolderAccessChecking {
    /// The scheduler.
    public let scheduler: IOScheduler

    /// A checker.
    public init(scheduler: IOScheduler = .shared) {
        self.scheduler = scheduler
    }

    public func accessClass(of folder: URL) async -> FolderAccessClass? {
        let path = folder.modelPath
        return try? await scheduler.run(.metadata, for: folder) { try FolderAccessClass.classify(folderAtPath: path) }
    }
}

nonisolated extension FileSystemService: ItemDetailsLoading {
    public func details(of item: FileItem, keys: ItemDetailKeys) async throws -> ItemDetails {
        try await details(of: item, keys: keys, forcesLocalOnlyKeys: false)
    }
}

/// ``CloudStatusProviding`` over ExplorerSystem's `CloudStatusService` and `CloudUploadMonitor`.
public nonisolated struct LiveCloudStatus: CloudStatusProviding {
    /// The status service.
    public let service: CloudStatusService
    /// The upload monitor.
    public let monitor: CloudUploadMonitor

    /// Cloud facts of the user's home folder.
    public init(service: CloudStatusService, monitor: CloudUploadMonitor) {
        self.service = service
        self.monitor = monitor
    }

    public func providerName(for url: URL) async -> String? {
        service.provider(for: url)?.displayName
    }

    public func isSyncPaused(for url: URL) async -> Bool {
        await service.state(of: url)?.isSyncPaused ?? false
    }

    public func uploadEvents() -> AsyncStream<CloudUploadEvent> { monitor.events() }

    public func watchUploads(of items: [URL], job: UUID) async {
        _ = await monitor.watch(items, job: job)
    }

    public func stopWatchingUploads(job: UUID) async {
        await monitor.stop(job)
    }

    public func syncState(of folder: URL) async -> CloudItemState? {
        await service.state(of: folder)
    }

    public func requestDownload(of url: URL) async throws(ExplorerError) {
        let result: Result<Void, ExplorerError> = await withCheckedContinuation { continuation in
            // A blocking file-coordination call: on a private queue, never the cooperative pool.
            DispatchQueue(label: "de.macexplorer.model.cloudDownload").async {
                do {
                    try FileManager.default.startDownloadingUbiquitousItem(at: url) // lint:allow the live cloud adapter
                    continuation.resume(returning: .success(()))
                } catch {
                    continuation.resume(returning: .failure(ExplorerError(error, url: url)))
                }
            }
        }
        try result.get()
    }

    public func sharing(of items: [URL]) async -> [URL: CloudSharingInfo] {
        let states = await service.states(of: items)
        var result: [URL: CloudSharingInfo] = [:]
        for (url, state) in states {
            if let sharing = state.sharing { result[url] = sharing }
        }
        return result
    }
}

/// The app's thumbnail service drops a refreshed folder's thumbnails (VIEW-203).
extension ThumbnailService: ThumbnailInvalidating {}
