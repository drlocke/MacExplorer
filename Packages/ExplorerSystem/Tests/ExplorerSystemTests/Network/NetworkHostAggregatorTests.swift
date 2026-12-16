import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-041, DEV-057, DEVICES-G4: grouping, merging and classification of discovered hosts.
struct NetworkHostAggregatorTests {
    typealias F = NetworkFixtures

    @Test func categoriesInTheFixedOrderWithGermanHeaders() {
        let hosts = NetworkHostAggregator.hosts(services: [
            F.service("Office Printer", .ipp), F.service("Living Room", .airplay), F.service("NAS", .smb),
        ])
        #expect(hosts.map(\.category) == [.computer, .mediaDevices, .printers])
        #expect(hosts.map(\.name) == ["NAS", "Living Room", "Office Printer"])
        #expect(LocalizationOverride.withLanguage("de") { hosts.map(\.category.localizedTitle) } == ["Computer", "Mediengeräte", "Drucker"])
        #expect(LocalizationOverride.withLanguage("en") { NetworkCategory.allCases.map(\.localizedTitle) }
            == ["Computer", "Media Devices", "Network Infrastructure", "Printers", "Scanners", "Other Devices"])
        #expect(LocalizationOverride.withLanguage("de") { NetworkCategory.allCases.map(\.localizedTitle) }
            == ["Computer", "Mediengeräte", "Netzwerkinfrastruktur", "Drucker", "Scanner", "Andere Geräte"])
        #expect(NetworkCategory.allCases.sorted() == NetworkCategory.allCases)
        #expect(NetworkCategory.computer < NetworkCategory.otherDevices)
    }

    @Test func servicesOfOneInstanceMergeWithCapabilities() throws {
        let hosts = NetworkHostAggregator.hosts(services: [
            F.service("Alex's Mac mini", .smb), F.service("Alex's Mac mini", .rfb), F.service("Alex's Mac mini", .ssh),
            F.service("Alex's Mac mini", .deviceInfo, txt: ["model": "Macmini9,1"]),
        ])
        let host = try #require(hosts.first)
        #expect(hosts.count == 1)
        #expect(host.category == .computer)
        #expect(host.capabilities.screenSharing)
        #expect(host.capabilities.ssh)
        #expect(host.capabilities.rdp == .unknown)
        #expect(!host.capabilities.deviceWebpage)
        #expect(host.model == "Macmini9,1")
        #expect(host.symbolName == "desktopcomputer")
        #expect(host.discoveryMethods == [.bonjour])
        #expect(host.serviceTypes == ["_device-info._tcp", "_rfb._tcp", "_smb._tcp", "_ssh._tcp"])
        #expect(host.id == "bonjour:alex's mac mini")
        #expect(host.hasFileSharing)
    }

    @Test func bonjourAndWSDiscoveryWithTheSameAddressAreOneHost() throws {
        let id = F.id("DESKTOP-ABC", .smb)
        let hosts = NetworkHostAggregator.hosts(
            services: [F.service("DESKTOP-ABC", .smb)],
            resolved: [id: ResolvedEndpoint(hostName: "desktop-abc.local.", port: 445, addresses: ["192.168.1.20"])],
            devices: [DiscoveredDevice(method: .wsDiscovery, identifier: "urn:uuid:1", name: "DESKTOP-ABC", addresses: ["192.168.1.20"],
                                       role: .computer, workgroup: "WORKGROUP")]
        )
        let host = try #require(hosts.first)
        #expect(hosts.count == 1)
        #expect(host.discoveryMethods == [.bonjour, .wsDiscovery])
        #expect(host.isWindows)
        #expect(host.workgroup == "WORKGROUP")
        #expect(host.symbolName == "pc")
        #expect(host.hostNames == ["desktop-abc.local"])
        #expect(host.addresses == ["192.168.1.20"])
        #expect(host.connectionHost == "desktop-abc.local")
    }

    @Test func sameResolvedHostTargetMergesDifferentInstanceNames() {
        let smb = F.id("NAS (SMB)", .smb)
        let afp = F.id("NAS (AFP)", .afp)
        let endpoint = ResolvedEndpoint(hostName: "nas.local", port: 445, addresses: ["10.0.0.5"])
        let hosts = NetworkHostAggregator.hosts(services: [F.service("NAS (SMB)", .smb), F.service("NAS (AFP)", .afp)],
                                                resolved: [smb: endpoint, afp: ResolvedEndpoint(hostName: "nas.local", port: 548)])
        #expect(hosts.count == 1)
    }

    @Test func instanceNamesMatchHostNames() {
        let hosts = NetworkHostAggregator.hosts(services: [F.service("NAS", .smb), F.service("Printer", .ipp)],
                                                resolved: [F.id("Printer", .ipp): ResolvedEndpoint(hostName: "nas.local", port: 631)])
        #expect(hosts.count == 1, "“NAS” and a service on nas.local are one machine")
    }

    @Test func savedServersJoinTheirHostOrStandAlone() throws {
        let hosts = NetworkHostAggregator.hosts(services: [F.service("NAS", .smb)],
                                                resolved: [F.id("NAS", .smb): ResolvedEndpoint(hostName: "nas.local", port: 445)],
                                                savedServers: ["NAS.local", "files.example.com", "10.0.0.9"])
        #expect(hosts.count == 3)
        let nas = try #require(hosts.first { $0.name == "NAS" })
        #expect(nas.discoveryMethods == [.bonjour, .saved])
        let saved = try #require(hosts.first { $0.name == "files.example.com" })
        #expect(saved.discoveryMethods == [.saved])
        #expect(saved.category == .computer)
        #expect(saved.hostNames == ["files.example.com"])
        let address = try #require(hosts.first { $0.name == "10.0.0.9" })
        #expect(address.addresses == ["10.0.0.9"])
        #expect(address.hostNames.isEmpty)
    }

    @Test func routersAndMediaServersFromSSDP() throws {
        let router = DiscoveredDevice(method: .ssdp, identifier: "ssdp:uuid:r", name: "FRITZ!Box 7590", addresses: ["192.168.178.1"], role: .router,
                                      manufacturer: "AVM", modelName: "FRITZ!Box 7590", presentationURL: URL(string: "http://fritz.box/"))
        let media = DiscoveredDevice(method: .ssdp, identifier: "ssdp:uuid:m", name: "Plex", addresses: ["192.168.178.30"], role: .mediaServer)
        let insecure = DiscoveredDevice(method: .ssdp, identifier: "ssdp:uuid:x", name: "Camera", addresses: ["192.168.178.40"], role: .other,
                                        presentationURL: URL(string: "ftp://192.168.178.40/"))
        let hosts = NetworkHostAggregator.hosts(services: [], devices: [router, media, insecure])
        #expect(hosts.map(\.category) == [.mediaDevices, .networkInfrastructure, .otherDevices])
        let box = try #require(hosts.first { $0.category == .networkInfrastructure })
        #expect(box.presentationURL == URL(string: "http://fritz.box/"))
        #expect(box.capabilities.deviceWebpage)
        #expect(box.symbolName == "wifi.router")
        #expect(box.manufacturer == "AVM")
        #expect(box.model == "FRITZ!Box 7590")
        #expect(box.discoveryMethods == [.ssdp])
        let camera = try #require(hosts.first { $0.name == "Camera" })
        #expect(camera.presentationURL == nil, "only http and https device webpages are opened")
        #expect(!camera.capabilities.deviceWebpage)
    }

    @Test func classification() {
        typealias A = NetworkHostAggregator
        #expect(A.category(types: [.smb], devices: [], hasSaved: false, model: nil) == .computer)
        #expect(A.category(types: [.rfb], devices: [], hasSaved: false, model: nil) == .computer)
        #expect(A.category(types: [.deviceInfo], devices: [], hasSaved: false, model: "MacBookPro18,3") == .computer)
        #expect(A.category(types: [.deviceInfo, .airplay], devices: [], hasSaved: false, model: "AppleTV14,1") == .mediaDevices)
        #expect(A.category(types: [.airplay, .raop], devices: [], hasSaved: false, model: nil) == .mediaDevices)
        #expect(A.category(types: [.ipp, .http], devices: [], hasSaved: false, model: nil) == .printers)
        #expect(A.category(types: [.uscan], devices: [], hasSaved: false, model: nil) == .scanners)
        #expect(A.category(types: [.http], devices: [], hasSaved: false, model: nil) == .otherDevices)
        #expect(A.category(types: [], devices: [], hasSaved: true, model: nil) == .computer)
        #expect(A.category(types: [], devices: [DiscoveredDevice(method: .wsDiscovery, identifier: "p", role: .printer)], hasSaved: false,
                           model: nil) == .printers)
        #expect(A.category(types: [], devices: [DiscoveredDevice(method: .wsDiscovery, identifier: "s", role: .scanner)], hasSaved: false,
                           model: nil) == .scanners)
    }

    @Test func symbols() {
        #expect(NetworkHostSymbol.symbol(category: .computer, model: "MacBookAir10,1") == "laptopcomputer")
        #expect(NetworkHostSymbol.symbol(category: .computer, model: "iMac21,1") == "desktopcomputer")
        #expect(NetworkHostSymbol.symbol(category: .computer, model: "Mac14,3") == "desktopcomputer")
        #expect(NetworkHostSymbol.symbol(category: .computer, model: "DS920+ Synology") == "server.rack")
        #expect(NetworkHostSymbol.symbol(category: .computer, model: nil) == "server.rack")
        #expect(NetworkHostSymbol.symbol(category: .computer, model: nil, isWindows: true) == "pc")
        #expect(NetworkHostSymbol.symbol(category: .mediaDevices, model: "AppleTV6,2") == "tv")
        #expect(NetworkHostSymbol.symbol(category: .mediaDevices, model: nil) == "hifispeaker")
        #expect(NetworkHostSymbol.symbol(category: .printers, model: nil) == "printer")
        #expect(NetworkHostSymbol.symbol(category: .scanners, model: nil) == "scanner")
        #expect(NetworkHostSymbol.symbol(category: .networkInfrastructure, model: nil) == "wifi.router")
        #expect(NetworkHostSymbol.symbol(category: .otherDevices, model: nil) == "network")
    }

    @Test func rdpResultsAreAttachedByName() throws {
        let hosts = NetworkHostAggregator.hosts(services: [F.service("Office PC", .smb)], rdp: ["office-pc.local": .capable])
        #expect(try #require(hosts.first).capabilities.rdp == .capable)
    }

    @Test func namesAndLocations() {
        #expect(DiscoveredHost.localHostName(fromInstanceName: "Alex's Mac mini") == "Alexs-Mac-mini.local")
        #expect(DiscoveredHost.localHostName(fromInstanceName: "NAS") == "NAS.local")
        #expect(DiscoveredHost.localHostName(fromInstanceName: "Büro PC") == "Bro-PC.local")
        #expect(DiscoveredHost.localHostName(fromInstanceName: "…") == "….local")
        let host = DiscoveredHost(id: "h", name: "Alex's Mac mini", category: .computer, symbolName: "desktopcomputer", hostNames: ["mini.local"],
                                  addresses: ["192.168.1.2", "fe80::1"])
        #expect(host.connectionHost == "mini.local")
        #expect(host.networkLocation(style: .url) == "smb://mini.local")
        #expect(host.networkLocation(style: .unc) == "\\\\mini.local")
        #expect(host.knownNames.isSuperset(of: ["mini.local", "mini", "alex's mac mini", "alexs-mac-mini.local", "192.168.1.2", "fe80::1"]))
        let addressOnly = DiscoveredHost(id: "a", name: "X", category: .computer, symbolName: "pc", addresses: ["10.0.0.2"])
        #expect(addressOnly.connectionHost == "10.0.0.2")
        let nameOnly = DiscoveredHost(id: "n", name: "Studio", category: .computer, symbolName: "pc")
        #expect(nameOnly.connectionHost == "Studio.local")
        #expect(nameOnly.networkHost.name == "Studio")
        #expect(host.networkHost.hostName == "mini.local")
    }

    @Test func discoveryMethodTitles() {
        #expect(LocalizationOverride.withLanguage("en") { DiscoveryMethod.saved.localizedTitle } == "Saved")
        #expect(LocalizationOverride.withLanguage("de") { DiscoveryMethod.saved.localizedTitle } == "Gespeichert")
        #expect(LocalizationOverride.withLanguage("de") { DiscoveryMethod.typed.localizedTitle } == "Eingegeben")
        #expect(LocalizationOverride.withLanguage("en") { DiscoveryMethod.ssdp.localizedTitle } == "UPnP (SSDP)")
    }

    @Test func propertyValuesOfAHost() {
        let host = DiscoveredHost(id: "h", name: "NAS", category: .computer, symbolName: "server.rack", model: "DS920+", hostNames: ["nas.local"],
                                  addresses: ["fe80::2", "192.168.1.5"], services: [F.service("NAS", .smb)], discoveryMethods: [.saved, .bonjour],
                                  workgroup: "WORKGROUP")
        let values = LocalizationOverride.withLanguage("en") { host.propertyValues(style: .unc) }
        #expect(values[.networkCategory] == .string("computer"))
        #expect(values[.networkLocation] == .string("\\\\nas.local"))
        #expect(values[.discoveryMethod] == .strings(["Bonjour", "Saved"]))
        #expect(values[.services] == .strings(["_smb._tcp"]))
        #expect(values[.workgroup] == .string("WORKGROUP"))
        #expect(values[.ipAddress] == .string("192.168.1.5"), "IPv4 first")
        #expect(values[.model] == .string("DS920+"))
    }

    @Test func serviceTypesToBrowse() {
        #expect(BonjourServiceType.browsedTypes(afpClientAvailable: true).contains(.afp))
        #expect(!BonjourServiceType.browsedTypes(afpClientAvailable: false).contains(.afp))
        #expect(BonjourServiceType.browsedTypes(afpClientAvailable: false).count == BonjourServiceType.allCases.count - 1)
        #expect(BonjourServiceType.smb.urlScheme == "smb")
        #expect(BonjourServiceType.webdavs.urlScheme == "https")
        #expect(BonjourServiceType.rfb.urlScheme == "vnc")
        #expect(BonjourServiceType.ipp.urlScheme == nil)
        #expect(NetworkFixtures.service("x", .smb).serviceType == .smb)
        #expect(BonjourServiceRecord(id: BonjourServiceID(name: "x", type: "_smb._tcp.")).serviceType == .smb)
        #expect(BonjourServiceRecord(id: BonjourServiceID(name: "x", type: "_unknown._tcp")).serviceType == nil)
    }
}
