import ExplorerCore
import Foundation

/// The identity of a Bonjour service instance.
public struct BonjourServiceID: Sendable, Hashable, Codable {
    /// The instance name ("Alex's Mac mini").
    public var name: String
    /// The service type ("_smb._tcp").
    public var type: String
    /// The domain ("local.").
    public var domain: String

    public init(name: String, type: String, domain: String = "local.") {
        self.name = name
        self.type = type
        self.domain = domain
    }
}

/// A discovered Bonjour service with its TXT record.
public struct BonjourServiceRecord: Sendable, Hashable {
    public var id: BonjourServiceID
    /// The TXT record ("model" → "Macmini9,1").
    public var txt: [String: String]

    public init(id: BonjourServiceID, txt: [String: String] = [:]) {
        self.id = id
        self.txt = txt
    }

    /// The known service type, if any.
    public var serviceType: BonjourServiceType? { BonjourServiceType(rawValue: id.type.trimmingCharacters(in: CharacterSet(charactersIn: "."))) }
}

/// The resolved endpoint of a Bonjour service (`DNSServiceResolve`).
public struct ResolvedEndpoint: Sendable, Hashable, Codable {
    /// The host target without the trailing dot ("mini.local").
    public var hostName: String
    /// The service port.
    public var port: UInt16
    /// The IPv4/IPv6 addresses of the host target.
    public var addresses: [String]

    public init(hostName: String, port: UInt16, addresses: [String] = []) {
        var host = hostName
        while host.hasSuffix(".") { host.removeLast() }
        self.hostName = host
        self.port = port
        self.addresses = addresses
    }
}

/// A device found by WS-Discovery or SSDP (DEV-041, DEV-057).
public struct DiscoveredDevice: Sendable, Hashable {
    /// What a device is, from its WS-Discovery types or UPnP device type.
    public enum Role: String, Sendable, Hashable, Codable {
        case computer
        case printer
        case scanner
        case mediaServer
        case mediaRenderer
        case router
        case other
    }

    /// WS-Discovery or SSDP.
    public var method: DiscoveryMethod
    /// The endpoint identifier (WS-Discovery endpoint reference, SSDP USN).
    public var identifier: String
    /// The friendly name ("Office PC", "FRITZ!Box 7590").
    public var name: String?
    /// The addresses the device answered from.
    public var addresses: Set<String>
    /// What the device is.
    public var role: Role
    /// The manufacturer from the device description.
    public var manufacturer: String?
    /// The model name from the device description.
    public var modelName: String?
    /// The device webpage (SSDP `presentationURL`).
    public var presentationURL: URL?
    /// The workgroup or domain of a Windows computer ("WORKGROUP").
    public var workgroup: String?

    public init(method: DiscoveryMethod, identifier: String, name: String? = nil, addresses: Set<String> = [], role: Role = .other,
                manufacturer: String? = nil, modelName: String? = nil, presentationURL: URL? = nil, workgroup: String? = nil) {
        self.method = method
        self.identifier = identifier
        self.name = name
        self.addresses = addresses
        self.role = role
        self.manufacturer = manufacturer
        self.modelName = modelName
        self.presentationURL = presentationURL
        self.workgroup = workgroup
    }
}

/// Whether a host accepts Remote Desktop connections (DEVICES-G4).
public enum RDPCapability: String, Sendable, Hashable, Codable {
    /// Not probed yet, or the probe was blocked (Local Network denied): the command stays enabled.
    case unknown
    case capable
    case notCapable
}

/// The remote-access capabilities of a computer (DEVICES-G4).
public struct RemoteCapabilities: Sendable, Hashable, Codable {
    /// `_rfb._tcp`: Share Screen… (DEVICES-G2).
    public var screenSharing: Bool
    /// Remote Desktop (port 3389 probe, DEVICES-G3).
    public var rdp: RDPCapability
    /// `_ssh._tcp` or `_sftp-ssh._tcp`.
    public var ssh: Bool
    /// `_http._tcp` or an SSDP presentation URL (DEV-057).
    public var deviceWebpage: Bool

    public init(screenSharing: Bool = false, rdp: RDPCapability = .unknown, ssh: Bool = false, deviceWebpage: Bool = false) {
        self.screenSharing = screenSharing
        self.rdp = rdp
        self.ssh = ssh
        self.deviceWebpage = deviceWebpage
    }
}

/// One host of the Network page: every service and device record that belongs to the same
/// machine, merged (DEV-041, DEVICES-G4).
public struct DiscoveredHost: Sendable, Hashable, Identifiable {
    /// The merge key (stable while the host is visible).
    public var id: String
    /// The name shown ("Alex's Mac mini", "Office PC").
    public var name: String
    /// The group of the Network page.
    public var category: NetworkCategory
    /// The SF Symbol of the host.
    public var symbolName: String
    /// The model ("Macmini9,1", "FRITZ!Box 7590").
    public var model: String?
    /// The manufacturer (SSDP, WS-Discovery).
    public var manufacturer: String?
    /// Resolved host names ("mini.local").
    public var hostNames: Set<String>
    /// Resolved and answering IP addresses.
    public var addresses: Set<String>
    /// The Bonjour services of the host.
    public var services: [BonjourServiceRecord]
    /// The WS-Discovery and SSDP records of the host.
    public var devices: [DiscoveredDevice]
    /// How the host was found (`discoveryMethod`).
    public var discoveryMethods: Set<DiscoveryMethod>
    /// Screen sharing, Remote Desktop, SSH and device webpage (DEVICES-G4).
    public var capabilities: RemoteCapabilities
    /// The device webpage (`network.openDeviceWebpage`, http/https only).
    public var presentationURL: URL?
    /// The workgroup or domain of a Windows computer.
    public var workgroup: String?
    /// Classified as a Windows computer (WS-Discovery `pub:Computer`, NetBIOS name).
    public var isWindows: Bool
    /// The resolved screen-sharing endpoint, when known.
    public var screenSharingEndpoint: ResolvedEndpoint?

    public init(
        id: String, name: String, category: NetworkCategory, symbolName: String, model: String? = nil, manufacturer: String? = nil,
        hostNames: Set<String> = [], addresses: Set<String> = [], services: [BonjourServiceRecord] = [], devices: [DiscoveredDevice] = [],
        discoveryMethods: Set<DiscoveryMethod> = [], capabilities: RemoteCapabilities = RemoteCapabilities(), presentationURL: URL? = nil,
        workgroup: String? = nil, isWindows: Bool = false, screenSharingEndpoint: ResolvedEndpoint? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.symbolName = symbolName
        self.model = model
        self.manufacturer = manufacturer
        self.hostNames = hostNames
        self.addresses = addresses
        self.services = services
        self.devices = devices
        self.discoveryMethods = discoveryMethods
        self.capabilities = capabilities
        self.presentationURL = presentationURL
        self.workgroup = workgroup
        self.isWindows = isWindows
        self.screenSharingEndpoint = screenSharingEndpoint
    }

    /// The Bonjour service types of the host.
    public var serviceTypes: [String] { Array(Set(services.map(\.id.type))).sorted() }

    /// The best host name to connect to: a resolved `.local` name, else an address, else the
    /// Bonjour name as `<name>.local`.
    public var connectionHost: String {
        if let name = hostNames.sorted().first { return name }
        if let address = addresses.sorted().first { return address }
        return Self.localHostName(fromInstanceName: name)
    }

    /// Every name the host is known by (instance name, host names, addresses), for matching
    /// mounted volumes (DEVICES-G1) and saved servers.
    public var knownNames: Set<String> {
        var names = Set(hostNames.map { $0.lowercased() })
        names.formUnion(addresses.map { $0.lowercased() })
        names.insert(name.lowercased())
        names.insert(Self.localHostName(fromInstanceName: name).lowercased())
        for host in hostNames where host.lowercased().hasSuffix(".local") {
            names.insert(String(host.dropLast(".local".count)).lowercased())
        }
        return names
    }

    /// Whether the host offers file shares (it opens to a share list, DEV-043).
    public var hasFileSharing: Bool { services.contains { $0.serviceType?.isFileSharing == true } || category == .computer }

    /// The host as Core's ``NetworkHost`` (for `Location.networkHost`).
    public var networkHost: NetworkHost {
        NetworkHost(name: name, hostName: hostNames.sorted().first, serviceTypes: serviceTypes)
    }

    /// The `networkLocation` property: `smb://host` or `\\host` (DEV-041).
    public func networkLocation(style: AppSettings.NetworkPathStyle) -> String {
        let host = connectionHost
        switch style {
        case .url: return "smb://\(host)"
        case .unc: return "\\\\\(host)"
        }
    }

    /// "Alex's Mac mini" → "Alexs-Mac-mini.local" (the usual Bonjour host name).
    static func localHostName(fromInstanceName name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        var result = ""
        var lastWasDash = false
        for scalar in name.unicodeScalars {
            if allowed.contains(scalar), scalar.isASCII {
                result.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if scalar == " " || scalar == "_" || scalar == "." {
                if !lastWasDash, !result.isEmpty { result.append("-") }
                lastWasDash = true
            }
        }
        while result.hasSuffix("-") { result.removeLast() }
        return (result.isEmpty ? name : result) + ".local"
    }
}

/// Merges Bonjour services, WS-Discovery/SSDP devices and saved servers into hosts (DEVICES-G4).
///
/// Records are one host when they share a Bonjour instance name, a resolved host target or an
/// IP address; a saved server joins the host whose names it matches. Pure and deterministic.
public enum NetworkHostAggregator {
    private enum Member: Hashable {
        case service(BonjourServiceID)
        case device(String)
        case saved(String)
    }

    /// The merged hosts, sorted by category, then name.
    public static func hosts(
        services: [BonjourServiceRecord],
        resolved: [BonjourServiceID: ResolvedEndpoint] = [:],
        devices: [DiscoveredDevice] = [],
        savedServers: [String] = [],
        rdp: [String: RDPCapability] = [:]
    ) -> [DiscoveredHost] {
        var members: [Member] = []
        var parent: [Int] = []
        func find(_ index: Int) -> Int {
            var root = index
            while parent[root] != root { root = parent[root] }
            var current = index
            while parent[current] != root {
                let next = parent[current]
                parent[current] = root
                current = next
            }
            return root
        }
        func union(_ lhs: Int, _ rhs: Int) {
            let left = find(lhs)
            let right = find(rhs)
            if left != right { parent[max(left, right)] = min(left, right) }
        }
        var byKey: [String: Int] = [:]
        func link(_ index: Int, key: String) {
            let key = key.lowercased()
            if let existing = byKey[key] { union(existing, index) } else { byKey[key] = index }
        }
        let sortedServices = services.sorted { ($0.id.name, $0.id.type) < ($1.id.name, $1.id.type) }
        for service in sortedServices {
            let index = members.count
            members.append(.service(service.id))
            parent.append(index)
            link(index, key: "name:" + service.id.name)
            if let endpoint = resolved[service.id] {
                link(index, key: "host:" + endpoint.hostName)
                for address in endpoint.addresses { link(index, key: "ip:" + address) }
            }
        }
        let sortedDevices = devices.sorted { $0.identifier < $1.identifier }
        for device in sortedDevices {
            let index = members.count
            members.append(.device(device.identifier))
            parent.append(index)
            link(index, key: "device:" + device.identifier)
            for address in device.addresses { link(index, key: "ip:" + address) }
        }
        for server in savedServers.map({ $0.lowercased() }).sorted() {
            let index = members.count
            members.append(.saved(server))
            parent.append(index)
            // A saved server joins a host by its name ("nas.local", "nas", an address).
            link(index, key: "host:" + server)
            link(index, key: "ip:" + server)
            if server.hasSuffix(".local") { link(index, key: "host:" + String(server.dropLast(".local".count))) }
            link(index, key: "saved:" + server)
        }
        // Instance names also match host names ("NAS" ↔ "nas.local").
        for (index, member) in members.enumerated() {
            if case .service(let id) = member {
                let local = DiscoveredHost.localHostName(fromInstanceName: id.name).lowercased()
                if let other = byKey["host:" + local] { union(other, index) }
                if let other = byKey["host:" + id.name.lowercased()] { union(other, index) }
            }
        }

        var groups: [Int: [Member]] = [:]
        for index in members.indices { groups[find(index), default: []].append(members[index]) }
        let serviceTable = Dictionary(services.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let deviceTable = Dictionary(devices.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        let hosts = groups.map { root, group -> DiscoveredHost in
            let groupServices = group.compactMap { member -> BonjourServiceRecord? in
                if case .service(let id) = member { return serviceTable[id] } else { return nil }
            }
            let groupDevices = group.compactMap { member -> DiscoveredDevice? in
                if case .device(let id) = member { return deviceTable[id] } else { return nil }
            }
            let saved = group.compactMap { member -> String? in
                if case .saved(let server) = member { return server } else { return nil }
            }
            return makeHost(root: root, services: groupServices, resolved: resolved, devices: groupDevices, saved: saved, rdp: rdp)
        }
        return hosts.sorted { lhs, rhs in
            if lhs.category != rhs.category { return lhs.category < rhs.category }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }

    private static func makeHost(
        root: Int, services: [BonjourServiceRecord], resolved: [BonjourServiceID: ResolvedEndpoint], devices: [DiscoveredDevice],
        saved: [String], rdp: [String: RDPCapability]
    ) -> DiscoveredHost {
        let types = Set(services.compactMap(\.serviceType))
        var hostNames = Set<String>()
        var addresses = Set<String>()
        for service in services {
            if let endpoint = resolved[service.id] {
                hostNames.insert(endpoint.hostName)
                addresses.formUnion(endpoint.addresses)
            }
        }
        for device in devices { addresses.formUnion(device.addresses) }
        for server in saved where !server.isEmpty {
            if isIPAddress(server) { addresses.insert(server) } else { hostNames.insert(server) }
        }
        let fileSharingName = services.first { $0.serviceType?.isFileSharing == true || $0.serviceType == .rfb }?.id.name
        let name = fileSharingName ?? services.first?.id.name ?? devices.compactMap(\.name).first ?? saved.first ?? hostNames.first
            ?? addresses.sorted().first ?? "?"
        let model = services.first { $0.serviceType == .deviceInfo }?.txt["model"]
            ?? services.compactMap { $0.txt["model"] ?? $0.txt["am"] ?? $0.txt["ty"] ?? $0.txt["product"] }.first
            ?? devices.compactMap(\.modelName).first
        let isWindows = devices.contains { $0.role == .computer && ($0.method == .wsDiscovery || $0.method == .netBIOS) }
        let category = category(types: types, devices: devices, hasSaved: !saved.isEmpty, model: model)
        let presentation = devices.compactMap(\.presentationURL).first { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
        let candidates = [name, DiscoveredHost.localHostName(fromInstanceName: name)] + hostNames.sorted() + addresses.sorted()
        let rdpState = candidates.lazy.compactMap { rdp[$0.lowercased()] }.first ?? .unknown
        let capabilities = RemoteCapabilities(
            screenSharing: types.contains(.rfb), rdp: rdpState, ssh: types.contains(.ssh) || types.contains(.sftp),
            deviceWebpage: types.contains(.http) || presentation != nil
        )
        var methods = Set<DiscoveryMethod>()
        if !services.isEmpty { methods.insert(.bonjour) }
        for device in devices { methods.insert(device.method) }
        if !saved.isEmpty { methods.insert(.saved) }
        let rfb = services.first { $0.serviceType == .rfb }.flatMap { resolved[$0.id] }
        let key: String = if let fileSharingName { "bonjour:" + fileSharingName.lowercased() }
            else if let first = services.first { "bonjour:" + first.id.name.lowercased() }
            else if let device = devices.first { "device:" + device.identifier }
            else { "saved:" + (saved.first ?? String(root)) }
        return DiscoveredHost(
            id: key, name: name, category: category,
            symbolName: NetworkHostSymbol.symbol(category: category, model: model, isWindows: isWindows), model: model,
            manufacturer: devices.compactMap(\.manufacturer).first, hostNames: hostNames, addresses: addresses,
            services: services.sorted { $0.id.type < $1.id.type }, devices: devices, discoveryMethods: methods,
            capabilities: capabilities, presentationURL: presentation, workgroup: devices.compactMap(\.workgroup).first,
            isWindows: isWindows, screenSharingEndpoint: rfb
        )
    }

    /// The category of a host from its services and devices.
    static func category(types: Set<BonjourServiceType>, devices: [DiscoveredDevice], hasSaved: Bool, model: String?) -> NetworkCategory {
        let lowerModel = (model ?? "").lowercased()
        if types.contains(where: \.isFileSharing) || types.contains(.rfb) || types.contains(.ssh)
            || devices.contains(where: { $0.role == .computer }) {
            return .computer
        }
        if types.contains(.deviceInfo), !lowerModel.contains("appletv"), types.allSatisfy({ !$0.isDeviceOnly || $0 == .http }) {
            return .computer
        }
        if types.contains(.ipp) || types.contains(.ipps) || types.contains(.printer) || devices.contains(where: { $0.role == .printer }) {
            return .printers
        }
        if types.contains(.uscan) || types.contains(.scanner) || devices.contains(where: { $0.role == .scanner }) { return .scanners }
        if types.contains(.airplay) || types.contains(.raop) || lowerModel.contains("appletv")
            || devices.contains(where: { $0.role == .mediaServer || $0.role == .mediaRenderer }) {
            return .mediaDevices
        }
        if devices.contains(where: { $0.role == .router }) { return .networkInfrastructure }
        if hasSaved, types.isEmpty, devices.isEmpty { return .computer }
        return .otherDevices
    }

    static func isIPAddress(_ text: String) -> Bool {
        var v4 = in_addr()
        var v6 = in6_addr()
        return inet_pton(AF_INET, text, &v4) == 1 || inet_pton(AF_INET6, text, &v6) == 1
    }
}
