import AppKit
import CoreServices
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// An Apple Event transport that never sends anything; it records requests and answers with
/// scripted permission states and `OSStatus` errors.
final class AppleEventRecorder: AppleEventTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _sent: [AppleEventRequest] = []
    private var _permissionQueries: [(String, Bool)] = []
    var permission: AutomationPermission = .granted
    /// Errors to throw for the next sends, in order.
    var errors: [OSStatus] = []

    var sent: [AppleEventRequest] { lock.withLock { _sent } }
    var permissionQueries: [(String, Bool)] { lock.withLock { _permissionQueries } }

    func permission(forBundleIdentifier bundleIdentifier: String, askUserIfNeeded: Bool) -> AutomationPermission {
        lock.withLock { _permissionQueries.append((bundleIdentifier, askUserIfNeeded)) }
        return permission
    }

    func send(_ request: AppleEventRequest) throws {
        let error: OSStatus? = lock.withLock {
            _sent.append(request)
            return errors.isEmpty ? nil : errors.removeFirst()
        }
        if let error { throw NSError(domain: NSOSStatusErrorDomain, code: Int(error)) }
    }
}

@Suite(.timeLimit(.minutes(3)))
struct AppleEventsClientTests {
    @Test func descriptorsCarryTheEventAndItsFiles() {
        let files = [URL(fileURLWithPath: "/Users/alex/a.txt"), URL(fileURLWithPath: "/Users/alex/b.txt")]
        let reveal = SystemAppleEventTransport.descriptor(for: .finderReveal(files))
        #expect(reveal.eventClass == AppleEventCode("misc").rawValue)
        #expect(reveal.eventID == AppleEventCode("mvis").rawValue)
        let list = reveal.paramDescriptor(forKeyword: keyDirectObject)
        #expect(list?.numberOfItems == 2)
        #expect(list?.atIndex(1)?.fileURLValue == files[0])
        #expect(list?.atIndex(2)?.fileURLValue == files[1])

        let comment = SystemAppleEventTransport.descriptor(for: .finderSetComment("Draft", of: files[0]))
        #expect(comment.eventClass == AppleEventCode("core").rawValue && comment.eventID == AppleEventCode("setd").rawValue)
        #expect(comment.paramDescriptor(forKeyword: keyAEData)?.stringValue == "Draft")
        let specifier = comment.paramDescriptor(forKeyword: keyDirectObject)
        #expect(specifier?.descriptorType == typeObjectSpecifier)
        #expect(specifier?.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == AppleEventCode("comt").rawValue)
        #expect(specifier?.forKeyword(AEKeyword(keyAEContainer))?.fileURLValue == files[0])

        #expect(SystemAppleEventTransport.descriptor(for: .finderEmptyTrash()).eventID == AppleEventCode("empt").rawValue)
        #expect(AppleEventCode("misc").description == "misc")
        #expect(AppleEventCode("ab").description == "ab  ")
    }

    @Test func permissionStatusesAreMapped() {
        #expect(AppleEventsClient.permission(for: noErr) == .granted)
        #expect(AppleEventsClient.permission(for: -1743) == .denied)
        #expect(AppleEventsClient.permission(for: -1744) == .notDetermined)
        #expect(AppleEventsClient.permission(for: -600) == .targetNotRunning)
    }

    @Test func aDenialNamesTheAppAndGuidesToAutomation() async throws {
        let directory = try TemporaryDirectory()
        let music = try AppBundleFixture.make(in: directory.url, name: "Music", bundleIdentifier: "com.apple.Music")
        let workspace = WorkspaceRecorder()
        workspace.bundles["com.apple.Music"] = music
        let transport = AppleEventRecorder()
        transport.errors = [-1743]
        let client = AppleEventsClient(transport: transport, workspace: workspace)
        do {
            try await client.send(.printDocuments([directory.url("song.m4a")], bundleIdentifier: "com.apple.Music"))
            Issue.record("expected a denial")
        } catch {
            #expect(error.kind == .privacyDenied)
            #expect(error.itemName == "Music")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(AppleEventsClient.denialMessage(appName: "Music")
                == "MacExplorer isn’t allowed to control “Music”. You can allow it in System Settings ▸ Privacy & Security ▸ Automation.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(AppleEventsClient.denialMessage(appName: "Musik")
                == "MacExplorer darf „Musik“ nicht steuern. Du kannst dies unter „Systemeinstellungen“ ▸ „Datenschutz & Sicherheit“ ▸ „Automation“ erlauben.")
        }
    }

    @Test func aTargetThatIsNotRunningIsLaunchedOnce() async throws {
        let directory = try TemporaryDirectory()
        let preview = try AppBundleFixture.make(in: directory.url, name: "Preview", bundleIdentifier: "com.apple.Preview")
        let workspace = WorkspaceRecorder()
        workspace.bundles["com.apple.Preview"] = preview
        let transport = AppleEventRecorder()
        transport.errors = [-600]
        let client = AppleEventsClient(transport: transport, workspace: workspace)
        try await client.send(.printDocuments([directory.url("a.pdf")], bundleIdentifier: "com.apple.Preview"))
        #expect(transport.sent.count == 2)
        #expect(workspace.calls == [.openApplication(preview, arguments: [], newInstance: false)])
        transport.errors = [-600]
        await #expect(throws: ExplorerError.self) { try await client.send(.finderActivate()) }
    }

    @Test func nothingIsSentWithoutARequest() async {
        let transport = AppleEventRecorder()
        _ = AppleEventsClient(transport: transport, workspace: WorkspaceRecorder())
        #expect(transport.sent.isEmpty)
        #expect(transport.permissionQueries.isEmpty)
        let client = AppleEventsClient(transport: transport, workspace: WorkspaceRecorder())
        #expect(await client.permission(forBundleIdentifier: "com.apple.finder") == .granted)
        #expect(transport.permissionQueries.last?.1 == false)
        _ = await client.requestPermission(forBundleIdentifier: "com.apple.finder")
        #expect(transport.permissionQueries.last?.1 == true)
        #expect(transport.sent.isEmpty)
    }
}

@Suite(.timeLimit(.minutes(3)))
struct FinderBridgeTests {
    struct Fixture {
        let directory: TemporaryDirectory
        let finder: URL
        let workspace = WorkspaceRecorder()
        let transport = AppleEventRecorder()
        init() throws {
            directory = try TemporaryDirectory()
            finder = try AppBundleFixture.make(in: try directory.createFolder("CoreServices"), name: "Finder", bundleIdentifier: "com.apple.finder")
            workspace.bundles["com.apple.finder"] = finder
        }
        var bridge: FinderBridge { FinderBridge(workspace: workspace, appleEvents: AppleEventsClient(transport: transport, workspace: workspace)) }
    }

    @Test func showInFinderOpensTheFolderWithFinderAndRevealsTheItems() async throws {
        let fixture = try Fixture()
        let a = try fixture.directory.createFile("Docs/a.txt", contents: "a")
        let b = try fixture.directory.createFile("Docs/b.txt", contents: "b")
        let outcome = try await fixture.bridge.showInFinder([a, b])
        #expect(outcome == .revealed)
        #expect(fixture.workspace.calls == [.open([a.deletingLastPathComponent()], app: fixture.finder)])
        #expect(fixture.transport.sent.map(\.eventID) == ["mvis", "actv"])
        #expect(fixture.transport.sent.first?.directObject == .files([a, b]))
        #expect(fixture.transport.sent.allSatisfy { $0.targetBundleIdentifier == "com.apple.finder" })
    }

    @Test func withoutAutomationOnlyTheFolderOpens() async throws {
        let fixture = try Fixture()
        fixture.transport.permission = .denied
        let file = try fixture.directory.createFile("Docs/a.txt", contents: "a")
        let other = try fixture.directory.createFile("Other/b.txt", contents: "b")
        let outcome = try await fixture.bridge.showInFinder([file, other])
        #expect(outcome == .folderOpened(permission: .denied))
        #expect(fixture.workspace.calls == [.open([file.deletingLastPathComponent(), other.deletingLastPathComponent()], app: fixture.finder)])
        #expect(fixture.transport.sent.isEmpty)
        #expect(fixture.transport.permissionQueries.last?.1 == true, "asked lazily on first use")
    }

    @Test func aDenialDuringTheRevealStillOpensTheFolder() async throws {
        let fixture = try Fixture()
        fixture.transport.errors = [-1743]
        let file = try fixture.directory.createFile("Docs/a.txt", contents: "a")
        #expect(try await fixture.bridge.showInFinder([file]) == .folderOpened(permission: .denied))
    }

    @Test func finderFallbacks() async throws {
        let fixture = try Fixture()
        try await fixture.bridge.emptyTrashWithFinder()
        #expect(fixture.transport.sent.last?.eventID == "empt")
        let file = try fixture.directory.createFile("x.txt", contents: "x")
        #expect(try await fixture.bridge.setFinderComment("Hello", of: file))
        #expect(fixture.transport.sent.last?.textData == "Hello")
        fixture.transport.permission = .notDetermined
        #expect(try await fixture.bridge.setFinderComment("Hello", of: file) == false)
        #expect(await FinderBridge(workspace: WorkspaceRecorder(), finderURL: fixture.finder).finderURL() == fixture.finder)
        #expect(await FinderBridge(workspace: WorkspaceRecorder(), appleEvents: AppleEventsClient(transport: fixture.transport)).finderURL()
            == SystemApp.finder.standardLocation)
    }
}
