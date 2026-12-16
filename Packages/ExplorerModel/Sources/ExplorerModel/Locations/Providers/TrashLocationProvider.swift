import ExplorerCore
import ExplorerFileSystem
import ExplorerSystem
import Foundation
import Observation

/// Ledger records of a volume that is not connected (the DEVICES-G8 footer).
public nonisolated struct DisconnectedTrashVolume: Hashable, Sendable, Identifiable {
    /// The trash volume's UUID.
    public var volumeUUID: String
    /// The volume's name (the last name seen, else the UUID).
    public var volumeName: String
    /// The records of the items on it (the read-only list behind [Show]).
    public var records: [TrashRecord]

    /// A disconnected volume.
    public init(volumeUUID: String, volumeName: String, records: [TrashRecord]) {
        self.volumeUUID = volumeUUID
        self.volumeName = volumeName
        self.records = records
    }

    public var id: String { volumeUUID }

    /// "3 items on “KINGSTON” aren't shown because the drive isn't connected."
    public var note: String { TrashSnapshot.disconnectedNote(count: records.count, volumeName: volumeName) }
    /// "Connect “KINGSTON” to restore these items." (the tooltip of the disabled Restore).
    public var restoreDisabledToolTip: String { loc("trash.disconnected.connectToRestore \(volumeName)") }
}

/// The Trash of the app (PANE-012, DEV-094, DEV-103, DEV-106, DEVICES-G8): the latest scan of
/// every trash folder, whether it is empty (the navigation-pane icon), the Full Disk Access
/// card, the notes about disconnected drives and unreadable trash folders.
///
/// The model rescans when a trash folder changes, a volume mounts or unmounts, the app becomes
/// active (Full Disk Access may have been granted) and `files.trash.showOtherComputersItems`
/// changes. Scans are coalesced; the Trash location and the tree read the same state.
@Observable
public final class TrashModel {
    /// The latest scan (`nil` before the first).
    public private(set) var snapshot: TrashSnapshot?
    /// Whether no item is in any trash of a connected volume (the empty/full icon).
    public private(set) var isEmpty = true
    /// Whether a scan runs.
    public private(set) var isScanning = false
    /// Ledger records of drives that are not connected (the footer of DEVICES-G8, shown while
    /// `files.trash.showDisconnectedDriveNote` is on).
    public private(set) var disconnectedVolumes: [DisconnectedTrashVolume] = []
    /// Names of connected volumes whose trash folder cannot be read.
    public private(set) var unreadableVolumeNames: [String] = []

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private let inventory: (any TrashInventoryReading)?
    @ObservationIgnored private var tokens: [ObserverToken] = []
    @ObservationIgnored private let observers = ObserverList<Void>()
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var rescanRequested = false
    @ObservationIgnored private var debounce: Debouncer
    @ObservationIgnored private var volumeNames: [String: String] = [:]
    @ObservationIgnored private var hasScanned = false
    /// The total the user answered Not Now for (asked again only when the Trash grows beyond it).
    @ObservationIgnored private var postponedTotal: Int64?
    /// The identity of the size-limit notification (one at a time).
    @ObservationIgnored private let sizeLimitNotificationID = UUID()
    @ObservationIgnored private var isSizeLimitNoticePending = false

    init(app: AppModel, inventory: (any TrashInventoryReading)?) {
        self.app = app
        self.inventory = inventory
        debounce = Debouncer(scheduler: app.scheduler, delay: 0.2)
    }

    /// Starts observing the trash folders, volumes and settings (the app calls it once).
    func start() {
        guard tokens.isEmpty, let app else { return }
        if let inventory {
            tokens.append(.observing(making: { await inventory.changes() }) { [weak self] _ in self?.setNeedsRescan() })
        }
        tokens.append(app.addObserver { [weak self] event in
            switch event {
            case .volume(let volumeEvent):
                switch volumeEvent {
                case .mounted, .unmounted, .renamed: self?.setNeedsRescan()
                case .willUnmount, .volumesChanged, .didWake, .sessionDidBecomeActive: break
                }
            case .volumesChanged:
                self?.rememberVolumeNames()
            case .didBecomeActive, .fullDiskAccessChanged:
                self?.setNeedsRescan()
            case .settingsChanged(let keys):
                if keys.isEmpty || keys.contains(AppSettings.Keys.filesTrashShowOtherComputersItems.name)
                    || keys.contains(AppSettings.Keys.filesTrashShowDisconnectedDriveNote.name) {
                    self?.setNeedsRescan()
                }
            case .cloudRootsChanged, .memoryPressure, .historyCleared:
                break
            }
        })
        rememberVolumeNames()
        rescan()
    }

    /// Stops observing (tear-down).
    func stop() {
        for token in tokens { token.cancel() }
        tokens = []
        scanTask?.cancel()
        debounce.cancel()
    }

    private var settings: AppSettings { app?.settings ?? AppSettings() }

    /// Observes every completed scan.
    public func addObserver(_ handler: @escaping () -> Void) -> ObserverToken {
        observers.add { handler() }
    }

    /// Whether Full Disk Access is denied and the Trash cannot be listed: the Trash view shows
    /// the onboarding card instead of the items (DEV-106).
    public var needsFullDiskAccess: Bool {
        guard app?.fullDiskAccess == .denied else { return false }
        guard let snapshot else { return true }
        return snapshot.unreadableRoots.contains { $0.kind == .home } || (snapshot.items.isEmpty && !snapshot.unreadableRoots.isEmpty)
    }

    /// The items shown: the connected items plus, with `files.trash.showOtherComputersItems`,
    /// the items of other users, Macs and Windows (DEVICES-G11).
    public var items: [FileItem] {
        guard let snapshot else { return [] }
        let others = settings[AppSettings.Keys.filesTrashShowOtherComputersItems] ? snapshot.otherComputerItems : []
        return (snapshot.items + others).map(\.item)
    }

    /// The Trash item of a listed item (Restore, Original Location, Date Deleted).
    public func trashItem(for id: ItemID) -> TrashItem? {
        guard let snapshot else { return nil }
        return (snapshot.items + snapshot.otherComputerItems).first { $0.item.id == id }
    }

    /// The number of connected items (the Empty Trash confirmation, D-10).
    public var itemCount: Int { snapshot?.items.count ?? 0 }

    /// The items in the Trash per volume, in volume order (connected volumes first, then the
    /// drives that are not connected with the items their ledger records): the Trash node's
    /// tooltip (DEV-103).
    public var itemCountsByVolume: [(volumeName: String, count: Int)] {
        guard let snapshot else { return [] }
        var order: [String] = []
        var counts: [String: Int] = [:]
        for item in snapshot.items {
            let name = item.root.volumeName
            if counts[name] == nil { order.append(name) }
            counts[name, default: 0] += 1
        }
        for volume in disconnectedVolumes where !volume.records.isEmpty {
            if counts[volume.volumeName] == nil { order.append(volume.volumeName) }
            counts[volume.volumeName, default: 0] += volume.records.count
        }
        return order.map { ($0, counts[$0] ?? 0) }
    }

    /// The Trash node's tooltip: "3 items on KINGSTON", one line per volume; `nil` while the
    /// Trash is empty everywhere (DEV-103).
    public var volumeCountsToolTip: String? {
        let lines = itemCountsByVolume.map { loc("trash.tooltip.volume \($0.count) \($0.volumeName)") }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Whether ledger records of absent drives exist: the Empty Trash confirmation adds
    /// "Items on drives that aren't connected aren't affected." (DEVICES-G8).
    public var hasItemsOnDisconnectedDrives: Bool { !(snapshot?.disconnectedRecords.isEmpty ?? true) }

    /// Requests a rescan (coalesced).
    public func setNeedsRescan() {
        debounce.call { [weak self] in self?.rescan() }
    }

    /// Scans now (a running scan finishes first, then one more scan runs).
    public func rescan() {
        guard let inventory else {
            hasScanned = true
            isEmpty = true
            observers.send(())
            return
        }
        guard scanTask == nil else {
            rescanRequested = true
            return
        }
        isScanning = true
        let includesOthers = settings[AppSettings.Keys.filesTrashShowOtherComputersItems]
        scanTask = Task { [weak self] in
            let result = await inventory.scan(includesOtherComputers: includesOthers)
            guard let self else { return }
            self.scanTask = nil
            self.apply(result)
            if self.rescanRequested {
                self.rescanRequested = false
                self.rescan()
            }
        }
    }

    /// Waits for the running scan (tests, the first load of the Trash location).
    public func waitForScan() async {
        while let task = scanTask { await task.value }
        guard !hasScanned else { return }
        rescan()
        while let task = scanTask { await task.value }
    }

    private func apply(_ result: TrashSnapshot) {
        hasScanned = true
        snapshot = result
        isEmpty = result.isEmpty
        isScanning = false
        unreadableVolumeNames = result.unreadableRoots.filter { $0.kind != .home }.map(\.volumeName)
        if settings[AppSettings.Keys.filesTrashShowDisconnectedDriveNote] {
            disconnectedVolumes = result.disconnectedRecords.map { uuid, records in
                DisconnectedTrashVolume(volumeUUID: uuid, volumeName: volumeNames[uuid] ?? uuid, records: records.sorted { $0.dateDeleted > $1.dateDeleted })
            }.sorted { $0.volumeName.localizedStandardCompare($1.volumeName) == .orderedAscending }
        } else {
            disconnectedVolumes = []
        }
        observers.send(())
        checkSizeLimit()
    }

    // MARK: Size limit (DEV-101)

    /// "Delete Oldest Items" / „Älteste Objekte löschen“.
    public nonisolated static var deleteOldestItemsTitle: String { loc("trash.sizeLimit.deleteOldest") }
    /// "Not Now" / „Nicht jetzt“.
    public nonisolated static var notNowTitle: String { loc("trash.sizeLimit.notNow") }

    /// "The Trash is larger than 20 GB. The oldest items will be deleted." (DEV-101).
    public nonisolated static func sizeLimitMessage(gigabytes: Int) -> String { loc("trash.sizeLimit.exceeded \(String(gigabytes))") }

    /// The total size of the items in the Trash on connected volumes.
    public var totalSize: Int64 { snapshot?.totalSize ?? 0 }

    /// With `files.trash.maxSizeGB` set and exceeded, a notification offers to delete the
    /// oldest items ([Delete Oldest Items] [Not Now]); Not Now asks again only after the Trash
    /// grew. macOS has no Trash limit of its own: MacExplorer enforces it.
    private func checkSizeLimit() {
        guard let app, let limit = TrashPolicy.sizeLimitInBytes(settings: settings), let gigabytes = settings.files.trashMaxSizeGB else { return }
        let total = totalSize
        guard total > limit else {
            postponedTotal = nil
            return
        }
        guard !isSizeLimitNoticePending, postponedTotal.map({ total > $0 }) ?? true else { return }
        isSizeLimitNoticePending = true
        let request = UserNotificationRequest(
            id: sizeLimitNotificationID, title: Location.trash.virtualDisplayName ?? "", body: Self.sizeLimitMessage(gigabytes: gigabytes), action: .none,
            buttons: [UserNotificationRequest.Button(id: Self.deleteOldestButtonID, title: Self.deleteOldestItemsTitle, isDestructive: true),
                      UserNotificationRequest.Button(id: Self.notNowButtonID, title: Self.notNowTitle)]
        )
        app.postNotification(request) { [weak self] buttonID in
            guard let self else { return }
            self.isSizeLimitNoticePending = false
            if buttonID == Self.deleteOldestButtonID {
                Task { await self.deleteOldestItems() }
            } else {
                self.postponedTotal = self.totalSize
            }
        }
    }

    static let deleteOldestButtonID = "deleteOldest"
    static let notNowButtonID = "notNow"

    /// The oldest items (by Date Deleted) whose removal brings the Trash below `limit`; items
    /// without a size count as 0 (the rule of `TrashPolicy.recordsToDelete`).
    nonisolated static func oldestItems(_ items: [TrashItem], limit: Int64) -> [TrashItem] {
        let total = items.reduce(Int64(0)) { $0 + ($1.item.size ?? $1.record?.size ?? 0) }
        guard total > limit else { return [] }
        var excess = total - limit
        var result: [TrashItem] = []
        let ordered = items.sorted { lhs, rhs in
            (lhs.dateDeleted ?? .distantPast, lhs.item.url.path) < (rhs.dateDeleted ?? .distantPast, rhs.item.url.path)
        }
        for item in ordered {
            guard excess >= 0 else { break }
            result.append(item)
            excess -= item.item.size ?? item.record?.size ?? 0
        }
        return result
    }

    /// Delete Oldest Items: deletes the oldest items until the Trash is below the limit (the
    /// permanent-delete confirmation names them).
    @discardableResult
    public func deleteOldestItems() async -> UUID? {
        guard let app, let limit = TrashPolicy.sizeLimitInBytes(settings: settings), let snapshot else { return nil }
        let oldest = Self.oldestItems(snapshot.items, limit: limit)
        guard !oldest.isEmpty else { return nil }
        return await app.operations.deletePermanently(oldest.map(\.item.url), origin: OperationOrigin(windowID: app.keyWindowID))
    }

    private func rememberVolumeNames() {
        for volume in app?.volumes.volumes ?? [] {
            if let uuid = volume.uuid { volumeNames[uuid] = volume.name }
        }
    }
}

/// Texts of the Trash location (DEV-106).
public nonisolated enum TrashTexts {
    /// "MacExplorer needs Full Disk Access to show the Trash."
    public static var fullDiskAccessMessage: String { loc("trash.fullDiskAccess.message") }
    /// "Open Privacy Settings"
    public static var openPrivacySettingsTitle: String { loc("trash.fullDiskAccess.openSettings") }
    /// "Empty Trash with Finder"
    public static var emptyWithFinderTitle: String { loc("trash.emptyWithFinder") }
}

/// The provider of `Location.trash` (DEV-094): the items of every trash folder of the connected
/// volumes with their original names, Original Location and Date Deleted (from the Trash
/// inventory), live while any trash changes. New, Paste and Rename are disabled; drops move items
/// to the Trash; Cut in the Trash and Paste elsewhere restores to that folder (DEV-099).
public final class TrashLocationProvider: LocationProvider {
    public let identifier = "trash"
    /// The Trash model.
    public let trash: TrashModel
    private let scheduler: any ModelScheduling

    init(trash: TrashModel, scheduler: any ModelScheduling) {
        self.trash = trash
        self.scheduler = scheduler
    }

    public func handles(_ location: Location) -> Bool { location == .trash }

    public func capabilities(for location: Location) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: false, canPaste: false, canRenameItems: false, canMoveItemsToTrash: false, canDeleteItems: true, canCutItems: true,
            dropBehavior: .moveToTrash, pasteDestination: nil, isSpringTarget: false, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: false, isLive: true, hasSections: false, viewTemplate: .trash, itemsComeFromSeveralFolders: true
        )
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        let trash = trash
        return ComputedLocationSession(scheduler: scheduler, debounce: 0, observe: { changed in
            [trash.addObserver(changed)]
        }, compute: {
            await trash.waitForScan()
            return LocationSnapshot(items: trash.items)
        })
    }
}
