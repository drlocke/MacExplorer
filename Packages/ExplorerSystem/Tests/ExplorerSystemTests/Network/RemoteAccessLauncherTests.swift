import ExplorerCore
import ExplorerTestSupport
import Foundation
import Security
import Testing
@testable import ExplorerSystem

/// DEVICES-G2, DEVICES-G3, DEVICES-G5: Screen Sharing, Remote Desktop and remote addresses.
@Suite(.timeLimit(.minutes(3)))
struct RemoteAccessLauncherTests {
    static let screenSharingApp = URL(fileURLWithPath: "/System/Applications/Utilities/Screen Sharing.app")
    static let windowsApp = URL(fileURLWithPath: "/Applications/Windows App.app")

    @Test func screenSharingURLs() {
        #expect(RemoteAccessLauncher.screenSharingURL(host: "mini.local", port: 5900, user: "alex")?.absoluteString == "vnc://alex@mini.local")
        #expect(RemoteAccessLauncher.screenSharingURL(host: "mini.local", port: 5901, user: "alex")?.absoluteString == "vnc://alex@mini.local:5901")
        #expect(RemoteAccessLauncher.screenSharingURL(host: "mini.local.", port: nil, user: nil)?.absoluteString == "vnc://mini.local")
        #expect(RemoteAccessLauncher.screenSharingURL(host: "mini.local", user: "guest")?.absoluteString == "vnc://mini.local",
                "guest sessions prefill no user")
        #expect(RemoteAccessLauncher.screenSharingURL(host: "fe80::1", port: 5900)?.absoluteString == "vnc://[fe80::1]")
        #expect(RemoteAccessLauncher.screenSharingURL(host: "192.168.1.5", port: 5902)?.absoluteString == "vnc://192.168.1.5:5902")
        let host = DiscoveredHost(id: "h", name: "Mini", category: .computer, symbolName: "desktopcomputer", hostNames: ["mini.local"])
        #expect(RemoteAccessLauncher.screenSharingURL(for: host, endpoint: ResolvedEndpoint(hostName: "mini.local.", port: 5901), sessionUser: "alex")?
            .absoluteString == "vnc://alex@mini.local:5901")
        #expect(RemoteAccessLauncher.screenSharingURL(for: host, endpoint: nil, sessionUser: nil)?.absoluteString == "vnc://mini.local")
    }

    @Test func manySessionsAskFirst() {
        #expect(!RemoteAccessLauncher.needsConfirmation(forSessionCount: 4))
        #expect(RemoteAccessLauncher.needsConfirmation(forSessionCount: 5))
        #expect(LocalizationOverride.withLanguage("en") { RemoteAccessLauncher.confirmationQuestion(count: 5) } == "Open 5 screen sharing sessions?")
        #expect(LocalizationOverride.withLanguage("de") { RemoteAccessLauncher.confirmationQuestion(count: 5) } == "5 Bildschirmfreigaben öffnen?")
    }

    @Test func shareScreenWithTheSystemDefaultOrScreenSharing() async throws {
        let workspace = DeviceFakeWorkspace(applications: [RemoteAccessLauncher.screenSharingBundleIdentifier: Self.screenSharingApp],
                                            defaultHandlers: ["vnc": URL(fileURLWithPath: "/Applications/Other VNC.app")])
        let directory = try TemporaryDirectory()
        let launcher = RemoteAccessLauncher(workspace: workspace, temporaryDirectory: directory.url)
        let url = URL(string: "vnc://alex@mini.local")!
        try await launcher.shareScreen([url], app: .systemDefault)
        #expect(workspace.openedURLs == [url])
        try await launcher.shareScreen([url], app: .screenSharing)
        #expect(workspace.openedWithApplication.map(\.application) == [Self.screenSharingApp], "third-party vnc handlers are bypassed")
        #expect(workspace.openedWithApplication.first?.urls == [url])
    }

    @Test func missingHandlersAreReported() async throws {
        let directory = try TemporaryDirectory()
        let launcher = RemoteAccessLauncher(workspace: DeviceFakeWorkspace(), temporaryDirectory: directory.url)
        do {
            try await launcher.shareScreen([URL(string: "vnc://mini.local")!], app: .systemDefault)
            Issue.record("no handler")
        } catch {
            #expect(error == .noHandler("vnc://mini.local"))
            #expect(LocalizationOverride.withLanguage("en") { error.message } == LocalizationOverride.withLanguage("en") {
                NetworkPathParser.noHandlerMessage(for: "vnc://mini.local")
            })
        }
        do {
            try await launcher.shareScreen([URL(string: "vnc://mini.local")!], app: .screenSharing)
            Issue.record("no Screen Sharing app")
        } catch {
            #expect(error == .noHandler("vnc://mini.local"))
        }
    }

    @Test func openFailuresAreWrapped() async throws {
        let workspace = DeviceFakeWorkspace(defaultHandlers: ["vnc": Self.screenSharingApp])
        workspace.fail(with: CocoaError(.fileNoSuchFile))
        let directory = try TemporaryDirectory()
        let launcher = RemoteAccessLauncher(workspace: workspace, temporaryDirectory: directory.url)
        do {
            try await launcher.shareScreen([URL(string: "vnc://mini.local")!], app: .systemDefault)
            Issue.record("the open fails")
        } catch {
            guard case .openFailed = error else { Issue.record("\(error)"); return }
            #expect(!error.message.isEmpty)
        }
    }

    // MARK: Remote Desktop (DEVICES-G3)

    @Test func rdpFileContents() {
        #expect(RemoteAccessLauncher.rdpFileContents(host: "office-pc.local") == "full address:s:office-pc.local\r\nprompt for credentials on client:i:1\r\n")
        #expect(RemoteAccessLauncher.rdpFileContents(host: "office-pc", port: 3390, user: "alex", domain: "CORP")
            == "full address:s:office-pc:3390\r\nprompt for credentials on client:i:1\r\nusername:s:CORP\\alex\r\n")
        #expect(RemoteAccessLauncher.rdpFileContents(host: "pc", port: 3389, user: "alex", domain: "")
            == "full address:s:pc\r\nprompt for credentials on client:i:1\r\nusername:s:alex\r\n")
        #expect(RemoteAccessLauncher.rdpFileContents(host: "pc", user: "guest") == "full address:s:pc\r\nprompt for credentials on client:i:1\r\n")
        #expect(RemoteAccessLauncher.rdpFileContents(host: "fe80::5", port: 3390).hasPrefix("full address:s:[fe80::5]:3390\r\n"))
        #expect(RemoteAccessLauncher.rdpURL(host: "pc")?.absoluteString == "rdp://full%20address=s%3Apc%3A3389")
        #expect(RemoteAccessLauncher.rdpURL(host: "fe80::5", port: 3390)?.absoluteString == "rdp://full%20address=s%3Afe80%3A%3A5%3A3390")
    }

    /// SRV-005: a value cannot add a line to the file, and `ssh` never reads a name as an option.
    @Test func valuesCannotAddSettingsOrOptions() {
        let contents = RemoteAccessLauncher.rdpFileContents(host: "pc\r\ngatewayhostname:s:evil", user: "alex\nalternate shell:s:evil.exe")
        #expect(contents.components(separatedBy: "\r\n").count == 4, "three settings and the end")
        #expect(!contents.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
        #expect(RemoteAccessLauncher.sshURL(host: "web1.example.com", port: 2222, user: "alex")?.absoluteString == "ssh://alex@web1.example.com:2222")
        #expect(RemoteAccessLauncher.sshURL(host: "web1", port: 22, user: nil)?.absoluteString == "ssh://web1")
        #expect(RemoteAccessLauncher.sshURL(host: "fd00::5", port: 2222, user: nil)?.absoluteString == "ssh://[fd00::5]:2222")
        #expect(RemoteAccessLauncher.sshURL(host: "-oProxyCommand=x", user: nil) == nil)
        #expect(RemoteAccessLauncher.sshURL(host: "web1", user: "-oProxyCommand=x") == nil)
        #expect(RemoteAccessLauncher.sshURL(host: "web1;x", user: nil) == nil)
        #expect(RemoteAccessLauncher.sshURL(host: "web1", port: 70_000, user: nil) == nil)
    }

    @Test func remoteDesktopWritesATemporaryFileAndOpensItWithTheClient() async throws {
        let directory = try TemporaryDirectory()
        let temporary = RemoteAccessLauncher.defaultTemporaryDirectory(cachesDirectory: directory.url)
        #expect(temporary.path.hasSuffix("de.macexplorer.MacExplorer/RDP"))
        let workspace = DeviceFakeWorkspace(applications: [RemoteAccessLauncher.windowsAppBundleIdentifier: Self.windowsApp])
        let launcher = RemoteAccessLauncher(workspace: workspace, temporaryDirectory: temporary)
        #expect(launcher.remoteDesktopClient() == Self.windowsApp)
        let file = try await launcher.remoteDesktop(host: "office-pc.local", user: "alex")
        #expect(file.lastPathComponent == "office-pc.local.rdp")
        #expect(try String(contentsOf: file, encoding: .utf8)
            == "full address:s:office-pc.local\r\nprompt for credentials on client:i:1\r\nusername:s:alex\r\n")
        #expect(workspace.openedWithApplication.first?.urls == [file])
        #expect(workspace.openedWithApplication.first?.application == Self.windowsApp)
        _ = try await launcher.remoteDesktop(host: "a/b")
        #expect(FileManager.default.fileExists(atPath: temporary.appendingPathComponent("a_b.rdp").path))
        try Data().write(to: temporary.appendingPathComponent("keep.txt"))
        #expect(await launcher.deleteTemporaryFiles() == 2, "temporary .rdp files are deleted at launch")
        #expect(FileManager.default.fileExists(atPath: temporary.appendingPathComponent("keep.txt").path))
        #expect(await RemoteAccessLauncher(workspace: workspace, temporaryDirectory: directory.url("missing")).deleteTemporaryFiles() == 0)
    }

    @Test func anyRDPAppIsAClient() {
        let other = URL(fileURLWithPath: "/Applications/Royal TSX.app")
        let launcher = RemoteAccessLauncher(workspace: DeviceFakeWorkspace(typeHandlers: [other]), temporaryDirectory: URL(fileURLWithPath: "/tmp"))
        #expect(launcher.remoteDesktopClient() == other)
    }

    @Test func withoutAClientTheAppStoreIsOffered() async throws {
        let directory = try TemporaryDirectory()
        let launcher = RemoteAccessLauncher(workspace: DeviceFakeWorkspace(), temporaryDirectory: directory.url)
        do {
            _ = try await launcher.remoteDesktop(host: "pc")
            Issue.record("no client")
        } catch {
            #expect(error == .noRemoteDesktopClient)
            #expect(LocalizationOverride.withLanguage("en") { error.message } == "To connect with Remote Desktop, install Windows App.")
            #expect(LocalizationOverride.withLanguage("de") { error.message } == "Installiere Windows App, um dich per Remotedesktop zu verbinden.")
        }
        #expect(RemoteAccessLauncher.windowsAppStoreURL.absoluteString.contains("1295203466"))
        #expect(LocalizationOverride.withLanguage("en") { RemoteAccessLauncher.openAppStoreTitle } == "Open App Store")
    }

    @Test func theRDPURLIsTheFallback() async throws {
        let directory = try TemporaryDirectory()
        let workspace = DeviceFakeWorkspace(applications: [RemoteAccessLauncher.windowsAppBundleIdentifier: Self.windowsApp])
        // A file where the temporary folder should be makes writing the .rdp file fail.
        let blocked = try directory.createFile("RDP", contents: "not a folder")
        let launcher = RemoteAccessLauncher(workspace: workspace, temporaryDirectory: blocked)
        let opened = try await launcher.remoteDesktop(host: "pc", port: 3390)
        #expect(opened.absoluteString == "rdp://full%20address=s%3Apc%3A3390")
        #expect(workspace.openedWithApplication.first?.urls == [opened])
    }

    // MARK: Remote addresses and aliases (DEVICES-G5)

    @Test func remoteAddressesOpenTheirHandler() async throws {
        let workspace = DeviceFakeWorkspace(applications: [RemoteAccessLauncher.screenSharingBundleIdentifier: Self.screenSharingApp],
                                            defaultHandlers: ["ssh": URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")])
        let launcher = RemoteAccessLauncher(workspace: workspace, temporaryDirectory: URL(fileURLWithPath: "/tmp"))
        try await launcher.openRemoteAddress(URL(string: "ssh://alex@server")!)
        #expect(workspace.openedURLs == [URL(string: "ssh://alex@server")!])
        try await launcher.openRemoteAddress(URL(string: "vnc://mini.local")!, screenSharingApp: .screenSharing)
        #expect(workspace.openedWithApplication.count == 1)
        do {
            try await launcher.openRemoteAddress(URL(string: "rdp://full%20address=s%3Apc")!)
            Issue.record("no rdp handler")
        } catch {
            #expect(error == .noHandler("rdp://full%20address=s%3Apc"))
        }
        #expect(RemoteAccessLauncher.sshURL(host: "server", user: "alex")?.absoluteString == "ssh://alex@server")
        #expect(RemoteAccessLauncher.sshURL(host: "server", user: "")?.absoluteString == "ssh://server")
    }

    @Test func aliasFiles() throws {
        let shares = try RemoteAccessLauncher.aliasFile(.shares, hostName: "mini.local", displayName: "Alex's Mac mini")
        #expect(shares.fileName == "Alex's Mac mini.inetloc")
        let sharesPlist = try #require(try PropertyListSerialization.propertyList(from: shares.data, format: nil) as? [String: String])
        #expect(sharesPlist["URL"] == "smb://mini.local")
        let vnc = try RemoteAccessLauncher.aliasFile(.screenSharing, hostName: "mini.local", displayName: "Mini/Studio", user: "alex")
        #expect(vnc.fileName == "Mini-Studio.vncloc")
        let vncPlist = try #require(try PropertyListSerialization.propertyList(from: vnc.data, format: nil) as? [String: String])
        #expect(vncPlist["URL"] == "vnc://alex@mini.local")
        let rdp = try RemoteAccessLauncher.aliasFile(.remoteDesktop, hostName: "office-pc", displayName: "Office")
        #expect(rdp.fileName == "Office.rdp")
        #expect(String(decoding: rdp.data, as: UTF8.self).hasPrefix("full address:s:office-pc\r\n"))
        #expect(LocalizationOverride.withLanguage("en") { RemoteAliasKind.allCases.map(\.localizedTitle) }
            == ["Alias to the computer’s shares", "Screen Sharing alias", "Remote Desktop alias"])
        #expect(LocalizationOverride.withLanguage("de") { RemoteAliasKind.shares.localizedTitle } == "Alias zu den Freigaben des Computers")
    }

    @Test func texts() {
        #expect(LocalizationOverride.withLanguage("en") { RemoteAccessLauncher.shareScreenTitle } == "Share Screen…")
        #expect(LocalizationOverride.withLanguage("de") { RemoteAccessLauncher.shareScreenTitle } == "Bildschirm teilen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { RemoteAccessLauncher.screenSharingUnavailableTooltip } == "This computer doesn’t offer screen sharing.")
        #expect(LocalizationOverride.withLanguage("de") { RemoteAccessLauncher.screenSharingUnavailableTooltip }
            == "Dieser Computer bietet keine Bildschirmfreigabe an.")
        #expect(LocalizationOverride.withLanguage("en") { RemoteAccessLauncher.shareScreenAccessibilityLabel(host: "Alex's Mac mini") }
            == "Share screen of “Alex's Mac mini”")
        #expect(LocalizationOverride.withLanguage("de") { RemoteAccessLauncher.shareScreenAccessibilityLabel(host: "Alexs Mac mini") }
            == "Bildschirm von „Alexs Mac mini“ teilen")
        #expect(LocalizationOverride.withLanguage("en") { RemoteAccessLauncher.remoteDesktopTitle } == "Remote Desktop…")
        #expect(LocalizationOverride.withLanguage("de") { RemoteAccessLauncher.remoteDesktopTitle } == "Remotedesktopverbindung\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { RemoteAccessLauncher.remoteDesktopAccessibilityLabel(host: "Office PC") }
            == "Remote Desktop to “Office PC”")
        #expect(RemoteAccessLauncher.shareScreenSymbol == "rectangle.inset.filled.and.person.filled")
        #expect(RemoteAccessLauncher.remoteDesktopSymbol == "pc")
    }
}

/// DEV-046: Forget Password… with a fake Keychain.
struct NetworkCredentialsTests {
    static let smb = kSecAttrProtocolSMB as String

    @Test func savedPasswordsAreFoundAndForgotten() throws {
        let keychain = DeviceFakeInternetKeychain([
            SavedServerCredential(server: "nas.local", account: "alex", protocolCode: Self.smb),
            SavedServerCredential(server: "nas.local", account: "guest", protocolCode: Self.smb),
            SavedServerCredential(server: "dav.example.com", account: "alex", protocolCode: kSecAttrProtocolHTTPS as String),
        ])
        let credentials = NetworkCredentials(keychain: keychain)
        #expect(credentials.hasSavedPassword(for: URL(string: "smb://alex@nas.local/Photos")!))
        #expect(credentials.hasSavedPassword(for: URL(string: "smb://nas.local/Photos")!), "any account of the server")
        #expect(!credentials.hasSavedPassword(for: URL(string: "smb://bob@nas.local/Photos")!))
        #expect(!credentials.hasSavedPassword(for: URL(string: "http://dav.example.com/")!), "the protocol must match")
        #expect(credentials.hasSavedPassword(for: URL(string: "https://alex@dav.example.com/")!))
        #expect(try credentials.forgetPassword(for: URL(string: "smb://alex@nas.local/Photos")!) == 1)
        #expect(keychain.remaining.map(\.account) == ["guest", "alex"])
        #expect(keychain.deleteRequests.first?.protocolCode == Self.smb)
        #expect(try credentials.forgetPassword(for: URL(string: "smb://nas.local/Photos")!) == 1)
        #expect(try credentials.forgetPassword(for: URL(string: "file:///tmp")!) == 0)
    }

    @Test func protocolCodes() {
        #expect(NetworkCredentials.protocolCode(forScheme: "SMB") == Self.smb)
        #expect(NetworkCredentials.protocolCode(forScheme: "cifs") == Self.smb)
        #expect(NetworkCredentials.protocolCode(forScheme: "http") == kSecAttrProtocolHTTP as String)
        #expect(NetworkCredentials.protocolCode(forScheme: "https") == kSecAttrProtocolHTTPS as String)
        #expect(NetworkCredentials.protocolCode(forScheme: "ftp") == kSecAttrProtocolFTP as String)
        #expect(NetworkCredentials.protocolCode(forScheme: "afp") == kSecAttrProtocolAFP as String)
        #expect(NetworkCredentials.protocolCode(forScheme: "nfs") == nil)
    }

    @Test func texts() {
        #expect(LocalizationOverride.withLanguage("en") { NetworkCredentials.forgetPasswordTitle } == "Forget Password…")
        #expect(LocalizationOverride.withLanguage("de") { NetworkCredentials.forgetPasswordTitle } == "Passwort vergessen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { NetworkCredentials.forgetPasswordConfirmation(server: "nas") }
            == "Delete the saved password for “nas”? You’ll be asked for it the next time you connect.")
        #expect(LocalizationOverride.withLanguage("de") { NetworkCredentials.forgetPasswordButtonTitle } == "Passwort vergessen")
        #expect(LocalizationOverride.withLanguage("de") { NetworkCredentials.connectAsTitle } == "Verbinden als\u{00A0}…")
    }
}
