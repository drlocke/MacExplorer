import dnssd
import ExplorerCore
import Foundation
import Network
import Testing
@testable import ExplorerSystem

/// DEV-041, DEV-057, DEV-201: SSDP, WS-Discovery, NetBIOS and the local-network address rules.
@Suite(.timeLimit(.minutes(3)))
struct DeviceDiscoveryTests {
    @Test func localNetworkAddresses() {
        let local = ["10.1.2.3", "172.16.0.1", "172.31.255.255", "192.168.1.20", "169.254.3.4", "127.0.0.1", "nas.local", "nas.local.", "NAS",
                     "fe80::1", "fe80::1%en0", "[fe80::1]", "fd12:3456::1", "::1"]
        for host in local { #expect(LocalNetworkAddress.isLocal(host), "\(host)") }
        let remote = ["8.8.8.8", "172.32.0.1", "172.15.0.1", "192.169.1.1", "example.com", "files.example.com", "2001:db8::1"]
        for host in remote { #expect(!LocalNetworkAddress.isLocal(host), "\(host)") }
    }

    @Test func multicastSocketsAreNotInheritedByChildProcesses() throws {
        // OPS-G018: FD_CLOEXEC is set right after socket() (macOS has no SOCK_CLOEXEC).
        let socketFD = try #require(MulticastExchange.makeSocket())
        defer { close(socketFD) }
        let flags = fcntl(socketFD, F_GETFD)
        #expect(flags >= 0)
        #expect(flags & FD_CLOEXEC != 0)
    }

    // MARK: SSDP

    @Test func ssdpSearchRequest() {
        let text = String(decoding: SSDPProtocol.searchRequest(maxWait: 3), as: UTF8.self)
        #expect(text.hasPrefix("M-SEARCH * HTTP/1.1\r\n"))
        #expect(text.contains("HOST: 239.255.255.250:1900\r\n"))
        #expect(text.contains("MAN: \"ssdp:discover\"\r\n"))
        #expect(text.contains("MX: 3\r\n"))
        #expect(text.contains("ST: ssdp:all\r\n"))
        #expect(text.hasSuffix("\r\n\r\n"))
        #expect(SSDPProtocol.group == "239.255.255.250" && SSDPProtocol.port == 1900)
    }

    @Test func ssdpResponsesAreParsedCaseInsensitively() throws {
        let response = """
        HTTP/1.1 200 OK\r
        CACHE-CONTROL: max-age=1800\r
        location: http://192.168.178.1:49000/igddesc.xml\r
        SERVER: FRITZ!Box 7590 UPnP/1.0 AVM FRITZ!Box 7590 154.07.57\r
        ST: urn:schemas-upnp-org:device:InternetGatewayDevice:1\r
        USN: uuid:75802409-bccb-40e7-8e6c-3431C4B3A1E2::urn:schemas-upnp-org:device:InternetGatewayDevice:1\r
        \r

        """
        let parsed = try #require(SSDPProtocol.parseResponse(Data(response.utf8)))
        #expect(parsed.location == URL(string: "http://192.168.178.1:49000/igddesc.xml"))
        #expect(parsed.searchTarget == "urn:schemas-upnp-org:device:InternetGatewayDevice:1")
        #expect(parsed.deviceIdentifier == "uuid:75802409-bccb-40e7-8e6c-3431C4B3A1E2")
        #expect(parsed.server?.hasPrefix("FRITZ!Box") == true)
        let notify = "NOTIFY * HTTP/1.1\nNT: urn:schemas-upnp-org:device:MediaServer:1\nUSN: uuid:abc\n\n"
        #expect(SSDPProtocol.parseResponse(Data(notify.utf8))?.searchTarget == "urn:schemas-upnp-org:device:MediaServer:1")
        #expect(SSDPProtocol.parseResponse(Data("HTTP/1.1 404 Not Found\r\n\r\n".utf8)) == nil)
        #expect(SSDPProtocol.parseResponse(Data("M-SEARCH * HTTP/1.1\r\n".utf8)) == nil)
    }

    @Test func upnpDescriptionsResolveThePresentationURL() {
        let xml = """
        <?xml version="1.0"?>
        <root xmlns="urn:schemas-upnp-org:device-1-0">
          <device>
            <deviceType>urn:schemas-upnp-org:device:InternetGatewayDevice:1</deviceType>
            <friendlyName>FRITZ!Box 7590</friendlyName>
            <manufacturer>AVM Berlin</manufacturer>
            <modelName>FRITZ!Box 7590</modelName>
            <presentationURL>/start.lua</presentationURL>
            <deviceList><device><deviceType>urn:schemas-upnp-org:device:WANDevice:1</deviceType><friendlyName>WANDevice</friendlyName></device></deviceList>
          </device>
        </root>
        """
        let description = SSDPProtocol.parseDescription(Data(xml.utf8), location: URL(string: "http://192.168.178.1:49000/igddesc.xml"))
        #expect(description.friendlyName == "FRITZ!Box 7590", "the root device's fields")
        #expect(description.manufacturer == "AVM Berlin")
        #expect(description.modelName == "FRITZ!Box 7590")
        #expect(description.deviceType == "urn:schemas-upnp-org:device:InternetGatewayDevice:1")
        #expect(description.presentationURL == URL(string: "http://192.168.178.1:49000/start.lua"))
        let withBase = "<root><URLBase>http://10.0.0.2:80/</URLBase><device><presentationURL>index.html</presentationURL></device></root>"
        #expect(SSDPProtocol.parseDescription(Data(withBase.utf8), location: nil).presentationURL == URL(string: "http://10.0.0.2:80/index.html"))
        #expect(SSDPProtocol.parseDescription(Data("not xml".utf8), location: nil).friendlyName == nil)
    }

    @Test func upnpRoles() {
        #expect(SSDPProtocol.role(of: ["urn:schemas-upnp-org:device:InternetGatewayDevice:1"]) == .router)
        #expect(SSDPProtocol.role(of: ["urn:schemas-wifialliance-org:device:WFADevice:1"]) == .router)
        #expect(SSDPProtocol.role(of: ["urn:schemas-upnp-org:device:MediaServer:1"]) == .mediaServer)
        #expect(SSDPProtocol.role(of: ["urn:schemas-upnp-org:device:MediaRenderer:1"]) == .mediaRenderer)
        #expect(SSDPProtocol.role(of: ["urn:schemas-upnp-org:device:Printer:1"]) == .printer)
        #expect(SSDPProtocol.role(of: ["urn:schemas-upnp-org:device:Scanner:1"]) == .scanner)
        #expect(SSDPProtocol.role(of: ["upnp:rootdevice"]) == .other)
    }

    // MARK: WS-Discovery

    @Test func wsDiscoveryProbe() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let text = String(decoding: WSDiscoveryProtocol.probe(messageID: id), as: UTF8.self)
        #expect(text.contains("<wsa:Action>http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</wsa:Action>"))
        #expect(text.contains("<wsd:Types>wsdp:Device</wsd:Types>"))
        #expect(text.contains("urn:uuid:11111111-2222-3333-4444-555555555555"))
        #expect(WSDiscoveryProtocol.port == 3702)
        let get = String(decoding: WSDiscoveryProtocol.metadataRequest(endpoint: "urn:uuid:a&b", messageID: id), as: UTF8.self)
        #expect(get.contains("<wsa:To>urn:uuid:a&amp;b</wsa:To>"))
        #expect(get.contains("http://schemas.xmlsoap.org/ws/2004/09/transfer/Get"))
    }

    @Test func probeMatchesAreParsed() {
        let xml = """
        <soap:Envelope xmlns:soap="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://schemas.xmlsoap.org/ws/2004/08/addressing"
          xmlns:wsd="http://schemas.xmlsoap.org/ws/2005/04/discovery" xmlns:pub="http://schemas.microsoft.com/windows/pub/2005/07"
          xmlns:wsdp="http://schemas.xmlsoap.org/ws/2006/02/devprof">
          <soap:Body><wsd:ProbeMatches>
            <wsd:ProbeMatch><wsa:EndpointReference><wsa:Address>urn:uuid:aaaa</wsa:Address></wsa:EndpointReference>
              <wsd:Types>wsdp:Device pub:Computer</wsd:Types><wsd:XAddrs>http://192.168.1.20:5357/aaaa/</wsd:XAddrs></wsd:ProbeMatch>
            <wsd:ProbeMatch><wsa:EndpointReference><wsa:Address>urn:uuid:bbbb</wsa:Address></wsa:EndpointReference>
              <wsd:Types>wsdp:Device wprt:PrintDeviceType</wsd:Types><wsd:XAddrs>http://192.168.1.30/ws/ http://[fe80::1]/ws/</wsd:XAddrs></wsd:ProbeMatch>
            <wsd:ProbeMatch><wsd:Types>wsdp:Device</wsd:Types></wsd:ProbeMatch>
          </wsd:ProbeMatches></soap:Body></soap:Envelope>
        """
        let matches = WSDiscoveryProtocol.parseProbeMatches(Data(xml.utf8))
        #expect(matches.map(\.endpoint) == ["urn:uuid:aaaa", "urn:uuid:bbbb"], "matches without an endpoint are dropped")
        #expect(matches[0].role == .computer)
        #expect(matches[0].transportAddresses == [URL(string: "http://192.168.1.20:5357/aaaa/")])
        #expect(matches[1].role == .printer)
        #expect(matches[1].transportAddresses.count == 2)
        #expect(WSDiscoveryProtocol.ProbeMatch(endpoint: "x", types: ["wscn:ScanDeviceType"], transportAddresses: []).role == .scanner)
        #expect(WSDiscoveryProtocol.ProbeMatch(endpoint: "x", types: ["wsdp:Device"], transportAddresses: []).role == .other)
    }

    @Test func windowsComputerMetadata() {
        let xml = """
        <soap:Envelope><soap:Body><wsx:Metadata><wsx:MetadataSection>
          <wsdp:ThisModel><wsdp:Manufacturer>Microsoft Corporation</wsdp:Manufacturer><wsdp:ModelName>Windows</wsdp:ModelName></wsdp:ThisModel>
          <wsdp:ThisDevice><wsdp:FriendlyName>Microsoft Publication Service Device Host</wsdp:FriendlyName></wsdp:ThisDevice>
          <pub:Computer>DESKTOP-ABC/Workgroup:WORKGROUP</pub:Computer>
        </wsx:MetadataSection></wsx:Metadata></soap:Body></soap:Envelope>
        """
        let metadata = WSDiscoveryProtocol.parseMetadata(Data(xml.utf8))
        #expect(metadata.computerName == "DESKTOP-ABC")
        #expect(metadata.workgroup == "WORKGROUP")
        #expect(metadata.manufacturer == "Microsoft Corporation")
        #expect(metadata.modelName == "Windows")
        let domain = WSDiscoveryProtocol.parseMetadata(Data("<x><pub:Computer>SRV01/Domain:CORP</pub:Computer></x>".utf8))
        #expect(domain.computerName == "SRV01")
        #expect(domain.workgroup == "CORP")
        let plain = WSDiscoveryProtocol.parseMetadata(Data("<x><pub:Computer>PC</pub:Computer></x>".utf8))
        #expect(plain.computerName == "PC")
        #expect(plain.workgroup == nil)
    }

    @Test func ipAddressDetection() {
        #expect(NetworkHostAggregator.isIPAddress("192.168.1.1"))
        #expect(NetworkHostAggregator.isIPAddress("fe80::1"))
        #expect(!NetworkHostAggregator.isIPAddress("nas.local"))
        #expect(!NetworkHostAggregator.isIPAddress("999.1.1.1"))
    }

    @Test func resolvedEndpointsDropTheTrailingDot() {
        #expect(ResolvedEndpoint(hostName: "mini.local.", port: 445).hostName == "mini.local")
        #expect(ResolvedEndpoint(hostName: "mini.local", port: 445).hostName == "mini.local")
    }

    @Test func bonjourPolicyDenialDetection() {
        #expect(SystemBonjourBrowser.isPolicyDenied(.dns(DNSServiceErrorType(dnsServicePolicyDenied))))
        #expect(!SystemBonjourBrowser.isPolicyDenied(.dns(DNSServiceErrorType(-65537))))
        #expect(!SystemBonjourBrowser.isPolicyDenied(.posix(.ENETDOWN)))
        #expect(dnsServicePolicyDenied == -65570)
    }
}
