import ExplorerCore
import Foundation

/// The provider of `Location.servers` (SRV-004): the servers of a group or of the whole list in
/// their order. The page draws its own rows; the items carry the selection for the commands.
public final class ServersLocationProvider: LocationProvider {
    public let identifier = "servers"
    private let servers: ServerCenter
    private let scheduler: any ModelScheduling

    init(servers: ServerCenter, scheduler: any ModelScheduling) {
        self.servers = servers
        self.scheduler = scheduler
    }

    public func handles(_ location: Location) -> Bool { if case .servers = location { true } else { false } }

    public func capabilities(for location: Location) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: false, canPaste: false, canRenameItems: false, canMoveItemsToTrash: false, canDeleteItems: false, canCutItems: false,
            dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: false, supportsSearch: false, supportsFilters: false,
            supportsHiddenItems: false, isLive: true, hasSections: false, viewTemplate: .network, itemsComeFromSeveralFolders: false
        )
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        guard case .servers(let group) = location else { return EmptyLocationSession() }
        let servers = servers
        return ComputedLocationSession(scheduler: scheduler, observe: { changed in
            [servers.addObserver(changed)]
        }, compute: {
            LocationSnapshot(items: servers.servers(ofOverview: group).map(ServerItems.item(for:)))
        })
    }
}
