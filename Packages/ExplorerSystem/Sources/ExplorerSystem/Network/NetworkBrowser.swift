import ExplorerCore
import Foundation

/// Whether MacExplorer may use the local network (DEV-042, DEV-201).
public enum LocalNetworkAccess: String, Sendable, Hashable {
    /// Nothing is known yet (the first browse triggers the system prompt).
    case unknown
    case granted
    /// Denied in Privacy & Security ▸ Local Network: the banner is shown.
    case denied

    /// The deep link of the banner and `network.settings`.
    public static let privacySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!

    /// "Local network access is turned off. Network computers and devices aren't visible. Click
    /// to open Privacy settings…" (DEV-042).
    public static var bannerText: String { loc("network.localNetwork.banner") }
}

/// An event of the network browser.
public enum NetworkBrowserEvent: Sendable, Hashable {
    /// The hosts changed (added, removed, merged, resolved, capabilities changed).
    case hostsChanged([DiscoveredHost])
    /// Local Network access changed.
    case accessChanged(LocalNetworkAccess)
}

/// Discovers computers and devices on the local network (DEV-041, DEV-042, DEV-057, PANE-009,
/// DEVICES-G1, DEVICES-G4).
///
/// Bonjour (`NWBrowser`) for every type of ``BonjourServiceType``, resolution of each service
/// (at most four at once) for host names and addresses, WS-Discovery and SSDP rounds for
/// devices without Bonjour, and the saved servers (`discoveryMethod` "Saved"). Records of the
/// same machine are merged by ``NetworkHostAggregator``. Removals are published at once, so a
/// host that goes away disappears within a second.
///
/// The Local Network access state follows the browser's own evidence first (Bonjour states,
/// services, discovery rounds) and otherwise the process-wide ``LocalNetworkPrivacyMonitor``,
/// which also carries denials seen by mounts and probes (DEV-201). The browser follows the
/// monitor from its creation on, also while it is not browsing.
public actor NetworkBrowser {
    /// Tunables of the browser.
    public struct Configuration: Sendable, Hashable {
        /// Browse `_afpovertcp._tcp` (only where the AFP client exists; `nil` detects it).
        public var browsesAFP: Bool?
        /// The length of one WS-Discovery/SSDP round.
        public var discoveryRoundDuration: Duration
        /// The pause between two discovery rounds while browsing.
        public var discoveryRoundInterval: Duration
        /// The time limit of one resolution.
        public var resolveTimeout: Duration
        /// The most resolutions that run at once.
        public var maximumConcurrentResolves: Int
        /// The coalescing delay for additions and changes (removals are published at once).
        public var debounce: Duration

        public init(browsesAFP: Bool? = nil, discoveryRoundDuration: Duration = .seconds(2), discoveryRoundInterval: Duration = .seconds(60),
                    resolveTimeout: Duration = .seconds(5), maximumConcurrentResolves: Int = 4, debounce: Duration = .milliseconds(100)) {
            self.browsesAFP = browsesAFP
            self.discoveryRoundDuration = discoveryRoundDuration
            self.discoveryRoundInterval = discoveryRoundInterval
            self.resolveTimeout = resolveTimeout
            self.maximumConcurrentResolves = max(1, maximumConcurrentResolves)
            self.debounce = debounce
        }
    }

    private let bonjour: any BonjourBrowsing
    private let deviceDiscovery: (any DeviceDiscovering)?
    private let rdpProber: RemoteDesktopProber?
    private let clock: any MonitoringClock
    private let configuration: Configuration
    private let privacy: LocalNetworkPrivacyMonitor
    private let hub = DeviceEventHub<NetworkBrowserEvent>()
    private let privacyFollower = OwnedTask()

    private var services: [BonjourServiceID: BonjourServiceRecord] = [:]
    private var resolved: [BonjourServiceID: ResolvedEndpoint] = [:]
    private var pendingResolves: [BonjourServiceID] = []
    private var resolving: Set<BonjourServiceID> = []
    private var devices: [DiscoveredDevice] = []
    private var savedServers: [String] = []
    private var typedHosts: Set<String> = []
    private var browserStates: [String: BonjourBrowserState] = [:]
    private var discoveryDenied = false
    private var currentHosts: [DiscoveredHost] = []
    private var currentAccess: LocalNetworkAccess
    /// The process-wide access as last known: the monitor's latest report, or what this browser
    /// reported itself.
    private var processAccess: LocalNetworkAccess
    /// The own evidence of the latest update (reported when it changes).
    private var lastOwnEvidence: LocalNetworkAccess?
    private var tasks: [Task<Void, Never>] = []
    private var publishTask: Task<Void, Never>?
    private var isRunning = false

    /// - Parameters:
    ///   - bonjour, deviceDiscovery, rdpProber, clock: the discovery sources (tests inject fakes).
    ///   - configuration: the tunables.
    ///   - privacy: the Local Network privacy state shared with mounts and probes (DEV-201);
    ///     tests inject their own monitor.
    public init(bonjour: any BonjourBrowsing = SystemBonjourBrowser(), deviceDiscovery: (any DeviceDiscovering)? = MulticastDeviceDiscovery(),
                rdpProber: RemoteDesktopProber? = RemoteDesktopProber(), clock: any MonitoringClock = SystemMonitoringClock(),
                configuration: Configuration = Configuration(), privacy: LocalNetworkPrivacyMonitor = .shared) {
        self.bonjour = bonjour
        self.deviceDiscovery = deviceDiscovery
        self.rdpProber = rdpProber
        self.clock = clock
        self.configuration = configuration
        self.privacy = privacy
        // Subscribe before reading the state, so no report falls between the two.
        let observations = privacy.observations()
        let known = privacy.access
        currentAccess = known
        processAccess = known
        privacyFollower.start { [weak self] in
            for await observation in observations {
                guard let self else { return }
                await self.follow(observation)
            }
        }
    }

    deinit {
        privacyFollower.cancel()
    }

    /// Events from now on.
    public nonisolated func events() -> AsyncStream<NetworkBrowserEvent> { hub.subscribe() }

    /// The current hosts, grouped by category in the fixed order, then by name.
    public var hosts: [DiscoveredHost] { currentHosts }

    /// The Local Network access state.
    public var access: LocalNetworkAccess { currentAccess }

    /// Whether the browser runs.
    public var isBrowsing: Bool { isRunning }

    /// The service types browsed on this Mac.
    public nonisolated func browsedTypes() -> [BonjourServiceType] {
        BonjourServiceType.browsedTypes(afpClientAvailable: configuration.browsesAFP ?? NetworkProtocolSupport.system().isSupported(.afp))
    }

    /// Starts browsing (Network page or Network node visible). Calling it again has no effect.
    public func start() {
        guard !isRunning else { return }
        isRunning = true
        let stream = bonjour.browse(types: browsedTypes().map(\.rawValue))
        tasks.append(Task { [weak self] in
            for await event in stream {
                await self?.handle(event)
            }
        })
        if let deviceDiscovery {
            let clock = clock
            let duration = configuration.discoveryRoundDuration
            let interval = configuration.discoveryRoundInterval
            tasks.append(Task { [weak self] in
                while !Task.isCancelled {
                    let result = await deviceDiscovery.discover(duration: duration)
                    guard !Task.isCancelled else { return }
                    await self?.apply(result)
                    do { try await clock.sleep(for: interval) } catch { return }
                }
            })
        }
    }

    /// Stops browsing and forgets the discovered services (saved servers stay).
    public func stop() {
        for task in tasks { task.cancel() }
        tasks.removeAll()
        publishTask?.cancel()
        publishTask = nil
        isRunning = false
        services.removeAll()
        resolved.removeAll()
        pendingResolves.removeAll()
        devices.removeAll()
        browserStates.removeAll()
        rebuild(publishImmediately: true)
    }

    /// The saved servers (host names of mapped drives and network locations, DEV-044, DEV-049).
    public func setSavedServers(_ servers: [String]) {
        savedServers = servers.map { $0.lowercased() }.filter { !$0.isEmpty }
        rebuild(publishImmediately: true)
    }

    /// Adds a host the user typed (Connect to Server, address bar); it qualifies for the RDP probe.
    public func addTypedHost(_ host: String) {
        let name = host.lowercased()
        guard !name.isEmpty else { return }
        typedHosts.insert(name)
        rebuild(publishImmediately: true)
    }

    /// The host with an identifier.
    public func host(id: String) -> DiscoveredHost? { currentHosts.first { $0.id == id } }

    /// The host known by a name ("nas.local", "NAS", an address).
    public func host(named name: String) -> DiscoveredHost? {
        let lower = name.lowercased()
        return currentHosts.first { $0.knownNames.contains(lower) }
    }

    /// Runs a WS-Discovery/SSDP round now (the Refresh command on the Network page).
    public func refreshDevices() async {
        guard let deviceDiscovery else { return }
        apply(await deviceDiscovery.discover(duration: configuration.discoveryRoundDuration))
    }

    /// Probes Remote Desktop for a host that is shown or selected (DEVICES-G4); `explicit` for
    /// a user action on a non-local host.
    @discardableResult
    public func probeRemoteDesktop(_ host: DiscoveredHost, explicit: Bool = false) async -> RDPCapability {
        guard let rdpProber else { return .unknown }
        let result = await rdpProber.capability(of: host, explicit: explicit || typedHosts.contains(host.connectionHost.lowercased()))
        if await rdpProber.sawPolicyDenial { setDiscoveryDenied(true) }
        rdpCache = await rdpProber.cachedCapabilities
        rebuild(publishImmediately: true)
        return result
    }

    /// The screen-sharing endpoint of a host (resolving `_rfb._tcp` when needed, DEVICES-G2).
    public func screenSharingEndpoint(of host: DiscoveredHost) async -> ResolvedEndpoint? {
        if let endpoint = host.screenSharingEndpoint { return endpoint }
        guard let service = host.services.first(where: { $0.serviceType == .rfb }) else { return nil }
        if let endpoint = resolved[service.id] { return endpoint }
        guard let endpoint = try? await bonjour.resolve(service.id, timeout: configuration.resolveTimeout) else { return nil }
        resolved[service.id] = endpoint
        rebuild(publishImmediately: false)
        return endpoint
    }

    // MARK: Events

    private func handle(_ event: BonjourBrowseEvent) {
        switch event {
        case .added(let record), .changed(let record):
            services[record.id] = record
            enqueueResolve(record.id)
            updateAccess()
            rebuild(publishImmediately: false)
        case .removed(let id):
            services.removeValue(forKey: id)
            resolved.removeValue(forKey: id)
            pendingResolves.removeAll { $0 == id }
            rebuild(publishImmediately: true)
        case .state(let type, let state):
            browserStates[type] = state
            updateAccess()
        }
    }

    private func apply(_ result: DeviceDiscoveryResult) {
        switch result {
        case .devices(let found):
            devices = found
            setDiscoveryDenied(false)
        case .localNetworkDenied:
            devices = []
            setDiscoveryDenied(true)
        }
        rebuild(publishImmediately: true)
    }

    private func setDiscoveryDenied(_ denied: Bool) {
        discoveryDenied = denied
        updateAccess()
    }

    /// A report of the process-wide monitor (a mount or probe elsewhere, another browser, or
    /// this browser's own). Reports of mounts and probes are answered when browsing shows
    /// otherwise; reports of browsers never are.
    private func follow(_ observation: LocalNetworkObservation) {
        processAccess = observation.access
        updateAccess(answeringReport: observation.source != .discovery)
    }

    /// What browsing itself shows, `nil` without evidence. Local Network denial affects every
    /// browser; a single denied service type (for example one missing from `NSBonjourServices`)
    /// does not count as a denial while others work.
    private func ownEvidence() -> LocalNetworkAccess? {
        let states = Array(browserStates.values)
        if !states.isEmpty, states.allSatisfy(\.isPolicyDenied) { return .denied }
        if !services.isEmpty || states.contains(.ready) { return .granted }
        if discoveryDenied || states.contains(where: \.isPolicyDenied) { return .denied }
        return nil
    }

    /// The browser's own evidence wins; it is reported to the monitor when it changes or when
    /// it contradicts a report of a mount or probe. Without evidence the monitor's state applies
    /// (DEV-201: a denied mount or probe shows the banner).
    private func updateAccess(answeringReport: Bool = false) {
        let access: LocalNetworkAccess
        if let own = ownEvidence() {
            access = own
            let changed = own != lastOwnEvidence
            lastOwnEvidence = own
            if changed || answeringReport, own != processAccess {
                processAccess = own
                privacy.report(own == .denied ? .denied(.discovery) : .granted(.discovery))
            }
        } else if processAccess != .unknown {
            access = processAccess
        } else {
            access = currentAccess
        }
        guard access != currentAccess else { return }
        currentAccess = access
        hub.publish(.accessChanged(access))
    }

    // MARK: Resolution

    private func enqueueResolve(_ id: BonjourServiceID) {
        guard resolved[id] == nil, !resolving.contains(id), !pendingResolves.contains(id) else { return }
        pendingResolves.append(id)
        startResolvesIfPossible()
    }

    private func startResolvesIfPossible() {
        while resolving.count < configuration.maximumConcurrentResolves, !pendingResolves.isEmpty {
            let id = pendingResolves.removeFirst()
            guard services[id] != nil else { continue }
            resolving.insert(id)
            let bonjour = bonjour
            let timeout = configuration.resolveTimeout
            Task { [weak self] in
                let endpoint = try? await bonjour.resolve(id, timeout: timeout)
                await self?.finishResolve(id, endpoint: endpoint)
            }
        }
    }

    private func finishResolve(_ id: BonjourServiceID, endpoint: ResolvedEndpoint?) {
        resolving.remove(id)
        if let endpoint, services[id] != nil {
            resolved[id] = endpoint
            rebuild(publishImmediately: false)
        }
        startResolvesIfPossible()
    }

    // MARK: Hosts

    /// The saved servers and the hosts the user typed (typed hosts stay when the saved list changes).
    private var knownServers: [String] {
        savedServers + typedHosts.sorted().filter { !savedServers.contains($0) }
    }

    /// The merged hosts, typed ones marked with ``DiscoveryMethod/typed``.
    private func currentAggregation() -> [DiscoveredHost] {
        let hosts = NetworkHostAggregator.hosts(services: Array(services.values), resolved: resolved, devices: devices,
                                                savedServers: knownServers, rdp: rdpCache)
        return hosts.map { host -> DiscoveredHost in
            guard host.knownNames.contains(where: typedHosts.contains) else { return host }
            var copy = host
            copy.discoveryMethods.insert(.typed)
            if !host.knownNames.contains(where: savedServers.contains) { copy.discoveryMethods.remove(.saved) }
            return copy
        }
    }

    private func rebuild(publishImmediately: Bool) {
        let marked = currentAggregation()
        guard marked != currentHosts else { return }
        currentHosts = marked
        if publishImmediately {
            publishTask?.cancel()
            publishTask = nil
            hub.publish(.hostsChanged(marked))
        } else if publishTask == nil {
            let delay = configuration.debounce
            publishTask = Task { [weak self] in
                try? await Task.sleep(for: delay)
                await self?.publishNow()
            }
        }
    }

    private var rdpCache: [String: RDPCapability] = [:]

    private func publishNow() async {
        publishTask = nil
        if let rdpProber { rdpCache = await rdpProber.cachedCapabilities }
        currentHosts = currentAggregation()
        hub.publish(.hostsChanged(currentHosts))
    }
}
