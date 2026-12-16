import ExplorerCore
import ExplorerModel
import ExplorerSearch
import ExplorerSystem
import Foundation

// SRCH-102: "Turn On Indexing for This Volume…" / „Indizierung für dieses Volume einschalten …“.
// It is `search.changeIndexedLocations` with the volume (or a folder on it) as `.url` payload:
// the non-indexed notice of search results (SRCH-022) and the Index table of Settings ▸ Search
// (SRCH-100) offer it for a local volume whose Spotlight indexing is off. After the user confirms,
// `mdutil -i on <volume>` runs through the administrator path (the vetted allow-list of D-55,
// with the system's authentication prompt). No command renames folders to `.noindex`.

extension SearchRefineCommands {
    /// The mounted volume `url` lies on (the longest mount point that contains it).
    static func volume(containing url: URL, in list: VolumeList) -> VolumeRecord? {
        let path = SearchPaths.path(of: url)
        return list.volumes
            .filter { volume in
                let mount = SearchPaths.path(of: volume.mountPoint)
                return path == mount || path.hasPrefix(mount == "/" ? "/" : mount + "/")
            }
            .max { SearchPaths.path(of: $0.mountPoint).count < SearchPaths.path(of: $1.mountPoint).count }
    }

    /// The volume whose indexing Turn On Indexing can switch on: a local, writable volume that is
    /// not a network share or an optical disc.
    static func indexableVolume(for url: URL, in list: VolumeList) -> VolumeRecord? {
        guard let volume = volume(containing: url, in: list), volume.isLocal, !volume.isNetworkVolume, !volume.isReadOnly,
              volume.kind != .optical else { return nil }
        return volume
    }

    /// Turn On Indexing for This Volume…: offered for a local volume without Spotlight indexing;
    /// hidden for volumes Spotlight already indexes, network shares and read-only media.
    func turnOnIndexingState(for url: URL, in context: CommandContext) -> CommandState {
        guard let volume = Self.indexableVolume(for: url, in: context.app.volumes) else { return .hidden }
        if let status = knownIndexStatus(of: volume), status != .disabled { return .hidden }
        let enabled = environment.administrator != nil && environment.indexStatus != nil && context.app.dialogs != nil
        return CommandState(isEnabled: enabled, title: .text(CommandTexts.turnOnIndexingTitle))
    }

    /// The last index state read for a volume; starts reading it when unknown (`nil` until then).
    private func knownIndexStatus(of volume: VolumeRecord) -> IndexStatus? {
        let key = SearchPaths.path(of: volume.mountPoint)
        if let known = indexStatuses[key] { return known }
        guard let reader = environment.indexStatus, !probingIndexStatuses.contains(key) else { return nil }
        probingIndexStatuses.insert(key)
        let mountPoint = volume.mountPoint
        Task { [weak self] in
            let status = await reader.status(ofVolumeAt: mountPoint)
            self?.indexStatuses[key] = status
            self?.probingIndexStatuses.remove(key)
        }
        return nil
    }

    /// Asks, then runs `mdutil -i on` with administrator rights; a cancelled authentication
    /// changes nothing.
    func turnOnIndexing(for url: URL, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let volume = Self.indexableVolume(for: url, in: app.volumes), let administrator = environment.administrator,
              let reader = environment.indexStatus, let dialogs = app.dialogs else { return .unavailable }
        let name = VolumeNaming.displayName(for: volume)
        let key = SearchPaths.path(of: volume.mountPoint)
        let status = await reader.status(ofVolumeAt: volume.mountPoint)
        indexStatuses[key] = status
        switch status {
        case .disabled:
            break
        case .enabled, .serverSearch:
            context.report(CommandTexts.indexingAlreadyOn(name))
            return .unavailable
        case .unknown:
            // The state could not be read (the item is not offered then): nothing to say.
            Log.search.notice("Turn On Indexing: the volume's Spotlight state is unknown")
            return .unavailable
        }
        let request = AlertRequest(message: CommandTexts.turnOnIndexingQuestion(name), informativeText: CommandTexts.turnOnIndexingDetail, buttons: [
            AlertButton(id: "turnOn", title: CommandTexts.turnOnIndexingButton, role: .default), .cancel,
        ])
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "turnOn" else { return .cancelled }
        do {
            _ = try await administrator.runAsAdministrator(IndexStatusService.turnOnIndexingRequest(for: volume.mountPoint))
        } catch {
            let failure = error.asExplorerError
            if failure.kind == .cancelled { return .cancelled }
            context.report(failure)
            return .performed
        }
        await reader.invalidate(volumeAt: volume.mountPoint)
        indexStatuses[key] = .enabled
        Log.search.notice("Spotlight indexing turned on for a volume")
        context.report(CommandTexts.indexingTurnedOn(name))
        return .performed
    }
}
