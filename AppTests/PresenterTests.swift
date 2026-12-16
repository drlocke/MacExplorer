import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
import UserNotifications
@testable import MacExplorer

extension AppE2E {
    /// Completion notifications (OPS-050): no permission prompt until a notification is posted.
    @Suite(.timeLimit(.minutes(2))) struct NotificationPresenterTests {
        @Test func asksForPermissionOnlyWhenPosting() async throws {
            let center = RecordingNotificationCenter()
            var performed: [UserNotificationRequest.Action] = []
            let presenter = UserNotificationPresenter(center: center) { performed.append($0) }
            #expect(center.delegate === presenter)
            await presenter.refreshAuthorization()
            #expect(center.authorizationRequests == 0)
            #expect(presenter.isAuthorized == nil)
            let folder = URL(fileURLWithPath: "/Users/alex/Documents", isDirectory: true)
            await presenter.post(UserNotificationRequest(title: "Copied", body: "3 items", action: .showFolder(folder)))
            #expect(center.authorizationRequests == 1)
            #expect(presenter.isAuthorized == true)
            let request = try #require(center.added.first)
            #expect(request.content.title == "Copied")
            #expect(request.content.categoryIdentifier == UserNotificationPresenter.operationCategory)
            #expect(center.registeredCategories.first?.actions.first?.identifier == UserNotificationPresenter.showAction)
            var info: [String: String] = [:]
            for (key, value) in request.content.userInfo { if let key = key as? String, let value = value as? String { info[key] = value } }
            presenter.handleResponse(actionIdentifier: UserNotificationPresenter.showAction, userInfo: info)
            #expect(performed == [.showFolder(folder)])
            presenter.handleResponse(actionIdentifier: UNNotificationDismissActionIdentifier, userInfo: info)
            #expect(performed.count == 1)
        }

        @Test func deniedAuthorizationPostsNothing() async {
            let center = RecordingNotificationCenter()
            center.grantsAuthorization = false
            let presenter = UserNotificationPresenter(center: center) { _ in }
            await presenter.post(UserNotificationRequest(title: "Moved", body: "1 item"))
            #expect(center.added.isEmpty)
            #expect(presenter.isAuthorized == false)
            await presenter.post(UserNotificationRequest(title: "Moved", body: "1 item"))
            #expect(center.authorizationRequests == 1)
        }

        @Test func actionsRoundTripThroughUserInfo() {
            let job = UUID()
            let actions: [UserNotificationRequest.Action] = [.showFolder(URL(fileURLWithPath: "/tmp/x", isDirectory: true)), .showSummary(jobID: job), .none]
            for action in actions {
                #expect(UserNotificationPresenter.action(from: UserNotificationPresenter.userInfo(for: action)) == action)
            }
            #expect(UserNotificationPresenter.action(from: ["action": "showFolder", "path": "relative"]) == .none)
        }

        @Test func theShowActionOpensTheFolder() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Done")
            AppEnvironment.performNotificationAction(.showFolder(folder), app: fixture.app)
            try await eventuallyOnMain(timeout: .seconds(5), "the folder opens") {
                fixture.app.allTabs.first?.location.folderURL?.lastPathComponent == "Done"
            }
        }
    }

    /// Share pickers (share.share, share.shareMenu; D-12).
    @Suite(.timeLimit(.minutes(2))) struct SharingPresenterTests {
        @Test func namedServicesAndAnchors() async throws {
            #expect(SharingServicePresenter.service(named: "airDrop") != nil)
            #expect(SharingServicePresenter.service(named: NSSharingService.Name.composeEmail.rawValue) != nil)
            let view = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
            let rect = SharingServicePresenter.anchorRect(nil, in: view)
            #expect(rect.width == 1 && rect.minX == 400)
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let file = try fixture.file("Documents/share.txt")
            let window = try await fixture.openWindow(at: file.deletingLastPathComponent())
            let presenter = fixture.environment.sharing
            presenter.showsPickers = false
            presenter.share([file], anchor: SharingAnchor(windowID: window.id, surface: .menuBar))
            #expect(presenter.currentPicker != nil)
        }
    }

    /// The composition-root adapters (A11Y-G081, D-55, MENUS-G10).
    @Suite(.timeLimit(.minutes(2))) struct AdapterTests {
        @Test func privilegedPrimitivesMapToVettedCommands() {
            let url = URL(fileURLWithPath: "/Library/Item")
            let other = URL(fileURLWithPath: "/Library/Other")
            #expect(EnginePrivilegedExecutor.operation(for: .copy(source: url, destination: other)) == .copy(source: url, destination: other))
            #expect(EnginePrivilegedExecutor.operation(for: .move(source: url, destination: other)) == .move(source: url, destination: other))
            #expect(EnginePrivilegedExecutor.operation(for: .remove(url)) == .delete(url))
            #expect(EnginePrivilegedExecutor.operation(for: .createFolder(url)) == .makeDirectory(url))
            #expect(EnginePrivilegedExecutor.operation(for: .setFlags(url, flags: 2)) == .setFlagBits(url, flags: 2))
        }

        @Test func standardEditSelectorsMapToTheirCommands() {
            for command in [CommandID.editCut, .editCopy, .editPaste, .editMoveItemHere, .selectAll, .editUndo, .editRedo] {
                let selector = StandardEditActions.selector(for: command)
                #expect(selector.flatMap(StandardEditActions.command(for:)) == command)
            }
            #expect(StandardEditActions.selector(for: .fileRename) == nil)
            #expect(NSStringFromSelector(StandardEditActions.pasteAsMove) == "pasteAsMove:")
        }

        /// The running app's presenter is ExplorerDialogsUI's coordinator over the environment's
        /// shared pieces (tests install a recording presenter instead, so nothing appears).
        @Test func theDialogFactoryBuildsTheCoordinatorOverTheEnvironment() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let coordinator = DialogPresenterFactory.make(for: fixture.environment)
            #expect(coordinator.app === fixture.app)
            #expect(coordinator.environment === fixture.environment.dialogEnvironment, "one dialog environment for the coordinator and the Dock progress")
            #expect(coordinator.environment.pasteboard == fixture.pasteboard.pasteboard, "dialogs write the configuration's private pasteboard")
            #expect(coordinator.environment.imageProvider === fixture.environment.imageProvider)
            #expect(coordinator.environment.accessibility === fixture.environment.accessibility)
            #expect(coordinator.environment.showItems != nil, "Show in MacExplorer opens an item-list tab (OPS-G034)")
            #expect(!coordinator.autosavesWindowFrames, "only the running app autosaves dialog frames")
            let window = try await fixture.openWindow(at: fixture.home)
            #expect(coordinator.services.browserWindow(window.id) === (try fixture.assembly(of: window).window))
            #expect(fixture.app.dialogs is RecordingDialogPresenter)
        }

        @Test func textSizeCommandsReachTheSharedScale() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            try fixture.makeKey(window)
            let scale = fixture.environment.textScale
            #expect(scale.followsSystem)
            _ = await fixture.environment.menuTarget.perform(.viewTextBigger)?.value
            #expect(scale.factor > 1)
            try await eventuallyOnMain(timeout: .seconds(5), "the text size is stored") { fixture.app.settings.accessibility.textSize != nil }
        }

        @Test func windowSnapshotsRenderTheLayerTree() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            await settle(200)
            let actions = try #require(fixture.environment.commandEnvironment.application as? AppApplicationActions)
            let data = try #require(actions.snapshotPNG(windowID: window.id), "Render Window Snapshot uses the app's layer rendering")
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            let bitmap = try #require(NSBitmapImageRep(data: data))
            #expect(bitmap.pixelsWide == Int(nsWindow.frame.width * nsWindow.backingScaleFactor))
            #expect(actions.snapshotPNG(windowID: UUID()) == nil)
        }

        @Test func theDebugCommandsBelongToTheCommandLayer() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            for command in [CommandID.debugRenderSnapshot, .debugDumpModelState, .debugResetAllSettings] {
                #expect(fixture.app.commands.isHandled(command), "\(command.rawValue) has a handler")
            }
        }
    }
}
