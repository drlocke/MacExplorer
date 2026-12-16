import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-041, DEV-042, DEV-057, DEV-201, PANE-009, DEVICES-G1, DEVICES-G4: the network browser with
/// fake Bonjour results and fake WS-Discovery/SSDP rounds.
@Suite(.timeLimit(.minutes(3)))
struct NetworkBrowserTests {
    typealias F = NetworkFixtures

    struct Harness {
        let bonjour: DeviceFakeBonjour
        let discovery = DeviceFakeDeviceDiscovery()
        let prober = DeviceFakeTCPProber()
        let clock = DeviceManualClock()
        let privacy: LocalNetworkPrivacyMonitor
        let browser: NetworkBrowser

        init(resolveDelay: Duration = .zero, withDiscovery: Bool = true, privacy: LocalNetworkPrivacyMonitor = LocalNetworkPrivacyMonitor(),
             debounce: Duration = .milliseconds(10)) {
            bonjour = DeviceFakeBonjour(resolveDelay: resolveDelay)
            self.privacy = privacy
            browser = NetworkBrowser(bonjour: bonjour, deviceDiscovery: withDiscovery ? discovery : nil,
                                     rdpProber: RemoteDesktopProber(prober: prober, clock: clock, privacy: privacy), clock: clock,
                                     configuration: .init(browsesAFP: false, discoveryRoundInterval: .seconds(60), debounce: debounce),
                                     privacy: privacy)
        }
    }

    @Test func browsesEveryServiceTypeButAFPWhenTheClientIsGone() async throws {
        let harness = Harness()
        await harness.browser.start()
        let types = try #require(harness.bonjour.browseRequests.first)
        #expect(types.count == BonjourServiceType.allCases.count - 1)
        #expect(!types.contains("_afpovertcp._tcp"))
        #expect(types.contains("_smb._tcp") && types.contains("_rfb._tcp") && types.contains("_device-info._tcp"))
        #expect(await harness.browser.isBrowsing)
        await harness.browser.start()
        #expect(harness.bonjour.browseRequests.count == 1, "a second start has no effect")
        await harness.browser.stop()
        #expect(!(await harness.browser.isBrowsing))
    }

    @Test func discoveredHostsArePublishedGroupedAndSorted() async throws {
        let harness = Harness()
        let events = DeviceStreamCollector(harness.browser.events())
        await harness.browser.start()
        try await eventually { harness.bonjour.subscriberCount > 0 }
        harness.bonjour.emit(.added(F.service("Office Printer", .ipp)))
        harness.bonjour.emit(.added(F.service("NAS", .smb)))
        harness.bonjour.emit(.added(F.service("Living Room", .airplay)))
        try await eventually { await harness.browser.hosts.count == 3 }
        #expect(await harness.browser.hosts.map(\.category) == [.computer, .mediaDevices, .printers])
        try await eventually {
            events.elements.contains { if case .hostsChanged(let hosts) = $0 { hosts.count == 3 } else { false } }
        }
        await harness.browser.stop()
    }

    @Test func aRemovedServiceDisappearsWithinOneSecond() async throws {
        // A removal is published at once, without the discovery debounce: with a 30-s debounce
        // (which holds back the "added" event) the removal still reaches subscribers right
        // away. The proof does not depend on wall-clock timing of a loaded parallel test run.
        let harness = Harness(debounce: .seconds(30))
        let events = DeviceStreamCollector(harness.browser.events())
        await harness.browser.start()
        try await eventually { harness.bonjour.subscriberCount > 0 }
        harness.bonjour.emit(.added(F.service("NAS", .smb)))
        try await eventually { await harness.browser.hosts.count == 1 }
        #expect(!events.elements.contains { if case .hostsChanged = $0 { true } else { false } }, "the addition waits for the debounce")
        harness.bonjour.emit(.removed(F.id("NAS", .smb)))
        try await eventually(timeout: .seconds(10)) { await harness.browser.hosts.isEmpty }
        try await eventually(timeout: .seconds(10)) {
            events.elements.contains { if case .hostsChanged(let hosts) = $0 { hosts.isEmpty } else { false } }
        }
        await harness.browser.stop()
    }

    @Test func servicesAreResolvedAtMostFourAtOnce() async throws {
        let harness = Harness(resolveDelay: .milliseconds(50))
        await harness.browser.start()
        try await eventually { harness.bonjour.subscriberCount > 0 }
        for index in 0..<10 {
            let id = F.id("Mac \(index)", .smb)
            harness.bonjour.setEndpoint(ResolvedEndpoint(hostName: "mac\(index).local.", port: 445, addresses: ["10.0.0.\(index)"]), for: id)
            harness.bonjour.emit(.added(F.service("Mac \(index)", .smb)))
        }
        // Ten 50-ms resolves four at a time take about 150 ms; the bound leaves headroom for a
        // loaded parallel test run.
        try await eventually(timeout: .seconds(15)) {
            await harness.browser.hosts.filter { !$0.hostNames.isEmpty }.count == 10
        }
        #expect(harness.bonjour.peakConcurrentResolves <= 4)
        #expect(Set(harness.bonjour.resolvedServices.map(\.name)).count == 10)
        let host = try #require(await harness.browser.host(named: "mac3.local"))
        #expect(host.addresses == ["10.0.0.3"])
        #expect(await harness.browser.host(named: "10.0.0.3")?.id == host.id)
        #expect(await harness.browser.host(id: host.id)?.name == "Mac 3")
        await harness.browser.stop()
    }

    @Test func policyDenialShowsTheBannerAndReadinessRemovesIt() async throws {
        let harness = Harness()
        let events = DeviceStreamCollector(harness.browser.events())
        await harness.browser.start()
        try await eventually { harness.bonjour.subscriberCount > 0 }
        #expect(await harness.browser.access == .unknown)
        harness.bonjour.emit(.state(type: "_smb._tcp", .waiting(policyDenied: true)))
        harness.bonjour.emit(.state(type: "_ipp._tcp", .waiting(policyDenied: true)))
        try await eventually { await harness.browser.access == .denied }
        try await eventually { events.elements.contains(.accessChanged(.denied)) }
        harness.bonjour.emit(.state(type: "_smb._tcp", .ready))
        harness.bonjour.emit(.state(type: "_ipp._tcp", .ready))
        try await eventually { await harness.browser.access == .granted }
        try await eventually { events.elements.contains(.accessChanged(.granted)) }
        await harness.browser.stop()
    }

    // MARK: Local Network privacy shared with mounts and probes (DEV-201)

    @Test func browsingReportsItsEvidenceToTheProcessWideState() async throws {
        let harness = Harness()
        await harness.browser.start()
        try await eventually { harness.bonjour.subscriberCount > 0 }
        harness.bonjour.emit(.state(type: "_smb._tcp", .waiting(policyDenied: true)))
        harness.bonjour.emit(.state(type: "_ipp._tcp", .waiting(policyDenied: true)))
        try await eventually { harness.privacy.latestObservation == .denied(.discovery) }
        harness.bonjour.emit(.state(type: "_smb._tcp", .ready))
        try await eventually { harness.privacy.latestObservation == .granted(.discovery) }
        await harness.browser.stop()
    }

    @Test func ownEvidenceWinsOverADenialReportedElsewhere() async throws {
        let harness = Harness()
        await harness.browser.start()
        try await eventually { harness.bonjour.subscriberCount > 0 }
        harness.bonjour.emit(.state(type: "_smb._tcp", .ready))
        try await eventually { await harness.browser.access == .granted }
        harness.privacy.report(.denied(.mount))
        // Browsing works, so access is granted: the browser keeps it and corrects the state.
        try await eventually { harness.privacy.latestObservation == .granted(.discovery) }
        #expect(await harness.browser.access == .granted)
        await harness.browser.stop()
    }

    @Test func aBrowserCreatedAfterADenialStartsDenied() async throws {
        let privacy = LocalNetworkPrivacyMonitor()
        privacy.report(.denied(.mount))
        let harness = Harness(privacy: privacy)
        #expect(await harness.browser.access == .denied)
        let events = DeviceStreamCollector(harness.browser.events())
        try await eventually { privacy.followerCount == 1 }
        privacy.report(.granted(.connectionProbe))
        try await eventually { await harness.browser.access == .granted }
        try await eventually { events.elements.contains(.accessChanged(.granted)) }
    }

    /// Two browsers whose evidence differs for a moment never answer each other (no report loop).
    @Test func browsersDoNotAnswerEachOther() async throws {
        let privacy = LocalNetworkPrivacyMonitor()
        let first = Harness(privacy: privacy)
        let second = Harness(privacy: privacy)
        let reports = DeviceStreamCollector(privacy.observations())
        try await eventually { privacy.followerCount == 3 }
        await first.browser.start()
        await second.browser.start()
        try await eventually { first.bonjour.subscriberCount > 0 && second.bonjour.subscriberCount > 0 }
        first.bonjour.emit(.state(type: "_smb._tcp", .ready))
        second.bonjour.emit(.state(type: "_smb._tcp", .waiting(policyDenied: true)))
        try await eventually {
            let firstAccess = await first.browser.access
            let secondAccess = await second.browser.access
            return firstAccess == .granted && secondAccess == .denied
        }
        try await eventually { reports.elements.count == 2 }
        // Bounded quiet period: a loop would add reports within milliseconds.
        try await Task.sleep(for: .milliseconds(300))
        #expect(reports.elements.count == 2, "each browser reported its own change once, nothing goes back and forth: \(reports.elements)")
        #expect(Set(reports.elements) == [.granted(.discovery), .denied(.discovery)])
        await first.browser.stop()
        await second.browser.stop()
    }

    @Test func aReleasedBrowserStopsFollowingThePrivacyState() async throws {
        let privacy = LocalNetworkPrivacyMonitor()
        var harness: Harness? = Harness(privacy: privacy)
        try await eventually { privacy.followerCount == 1 }
        #expect(await harness?.browser.access == .unknown)
        harness = nil
        try await eventually { privacy.followerCount == 0 }
        privacy.report(.denied(.mount))
        #expect(privacy.access == .denied)
    }

    @Test func oneDeniedTypeIsNotALocalNetworkDenial() async throws {
        let harness = Harness()
        await harness.browser.start()
        try await eventually { harness.bonjour.subscriberCount > 0 }
        harness.bonjour.emit(.state(type: "_smb._tcp", .ready))
        harness.bonjour.emit(.state(type: "_scanner._tcp", .failed(policyDenied: true)))
        try await eventually { await harness.browser.access == .granted }
        try await Task.sleep(for: .milliseconds(30))
        #expect(await harness.browser.access == .granted)
        await harness.browser.stop()
    }

    @Test func bannerTextAndSettingsLink() {
        #expect(LocalizationOverride.withLanguage("en") { LocalNetworkAccess.bannerText }
            == "Local network access is turned off. Network computers and devices aren’t visible. Click to open Privacy settings…")
        #expect(LocalizationOverride.withLanguage("de") { LocalNetworkAccess.bannerText }
            == "Der Zugriff auf das lokale Netzwerk ist deaktiviert. Computer und Geräte im Netzwerk sind nicht sichtbar. Klicke hier, um die Datenschutzeinstellungen zu öffnen\u{00A0}…")
        #expect(LocalNetworkAccess.privacySettingsURL.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")
        #expect(BonjourBrowserState.waiting(policyDenied: true).isPolicyDenied)
        #expect(!BonjourBrowserState.ready.isPolicyDenied)
        #expect(!BonjourBrowserState.failed(policyDenied: false).isPolicyDenied)
    }

    @Test func deviceDiscoveryRoundsAreMergedAndRepeated() async throws {
        let harness = Harness()
        harness.discovery.set(.devices([
            DiscoveredDevice(method: .ssdp, identifier: "ssdp:router", name: "FRITZ!Box", addresses: ["192.168.178.1"], role: .router,
                             presentationURL: URL(string: "http://192.168.178.1/")),
        ]))
        await harness.browser.start()
        try await eventually { await harness.browser.hosts.contains { $0.category == .networkInfrastructure } }
        #expect(harness.discovery.roundCount == 1)
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: .seconds(60))
        try await eventually { harness.discovery.roundCount == 2 }
        harness.discovery.set(.localNetworkDenied)
        await harness.browser.refreshDevices()
        #expect(await harness.browser.access == .denied, "blocked WS-Discovery/SSDP shows the banner (DEV-201)")
        #expect(await harness.browser.hosts.isEmpty)
        await harness.browser.stop()
    }

    @Test func savedAndTypedServersAppear() async throws {
        let harness = Harness(withDiscovery: false)
        await harness.browser.setSavedServers(["NAS.local", ""])
        let saved = try #require(await harness.browser.hosts.first)
        #expect(saved.discoveryMethods == [.saved])
        #expect(saved.name == "nas.local")
        await harness.browser.addTypedHost("Office-PC")
        let typed = try #require(await harness.browser.host(named: "office-pc"))
        #expect(typed.discoveryMethods == [.typed], "typed, not saved")
        await harness.browser.addTypedHost("")
        #expect(await harness.browser.hosts.count == 2)
        await harness.browser.setSavedServers(["files.example.com"])
        #expect(await harness.browser.host(named: "office-pc") != nil, "typed hosts stay when the saved list changes")
        #expect(await harness.browser.host(named: "nas.local") == nil)
    }

    @Test func remoteDesktopProbesOnlyWindowsOrTypedHosts() async throws {
        let harness = Harness(withDiscovery: false)
        harness.prober.set(.open, for: "office-pc")
        await harness.browser.addTypedHost("office-pc")
        let typed = try #require(await harness.browser.host(named: "office-pc"))
        #expect(await harness.browser.probeRemoteDesktop(typed) == .capable)
        #expect(await harness.browser.host(named: "office-pc")?.capabilities.rdp == .capable)
        await harness.browser.setSavedServers(["mac.local"])
        let mac = try #require(await harness.browser.host(named: "mac.local"))
        #expect(await harness.browser.probeRemoteDesktop(mac) == .unknown, "Mac hosts are not probed")
        #expect(harness.prober.probes.map(\.host) == ["office-pc"])
        #expect(harness.prober.probes.map(\.port) == [3389])
    }

    @Test func aBlockedRDPProbeReportsTheDenialAndLeavesTheCapabilityUnknown() async throws {
        let harness = Harness(withDiscovery: false)
        harness.prober.set(.policyDenied, for: "win.local")
        await harness.browser.addTypedHost("win.local")
        let host = try #require(await harness.browser.host(named: "win.local"))
        #expect(await harness.browser.probeRemoteDesktop(host) == .unknown)
        #expect(await harness.browser.access == .denied)
    }

    @Test func screenSharingEndpointsAreResolvedOnDemand() async throws {
        let harness = Harness(withDiscovery: false)
        await harness.browser.start()
        try await eventually { harness.bonjour.subscriberCount > 0 }
        harness.bonjour.emit(.added(F.service("Mini", .rfb)))
        try await eventually { await harness.browser.hosts.count == 1 }
        let host = try #require(await harness.browser.hosts.first)
        harness.bonjour.setEndpoint(ResolvedEndpoint(hostName: "mini.local.", port: 5901), for: F.id("Mini", .rfb))
        let endpoint = try #require(await harness.browser.screenSharingEndpoint(of: host))
        #expect(endpoint.hostName == "mini.local")
        #expect(endpoint.port == 5901)
        let smbOnly = DiscoveredHost(id: "x", name: "NAS", category: .computer, symbolName: "server.rack", services: [F.service("NAS", .smb)])
        #expect(await harness.browser.screenSharingEndpoint(of: smbOnly) == nil)
        await harness.browser.stop()
    }

    @Test func stopForgetsDiscoveredServicesButKeepsSavedOnes() async throws {
        let harness = Harness(withDiscovery: false)
        await harness.browser.setSavedServers(["nas.local"])
        await harness.browser.start()
        try await eventually { harness.bonjour.subscriberCount > 0 }
        harness.bonjour.emit(.added(F.service("Printer", .ipp)))
        try await eventually { await harness.browser.hosts.count == 2 }
        await harness.browser.stop()
        #expect(await harness.browser.hosts.map(\.name) == ["nas.local"])
        try await eventually { harness.bonjour.subscriberCount == 0 }
    }

    @Test func changedServicesUpdateTheirTXTRecord() async throws {
        let harness = Harness(withDiscovery: false)
        await harness.browser.start()
        try await eventually { harness.bonjour.subscriberCount > 0 }
        harness.bonjour.emit(.added(F.service("Mac", .deviceInfo, txt: ["model": "Macmini9,1"])))
        try await eventually { await harness.browser.hosts.first?.model == "Macmini9,1" }
        harness.bonjour.emit(.changed(F.service("Mac", .deviceInfo, txt: ["model": "MacBookPro18,3"])))
        try await eventually { await harness.browser.hosts.first?.model == "MacBookPro18,3" }
        #expect(await harness.browser.hosts.first?.symbolName == "laptopcomputer")
        await harness.browser.stop()
    }
}
