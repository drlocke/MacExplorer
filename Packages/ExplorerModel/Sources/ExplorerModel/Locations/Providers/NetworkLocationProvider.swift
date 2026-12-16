import ExplorerCore
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// The network neighbourhood of the app (PANE-009, DEV-041, DEV-042, DEVICES-G1): discovered
/// hosts, the Local Network access state, share lists and connection states. Discovery runs only
/// while a consumer holds a browsing token (the Network page, an expanded Network node); the
/// host names of mapped drives and saved network locations are always passed to the browser
/// (`discoveryMethod` Saved).
@Observable
public final class NetworkModel {
    /// The discovered and saved hosts, grouped by category in the fixed order, then by name.
    public private(set) var hosts: [DiscoveredHost] = []
    /// The Local Network access state (the DEV-042 banner when denied).
    public private(set) var access: LocalNetworkAccess = .unknown
    /// Whether discovery runs.
    public private(set) var isBrowsing = false

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private let browser: (any NetworkBrowsing)?
    @ObservationIgnored private let shareListing: (any ShareListing)?
    @ObservationIgnored private var consumers = 0
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var tokens: [ObserverToken] = []
    @ObservationIgnored private let observers = ObserverList<Void>()

    init(app: AppModel, browser: (any NetworkBrowsing)?, shares: (any ShareListing)?) {
        self.app = app
        self.browser = browser
        shareListing = shares
    }

    /// Starts following the saved servers (the app calls it once).
    func start() {
        guard tokens.isEmpty, let app else { return }
        tokens.append(.observing(app.stores.networkLocations.changes()) { [weak self] snapshot in
            self?.updateSavedServers(snapshot)
        })
        if let browser {
            let events = browser.events()
            eventTask = Task { [weak self] in
                for await event in events {
                    guard let self else { return }
                    switch event {
                    case .hostsChanged(let list): self.hosts = list
                    case .accessChanged(let state): self.access = state
                    }
                    self.observers.send(())
                }
            }
        }
    }

    /// Stops everything (tear-down).
    func stop() {
        for token in tokens { token.cancel() }
        tokens = []
        eventTask?.cancel()
        eventTask = nil
        if isBrowsing, let browser { Task { await browser.stop() } }
        isBrowsing = false
    }

    /// Observes host and access changes.
    public func addObserver(_ handler: @escaping () -> Void) -> ObserverToken {
        observers.add { handler() }
    }

    /// Starts discovery until the returned token is cancelled or released (reference counted).
    public func beginBrowsing() -> ObserverToken {
        consumers += 1
        if consumers == 1, let browser {
            isBrowsing = true
            Task { [weak self] in
                await browser.start()
                let hosts = await browser.currentHosts()
                let access = await browser.currentAccess()
                guard let self else { return }
                self.hosts = hosts
                self.access = access
                self.observers.send(())
            }
        }
        return ObserverToken { [weak self] in self?.endBrowsing() }
    }

    private func endBrowsing() {
        consumers = max(0, consumers - 1)
        guard consumers == 0, isBrowsing, let browser else { return }
        isBrowsing = false
        Task { await browser.stop() }
    }

    private func updateSavedServers(_ snapshot: NetworkLocationStore.Snapshot) {
        guard let browser else { return }
        var servers = snapshot.mappedDrives.compactMap { $0.url.host(percentEncoded: false) }
        servers += snapshot.networkLocations.compactMap { $0.url.host(percentEncoded: false) }
        let unique = Array(Set(servers.map { $0.lowercased() })).sorted()
        Task { await browser.setSavedServers(unique) }
    }

    // MARK: Address suggestions (NAV-060)

    /// The `\\host` rows of the address bar's AutoSuggest while the typed text names a server:
    /// `\\off` or `smb://off` suggests the discovered and saved computers with file sharing whose
    /// name starts with "off" (case-insensitive), in the Network page order, at most `limit`.
    /// Nothing is suggested once the text continues past the host (the share list takes over)
    /// or does not start like a network path. Discovery runs only while a consumer holds
    /// ``beginBrowsing()``: the address bar holds a token while it shows these rows.
    public func hostSuggestions(for typed: String, limit: Int = 8) -> [NetworkHostSuggestion] {
        guard let request = NetworkHostSuggestion.Request(typed: typed) else { return [] }
        var result: [NetworkHostSuggestion] = []
        for host in hosts where host.hasFileSharing {
            let names = host.knownNames
            guard request.prefix.isEmpty || names.contains(where: { $0.hasPrefix(request.prefix) }) else { continue }
            let connection = host.connectionHost
            let hostName = connection.lowercased().hasSuffix(".local") ? String(connection.dropLast(".local".count)) : connection
            result.append(NetworkHostSuggestion(id: host.id, name: host.name, text: request.style.text(forHost: hostName),
                                                location: .networkHost(host.networkHost), symbolName: host.symbolName))
            if result.count >= limit { break }
        }
        return result
    }

    // MARK: Hosts

    /// The discovered host of a network host location.
    public func host(for networkHost: NetworkHost) -> DiscoveredHost? {
        let names = Set([networkHost.name.lowercased()] + (networkHost.hostName.map { [$0.lowercased()] } ?? []))
        return hosts.first { !$0.knownNames.isDisjoint(with: names) }
    }

    /// The host name to connect to (`smbutil`, mounting).
    public func connectionHost(for networkHost: NetworkHost) -> String {
        networkHost.hostName ?? host(for: networkHost)?.connectionHost ?? networkHost.name
    }

    /// Every name the host is known by.
    public func knownNames(of networkHost: NetworkHost) -> Set<String> {
        var names = host(for: networkHost)?.knownNames ?? []
        names.insert(networkHost.name.lowercased())
        if let hostName = networkHost.hostName?.lowercased() {
            names.insert(hostName)
            if hostName.hasSuffix(".local") { names.insert(String(hostName.dropLast(".local".count))) }
        }
        return names
    }

    /// How MacExplorer is connected to a host (the DEVICES-G1 header).
    public func connectionStatus(of networkHost: NetworkHost) -> NetworkHostConnectionStatus {
        NetworkHostConnectionStatus.status(knownNames: knownNames(of: networkHost), volumes: app?.volumes.volumes ?? [])
    }

    /// The mounted volumes of a host (Disconnect unmounts them).
    public func mountedVolumes(of networkHost: NetworkHost) -> [VolumeRecord] {
        NetworkHostConnectionStatus.mountedVolumes(knownNames: knownNames(of: networkHost), volumes: app?.volumes.volumes ?? [])
    }

    /// The shares of a host.
    public func shares(of networkHost: NetworkHost) async throws -> [NetworkShare] {
        guard let shareListing else { return [] }
        return try await shareListing.shares(of: connectionHost(for: networkHost),
                                             showsHiddenShares: app?.settings[AppSettings.Keys.navigationNetworkShowHiddenShares] ?? false)
    }

    /// The item of a host (the Network location and the tree): hosts with file sharing open
    /// their share list, devices their webpage.
    public func item(for host: DiscoveredHost) -> FileItem {
        let style = app?.settings[AppSettings.Keys.navigationAddressBarNetworkPathStyle] ?? .url
        let target: VirtualItemTarget?
        if host.hasFileSharing {
            target = .location(.networkHost(host.networkHost))
        } else if let page = host.presentationURL {
            target = .openURL(page)
        } else {
            target = nil
        }
        return VirtualItems.item(id: VirtualItems.id("host", host.id), target: target, name: host.name, symbolName: host.symbolName,
                                 typeDescription: host.category.localizedTitle, extra: host.propertyValues(style: style))
    }

    /// The item of a share: a mounted share opens its mount point (connected badge), an
    /// unmounted one mounts first; printers open Printers & Scanners (DEV-043).
    public func item(for share: NetworkShare, of networkHost: NetworkHost) -> FileItem {
        let host = connectionHost(for: networkHost)
        let id = VirtualItems.id("share", host.lowercased() + "/" + share.name)
        var extra: [PropertyKey: PropertyValue] = [:]
        if let comment = share.comment, !comment.isEmpty { extra[.comments] = .string(comment) }
        let shareURL = share.url(host: host)
        if let shareURL { extra[.networkLocation] = .string(shareURL.absoluteString) }
        switch share.kind {
        case .disk:
            if let volume = mountedVolume(of: share, host: networkHost) {
                return VirtualItems.item(id: id, target: .location(.folderLocation(volume.mountPoint)), name: share.name, kind: .folder,
                                         symbolName: "externaldrive.connected.to.line.below", status: .connected,
                                         typeDescription: share.kind.localizedTitle, extra: extra)
            }
            return VirtualItems.item(id: id, target: shareURL.map { .mount($0) }, name: share.name, kind: .folder,
                                     symbolName: "externaldrive.connected.to.line.below", typeDescription: share.kind.localizedTitle, extra: extra)
        case .printer, .pipe, .device, .other:
            return VirtualItems.item(id: id, target: .openURL(SpecialFolders.printersSettingsURL), name: share.name, symbolName: "printer",
                                     typeDescription: share.kind.localizedTitle, extra: extra)
        }
    }

    /// The mounted volume of a share of a host, if any.
    public func mountedVolume(of share: NetworkShare, host networkHost: NetworkHost) -> VolumeRecord? {
        mountedVolumes(of: networkHost).first { volume in
            guard let remount = volume.remountURL else { return false }
            let shareName = remount.pathComponents.dropFirst().first ?? ""
            return shareName.compare(share.name, options: [.caseInsensitive]) == .orderedSame
        }
    }
}

/// A `\\host` row of the address bar's AutoSuggest (NAV-060, ``NetworkModel/hostSuggestions(for:limit:)``).
public nonisolated struct NetworkHostSuggestion: Hashable, Sendable, Identifiable {
    /// The typed network path the suggestions complete.
    struct Request: Hashable, Sendable {
        /// How the user writes network paths.
        enum Style: Hashable, Sendable {
            /// `\\host` (Windows).
            case unc
            /// `//host`.
            case slashes
            /// `smb://host`.
            case url

            func text(forHost host: String) -> String {
                switch self {
                case .unc: "\\\\" + host
                case .slashes: "//" + host
                case .url: "smb://" + host
                }
            }
        }

        /// The style of the typed text.
        var style: Style
        /// The typed host prefix, lowercased ("" right after `\\`).
        var prefix: String

        /// The request of typed text; `nil` when the text is not a host prefix.
        init?(typed: String) {
            let text = typed.trimmingCharacters(in: .whitespaces)
            let rest: Substring
            if text.hasPrefix("\\\\") {
                style = .unc
                rest = text.dropFirst(2)
            } else if text.lowercased().hasPrefix("smb://") {
                style = .url
                rest = text.dropFirst(6)
            } else if text.hasPrefix("//") {
                style = .slashes
                rest = text.dropFirst(2)
            } else {
                return nil
            }
            guard !rest.contains("\\"), !rest.contains("/") else { return nil }
            prefix = rest.lowercased()
        }
    }

    /// The host's identity.
    public var id: String
    /// The name shown ("Office NAS").
    public var name: String
    /// What choosing the row puts into the address field (`\\office-nas`, in the typed style).
    public var text: String
    /// The host's share list (`Location.networkHost`).
    public var location: Location
    /// The SF Symbol of the host.
    public var symbolName: String

    /// A suggestion.
    public init(id: String, name: String, text: String, location: Location, symbolName: String) {
        self.id = id
        self.name = name
        self.text = text
        self.location = location
        self.symbolName = symbolName
    }
}

/// The provider of `Location.network` (DEV-041): the hosts of ``NetworkModel`` as virtual items
/// with the Network columns (`networkCategory`, `workgroup`, `networkLocation`, …), grouped by
/// category through the Network template; discovery runs while a tab shows the location.
public final class NetworkLocationProvider: LocationProvider {
    public let identifier = "network"
    /// The network model.
    public let network: NetworkModel
    private let scheduler: any ModelScheduling

    init(network: NetworkModel, scheduler: any ModelScheduling) {
        self.network = network
        self.scheduler = scheduler
    }

    public func handles(_ location: Location) -> Bool { location == .network }

    public func capabilities(for location: Location) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: false, canPaste: false, canRenameItems: false, canMoveItemsToTrash: false, canDeleteItems: false, canCutItems: false,
            dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: false, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: false, isLive: true, hasSections: false, viewTemplate: .network, itemsComeFromSeveralFolders: false
        )
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        let network = network
        return ComputedLocationSession(scheduler: scheduler, observe: { changed in
            [network.beginBrowsing(), network.addObserver(changed)]
        }, compute: {
            LocationSnapshot(items: network.hosts.map(network.item(for:)))
        })
    }
}

/// The provider of `Location.networkHost` (DEV-043): the disk and printer shares of a server
/// (`smbutil view`, `$` shares only with `navigation.network.showHiddenShares`). Mounted shares
/// open their mount point and carry the connected badge; unmounted shares mount when opened. The
/// list follows mounts and unmounts.
public final class NetworkHostLocationProvider: LocationProvider {
    public let identifier = "networkHost"
    /// The network model.
    public let network: NetworkModel
    private weak var app: AppModel?
    private let scheduler: any ModelScheduling

    init(network: NetworkModel, app: AppModel) {
        self.network = network
        self.app = app
        scheduler = app.scheduler
    }

    public func handles(_ location: Location) -> Bool {
        if case .networkHost = location { return true }
        return false
    }

    public func capabilities(for location: Location) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: false, canPaste: false, canRenameItems: false, canMoveItemsToTrash: false, canDeleteItems: false, canCutItems: false,
            dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: false, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: false, isLive: true, hasSections: false, viewTemplate: .networkHost, itemsComeFromSeveralFolders: false
        )
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        guard case .networkHost(let host) = location else { return EmptyLocationSession() }
        let network = network
        var shares: [NetworkShare]?
        return ComputedLocationSession(scheduler: scheduler, observe: { [weak app] changed in
            guard let app else { return [] }
            return [app.addObserver { event in
                if case .volumesChanged = event { changed() }
            }, app.observeSettings([AppSettings.Keys.navigationNetworkShowHiddenShares.name]) {
                shares = nil
                changed()
            }]
        }, onReload: {
            shares = nil
        }, compute: {
            do {
                let list: [NetworkShare]
                if let cached = shares {
                    list = cached
                } else {
                    list = try await network.shares(of: host)
                    shares = list
                }
                return LocationSnapshot(items: list.map { network.item(for: $0, of: host) })
            } catch {
                shares = nil
                return .failed(LocationFailure(kind: .unavailable(remountURL: nil), error: error.asExplorerError))
            }
        })
    }
}
