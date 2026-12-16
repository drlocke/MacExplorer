import ExplorerCore
import Foundation

/// Unmounts a volume by its mount point (network volumes, DEV-048; volumes without a device).
public protocol VolumeUnmounting: Sendable {
    /// Unmounts the volume; `force` closes open files (possible data loss).
    func unmount(at mountPoint: URL, force: Bool) async throws
}

/// The production unmounter: `FileManager.unmountVolume(at:options: .withoutUI)`, and
/// `diskutil unmount force <mount>` for a forced unmount.
public struct SystemVolumeUnmounter: VolumeUnmounting {
    private let runner: any ProcessRunning

    public init(runner: any ProcessRunning) {
        self.runner = runner
    }

    public func unmount(at mountPoint: URL, force: Bool) async throws {
        if force {
            let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/sbin/diskutil"), arguments: ["unmount", "force", mountPoint.path],
                                         timeout: .seconds(60))
            _ = try await runner.run(request).checked(tool: "diskutil")
            return
        }
        do {
            try await FileManager.default.unmountVolume(at: mountPoint, options: [.withoutUI])
        } catch {
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileManagerUnmountBusyError {
                throw ExplorerError(.fileInUse, url: mountPoint, itemName: mountPoint.lastPathComponent, domain: nsError.domain,
                                    code: nsError.code, posixCode: EBUSY, underlyingDescription: nsError.localizedDescription)
            }
            throw ExplorerError(error, url: mountPoint)
        }
    }
}

/// Releases MacExplorer's own handles on volumes before they are ejected (6.8.20 rule 3):
/// watchers, thumbnail and Quick Look requests, previews, archive readers, Git processes,
/// searches and trash scans. ``VolumeMonitor`` implements it.
public protocol VolumeReleasing: Sendable {
    /// Asks every registered user to release the volumes and waits for them (at most 2 s).
    func releaseVolumes(_ volumes: [VolumeRecord]) async
}

/// How the volumes of a disk are ejected (DEV-014).
public enum EjectScope: String, Sendable, Hashable {
    /// Only the chosen volume is unmounted; the disk stays attached.
    case volumeOnly
    /// Every volume of the physical disk is unmounted and the disk is ejected.
    case allVolumesOnDisk
}

/// What an eject of a volume involves (DEV-014, DEV-036, DEV-048, DEVICES-G7).
public struct EjectPlan: Sendable, Hashable {
    /// How the volume leaves.
    public enum Method: Sendable, Hashable {
        /// Unmount and eject the physical whole disk through DiskArbitration (disk images are
        /// detached, optical trays open).
        case disk(physicalWholeDisk: String)
        /// Unmount a network share (the saved mapping is kept, DEV-048).
        case network
        /// Unmount a volume without a device (user-space file systems).
        case unmountOnly
    }

    /// The volume the user ejects.
    public var volume: VolumeRecord
    /// The other mounted volumes on the same physical disk.
    public var otherVolumesOnDisk: [VolumeRecord]
    /// How it leaves.
    public var method: Method

    public init(volume: VolumeRecord, otherVolumesOnDisk: [VolumeRecord], method: Method) {
        self.volume = volume
        self.otherVolumesOnDisk = otherVolumesOnDisk
        self.method = method
    }

    /// Whether the "only this volume, or all N volumes?" question is asked.
    public var asksForScope: Bool { !otherVolumesOnDisk.isEmpty }

    /// The number of volumes on the disk (the chosen one included).
    public var volumeCount: Int { otherVolumesOnDisk.count + 1 }

    /// Whether the Trash check of DEVICES-G7 applies: removable and external physical volumes,
    /// never disk images or network volumes.
    public var appliesTrashCheck: Bool {
        guard case .disk = method else { return false }
        return volume.kind != .diskImage && volume.kind != .network && volume.kind != .startup && volume.kind != .internalDisk
    }

    /// "Do you want to eject “X” only, or all N volumes on the disk?"
    public var scopeQuestion: String? {
        guard asksForScope else { return nil }
        return loc("eject.scope.question \(VolumeNaming.displayName(for: volume)) \(volumeCount)")
    }

    /// The buttons of the scope question: [Eject All] [Eject] [Cancel].
    public static var ejectAllButtonTitle: String { loc("eject.scope.ejectAll") }
    /// [Eject].
    public static var ejectButtonTitle: String { loc("eject.scope.eject") }
    /// [Cancel].
    public static var cancelButtonTitle: String { loc("eject.cancel") }
}

/// Why an eject failed (DEV-014).
public struct EjectFailure: Error, Sendable, Hashable {
    /// What went wrong.
    public enum Reason: Sendable, Hashable {
        /// Files are open: the processes that use the volume (may be empty when unknown).
        case busy([BlockingProcess])
        /// The user may not eject the disk.
        case notPermitted
        /// Any other failure.
        case failed
    }

    /// The display name of the volume.
    public var volumeName: String
    /// Why the eject failed.
    public var reason: Reason
    /// The underlying error.
    public var error: ExplorerError

    public init(volumeName: String, reason: Reason, error: ExplorerError) {
        self.volumeName = volumeName
        self.reason = reason
        self.error = error
    }

    /// "The disk “NAME” wasn't ejected because one or more programs may be using it."
    public var message: String {
        switch reason {
        case .busy: loc("eject.busy.message \(volumeName)")
        case .notPermitted: loc("eject.notPermitted.message \(volumeName)")
        case .failed: loc("eject.failed.message \(volumeName)")
        }
    }

    /// One line per blocking process ("“Preview” is using it.").
    public var processLines: [String] {
        guard case .busy(let processes) = reason else { return [] }
        return processes.map(\.usageLine)
    }

    /// The buttons of the busy alert: [Force Eject…] [Try Again] [Cancel].
    public static var forceEjectButtonTitle: String { loc("eject.busy.forceEject") }
    /// [Try Again].
    public static var tryAgainButtonTitle: String { loc("eject.busy.tryAgain") }

    /// The second confirmation of Force Eject: "Force-ejecting can cause data loss in the open files."
    public static var forceEjectWarning: String { loc("eject.force.warning") }
    /// [Force Eject] of the second confirmation.
    public static var forceEjectConfirmButtonTitle: String { loc("eject.force.confirm") }
}

/// The result of a successful eject.
public struct EjectOutcome: Sendable, Hashable {
    /// The volumes that were unmounted.
    public var unmountedVolumes: [VolumeRecord]
    /// Whether the physical disk was ejected (not only unmounted).
    public var diskEjected: Bool
    /// Whether the "can now be safely removed" notification was posted.
    public var postedRemovalNotification: Bool
}

/// Unmounts and ejects volumes (DEV-014, DEV-036, DEV-040, DEV-048 eject path).
///
/// Order: MacExplorer releases its own handles (``VolumeReleasing``), then the volume (or every
/// volume of the physical disk) is unmounted, then the disk is ejected. A busy volume reports
/// the processes that use it. MacExplorer never registers DiskArbitration approval callbacks,
/// so ejects started elsewhere are never intercepted (DEVICES-G7).
public final class VolumeEjector: Sendable {
    private let diskArbitration: any DiskArbitrationProviding
    private let unmounter: any VolumeUnmounting
    private let blockingProcesses: any BlockingProcessFinding
    private let releaser: (any VolumeReleasing)?
    private let notifier: (any DeviceNotificationPosting)?

    public init(
        diskArbitration: any DiskArbitrationProviding, unmounter: any VolumeUnmounting, blockingProcesses: any BlockingProcessFinding,
        releaser: (any VolumeReleasing)? = nil, notifier: (any DeviceNotificationPosting)? = nil
    ) {
        self.diskArbitration = diskArbitration
        self.unmounter = unmounter
        self.blockingProcesses = blockingProcesses
        self.releaser = releaser
        self.notifier = notifier
    }

    /// The plan for ejecting `volume`, given the current volume list.
    public func plan(for volume: VolumeRecord, in list: VolumeList) -> EjectPlan {
        if volume.isNetworkVolume { return EjectPlan(volume: volume, otherVolumesOnDisk: [], method: .network) }
        guard let physical = volume.physicalWholeDiskBSDName ?? volume.wholeDiskBSDName else {
            return EjectPlan(volume: volume, otherVolumesOnDisk: [], method: .unmountOnly)
        }
        let others = list.volumes.filter { other in
            other.id != volume.id && other.mountPoint != volume.mountPoint && !other.isNetworkVolume
                && (other.physicalWholeDiskBSDName ?? other.wholeDiskBSDName) == physical
        }
        return EjectPlan(volume: volume, otherVolumesOnDisk: others, method: .disk(physicalWholeDisk: physical))
    }

    /// Ejects according to `plan`.
    ///
    /// - Parameters:
    ///   - scope: Only the volume, or every volume of the disk (the answer to the scope question).
    ///   - force: Unmount even with open files (after the Force Eject confirmation).
    ///   - notifiesWhenRemovable: `general.notifications.driveCanBeRemoved`.
    public func eject(_ plan: EjectPlan, scope: EjectScope = .allVolumesOnDisk, force: Bool = false,
                      notifiesWhenRemovable: Bool = true) async throws(EjectFailure) -> EjectOutcome {
        let volume = plan.volume
        let name = VolumeNaming.displayName(for: volume)
        let affected = scope == .allVolumesOnDisk ? [volume] + plan.otherVolumesOnDisk : [volume]
        if let releaser { await releaser.releaseVolumes(affected) }
        do {
            switch plan.method {
            case .network, .unmountOnly:
                try await unmounter.unmount(at: volume.mountPoint, force: force)
                return EjectOutcome(unmountedVolumes: [volume], diskEjected: false, postedRemovalNotification: false)
            case .disk(let physical):
                var options: DiskUnmountOptions = force ? [.force] : []
                let ejectsDisk = scope == .allVolumesOnDisk || !plan.asksForScope
                if ejectsDisk {
                    options.insert(.whole)
                    try await diskArbitration.unmount(bsdName: physical, options: options)
                } else if let bsdName = volume.bsdName {
                    try await diskArbitration.unmount(bsdName: bsdName, options: options)
                } else {
                    try await unmounter.unmount(at: volume.mountPoint, force: force)
                }
                var ejected = false
                if ejectsDisk, volume.isEjectable || volume.isRemovable || volume.kind == .diskImage || volume.kind == .optical {
                    try await diskArbitration.eject(wholeDiskBSDName: physical)
                    ejected = true
                }
                var posted = false
                if ejected, notifiesWhenRemovable, volume.kind != .diskImage, volume.kind != .optical, let notifier {
                    posted = await postRemovalNotification(for: volume, notifier: notifier)
                }
                return EjectOutcome(unmountedVolumes: ejectsDisk ? affected : [volume], diskEjected: ejected,
                                    postedRemovalNotification: posted)
            }
        } catch let failure as DiskArbitrationFailure {
            let error = failure.explorerError(volumeName: name, url: volume.mountPoint)
            if failure.isBusy {
                throw EjectFailure(volumeName: name, reason: .busy(await blockers(of: affected)), error: error)
            }
            throw EjectFailure(volumeName: name, reason: failure.isNotPermitted ? .notPermitted : .failed, error: error)
        } catch {
            let explorerError = ExplorerError(error, url: volume.mountPoint)
            switch explorerError.kind {
            case .fileInUse:
                throw EjectFailure(volumeName: name, reason: .busy(await blockers(of: affected)), error: explorerError)
            case .accessDenied:
                throw EjectFailure(volumeName: name, reason: .notPermitted, error: explorerError)
            default:
                throw EjectFailure(volumeName: name, reason: .failed, error: explorerError)
            }
        }
    }

    private func blockers(of volumes: [VolumeRecord]) async -> [BlockingProcess] {
        var result: [Int32: BlockingProcess] = [:]
        for volume in volumes {
            for process in await blockingProcesses.processes(usingVolumeAt: volume.mountPoint) {
                result[process.pid] = process
            }
        }
        return result.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func postRemovalNotification(for volume: VolumeRecord, notifier: any DeviceNotificationPosting) async -> Bool {
        let notification = Self.removalNotification(for: volume)
        do {
            try await notifier.post(notification)
            return true
        } catch {
            Log.system.info("The removal notification was not posted: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return false
        }
    }

    /// "“NAME” can now be safely removed." (DEV-014).
    public static func removalNotification(for volume: VolumeRecord) -> DeviceNotification {
        let name = VolumeNaming.displayName(for: volume)
        return DeviceNotification(
            id: "eject.\(volume.id.rawValue)", title: loc("eject.removable.title"), body: loc("eject.removable.body \(name)"),
            categoryIdentifier: "de.macexplorer.eject", userInfo: ["volumeID": volume.id.rawValue]
        )
    }
}
