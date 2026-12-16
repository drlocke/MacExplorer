import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation

/// The drive commands (DEV-009 … DEV-040, DEVICES-G7, DEVICES-G10, DEVICES-G12, D-56): Eject
/// (⌘E), Eject All (⌥⇧⌘E), Eject for Windows, Mount, the Disk Image ▸ commands (Verify, Burn Disc
/// Image…, New Disk Image from “Folder”…), Burn to Disc…, Finish Burning, Erase Disc…, Format…,
/// Encrypt / Decrypt / Unlock “Name”…, Change Password…, Check for Errors…, Clean Up…, Open
/// AutoPlay… and Import Pictures and Videos…. It also installs the model's disk-image opener
/// (DEV-033, DEV-035).
///
/// Ejecting follows 6.8.20: jobs of MacExplorer on the volume are stopped first (DEVICES-G10),
/// the scope question for multi-volume disks, the Trash check of removable drives (DEVICES-G7),
/// then the eject with the busy alert, Force Eject… and Try Again (DEV-014); ⌘E on an empty
/// optical drive opens its tray (DEV-040). Check for Errors… runs First Aid with `diskutil
/// verifyVolume` / `repairVolume` (DEV-019, PANE-147). Format… (DEV-017), Clean Up… (DEV-021),
/// the password of encrypted disk images (DEV-035) and Burn Disc Image… (DEV-037) use the app's
/// sheets (``CommandPanelPresenting``); without them Format… continues in Disk Utility and Clean
/// Up… in System Settings ▸ Storage. Import Pictures and Videos… also imports from cameras and
/// phones (DEV-031); their Delete from Device… is a variant of Delete in ``FileCommands``
/// (DEV-028).
final class DriveCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .driveMenu, .driveEject, .driveEjectAll, .driveEjectForWindows, .driveMount, .driveDiskImageMenu, .driveVerifyImage, .driveBurnImage,
        .driveNewDiskImageFromFolder, .driveBurnToDisc, .driveFinishBurning, .driveEraseDisc, .driveFormat, .driveEncrypt, .driveDecrypt,
        .driveUnlock, .driveChangePassword, .driveFirstAid, .driveCleanUp, .driveOpenAutoPlay, .driveImportPictures,
    ]

    /// The extension of Finder's burn folders (Finish Burning).
    static let burnFolderExtension = "fpbf"

    // MARK: Targets

    /// The mounted volumes a command acts on: selected or clicked volume items and navigation
    /// volume nodes.
    static func volumes(in context: CommandContext) -> [VolumeRecord] {
        let list = context.app.volumes
        var result: [VolumeRecord] = []
        func add(_ volume: VolumeRecord?) {
            guard let volume, !result.contains(where: { $0.id == volume.id }) else { return }
            result.append(volume)
        }
        if context.items.isEmpty, let url = context.clickedLocation?.folderURL {
            add(list.volume(mountedAt: url))
        }
        for item in context.items where item.kind == .volume {
            add(list.volume(mountedAt: item.url))
        }
        return result
    }

    /// The one target volume.
    static func singleVolume(in context: CommandContext) -> VolumeRecord? {
        let volumes = volumes(in: context)
        return volumes.count == 1 ? volumes.first : nil
    }

    /// The present but unmounted disk of a This Mac item (DEV-005).
    static func unmountedDisk(in context: CommandContext) -> UnmountedDisk? {
        guard let item = context.singleItem, case .string(let bsdName)? = item.extra[.device] else { return nil }
        return context.app.volumes.unmountedDisks.first { $0.bsdName == bsdName }
    }

    /// The optical drive without a mounted disc of a This Mac item (DEV-040: an empty drive, or
    /// one with blank media): its DiscRecording identifier and name.
    static func opticalDrive(in context: CommandContext) -> (id: String, name: String)? {
        guard let item = context.singleItem, case .opticalDrive(let id)? = VirtualItems.target(of: item) else { return nil }
        return (id, item.displayName)
    }

    /// What Format… erases (DEV-017): the one targeted volume (protected unless its
    /// capabilities allow formatting: the startup volume, its container, network and disk-image
    /// volumes), else the targeted disk without a mounted file system (DEV-011).
    static func formatTarget(in context: CommandContext) -> FormatTarget? {
        if let volume = singleVolume(in: context) {
            var target = FormatTarget(volume: volume)
            target.isProtected = !volume.capabilities.isFormattable
            return target
        }
        guard let disk = unmountedDisk(in: context) else { return nil }
        let isWholeDisk = disk.wholeDiskBSDName == nil || disk.wholeDiskBSDName == disk.bsdName
        return FormatTarget(disk: disk, isWholeDisk: isWholeDisk, isRemovable: isRemovableProtocol(disk.deviceProtocol))
    }

    /// The device protocols of removable media (USB sticks, card readers): their default file
    /// system is FAT32 or ExFAT instead of APFS.
    private static func isRemovableProtocol(_ deviceProtocol: String?) -> Bool {
        guard let name = deviceProtocol?.lowercased() else { return false }
        return name.contains("usb") || name.contains("secure digital") || name == "sd"
    }

    /// Whether Format… can run: the app's sheet, else Disk Utility.
    private var canFormat: Bool { environment.panels != nil || environment.systemLinks != nil }

    /// The one selected disk image file.
    static func diskImage(in context: CommandContext) -> URL? {
        guard let item = context.singleItem, item.kind == .file, item.archivePath == nil,
              OpenIntentResolver.diskImageExtensions.contains(item.url.pathExtension.lowercased()) else { return nil }
        return item.url
    }

    /// The one selected Microsoft virtual disk (`.vhd`, `.vhdx`; DEV-034).
    static func virtualDisk(in context: CommandContext) -> URL? {
        guard let item = context.singleItem, item.kind == .file, item.archivePath == nil else { return nil }
        let format = DiskImageFormat(url: item.url)
        return format == .vhd || format == .vhdx ? item.url : nil
    }

    /// What is known about mounting virtual disks, by path and modification date (the footer is
    /// read once, off the main actor).
    private var virtualDiskSupport: [String: DiskImageSupport] = [:]
    private var probingVirtualDisks: Set<String> = []

    private static func supportKey(_ item: FileItem) -> String {
        item.url.commandPath + "|" + String(item.dateModified?.timeIntervalSinceReferenceDate ?? 0)
    }

    /// The known support of the selected virtual disk; starts reading its footer when unknown
    /// (`nil` until then). A VHDX is never mountable.
    func virtualDiskSupport(in context: CommandContext) -> DiskImageSupport? {
        guard let image = Self.virtualDisk(in: context), let item = context.singleItem else { return nil }
        if DiskImageFormat(url: image) == .vhdx { return .unsupportedVirtualDisk }
        let key = Self.supportKey(item)
        if let known = virtualDiskSupport[key] { return known }
        guard let drives = environment.drives, !probingVirtualDisks.contains(key) else { return nil }
        probingVirtualDisks.insert(key)
        Task { [weak self] in
            let support = await drives.diskImageSupport(of: image)
            self?.virtualDiskSupport[key] = support
            self?.probingVirtualDisks.remove(key)
        }
        return nil
    }

    private func hasBurner(_ context: CommandContext) -> Bool {
        context.app.dispatcher.environmentFacts().contains(.burnerPresent)
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        let drives = environment.drives
        switch command {
        case .driveMenu, .driveDiskImageMenu:
            return .enabled
        case .driveEject:
            let volumes = Self.volumes(in: context)
            if volumes.isEmpty, let disk = Self.unmountedDisk(in: context) {
                // A disk without a mounted volume (DEV-011): the whole disk is ejected.
                return CommandState(isEnabled: drives != nil).titled(context.itemTitle(command, count: 1, name: VolumeNaming.displayName(for: disk)))
            }
            if volumes.isEmpty, let drive = Self.opticalDrive(in: context) {
                // An optical drive without a disc (DEV-040): ⌘E opens its tray.
                return CommandState(isEnabled: drives != nil).titled(context.itemTitle(command, count: 1, name: drive.name))
            }
            guard drives != nil, !volumes.isEmpty, volumes.allSatisfy({ $0.capabilities.isEjectable }) else {
                return context.surface == .contextMenu && !context.items.isEmpty ? .hidden : .disabled
            }
            let name = volumes.count == 1 ? VolumeNaming.displayName(for: volumes[0]) : nil
            return CommandState.enabled.titled(context.itemTitle(command, count: volumes.count, name: name))
        case .driveEjectAll:
            return .enabledIf(drives != nil && !app.volumes.topLevelVolumes.isEmpty)
        case .driveEjectForWindows:
            guard let volume = Self.singleVolume(in: context) else { return .hidden }
            return volume.capabilities.supportsEjectForWindows && drives != nil ? .enabled : .hidden
        case .driveMount:
            if Self.virtualDisk(in: context) != nil {
                // DEV-034: macOS mounts only fixed VHDs; the others explain themselves.
                guard drives != nil else { return .disabled }
                return virtualDiskSupport(in: context) == .unsupportedVirtualDisk ? .unavailable(DiskImageSupport.unsupportedTooltip) : .enabled
            }
            if Self.diskImage(in: context) != nil { return .enabledIf(drives != nil) }
            if let disk = Self.unmountedDisk(in: context) { return .enabledIf(drives != nil && disk.isMountable && !disk.isLockedEncryptedVolume) }
            return context.surface == .contextMenu ? .hidden : .disabled
        case .driveVerifyImage:
            return .enabledIf(drives != nil && Self.diskImage(in: context) != nil)
        case .driveBurnImage:
            guard hasBurner(context) else { return .hidden }
            return .enabledIf(drives != nil && Self.diskImage(in: context) != nil)
        case .driveNewDiskImageFromFolder:
            guard let item = context.singleItem, item.isFolderLike, item.kind == .folder, context.archiveFree, !VirtualItems.isVirtual(item) else {
                return context.surface == .contextMenu ? .hidden : .disabled
            }
            return CommandState(isEnabled: drives != nil, title: .selection(.name(item.displayName)))
        case .driveBurnToDisc:
            guard hasBurner(context) else { return .hidden }
            return .enabledIf(drives != nil && !context.fileItems.isEmpty && context.archiveFree)
        case .driveFinishBurning:
            guard hasBurner(context) else { return .hidden }
            guard let folder = context.tab?.folderURL, folder.pathExtension.lowercased() == Self.burnFolderExtension else { return .hidden }
            return .enabledIf(drives != nil && !(context.tab?.contents.snapshot.items.isEmpty ?? true))
        case .driveEraseDisc:
            guard hasBurner(context), let volume = Self.singleVolume(in: context), volume.capabilities.isOptical else { return .hidden }
            return .enabledIf(drives != nil)
        case .driveFormat:
            // An unreadable disk is formatted in Disk Utility too (DEV-011).
            if Self.singleVolume(in: context) == nil, let disk = Self.unmountedDisk(in: context), disk.isUnreadable {
                return .enabledIf(canFormat)
            }
            guard let volume = Self.singleVolume(in: context) else { return context.surface == .contextMenu ? .hidden : .disabled }
            return volume.capabilities.isFormattable ? .enabledIf(canFormat) : (context.surface == .contextMenu ? .hidden : .disabled)
        case .driveEncrypt, .driveDecrypt:
            guard let volume = Self.singleVolume(in: context) else { return .hidden }
            let action = volume.capabilities.encryption
            let applies = command == .driveEncrypt ? (action == .encrypt || action == .requiresErase) : action == .decrypt
            guard applies else { return .hidden }
            return CommandState(isEnabled: canChangeEncryption, title: .selection(.name(VolumeNaming.displayName(for: volume))))
        case .driveUnlock:
            guard let disk = Self.unmountedDisk(in: context), disk.isLockedEncryptedVolume else { return .hidden }
            return CommandState(isEnabled: canChangeEncryption, title: .selection(.name(VolumeNaming.displayName(for: disk))))
        case .driveChangePassword:
            guard let volume = Self.singleVolume(in: context), volume.isEncrypted, !volume.isStartupVolume, volume.isLocal else { return .hidden }
            return .enabledIf(canChangeEncryption)
        case .driveFirstAid:
            guard let volume = Self.singleVolume(in: context) else { return context.surface == .contextMenu ? .hidden : .disabled }
            return .enabledIf(volume.capabilities.canVerify && drives != nil)
        case .driveCleanUp:
            guard let volume = Self.singleVolume(in: context) else { return context.surface == .contextMenu ? .hidden : .disabled }
            return .enabledIf(volume.isLocal && (environment.panels != nil || environment.systemLinks != nil))
        case .driveOpenAutoPlay:
            guard let volume = Self.singleVolume(in: context), AutoPlayService.prompt(for: volume) != nil else { return .hidden }
            return .enabledIf(app.dialogs != nil)
        case .driveImportPictures:
            let canImport = environment.operationServices != nil || app.services.jobs is LiveJobFactory
            if context.deviceImportTarget != nil { return .enabledIf(canImport && environment.deviceContent(in: app) != nil) }
            guard let volume = Self.singleVolume(in: context), volume.capabilities.hasDCIM else { return .hidden }
            return .enabledIf(canImport)
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .driveMenu, .driveDiskImageMenu:
            return .performed
        case .driveEject:
            let volumes = Self.volumes(in: context)
            if volumes.isEmpty, let disk = Self.unmountedDisk(in: context) {
                return await ejectUnmountedDisk(disk, in: context)
            }
            if volumes.isEmpty, let drive = Self.opticalDrive(in: context) {
                return await ejectOpticalDrive(drive.id, in: context)
            }
            guard !volumes.isEmpty else { return .unavailable }
            var result = CommandResult.performed
            for volume in volumes {
                result = await eject(volume, in: context)
                if result == .cancelled { break }
            }
            return result
        case .driveEjectAll:
            return await ejectAll(in: context)
        case .driveEjectForWindows:
            guard let volume = Self.singleVolume(in: context) else { return .unavailable }
            return await ejectForWindows(volume, in: context)
        case .driveMount:
            if let image = Self.virtualDisk(in: context) {
                guard let drives = environment.drives else { return .unavailable }
                guard await drives.diskImageSupport(of: image) == .supported else {
                    context.report(DiskImageSupport.unsupportedTooltip, error: true)
                    return .unavailable
                }
                _ = await mountDiskImage(image, navigate: false, context: context)
                return .performed
            }
            if let image = Self.diskImage(in: context) {
                _ = await mountDiskImage(image, navigate: false, context: context)
                return .performed
            }
            guard let disk = Self.unmountedDisk(in: context), let drives = environment.drives else { return .unavailable }
            do throws(ExplorerError) {
                try await drives.mountDisk(bsdName: disk.bsdName)
            } catch {
                context.report(error)
            }
        case .driveVerifyImage:
            return await verify(in: context)
        case .driveBurnImage:
            return await burnImage(in: context)
        case .driveNewDiskImageFromFolder:
            return await newDiskImage(in: context)
        case .driveBurnToDisc:
            return await burnFiles(context.fileItems.map(\.url), title: context.singleItem?.displayName ?? "", in: context)
        case .driveFinishBurning:
            guard let tab = context.tab, let folder = tab.folderURL else { return .unavailable }
            let items = tab.contents.snapshot.items.filter { $0.kind != .virtual }.map(\.url)
            // The burn folder collects aliases (DEV-038): the disc gets their originals.
            return await burnFiles(items, title: NameGenerator.split(FileNameCodec.displayName(of: folder), isFolder: false).base,
                                   burnFolder: folder, in: context)
        case .driveEraseDisc:
            return await eraseDisc(in: context)
        case .driveFormat:
            return await format(in: context)
        case .driveFirstAid:
            return await firstAid(in: context)
        case .driveEncrypt, .driveDecrypt, .driveUnlock, .driveChangePassword:
            return await changeEncryption(command, in: context)
        case .driveCleanUp:
            return await cleanUp(in: context)
        case .driveOpenAutoPlay:
            return await openAutoPlay(in: context)
        case .driveImportPictures:
            if let target = context.deviceImportTarget { return await importPictures(fromDevice: target, in: context) }
            guard let volume = Self.singleVolume(in: context) else { return .unavailable }
            return await importPictures(from: volume, in: context)
        default:
            return .unhandled
        }
        _ = app
        return .performed
    }

    // MARK: Eject (DEV-014, DEV-048, DEVICES-G7, DEVICES-G10)

    /// Ejects one volume with every question of the eject flow.
    func eject(_ volume: VolumeRecord, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let drives = environment.drives else { return .unavailable }
        let name = VolumeNaming.displayName(for: volume)
        guard await stopJobs(on: volume, in: context) else { return .cancelled }
        let plan = drives.ejectPlan(for: volume, in: app.volumes)
        var scope = EjectScope.allVolumesOnDisk
        if let question = plan.scopeQuestion, let dialogs = app.dialogs {
            let request = AlertRequest(message: question, buttons: [
                AlertButton(id: "all", title: EjectPlan.ejectAllButtonTitle, role: .default), AlertButton(id: "one", title: EjectPlan.ejectButtonTitle),
                AlertButton(id: "cancel", title: EjectPlan.cancelButtonTitle, role: .cancel),
            ])
            switch await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID {
            case "all": scope = .allVolumesOnDisk
            case "one": scope = .volumeOnly
            default: return .cancelled
            }
        }
        if plan.appliesTrashCheck {
            switch await trashCheck([volume], drives: drives, in: context) {
            case .cancel: return .cancelled
            case .eject: break
            }
        }
        if app.settings[AppSettings.Keys.filesEjectRemovesMacHelperFiles], volume.capabilities.supportsEjectForWindows {
            _ = await clean(volume, preventsIndexing: false, in: context)
        }
        return await performEject(plan, scope: scope, name: name, drives: drives, in: context)
    }

    /// The eject itself; a busy volume offers Force Eject… (confirmed twice) and Try Again.
    private func performEject(_ plan: EjectPlan, scope: EjectScope, name: String, drives: any DriveServicing,
                              in context: CommandContext) async -> CommandResult {
        let app = context.app
        var force = false
        while true {
            do throws(EjectFailure) {
                _ = try await drives.eject(plan, scope: scope, force: force,
                                           notifiesWhenRemovable: app.settings[AppSettings.Keys.generalNotificationsDriveCanBeRemoved])
                return .performed
            } catch {
                guard let dialogs = app.dialogs else {
                    context.report(error.message, error: true)
                    return .performed
                }
                guard case .busy = error.reason else {
                    _ = await dialogs.showAlert(AlertRequest(message: error.message, informativeText: error.error.recoverySuggestionText,
                                                             buttons: [.ok], style: .warning), anchor: context.dialogAnchor)
                    return .performed
                }
                let lines = error.processLines.joined(separator: "\n")
                let request = AlertRequest(message: error.message, informativeText: lines.isEmpty ? nil : lines, buttons: [
                    AlertButton(id: "force", title: EjectFailure.forceEjectButtonTitle), AlertButton(id: "retry", title: EjectFailure.tryAgainButtonTitle, role: .default),
                    .cancel,
                ], style: .warning)
                switch await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID {
                case "retry":
                    continue
                case "force":
                    let confirm = AlertRequest(message: EjectFailure.forceEjectWarning, buttons: [
                        AlertButton(id: "cancel", title: AlertButton.cancel.title, role: .default),
                        AlertButton(id: "force", title: EjectFailure.forceEjectConfirmButtonTitle, role: .destructive),
                    ], style: .critical)
                    guard await dialogs.showAlert(confirm, anchor: context.dialogAnchor).buttonID == "force" else { return .cancelled }
                    force = true
                default:
                    return .cancelled
                }
            }
        }
    }

    /// DEVICES-G10: MacExplorer's own jobs on the volume stop after "“X” is being used by
    /// MacExplorer (Copying …)." [Stop and Eject]; `false` when the user cancelled.
    private func stopJobs(on volume: VolumeRecord, in context: CommandContext) async -> Bool {
        let app = context.app
        let root = volume.mountPoint.commandPath
        let jobs = app.operations.activeJobs.filter { job in
            guard let folder = job.destinationFolder?.commandPath else { return false }
            return folder == root || folder.hasPrefix(root == "/" ? "/" : root + "/")
        }
        guard !jobs.isEmpty else { return true }
        if let dialogs = app.dialogs {
            let status = jobs.map(\.statusText).joined(separator: ", ")
            let request = AlertRequest(message: CommandTexts.volumeInUseByJobs(VolumeNaming.displayName(for: volume), status: status),
                                       buttons: [AlertButton(id: "stop", title: CommandTexts.stopAndEjectButton, role: .default), .cancel],
                                       style: .warning)
            guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "stop" else { return false }
        }
        for job in jobs { app.operations.cancel(job.id) }
        for job in jobs { _ = await app.operations.completion(of: job.id) }
        return true
    }

    private enum TrashDecision {
        case eject, cancel
    }

    /// DEVICES-G7: the Trash of removable drives may be emptied before the eject; one
    /// aggregated sheet for several drives; "Don't ask again" keeps the items from now on.
    private func trashCheck(_ volumes: [VolumeRecord], drives: any DriveServicing, in context: CommandContext) async -> TrashDecision {
        let app = context.app
        let setting = app.settings[AppSettings.Keys.filesTrashEjectWithItems]
        guard setting != .keep else { return .eject }
        var summaries: [VolumeTrashSummary] = []
        for volume in volumes {
            if let summary = await drives.trashSummary(of: volume), !summary.isEmpty { summaries.append(summary) }
        }
        guard !summaries.isEmpty else { return .eject }
        var emptiesTrash = setting == .empty
        if setting == .ask, let dialogs = app.dialogs {
            let units = app.settings[AppSettings.Keys.viewSizeUnits]
            let single = summaries.count == 1 && volumes.count == 1
            let message = single ? VolumeTrashInspector.title(for: summaries[0]) : VolumeTrashInspector.aggregatedTitle(for: summaries, units: units)
            let detail = single ? VolumeTrashInspector.detail(for: summaries[0], units: units) : nil
            let request = AlertRequest(message: message, informativeText: detail, buttons: [
                AlertButton(id: "eject", title: single ? VolumeTrashInspector.ejectButtonTitle : VolumeTrashInspector.ejectAllButtonTitle, role: .default),
                AlertButton(id: "empty", title: single ? VolumeTrashInspector.emptyAndEjectButtonTitle : VolumeTrashInspector.emptyAndEjectAllButtonTitle,
                            role: .destructive),
                AlertButton(id: "cancel", title: VolumeTrashInspector.cancelButtonTitle, role: .cancel),
            ], style: .warning, suppressionTitle: VolumeTrashInspector.dontAskAgainTitle)
            let answer = await dialogs.showAlert(request, anchor: context.dialogAnchor)
            switch answer.buttonID {
            case "eject": emptiesTrash = false
            case "empty": emptiesTrash = true
            default: return .cancel
            }
            if answer.suppressesFutureAlerts { app.set(emptiesTrash ? .empty : .keep, for: AppSettings.Keys.filesTrashEjectWithItems) }
        }
        guard emptiesTrash else { return .eject }
        for volume in volumes where summaries.contains(where: { $0.volumeID == volume.id }) {
            guard let id = await app.operations.submit(.emptyTrash(volume: volume.mountPoint), origin: context.origin(selects: false), checksDestination: false)
            else { return .cancel }
            let state = await app.operations.completion(of: id)
            let failed = state?.failure != nil || !(state?.outcome?.failures.isEmpty ?? true)
            if failed {
                // A partial failure does not eject; the user may eject anyway.
                guard let dialogs = app.dialogs else { return .cancel }
                let request = AlertRequest(message: CommandTexts.trashNotEmptied(VolumeNaming.displayName(for: volume)), buttons: [
                    AlertButton(id: "eject", title: VolumeTrashInspector.ejectAnywayButtonTitle), AlertButton.cancel,
                ], style: .warning)
                guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "eject" else { return .cancel }
            }
        }
        app.trash.setNeedsRescan()
        return .eject
    }

    /// Eject All (DEV-015): every ejectable volume; one aggregated Trash sheet and one alert
    /// that lists the drives that could not be ejected.
    private func ejectAll(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let drives = environment.drives else { return .unavailable }
        let volumes = app.volumes.topLevelVolumes
        guard !volumes.isEmpty else { return .unavailable }
        for volume in volumes {
            guard await stopJobs(on: volume, in: context) else { return .cancelled }
        }
        let checked = volumes.filter { drives.ejectPlan(for: $0, in: app.volumes).appliesTrashCheck }
        if !checked.isEmpty, await trashCheck(checked, drives: drives, in: context) == .cancel { return .cancelled }
        var failures: [EjectFailure] = []
        var ejected: Set<String> = []
        for volume in volumes where !ejected.contains(volume.id.rawValue) {
            let plan = drives.ejectPlan(for: volume, in: app.volumes)
            do throws(EjectFailure) {
                let unmounted = try await drives.eject(plan, scope: .allVolumesOnDisk, force: false,
                                                       notifiesWhenRemovable: app.settings[AppSettings.Keys.generalNotificationsDriveCanBeRemoved])
                ejected.formUnion(unmounted.map(\.rawValue))
            } catch {
                failures.append(error)
            }
        }
        guard !failures.isEmpty else { return .performed }
        let lines = failures.map(\.message).joined(separator: "\n")
        if let dialogs = app.dialogs {
            _ = await dialogs.showAlert(AlertRequest(message: CommandTexts.ejectAllFailed(failures.count), informativeText: lines, buttons: [.ok], style: .warning),
                                        anchor: context.dialogAnchor)
        } else {
            context.report(lines, error: true)
        }
        return .performed
    }

    /// Eject for Windows (DEVICES-G12): the confirmation names what is removed; the cleanup job
    /// runs, then the drive is ejected.
    private func ejectForWindows(_ volume: VolumeRecord, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let name = VolumeNaming.displayName(for: volume)
        var preventsIndexing = false
        if let dialogs = app.dialogs {
            let request = AlertRequest(message: CleanVolumeJob.confirmationMessage(volumeName: name), buttons: [
                AlertButton(id: "clean", title: CleanVolumeJob.confirmButtonTitle, role: .default), .cancel,
            ], suppressionTitle: CleanVolumeJob.preventIndexingTitle)
            let answer = await dialogs.showAlert(request, anchor: context.dialogAnchor)
            guard answer.buttonID == "clean" else { return .cancelled }
            preventsIndexing = answer.suppressesFutureAlerts
        }
        guard await stopJobs(on: volume, in: context) else { return .cancelled }
        guard await clean(volume, preventsIndexing: preventsIndexing, in: context) else { return .performed }
        guard let drives = environment.drives else { return .unavailable }
        return await performEject(drives.ejectPlan(for: volume, in: app.volumes), scope: .allVolumesOnDisk, name: name, drives: drives, in: context)
    }

    /// Runs the cleanup job of a FAT or exFAT drive and waits for it; `false` when it failed.
    private func clean(_ volume: VolumeRecord, preventsIndexing: Bool, in context: CommandContext) async -> Bool {
        let app = context.app
        guard let services = environment.operationServices ?? (app.services.jobs as? LiveJobFactory)?.services else { return true }
        let job = CleanVolumeJob(volume: volume.mountPoint, preventsIndexing: preventsIndexing, services: services)
        guard let id = await app.operations.submit(.job(job), origin: context.origin(selects: false), checksDestination: false) else { return false }
        let state = await app.operations.completion(of: id)
        return state?.failure == nil && !(state?.outcome?.wasCancelled ?? false)
    }

    // MARK: Disk images (DEV-033 … DEV-039)

    /// Mounts a disk image (DEV-033, DEV-035): "Mounting “NAME”…", the password of an encrypted
    /// image in the app's sheet (a wrong one asks again; "Remember password in my keychain"
    /// saves it after the mount), the license agreement, then the volume (the double-click also
    /// navigates to it). The password reaches `hdiutil` on standard input only. Only an app
    /// without the password sheet hands an encrypted image to the system's DiskImageMounter.
    /// Returns the mount point.
    func mountDiskImage(_ image: URL, navigate: Bool, context: CommandContext) async -> URL? {
        let app = context.app
        guard let drives = environment.drives else {
            await app.openIntents.openFiles([image], window: context.window)
            return nil
        }
        let name = NameGenerator.split(FileNameCodec.displayName(of: image), isFolder: false).base
        context.report(DiskImageService.mountingText(name))
        var options = DiskImageAttachOptions(settings: app.settings)
        var isRetry = false
        while true {
            let result: DiskImageAttachResult
            do throws(ExplorerError) {
                result = try await drives.attachDiskImage(image, options: options)
            } catch {
                if options.password != nil, error.kind == .accessDenied {
                    // A wrong password asks again ("The password is incorrect.").
                    isRetry = true
                    options.password = nil
                    if await askDiskImagePassword(for: image, isRetry: true, options: &options, context: context) { continue }
                    return nil
                }
                context.report(DiskImageService.mountFailedMessage(name) + " " + error.message, error: true)
                return nil
            }
            switch result {
            case .attached(let attached, _):
                guard let mountPoint = attached.mountPoints.first else { return nil }
                if navigate, let tab = context.tab {
                    await tab.navigate(to: .folder(at: mountPoint))
                }
                return mountPoint
            case .needsPassword:
                guard environment.panels != nil else {
                    // Without the app's sheet the system's mounter asks for the password.
                    await app.openIntents.openFiles([image], window: context.window)
                    return nil
                }
                if await askDiskImagePassword(for: image, isRetry: isRetry, options: &options, context: context) { continue }
                return nil
            case .needsLicenseAgreement(let text):
                guard let dialogs = app.dialogs else { return nil }
                let request = AlertRequest(message: FileNameCodec.displayName(of: image), informativeText: text, buttons: [
                    AlertButton(id: "agree", title: DiskImageService.agreeButtonTitle, role: .default),
                    AlertButton(id: "disagree", title: DiskImageService.disagreeButtonTitle, role: .cancel),
                ])
                guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "agree" else { return nil }
                options.acceptsLicense = true
            }
        }
    }

    /// Asks for the password of an encrypted image (DEV-035) and puts it into `options`;
    /// `false` when the user cancelled. Without the app's sheet the system's mounter takes over.
    private func askDiskImagePassword(for image: URL, isRetry: Bool, options: inout DiskImageAttachOptions, context: CommandContext) async -> Bool {
        let panels = environment.panels
        switch await panels?.askDiskImagePassword(imageName: FileNameCodec.displayName(of: image), isRetry: isRetry, anchor: context.dialogAnchor)
            ?? .unsupported {
        case .entered(let password, let remembers):
            options.password = password
            options.remembersPassword = remembers
            return true
        case .cancelled:
            return false
        case .unsupported:
            await context.app.openIntents.openFiles([image], window: context.window)
            return false
        }
    }

    /// Verify: the image's checksums, with the result in the status bar.
    private func verify(in context: CommandContext) async -> CommandResult {
        guard let image = Self.diskImage(in: context), let drives = environment.drives else { return .unavailable }
        context.report(DiskImageService.verifyingText)
        do throws(ExplorerError) {
            try await drives.verifyDiskImage(image)
            context.report(CommandTexts.diskImageVerified(FileNameCodec.displayName(of: image)))
        } catch {
            context.report(CommandTexts.diskImageVerifyFailed(FileNameCodec.displayName(of: image)) + " " + error.message, error: true)
        }
        return .performed
    }

    /// Burn Disc Image… (DEV-037): the app's sheet chooses the burner (the image is burned on
    /// that drive) and whether the disc is verified after burning and ejected when done (both
    /// on); without the sheet a confirmation burns on the first burner with both options. The
    /// burn runs as a file operation.
    private func burnImage(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let image = Self.diskImage(in: context), let drives = environment.drives else { return .unavailable }
        let name = FileNameCodec.displayName(of: image)
        var options = BurnOptions()
        var device: String?
        let burners = environment.panels == nil ? [] : await drives.discBurners()
        let choice: BurnOptionsChoice = burners.isEmpty ? .unsupported
            : await environment.panels?.chooseBurnOptions(imageName: name, burners: burners, anchor: context.dialogAnchor) ?? .unsupported
        switch choice {
        case .burn(let burner, let chosen):
            options = chosen
            device = burner.id
            Log.system.notice("Burning a disc image on \(burner.name, privacy: .public)")
        case .cancelled:
            return .cancelled
        case .unsupported:
            if let dialogs = app.dialogs {
                let request = AlertRequest(message: CommandTexts.burnImageQuestion(name), informativeText: CommandTexts.burnOptionsDetail,
                                           buttons: [AlertButton(id: "burn", title: CommandTexts.burnButton, role: .default), .cancel])
                guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "burn" else { return .cancelled }
            }
        }
        let chosen = options
        let burner = device
        let job = ServiceJob(kind: .copy, sourceName: name, destinationName: CommandTexts.discName, totalItems: 1, volumes: [image]) { progress in
            try await drives.burnImage(image, device: burner, options: chosen, progress: { progress.fraction($0) })
            return ServiceJob.Result()
        }
        return .submitted(await app.operations.submit(.job(job), origin: context.origin(selects: false), checksDestination: false))
    }

    /// Burn to Disc… and Finish Burning (DEV-038), on the drive of the burn folder or else the
    /// burner with a blank disc (``discBurner(for:among:)``). A burn folder collects aliases:
    /// the disc gets their originals, and an alias whose original is gone ends the burn with its
    /// name.
    private func burnFiles(_ items: [URL], title: String, burnFolder: URL? = nil, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard !items.isEmpty, let drives = environment.drives else { return .unavailable }
        if let dialogs = app.dialogs {
            let request = AlertRequest(message: CommandTexts.burnFilesQuestion(items.count), informativeText: CommandTexts.burnOptionsDetail,
                                       buttons: [AlertButton(id: "burn", title: CommandTexts.burnButton, role: .default), .cancel])
            guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "burn" else { return .cancelled }
        }
        let job = ServiceJob(kind: .copy, sourceName: items.count == 1 ? FileNameCodec.displayName(of: items[0]) : nil,
                             destinationName: CommandTexts.discName, totalItems: items.count, volumes: items) { progress in
            let sources = burnFolder == nil ? items : try await BurnFolderOriginals.resolve(items)
            let burners = await drives.discBurners()
            let device = Self.discBurner(for: burnFolder, among: burners)?.id
            try await drives.burnFiles(sources, title: title, device: device, options: BurnOptions(), progress: { progress.fraction($0) })
            return ServiceJob.Result()
        }
        return .submitted(await app.operations.submit(.job(job), origin: context.origin(selects: false), checksDestination: false))
    }

    /// The burner that writes Burn to Disc… and Finish Burning (DEV-038): the drive whose burn
    /// folder `burnFolder` is (one per drive, `BurnFolders.folder(for:in:)`), else the first
    /// burner with a blank disc; `nil` lets hdiutil take the first burner.
    nonisolated static func discBurner(for burnFolder: URL?, among burners: [OpticalDrive]) -> OpticalDrive? {
        if let burnFolder {
            let root = burnFolder.deletingLastPathComponent()
            if let drive = burners.first(where: { BurnFolders.folder(for: $0, in: root).commandPath == burnFolder.commandPath }) { return drive }
        }
        return burners.first { $0.mediaState == .present && $0.isBlank }
    }

    /// The drive that holds the disc of `volume` (Erase Disc…, DEV-040): the burner whose medium
    /// is the volume's disk, else the only burner when its medium is not known to be another
    /// disk. `nil` without a list of burners (drutil picks the drive). Otherwise it throws
    /// `deviceGone`, so a disc in another drive (another burner, or a drive that only reads
    /// while the only burner holds a different disc) is never erased.
    nonisolated static func drive(holding volume: VolumeRecord, among burners: [OpticalDrive]) throws(ExplorerError) -> String? {
        let disks = Set([volume.bsdName, volume.wholeDiskBSDName, volume.physicalWholeDiskBSDName].compactMap(\.self))
        if let drive = burners.first(where: { $0.mediaBSDName.map(disks.contains) ?? false }) { return drive.id }
        switch burners.count {
        case 0: return nil
        case 1 where burners[0].mediaBSDName == nil: return burners[0].id
        default: throw ExplorerError(.deviceGone, itemName: VolumeNaming.displayName(for: volume))
        }
    }

    /// Erase Disc… (DEV-040): Quick or Full, destructive, in the drive that holds the disc.
    private func eraseDisc(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let volume = Self.singleVolume(in: context), let drives = environment.drives, let dialogs = app.dialogs else { return .unavailable }
        let name = VolumeNaming.displayName(for: volume)
        let request = AlertRequest(message: CommandTexts.eraseDiscQuestion(name), informativeText: CommandTexts.eraseDiscDetail, buttons: [
            AlertButton(id: "quick", title: BurnService.quickEraseTitle, role: .destructive), AlertButton(id: "full", title: BurnService.fullEraseTitle),
            AlertButton(id: "cancel", title: AlertButton.cancel.title, role: .cancel),
        ], style: .critical)
        let answer = await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID
        guard answer == "quick" || answer == "full" else { return .cancelled }
        let quick = answer == "quick"
        let job = ServiceJob(kind: .deletePermanently, sourceName: name, destinationName: nil, totalItems: 1, volumes: [volume.mountPoint]) { progress in
            progress.fraction(nil)
            let burners = await drives.discBurners()
            let drive = try Self.drive(holding: volume, among: burners)
            try await drives.eraseDisc(quick: quick, drive: drive)
            return ServiceJob.Result()
        }
        return .submitted(await app.operations.submit(.job(job), origin: context.origin(selects: false), checksDestination: false))
    }

    /// The payload of Properties ▸ Advanced ▸ Create Encrypted Disk Image… (PANE-117): the sheet
    /// starts with AES-256.
    static let encryptedImagePayload = CommandPayload.string("encrypted")

    /// New Disk Image from “Folder”… (DEV-039): the sheet chooses name, format, encryption and
    /// destination (the Properties payload presets AES-256, PANE-117); the image is created as a
    /// file operation. Without the sheet a compressed, unencrypted image is made next to the
    /// folder; an encrypted one needs the sheet's password and points to Disk Utility instead.
    private func newDiskImage(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let item = context.singleItem, item.isFolderLike, let drives = environment.drives else { return .unavailable }
        let folder = item.url
        let encrypted = context.payload == Self.encryptedImagePayload
        var options = DiskImageCreationOptions(name: item.displayName, encryption: encrypted ? .aes256 : .none,
                                               namingStyle: app.settings[AppSettings.Keys.filesCopyNaming])
        let answer = await environment.panels?.chooseDiskImageOptions(NewDiskImageRequest(folder: folder, options: options), anchor: context.dialogAnchor)
            ?? .unsupported
        switch answer {
        case .create(let chosen):
            guard chosen.encryption == .none || chosen.password != nil else { return .cancelled }
            options = chosen
        case .cancelled:
            return .cancelled
        case .unsupported:
            if encrypted { return await explainEncryptedImage(in: context) }
        }
        let chosen = options
        let job = ServiceJob(kind: .compress, sourceName: item.displayName, destinationName: nil, totalItems: 1, volumes: [folder]) { progress in
            let image = try await drives.createDiskImage(fromFolder: folder, options: chosen, progress: { progress.fraction($0) })
            return ServiceJob.Result(createdItems: [image])
        }
        return .submitted(await app.operations.submit(.job(job), origin: context.origin(), checksDestination: false))
    }

    /// An encrypted image without the sheet: "An encrypted disk image needs a password. Create
    /// it in Disk Utility with File ▸ New Image ▸ Image from Folder." [Open Disk Utility] [Cancel].
    private func explainEncryptedImage(in context: CommandContext) async -> CommandResult {
        guard let dialogs = context.app.dialogs else { return .unavailable }
        let request = AlertRequest(message: CommandTexts.encryptedImageNeedsPassword, informativeText: CommandTexts.encryptedImageInDiskUtility,
                                   buttons: [AlertButton(id: "open", title: CommandTexts.openDiskUtilityButton, role: .default), .cancel])
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "open" else { return .cancelled }
        return await openDiskUtility(in: context)
    }

    // MARK: First Aid (DEV-019, PANE-147)

    /// Check for Errors… (DEV-019): verifies the volume with `diskutil verifyVolume` and shows
    /// the result; found errors offer [Repair] (`repairVolume`), except on the startup volume,
    /// which can only be repaired from macOS Recovery. [Show Details] opens the raw output.
    private func firstAid(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let volume = Self.singleVolume(in: context), let drives = environment.drives else { return .unavailable }
        let name = VolumeNaming.displayName(for: volume)
        var repair = false
        while true {
            context.report(repair ? CommandTexts.firstAidRepairing(name) : CommandTexts.firstAidChecking(name))
            let report: VolumeCheckReport
            do throws(ExplorerError) {
                report = try await drives.checkVolume(volume, repair: repair)
            } catch {
                context.report(error)
                return .performed
            }
            Log.system.notice("First Aid on \(name, privacy: .public): \(report.foundProblems ? "problems" : "ok", privacy: .public)")
            guard let dialogs = app.dialogs else {
                context.report(Self.firstAidAlert(report, volumeName: name, isStartupVolume: volume.isStartupVolume).message, error: report.foundProblems)
                return .performed
            }
            let answer = await dialogs.showAlert(Self.firstAidAlert(report, volumeName: name, isStartupVolume: volume.isStartupVolume),
                                                 anchor: context.dialogAnchor)
            switch answer.buttonID {
            case Self.repairButtonID:
                repair = true
            case Self.detailsButtonID:
                await showCheckLog(report, volumeName: name, in: context)
                return .performed
            case Self.diskUtilityButtonID:
                return await openDiskUtility(in: context)
            default:
                return .performed
            }
        }
    }

    static let repairButtonID = "repair"
    static let detailsButtonID = "details"
    static let diskUtilityButtonID = "diskUtility"

    /// The result alert of First Aid: no errors, repaired, errors with [Repair] (or the Recovery
    /// hint on the startup volume), or a failed repair with [Open Disk Utility]; always with
    /// [Show Details].
    static func firstAidAlert(_ report: VolumeCheckReport, volumeName: String, isStartupVolume: Bool) -> AlertRequest {
        let details = AlertButton(id: detailsButtonID, title: CommandTexts.firstAidShowDetails)
        switch (report.foundProblems, report.isRepair) {
        case (false, false):
            return AlertRequest(message: CommandTexts.firstAidNoErrors, informativeText: CommandTexts.firstAidVolumeOK(volumeName), buttons: [.ok, details])
        case (false, true):
            return AlertRequest(message: CommandTexts.firstAidRepaired(volumeName), buttons: [.ok, details])
        case (true, false) where isStartupVolume:
            return AlertRequest(message: CommandTexts.firstAidErrorsFound(volumeName), informativeText: CommandTexts.firstAidStartupHint,
                                buttons: [.ok, details], style: .warning, playsAlertSound: true)
        case (true, false):
            return AlertRequest(message: CommandTexts.firstAidErrorsFound(volumeName), informativeText: CommandTexts.firstAidRepairHint,
                                buttons: [AlertButton(id: repairButtonID, title: CommandTexts.firstAidRepairButton, role: .default), details, .cancel],
                                style: .warning, playsAlertSound: true)
        case (true, true):
            return AlertRequest(message: CommandTexts.firstAidRepairFailed(volumeName), informativeText: CommandTexts.firstAidRepairFailedHint,
                                buttons: [AlertButton(id: diskUtilityButtonID, title: CommandTexts.openDiskUtilityButton, role: .default), details, .cancel],
                                style: .critical, playsAlertSound: true)
        }
    }

    /// [Show Details]: the raw `diskutil` output as a text file opened with its default app.
    private func showCheckLog(_ report: VolumeCheckReport, volumeName: String, in context: CommandContext) async {
        let folder = FileManager.default.temporaryDirectory.appending(components: "MacExplorer", "FirstAid", directoryHint: .isDirectory)
        let file = FileNameCodec.appending(displayName: NameValidator.sanitized(CommandTexts.firstAidLogName(volumeName)) + ".log", to: folder)
        let log = report.log
        let written = await Task.detached { () -> Bool in
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Data(log.utf8).write(to: file, options: .atomic)
                return true
            } catch {
                return false
            }
        }.value
        guard written else {
            context.report(CommandTexts.firstAidLogUnavailable, error: true)
            return
        }
        await context.app.openIntents.openFiles([file], window: context.window)
    }

    // MARK: Format and Clean Up (DEV-017, DEV-021)

    /// Format… (DEV-017): the app's Format sheet, which asks "Formatting will erase all data on
    /// “NAME”." and formats; it refuses the startup disk. Without the sheet the drive is
    /// formatted in Disk Utility. Encrypt on an HFS+ volume leads here too (DEV-024).
    func format(in context: CommandContext) async -> CommandResult {
        guard let target = Self.formatTarget(in: context) else { return .unavailable }
        switch await environment.panels?.formatDrive(target, anchor: context.dialogAnchor) ?? .unsupported {
        case .formatted(let request):
            Log.system.notice("Formatted \(request.target.bsdName, privacy: .public) as \(request.fileSystem.rawValue, privacy: .public)")
            return .performed
        case .cancelled:
            return .cancelled
        case .unsupported:
            return await openDiskUtility(in: context)
        }
    }

    /// Clean Up… (DEV-021, PANE-145): the app's checklist sheet for a local, writable volume;
    /// otherwise (network and read-only volumes, or no sheet) System Settings ▸ Storage.
    private func cleanUp(in context: CommandContext) async -> CommandResult {
        guard let volume = Self.singleVolume(in: context) else { return .unavailable }
        if volume.isLocal, !volume.isReadOnly, !volume.isNetworkVolume, let panels = environment.panels {
            switch await panels.cleanUp(volume: volume, anchor: context.dialogAnchor) {
            case .completed: return .performed
            case .cancelled: return .cancelled
            case .unsupported: break
            }
        }
        guard let links = environment.systemLinks else { return .unavailable }
        await links.open(.storage)
        return .performed
    }

    // MARK: Disk Utility and System Settings

    /// Ejects an optical drive without a disc (DEV-040): the tray opens.
    private func ejectOpticalDrive(_ id: String, in context: CommandContext) async -> CommandResult {
        guard let drives = environment.drives else { return .unavailable }
        do throws(ExplorerError) {
            try await drives.ejectOpticalDrive(id: id)
        } catch {
            context.report(error)
        }
        return .performed
    }

    /// Ejects a disk that has no mounted volume (an unreadable disk, DEV-011): the whole disk.
    private func ejectUnmountedDisk(_ disk: UnmountedDisk, in context: CommandContext) async -> CommandResult {
        guard let drives = environment.drives else { return .unavailable }
        do throws(ExplorerError) {
            try await drives.ejectDisk(bsdName: disk.wholeDiskBSDName ?? disk.bsdName)
        } catch {
            context.report(error)
        }
        return .performed
    }

    func openDiskUtility(in context: CommandContext) async -> CommandResult {
        guard let links = environment.systemLinks else { return .unavailable }
        do throws(ExplorerError) {
            try await links.open(.diskUtility)
        } catch {
            context.report(error)
        }
        return .performed
    }

    /// Encrypt / Decrypt / Unlock / Change Password (DEV-024): the password is entered in Disk
    /// Utility (MacExplorer has no password sheet); an HFS+ volume must be erased as APFS
    /// (Encrypted) first and offers Format….
    func continueInDiskUtility(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let volume = Self.singleVolume(in: context)
        let name = volume.map { VolumeNaming.displayName(for: $0) } ?? Self.unmountedDisk(in: context).map { VolumeNaming.displayName(for: $0) } ?? ""
        let message: String = switch command {
        case .driveEncrypt where volume?.capabilities.encryption == .requiresErase: VolumeEncryptionService.requiresEraseMessage(volumeName: name)
        case .driveEncrypt: VolumeEncryptionService.encryptTitle(volumeName: name)
        case .driveDecrypt: VolumeEncryptionService.decryptTitle(volumeName: name)
        case .driveUnlock: VolumeEncryptionService.unlockTitle(volumeName: name)
        default: VolumeEncryptionService.changePasswordTitle
        }
        if let dialogs = app.dialogs {
            let request = AlertRequest(message: message, informativeText: CommandTexts.continueInDiskUtility, buttons: [
                AlertButton(id: "open", title: CommandTexts.openDiskUtilityButton, role: .default), .cancel,
            ])
            guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "open" else { return .cancelled }
        }
        return await openDiskUtility(in: context)
    }

    // MARK: AutoPlay and import (DEV-025, DEV-027, DEV-031)

    /// Image Capture, the app AutoPlay's "Open Image Capture" launches.
    static let imageCaptureBundleIdentifier = "com.apple.Image_Capture"

    /// Open AutoPlay…: the AutoPlay choices of the drive as an alert.
    private func openAutoPlay(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let volume = Self.singleVolume(in: context), let prompt = AutoPlayService.prompt(for: volume), let dialogs = app.dialogs else { return .unavailable }
        var buttons = prompt.actions.filter { $0 != .takeNoAction }.map { AlertButton(id: $0.rawValue, title: $0.localizedTitle) }
        if !buttons.isEmpty { buttons[0].role = .default }
        buttons.append(AlertButton(id: AutoPlayAction.takeNoAction.rawValue, title: AutoPlayAction.takeNoAction.localizedTitle, role: .cancel))
        let answer = await dialogs.showAlert(AlertRequest(message: prompt.title, informativeText: prompt.message, buttons: buttons), anchor: context.dialogAnchor)
        switch AutoPlayAction(rawValue: answer.buttonID) {
        case .openFolder?:
            _ = await app.openWindow(at: .folder(at: volume.mountPoint))
        case .importPhotos?:
            return await importPictures(from: volume, in: context)
        case .openImageCapture?:
            guard let imageCapture = await InstalledApplications.url(forBundleIdentifier: Self.imageCaptureBundleIdentifier) else {
                context.report(ExplorerError(.notFound, itemName: AutoPlayAction.openImageCapture.localizedTitle))
                return .performed
            }
            await app.openIntents.openFiles([imageCapture], window: context.window)
        case .takeNoAction?, nil:
            return .cancelled
        }
        return .performed
    }

    /// Import Pictures and Videos… (DEV-031): the DCIM folder into `~/Pictures` with
    /// Year-Month subfolders; the destination opens in a new tab when the job finished.
    private func importPictures(from volume: VolumeRecord, in context: CommandContext) async -> CommandResult {
        let dcim = volume.mountPoint.appending(component: "DCIM", directoryHint: .isDirectory)
        return await runImport(.files([dcim]), sourceName: VolumeNaming.displayName(for: volume), in: context)
    }

    /// Import Pictures and Videos from a camera or phone (DEV-028, DEV-031): the whole device,
    /// the browsed device folder or the selected device items.
    private func importPictures(fromDevice target: DeviceTargets, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let service = environment.deviceContent(in: app) else { return .unavailable }
        let name = app.devices.device(target.device)?.displayName ?? target.device.rawValue
        return await runImport(.device(service.importSource(for: target.device, named: name, files: target.files, folders: target.folders)),
                               sourceName: name, in: context)
    }

    /// Runs an import as a file operation with the Import sheet's choices (default `~/Pictures`
    /// with Year-Month subfolders) and opens the destination in a new tab when it succeeds.
    private func runImport(_ source: ImportJob.Source, sourceName: String, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let services = environment.operationServices ?? (app.services.jobs as? LiveJobFactory)?.services else { return .unavailable }
        var options = ImportPicturesOptions(destination: app.homeDirectory.appending(component: "Pictures", directoryHint: .isDirectory))
        switch await environment.panels?.chooseImportOptions(ImportPicturesRequest(sourceName: sourceName, options: options), anchor: context.dialogAnchor) {
        case .importItems(let chosen)?: options = chosen
        case .cancelled?: return .cancelled
        case .unsupported?, nil: break
        }
        let destination = options.destination
        let job = ImportJob(source: source, destination: destination, subfolders: options.subfolders, deletesAfterImport: options.deletesAfterImport,
                            services: services)
        guard let id = await app.operations.submit(.job(job), origin: context.origin(selects: false), checksDestination: false) else { return .cancelled }
        Task { [weak app] in
            guard let app, let state = await app.operations.completion(of: id), state.failure == nil, state.outcome?.wasCancelled == false else { return }
            if let window = app.targetWindow {
                window.openTab(at: .folder(at: destination), activate: true)
            }
        }
        return .performed
    }
}

/// The originals of the items a burn folder collected (DEV-038): drops and pastes put aliases
/// into it, and `ditto` would copy the alias files themselves. Aliases and symbolic links are
/// resolved without UI and without mounting; other items stay. The file-system calls run on a
/// private queue, never on the cooperative pool.
nonisolated enum BurnFolderOriginals {
    private static let queue = DispatchQueue(label: "de.macexplorer.commands.burnFolderOriginals")

    /// The originals of `items` in order; an alias whose original cannot be found throws
    /// `notFound` with the alias's name.
    static func resolve(_ items: [URL]) async throws(ExplorerError) -> [URL] {
        let result: Result<[URL], ExplorerError> = await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: resolveBlocking(items)) }
        }
        return try result.get()
    }

    /// The blocking resolution (``queue`` only).
    static func resolveBlocking(_ items: [URL]) -> Result<[URL], ExplorerError> {
        let resolver = LinkResolver()
        var originals: [URL] = []
        for item in items {
            let values = try? item.resourceValues(forKeys: [.isAliasFileKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true {
                do throws(ExplorerError) {
                    originals.append(try LinkResolver.resolveSymbolicLinkChain(at: item))
                } catch {
                    return .failure(error)
                }
                continue
            }
            guard values?.isAliasFile == true else {
                originals.append(item)
                continue
            }
            switch resolver.resolveAliasForDisplay(at: item) {
            case .resolved(let target, _):
                originals.append(target)
            case .needsMount(let info), .broken(let info):
                return .failure(ExplorerError(.notFound, url: info.targetPath.map { URL(filePath: $0) } ?? item,
                                              itemName: FileNameCodec.displayName(of: item)))
            }
        }
        return .success(originals)
    }
}

extension ExplorerError {
    /// The recovery suggestion of the message, when there is one.
    var recoverySuggestionText: String? { recovery }
}
