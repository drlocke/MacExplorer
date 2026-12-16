import Darwin
import ExplorerCore
import Foundation

/// Addresses on the local network (RFC 1918, link-local, unique-local, `.local` names), for
/// the Local Network privacy rules (DEV-201) and the SSDP/WS-Discovery fetches.
public enum LocalNetworkAddress {
    /// Whether `host` is on the local network.
    public static func isLocal(_ host: String) -> Bool {
        var host = host.lowercased()
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if let percent = host.firstIndex(of: "%") { host = String(host[..<percent]) }
        if host.hasSuffix(".local") || host.hasSuffix(".local.") || !host.contains(".") && !host.contains(":") { return true }
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 {
            let value = UInt32(bigEndian: v4.s_addr)
            let a = value >> 24, b = (value >> 16) & 0xFF
            return a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || (a == 169 && b == 254) || a == 127
        }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 {
            let first = withUnsafeBytes(of: v6) { $0[0] }
            let second = withUnsafeBytes(of: v6) { $0[1] }
            let isLinkLocal = first == 0xFE && second & 0xC0 == 0x80
            let isUniqueLocal = first & 0xFE == 0xFC
            let isLoopback = host == "::1"
            return isLinkLocal || isUniqueLocal || isLoopback
        }
        return false
    }
}

// MARK: - SSDP (DEV-041, DEV-057)

/// The SSDP M-SEARCH exchange and UPnP device descriptions.
public enum SSDPProtocol {
    /// The multicast group.
    public static let group = "239.255.255.250"
    /// The SSDP port.
    public static let port: UInt16 = 1900

    /// The M-SEARCH request for all devices.
    public static func searchRequest(maxWait: Int = 2) -> Data {
        Data(("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: \(maxWait)\r\nST: ssdp:all\r\n\r\n").utf8)
    }

    /// One SSDP response.
    public struct Response: Sendable, Hashable {
        /// `LOCATION`: the device description document.
        public var location: URL?
        /// `ST` (or `NT` of a NOTIFY): the device or service type.
        public var searchTarget: String?
        /// The unique service name ("uuid:…::urn:…").
        public var usn: String?
        /// `SERVER`: the operating system and product.
        public var server: String?

        /// The device UUID of the USN ("uuid:1234").
        public var deviceIdentifier: String? {
            guard let usn else { return nil }
            return usn.components(separatedBy: "::").first
        }
    }

    /// Parses an SSDP response (HTTP-style headers, case-insensitive).
    public static func parseResponse(_ data: Data) -> Response? {
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.components(separatedBy: "\r\n").flatMap { $0.components(separatedBy: "\n") }
        guard let status = lines.first, status.uppercased().hasPrefix("HTTP/1.1 200") || status.uppercased().hasPrefix("NOTIFY") else {
            return nil
        }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).uppercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        return Response(location: headers["LOCATION"].flatMap(URL.init(string:)), searchTarget: headers["ST"] ?? headers["NT"],
                        usn: headers["USN"], server: headers["SERVER"])
    }

    /// The fields of a UPnP device description.
    public struct Description: Sendable, Hashable {
        /// `deviceType` ("urn:schemas-upnp-org:device:InternetGatewayDevice:1").
        public var deviceType: String?
        /// `friendlyName` ("FRITZ!Box 7590").
        public var friendlyName: String?
        /// `manufacturer`.
        public var manufacturer: String?
        /// `modelName`.
        public var modelName: String?
        /// `presentationURL`, resolved against `URLBase` or the location (the device webpage).
        public var presentationURL: URL?
    }

    /// Parses a UPnP device description (the root device's fields), resolving a relative
    /// `presentationURL` against `URLBase` or the description's location.
    public static func parseDescription(_ data: Data, location: URL?) -> Description {
        let fields = XMLFieldCollector.collect(data, fields: ["deviceType", "friendlyName", "manufacturer", "modelName", "presentationURL", "URLBase"])
        var presentation: URL?
        if let raw = fields["presentationURL"]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            let base = fields["URLBase"].flatMap(URL.init(string:)) ?? location
            presentation = URL(string: raw, relativeTo: base)?.absoluteURL
        }
        return Description(deviceType: fields["deviceType"], friendlyName: fields["friendlyName"], manufacturer: fields["manufacturer"],
                           modelName: fields["modelName"], presentationURL: presentation)
    }

    /// The role of a UPnP device type or search target.
    public static func role(of types: [String]) -> DiscoveredDevice.Role {
        let text = types.joined(separator: " ").lowercased()
        if text.contains("internetgatewaydevice") || text.contains("wandevice") || text.contains("wfadevice") || text.contains("landevice") {
            return .router
        }
        if text.contains("mediaserver") { return .mediaServer }
        if text.contains("mediarenderer") { return .mediaRenderer }
        if text.contains("printer") { return .printer }
        if text.contains("scanner") { return .scanner }
        return .other
    }
}

// MARK: - WS-Discovery (DEV-041)

/// The WS-Discovery Probe exchange and the WS-Transfer metadata of Windows computers.
public enum WSDiscoveryProtocol {
    /// The multicast group.
    public static let group = "239.255.255.250"
    /// The WS-Discovery port.
    public static let port: UInt16 = 3702

    /// The Probe for devices (`wsdp:Device`).
    public static func probe(messageID: UUID = UUID()) -> Data {
        Data("""
        <?xml version="1.0" encoding="utf-8"?>\
        <soap:Envelope xmlns:soap="http://www.w3.org/2003/05/soap-envelope" \
        xmlns:wsa="http://schemas.xmlsoap.org/ws/2004/08/addressing" \
        xmlns:wsd="http://schemas.xmlsoap.org/ws/2005/04/discovery" \
        xmlns:wsdp="http://schemas.xmlsoap.org/ws/2006/02/devprof">\
        <soap:Header><wsa:To>urn:schemas-xmlsoap-org:ws:2005:04:discovery</wsa:To>\
        <wsa:Action>http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</wsa:Action>\
        <wsa:MessageID>urn:uuid:\(messageID.uuidString.lowercased())</wsa:MessageID></soap:Header>\
        <soap:Body><wsd:Probe><wsd:Types>wsdp:Device</wsd:Types></wsd:Probe></soap:Body></soap:Envelope>
        """.utf8)
    }

    /// The WS-Transfer Get for a device's metadata.
    public static func metadataRequest(endpoint: String, messageID: UUID = UUID()) -> Data {
        Data("""
        <?xml version="1.0" encoding="utf-8"?>\
        <soap:Envelope xmlns:soap="http://www.w3.org/2003/05/soap-envelope" \
        xmlns:wsa="http://schemas.xmlsoap.org/ws/2004/08/addressing">\
        <soap:Header><wsa:To>\(escaped(endpoint))</wsa:To>\
        <wsa:Action>http://schemas.xmlsoap.org/ws/2004/09/transfer/Get</wsa:Action>\
        <wsa:MessageID>urn:uuid:\(messageID.uuidString.lowercased())</wsa:MessageID>\
        <wsa:ReplyTo><wsa:Address>http://schemas.xmlsoap.org/ws/2004/08/addressing/role/anonymous</wsa:Address></wsa:ReplyTo>\
        </soap:Header><soap:Body/></soap:Envelope>
        """.utf8)
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    /// One ProbeMatch.
    public struct ProbeMatch: Sendable, Hashable {
        /// The endpoint reference ("urn:uuid:…").
        public var endpoint: String
        /// The WS-Discovery types ("wsdp:Device pub:Computer").
        public var types: [String]
        /// `XAddrs`: where the device's metadata is fetched.
        public var transportAddresses: [URL]

        /// The role from the WS-Discovery types.
        public var role: DiscoveredDevice.Role {
            let text = types.joined(separator: " ").lowercased()
            if text.contains("computer") { return .computer }
            if text.contains("printdevicetype") || text.contains("printer") { return .printer }
            if text.contains("scandevicetype") || text.contains("scanner") { return .scanner }
            return .other
        }
    }

    /// Parses a ProbeMatches message.
    public static func parseProbeMatches(_ data: Data) -> [ProbeMatch] {
        XMLFieldCollector.records(data, recordElement: "ProbeMatch", fields: ["Address", "Types", "XAddrs"]).compactMap { record in
            guard let endpoint = record["Address"]?.trimmingCharacters(in: .whitespacesAndNewlines), !endpoint.isEmpty else { return nil }
            let types = (record["Types"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
            let addresses = (record["XAddrs"] ?? "").split(whereSeparator: \.isWhitespace).compactMap { URL(string: String($0)) }
            return ProbeMatch(endpoint: endpoint, types: types, transportAddresses: addresses)
        }
    }

    /// The metadata of a device.
    public struct Metadata: Sendable, Hashable {
        /// The computer name ("DESKTOP-ABC").
        public var computerName: String?
        /// The workgroup or domain ("WORKGROUP").
        public var workgroup: String?
        /// The friendly name of the device host.
        public var friendlyName: String?
        /// The manufacturer.
        public var manufacturer: String?
        /// The model name.
        public var modelName: String?
    }

    /// Parses the WS-Transfer Get response (`pub:Computer` = "NAME/Workgroup:WORKGROUP" or
    /// "NAME/Domain:CORP").
    public static func parseMetadata(_ data: Data) -> Metadata {
        let fields = XMLFieldCollector.collect(data, fields: ["Computer", "FriendlyName", "Manufacturer", "ModelName"])
        var name: String?
        var workgroup: String?
        if let computer = fields["Computer"]?.trimmingCharacters(in: .whitespacesAndNewlines), !computer.isEmpty {
            let parts = computer.split(separator: "/", maxSplits: 1).map(String.init)
            name = parts.first
            if parts.count > 1, let colon = parts[1].firstIndex(of: ":") {
                workgroup = String(parts[1][parts[1].index(after: colon)...])
            }
        }
        return Metadata(computerName: name, workgroup: workgroup, friendlyName: fields["FriendlyName"], manufacturer: fields["Manufacturer"],
                        modelName: fields["ModelName"])
    }
}

/// Collects element texts by local name (namespace prefixes ignored) with `XMLParser`.
final class XMLFieldCollector: NSObject, XMLParserDelegate {
    private let fields: Set<String>
    private let recordElement: String?
    private var current: String?
    private var text = ""
    private var values: [String: String] = [:]
    private var records: [[String: String]] = []
    private var record: [String: String]?

    private init(fields: Set<String>, recordElement: String?) {
        self.fields = fields
        self.recordElement = recordElement
    }

    /// The first value of each field in the document.
    static func collect(_ data: Data, fields: Set<String>) -> [String: String] {
        let collector = XMLFieldCollector(fields: fields, recordElement: nil)
        let parser = XMLParser(data: data)
        parser.delegate = collector
        parser.shouldProcessNamespaces = false
        parser.parse()
        return collector.values
    }

    /// The field values inside each `recordElement`.
    static func records(_ data: Data, recordElement: String, fields: Set<String>) -> [[String: String]] {
        let collector = XMLFieldCollector(fields: fields, recordElement: recordElement)
        let parser = XMLParser(data: data)
        parser.delegate = collector
        parser.parse()
        return collector.records
    }

    private static func localName(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init) ?? name
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        let name = Self.localName(elementName)
        if name == recordElement { record = [:] }
        if fields.contains(name) {
            current = name
            text = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if current != nil { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        let name = Self.localName(elementName)
        if let current, current == name {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if record != nil {
                if record?[name] == nil { record?[name] = value }
            } else if values[name] == nil {
                values[name] = value
            }
            self.current = nil
        }
        if name == recordElement, let finished = record {
            records.append(finished)
            record = nil
        }
    }
}

// MARK: - Transport

/// The result of a device discovery round.
public enum DeviceDiscoveryResult: Sendable, Hashable {
    case devices([DiscoveredDevice])
    /// Local Network access is denied (DEV-042, DEV-201).
    case localNetworkDenied
}

/// Finds devices without Bonjour (WS-Discovery and SSDP). Production:
/// ``MulticastDeviceDiscovery``; tests inject fixed devices.
public protocol DeviceDiscovering: Sendable {
    /// One discovery round of `duration`.
    func discover(duration: Duration) async -> DeviceDiscoveryResult
}

/// Fetches small HTTP documents on the local network (SSDP descriptions, WS-Transfer metadata).
public protocol LocalHTTPFetching: Sendable {
    /// GET (`body == nil`) or POST a document; throws on failure or timeout.
    func fetch(_ url: URL, body: Data?, contentType: String?, timeout: Duration) async throws -> Data
}

/// `URLSession` with an ephemeral configuration, no cookies and no cache.
public struct URLSessionLocalHTTPFetcher: LocalHTTPFetching {
    public init() {}

    public func fetch(_ url: URL, body: Data?, contentType: String?, timeout: Duration) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: DeviceSupport.seconds(timeout))
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = DeviceSupport.seconds(timeout)
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ExplorerError(.network(.unreachable), url: url, itemName: url.host(), code: http.statusCode)
        }
        return data
    }
}

/// Sends one datagram to a multicast group and collects the unicast answers (BSD sockets on a
/// private queue).
enum MulticastExchange {
    /// One received datagram and its sender.
    struct Datagram: Sendable {
        var data: Data
        var address: String
    }

    enum Outcome: Sendable {
        case responses([Datagram])
        case denied
        case failed
    }

    /// A UDP socket that child processes never inherit: macOS has no `SOCK_CLOEXEC`, so
    /// `FD_CLOEXEC` is set right after `socket()` (OPS-G018). `nil` when either call fails (the
    /// socket is closed again).
    static func makeSocket() -> Int32? {
        let socketFD = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard socketFD >= 0 else { return nil }
        let flags = fcntl(socketFD, F_GETFD)
        guard flags >= 0, fcntl(socketFD, F_SETFD, flags | FD_CLOEXEC) == 0 else {
            close(socketFD)
            return nil
        }
        return socketFD
    }

    static func exchange(_ message: Data, group: String, port: UInt16, duration: Duration) -> Outcome {
        guard let socketFD = makeSocket() else { return .failed }
        defer { close(socketFD) }
        var ttl: UInt8 = 2
        setsockopt(socketFD, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))
        var timeout = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(socketFD, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        inet_pton(AF_INET, group, &address.sin_addr)
        let sent = message.withUnsafeBytes { bytes in
            withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(socketFD, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        if sent < 0 {
            return errno == EHOSTUNREACH || errno == EPERM || errno == EACCES || errno == ENETUNREACH ? .denied : .failed
        }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: duration)
        var responses: [Datagram] = []
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while clock.now < deadline {
            var sender = sockaddr_storage()
            var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let count = withUnsafeMutablePointer(to: &sender) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(socketFD, &buffer, buffer.count, 0, $0, &length) }
            }
            if count > 0 {
                let host = withUnsafePointer(to: &sender) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { numericHost($0) }
                }
                responses.append(Datagram(data: Data(buffer.prefix(count)), address: host ?? ""))
            }
        }
        return .responses(responses)
    }
}

/// WS-Discovery and SSDP over UDP multicast (DEV-041, DEV-057).
///
/// Whether macOS requires the multicast entitlement for these sockets in a non-sandboxed
/// Developer ID app is a verification item (DEV-041 notes); when sending fails with a policy
/// error the round reports ``DeviceDiscoveryResult/localNetworkDenied`` and only Bonjour
/// discovery remains.
public struct MulticastDeviceDiscovery: DeviceDiscovering {
    private let fetcher: any LocalHTTPFetching
    private let usesSSDP: Bool
    private let usesWSDiscovery: Bool
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.multicast")

    public init(fetcher: any LocalHTTPFetching = URLSessionLocalHTTPFetcher(), usesSSDP: Bool = true, usesWSDiscovery: Bool = true) {
        self.fetcher = fetcher
        self.usesSSDP = usesSSDP
        self.usesWSDiscovery = usesWSDiscovery
    }

    public func discover(duration: Duration) async -> DeviceDiscoveryResult {
        var devices: [DiscoveredDevice] = []
        var denied = false
        if usesSSDP {
            let outcome = await queue.perform { MulticastExchange.exchange(SSDPProtocol.searchRequest(), group: SSDPProtocol.group,
                                                                              port: SSDPProtocol.port, duration: duration) }
            switch outcome {
            case .denied: denied = true
            case .failed: break
            case .responses(let responses): devices += await ssdpDevices(responses)
            }
        }
        if usesWSDiscovery {
            let outcome = await queue.perform { MulticastExchange.exchange(WSDiscoveryProtocol.probe(), group: WSDiscoveryProtocol.group,
                                                                              port: WSDiscoveryProtocol.port, duration: duration) }
            switch outcome {
            case .denied: denied = true
            case .failed: break
            case .responses(let responses): devices += await wsDevices(responses)
            }
        }
        if denied, devices.isEmpty { return .localNetworkDenied }
        return .devices(devices)
    }

    private func ssdpDevices(_ responses: [MulticastExchange.Datagram]) async -> [DiscoveredDevice] {
        var byDevice: [String: (response: SSDPProtocol.Response, types: [String], address: String)] = [:]
        for datagram in responses {
            let address = datagram.address
            guard let response = SSDPProtocol.parseResponse(datagram.data), let identifier = response.deviceIdentifier ?? response.location?.absoluteString
            else { continue }
            var entry = byDevice[identifier] ?? (response, [], address)
            if let target = response.searchTarget { entry.types.append(target) }
            if entry.response.location == nil { entry.response.location = response.location }
            byDevice[identifier] = entry
        }
        var devices: [DiscoveredDevice] = []
        for (identifier, entry) in byDevice {
            var description = SSDPProtocol.Description()
            if let location = entry.response.location, location.scheme == "http", let host = location.host(), LocalNetworkAddress.isLocal(host),
               let data = try? await fetcher.fetch(location, body: nil, contentType: nil, timeout: .seconds(3)) {
                description = SSDPProtocol.parseDescription(data, location: location)
            }
            let role = SSDPProtocol.role(of: entry.types + [description.deviceType].compactMap { $0 })
            devices.append(DiscoveredDevice(method: .ssdp, identifier: "ssdp:" + identifier, name: description.friendlyName,
                                            addresses: entry.address.isEmpty ? [] : [entry.address], role: role,
                                            manufacturer: description.manufacturer, modelName: description.modelName,
                                            presentationURL: description.presentationURL))
        }
        return devices
    }

    private func wsDevices(_ responses: [MulticastExchange.Datagram]) async -> [DiscoveredDevice] {
        var matches: [String: (match: WSDiscoveryProtocol.ProbeMatch, address: String)] = [:]
        for datagram in responses {
            for match in WSDiscoveryProtocol.parseProbeMatches(datagram.data) where matches[match.endpoint] == nil {
                matches[match.endpoint] = (match, datagram.address)
            }
        }
        var devices: [DiscoveredDevice] = []
        for (endpoint, entry) in matches {
            var metadata = WSDiscoveryProtocol.Metadata()
            if let transport = entry.match.transportAddresses.first(where: { $0.host().map(LocalNetworkAddress.isLocal) ?? false }),
               let data = try? await fetcher.fetch(transport, body: WSDiscoveryProtocol.metadataRequest(endpoint: endpoint),
                                                   contentType: "application/soap+xml", timeout: .seconds(3)) {
                metadata = WSDiscoveryProtocol.parseMetadata(data)
            }
            devices.append(DiscoveredDevice(method: .wsDiscovery, identifier: "wsd:" + endpoint,
                                            name: metadata.computerName ?? metadata.friendlyName,
                                            addresses: entry.address.isEmpty ? [] : [entry.address], role: entry.match.role,
                                            manufacturer: metadata.manufacturer, modelName: metadata.modelName, workgroup: metadata.workgroup))
        }
        return devices
    }
}
