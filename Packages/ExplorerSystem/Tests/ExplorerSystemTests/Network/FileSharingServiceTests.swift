import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-056: sharing a folder through the privileged helper (fake helper).
@Suite(.timeLimit(.minutes(3)))
struct FileSharingServiceTests {
    static let listing = """
    List of Share Points
    name:		Projects
    path:		/Users/alex/Projects
    afp:	{
    	name:	Projects
    	shared:	1
    	guest access:	0
    	inherit perms:	0
    }
    smb:	{
    	name:	Projects
    	shared:	1
    	guest access:	1
    	read-only:	0
    }

    name:		Old
    path:		/Users/alex/Old
    smb:	{
    	name:	Old
    	shared:	0
    	guest access:	0
    }
    """

    @Test func sharePointsAreParsed() {
        let points = SharePoint.parse(Self.listing)
        #expect(points.map(\.name) == ["Projects", "Old"])
        #expect(points[0].path == "/Users/alex/Projects")
        #expect(points[0].isSharedOverSMB)
        #expect(points[0].allowsGuests)
        #expect(!points[0].isReadOnly)
        #expect(!points[1].isSharedOverSMB)
        #expect(SharePoint.parse("No share point records.\n").isEmpty)
    }

    @Test func sharingStateIsCached() async {
        let runner = DeviceScriptedRunner()
        runner.on("sharing", ["-l"], output: Self.listing)
        let service = FileSharingService(runner: runner, administrator: DeviceFakeAdministrator(), cacheLifetime: .seconds(60))
        #expect(await service.sharePoint(for: URL(fileURLWithPath: "/Users/alex/Projects/"))?.name == "Projects")
        #expect(await service.sharePoint(for: URL(fileURLWithPath: "/Users/alex/Old")) == nil, "not shared over SMB")
        #expect(await service.sharePoint(for: URL(fileURLWithPath: "/Users/alex")) == nil)
        #expect(runner.requests(for: "sharing").count == 1)
        #expect(runner.requests.first?.executable.path == "/usr/sbin/sharing")
    }

    @Test func fileSharingStateFromLaunchd() async {
        let on = DeviceScriptedRunner()
        #expect(await FileSharingService(runner: on, administrator: nil).isFileSharingOn())
        #expect(on.requests.first?.arguments == ["print", "system/com.apple.smbd"])
        #expect(on.requests.first?.executable.path == "/bin/launchctl")
        let off = DeviceScriptedRunner(fallback: { _ in ProcessResult(exitStatus: 113) })
        #expect(!(await FileSharingService(runner: off, administrator: nil).isFileSharingOn()))
    }

    @Test func sharingAFolderCallsTheHelper() async throws {
        let runner = DeviceScriptedRunner()
        runner.on("sharing", ["-l"], output: Self.listing)
        let administrator = DeviceFakeAdministrator()
        let service = FileSharingService(runner: runner, administrator: administrator)
        _ = await service.sharePoints()
        try await service.share(URL(fileURLWithPath: "/Users/alex/Photos"), name: "  Family Photos ")
        #expect(administrator.requests.map(\.arguments) == [["-a", "/Users/alex/Photos", "-S", "Family Photos", "-s", "001"]])
        _ = await service.sharePoints()
        #expect(runner.requests(for: "sharing").count == 2, "sharing invalidates the cached state")
        try await service.share(URL(fileURLWithPath: "/Users/alex/Music"), name: "")
        #expect(administrator.requests.last?.arguments == ["-a", "/Users/alex/Music", "-S", "Music", "-s", "001"])
        try await service.stopSharing(URL(fileURLWithPath: "/Users/alex/Projects"))
        #expect(administrator.requests.last?.arguments == ["-r", "Projects"])
        let count = administrator.requests.count
        try await service.stopSharing(URL(fileURLWithPath: "/Users/alex/Unshared"))
        #expect(administrator.requests.count == count, "a folder that is not shared needs nothing")
    }

    @Test func withoutTheHelperSharingIsDenied() async {
        let service = FileSharingService(runner: DeviceScriptedRunner(), administrator: nil)
        await #expect(throws: ExplorerError.self) { try await service.share(URL(fileURLWithPath: "/tmp/x"), name: "x") }
        await #expect(throws: ExplorerError.self) { try await service.stopSharing(URL(fileURLWithPath: "/tmp/x")) }
        let failing = FileSharingService(runner: DeviceScriptedRunner(), administrator: DeviceFakeAdministrator { _ in ProcessResult(exitStatus: 1) })
        await #expect(throws: ExplorerError.self) { try await failing.share(URL(fileURLWithPath: "/tmp/x"), name: "x") }
    }

    @Test func texts() {
        #expect(LocalizationOverride.withLanguage("en") { FileSharingService.shareCheckboxTitle } == "Share this folder on the network")
        #expect(LocalizationOverride.withLanguage("de") { FileSharingService.shareCheckboxTitle } == "Diesen Ordner im Netzwerk freigeben")
        #expect(LocalizationOverride.withLanguage("en") { FileSharingService.fileSharingOffMessage } == "File Sharing is turned off on this Mac.")
        #expect(LocalizationOverride.withLanguage("de") { FileSharingService.fileSharingOffMessage } == "Die Dateifreigabe ist auf diesem Mac deaktiviert.")
        #expect(LocalizationOverride.withLanguage("en") { FileSharingService.openSettingsTitle } == "Open Sharing Settings…")
        #expect(LocalizationOverride.withLanguage("en") { FileSharingService.sharedStatus } == "Shared")
        #expect(LocalizationOverride.withLanguage("de") { FileSharingService.shareNameLabel } == "Freigabename")
        #expect(LocalizationOverride.withLanguage("en") { FileSharingService.notSharedStatus } == "Not Shared")
        #expect(FileSharingService.settingsURL.scheme == "x-apple.systempreferences")
    }
}
