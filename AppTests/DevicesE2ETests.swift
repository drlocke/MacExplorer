import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import MacExplorer

/// Records device notifications instead of posting them (no permission prompt in tests).
nonisolated final class RecordingDeviceNotifier: DeviceNotificationPosting {
    private struct State {
        var authorization: DeviceNotificationAuthorization = .authorized
        var posted: [DeviceNotification] = []
        var removed: [String] = []
    }

    private let state = Mutex(State())

    /// The notifications posted, in order.
    var posted: [DeviceNotification] { state.withLock { $0.posted } }

    /// The identifiers of the withdrawn notifications, in order.
    var removed: [String] { state.withLock { $0.removed } }

    /// Sets the authorization the notifier reports.
    func setAuthorization(_ authorization: DeviceNotificationAuthorization) {
        state.withLock { $0.authorization = authorization }
    }

    func authorization() async -> DeviceNotificationAuthorization { state.withLock { $0.authorization } }

    func post(_ notification: DeviceNotification) async throws {
        state.withLock { $0.posted.append(notification) }
    }

    func remove(notificationID: String) async {
        state.withLock { $0.removed.append(notificationID) }
    }
}

/// The open in-app AutoPlay choosers of a test, answered by the test or by their cancellation.
@MainActor
final class PendingChooserAnswers: Sendable {
    private var continuations: [String: CheckedContinuation<AutoPlayAction?, Never>] = [:]

    /// Keeps the chooser of `identifier` open until it is answered.
    func wait(_ identifier: String, _ continuation: CheckedContinuation<AutoPlayAction?, Never>) {
        continuations[identifier] = continuation
    }

    /// Answers the chooser of `identifier` (nothing when it is not open).
    func answer(_ identifier: String, _ action: AutoPlayAction?) {
        continuations.removeValue(forKey: identifier)?.resume(returning: action)
    }
}

extension AppE2E {
    /// AutoPlay (DEV-025), the Continuity Camera fact (CMD-273) and the release of MacExplorer's
    /// own previews before an eject (DEV-014).
    @Suite(.timeLimit(.minutes(2))) struct DevicesE2ETests {
        /// A fixture whose device notifications are recorded, with AutoPlay turned on (it is
        /// off by default, D-133).
        func fixture(_ notifier: RecordingDeviceNotifier) async throws -> AppTestFixture {
            let fixture = try await AppTestFixture.make { $0.deviceNotifier = notifier }
            try await fixture.set(AppSettings.Keys.integrationsAutoPlayEnabled, true)
            return fixture
        }

        /// A removable USB drive "Stick" (or `name`) mounted at a fixture folder.
        func usbStick(_ fixture: AppTestFixture, dcim: Bool = false, name: String = "Stick") throws -> VolumeRecord {
            let root = try fixture.folder("Volumes/\(name)")
            return VolumeRecord(id: VolumeID(rawValue: "TEST-\(name.uppercased())"), mountPoint: root, name: name, fileSystemType: "msdos", kind: .usbDrive,
                                isRemovable: true, isEjectable: true, hasDCIMFolder: dcim)
        }

        /// D-133: with the default settings, connecting a drive asks nothing.
        @Test func autoPlayIsOffByDefault() async throws {
            let notifier = RecordingDeviceNotifier()
            notifier.setAuthorization(.denied)
            let fixture = try await AppTestFixture.make { $0.deviceNotifier = notifier }
            defer { fixture.tearDown() }
            var asked = 0
            fixture.environment.autoPlay.chooseInApp = { _, _ in
                asked += 1
                return .openFolder
            }
            await fixture.environment.autoPlay.volumeMounted(try usbStick(fixture))
            #expect(notifier.posted.isEmpty)
            #expect(asked == 0)
            #expect(fixture.environment.autoPlay.decisions == [.ignored])
        }

        /// Several drives at once show one in-app chooser at a time; a drive that goes away
        /// closes its chooser (no action) or leaves the queue, so nothing is left to click away.
        @Test func choosersAppearOneAtATimeAndCloseWhenTheirDriveIsGone() async throws {
            let notifier = RecordingDeviceNotifier()
            notifier.setAuthorization(.denied)
            let fixture = try await fixture(notifier)
            defer { fixture.tearDown() }
            let autoPlay = fixture.environment.autoPlay
            let first = try usbStick(fixture, name: "First")
            let second = try usbStick(fixture, name: "Second")
            let third = try usbStick(fixture, name: "Third")
            var shown: [String] = []
            var visible = 0
            var maximumVisible = 0
            // The chooser stays open until it is cancelled (its drive is gone) or answered.
            let answers = PendingChooserAnswers()
            autoPlay.chooseInApp = { prompt, _ in
                shown.append(prompt.target.displayName)
                visible += 1
                maximumVisible = max(maximumVisible, visible)
                defer { visible -= 1 }
                let identifier = prompt.target.identifier
                return await withTaskCancellationHandler {
                    await withCheckedContinuation { answers.wait(identifier, $0) }
                } onCancel: {
                    Task { @MainActor in answers.answer(identifier, .takeNoAction) }
                }
            }
            let before = fixture.app.windows.count
            let firstRun = Task { await autoPlay.volumeMounted(first) }
            try await eventuallyOnMain("the first chooser is shown") { autoPlay.shownPrompt?.target == .volume(first) }
            await autoPlay.volumeMounted(second)
            await autoPlay.volumeMounted(third)
            await autoPlay.volumeMounted(second)
            #expect(autoPlay.queuedPrompts.map(\.target) == [.volume(second), .volume(third)], "one prompt per drive, waiting")
            #expect(visible == 1)

            // The second drive goes away while it waits, the first while its chooser is open.
            await autoPlay.targetRemoved(AutoPlayTarget.volume(second).identifier)
            #expect(autoPlay.queuedPrompts.map(\.target) == [.volume(third)])
            await autoPlay.targetRemoved(AutoPlayTarget.volume(first).identifier)
            try await eventuallyOnMain("the third chooser follows") { autoPlay.shownPrompt?.target == .volume(third) }
            #expect(fixture.app.windows.count == before, "the closed chooser ran nothing")

            // The third is answered: its action runs.
            answers.answer(AutoPlayTarget.volume(third).identifier, .openFolder)
            await firstRun.value
            #expect(shown == ["First", "Third"])
            #expect(maximumVisible == 1)
            #expect(autoPlay.shownPrompt == nil && autoPlay.queuedPrompts.isEmpty)
            #expect(fixture.app.windows.count == before + 1)
            #expect(fixture.app.windows.last?.activeTab?.location.folderURL?.lastPathComponent == "Third")
        }

        /// The notification of a drive that is unmounted is withdrawn, and a late click on it
        /// does nothing.
        @Test func theNotificationOfARemovedDriveIsWithdrawn() async throws {
            let notifier = RecordingDeviceNotifier()
            let fixture = try await fixture(notifier)
            defer { fixture.tearDown() }
            fixture.environment.autoPlay.start()
            let stick = try usbStick(fixture)
            fixture.app.handle(.mounted(stick))
            try await eventuallyOnMain(timeout: .seconds(5), "the chooser is posted") { !notifier.posted.isEmpty }
            fixture.app.handle(.unmounted(stick))
            try await eventuallyOnMain(timeout: .seconds(5), "the notification is withdrawn") { notifier.removed == ["autoplay.volume:TEST-STICK"] }
            let before = fixture.app.windows.count
            let handled = await fixture.environment.autoPlay.handleResponse(actionIdentifier: "autoplay.openFolder", userInfo: notifier.posted[0].userInfo)
            #expect(handled)
            #expect(fixture.app.windows.count == before, "the drive is gone: nothing opens")
        }

        @Test func aMountedDriveAsksThroughANotificationAndOpensItsFolder() async throws {
            let notifier = RecordingDeviceNotifier()
            let fixture = try await fixture(notifier)
            defer { fixture.tearDown() }
            let stick = try usbStick(fixture)
            let autoPlay = fixture.environment.autoPlay
            await autoPlay.volumeMounted(stick)
            let notification = try #require(notifier.posted.first)
            #expect(notification.title.contains("Stick"))
            #expect(notification.actions.map(\.id) == ["autoplay.openFolder", "autoplay.takeNoAction"])
            #expect(notification.userInfo["target"] == "volume:TEST-STICK")
            // "Take no action" does nothing.
            let before = fixture.app.windows.count
            await autoPlay.handleResponse(actionIdentifier: "autoplay.takeNoAction", userInfo: notification.userInfo)
            #expect(fixture.app.windows.count == before)
            // "Open folder to view files" opens a new window at the volume.
            await autoPlay.volumeMounted(stick)
            let handled = await autoPlay.handleResponse(actionIdentifier: "autoplay.openFolder", userInfo: notification.userInfo)
            #expect(handled)
            #expect(fixture.app.windows.count == before + 1)
            #expect(fixture.app.windows.last?.activeTab?.location.folderURL?.lastPathComponent == "Stick")
        }

        @Test func aMemoryCardAlsoOffersTheImport() async throws {
            let notifier = RecordingDeviceNotifier()
            let fixture = try await fixture(notifier)
            defer { fixture.tearDown() }
            await fixture.environment.autoPlay.volumeMounted(try usbStick(fixture, dcim: true))
            #expect(notifier.posted.first?.actions.map(\.id) == ["autoplay.importPhotos", "autoplay.openFolder", "autoplay.takeNoAction"])
        }

        @Test func autoPlayOffPostsNothing() async throws {
            let notifier = RecordingDeviceNotifier()
            let fixture = try await fixture(notifier)
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.integrationsAutoPlayEnabled, false)
            await fixture.environment.autoPlay.volumeMounted(try usbStick(fixture))
            #expect(notifier.posted.isEmpty)
            #expect(fixture.environment.autoPlay.decisions == [.ignored])
        }

        @Test func withNotificationsDeniedTheChooserAppearsInTheWindow() async throws {
            let notifier = RecordingDeviceNotifier()
            notifier.setAuthorization(.denied)
            let fixture = try await fixture(notifier)
            defer { fixture.tearDown() }
            var asked: [AutoPlayPrompt] = []
            fixture.environment.autoPlay.chooseInApp = { prompt, _ in
                asked.append(prompt)
                return .openFolder
            }
            let before = fixture.app.windows.count
            await fixture.environment.autoPlay.volumeMounted(try usbStick(fixture))
            #expect(notifier.posted.isEmpty)
            #expect(asked.count == 1)
            #expect(fixture.app.windows.count == before + 1, "the chosen action ran")
        }

        /// The coordinator follows the model's volume events once started, and the responses of
        /// the notification center reach it through the completion-notification presenter.
        @Test func mountEventsAndNotificationResponsesReachAutoPlay() async throws {
            let notifier = RecordingDeviceNotifier()
            let center = RecordingNotificationCenter()
            let fixture = try await AppTestFixture.make { configuration in
                configuration.deviceNotifier = notifier
                configuration.notificationCenter = center
            }
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.integrationsAutoPlayEnabled, true)
            fixture.environment.autoPlay.start()
            let stick = try usbStick(fixture)
            fixture.app.handle(.mounted(stick))
            try await eventuallyOnMain(timeout: .seconds(5), "the mount is announced") { !notifier.posted.isEmpty }
            let presenter = try #require(fixture.environment.notifications)
            let before = fixture.app.windows.count
            presenter.handleResponse(actionIdentifier: "autoplay.openFolder", userInfo: notifier.posted[0].userInfo)
            try await eventuallyOnMain(timeout: .seconds(5), "the drive opens") { fixture.app.windows.count == before + 1 }
        }

        /// CMD-273: the system's "Import from iPhone or iPad" items are available, so the command
        /// is enabled in a folder and the menu-bar item carries AppKit's identifier.
        @Test func continuityCameraIsOffered() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            #expect(fixture.app.dispatcher.environmentFacts().contains(.continuityCameraAvailable))
            let window = try await fixture.openWindow(at: fixture.home.appending(component: "Pictures", directoryHint: .isDirectory))
            let context = fixture.app.dispatcher.context(for: window, surface: .menuBar, modifiers: [], payload: nil, focus: .window)
            #expect(fixture.app.dispatcher.state(of: .imageImportFromDevice, in: context).isEnabled)
            let builder = fixture.installMainMenu()
            _ = builder
            func find(_ menu: NSMenu?) -> NSMenuItem? {
                for item in menu?.items ?? [] {
                    if item.identifier == NSMenuItem.importFromDeviceIdentifier { return item }
                    if let found = find(item.submenu) { return found }
                }
                return nil
            }
            #expect(find(NSApp.mainMenu) != nil, "AppKit fills the item with the nearby devices")
        }

        /// DEV-014: before an eject, the preview pane and Quick Look let go of the volume.
        @Test func thePreviewsOfAVolumeAreReleasedBeforeAnEject() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let stick = try usbStick(fixture)
            let photo = try fixture.picture("Volumes/Stick/photo.png")
            let (window, tab) = try await fixture.openKeyWindow(at: stick.mountPoint)
            let rightPane = try fixture.assembly(of: window).controller.panes.rightPane
            if !rightPane.mode.showsPreview {
                try await fixture.press("p", keyCode: KeyCode.p, modifiers: [.command, .shift], in: window)
            }
            try await eventuallyOnMain(timeout: .seconds(5), "the preview pane is shown") { rightPane.preview != nil }
            let pane = try #require(rightPane.preview)
            #expect(fixture.environment.previewPanes.allObjects.contains { $0 === pane }, "the environment knows the pane")
            try await fixture.select([photo], in: tab)
            try await eventuallyOnMain(timeout: .seconds(10), "the photo is previewed") { pane.currentItem?.url.lastPathComponent == "photo.png" }
            await fixture.environment.previewVolumeUser.releaseVolume(stick)
            #expect(pane.currentItem == nil, "the pane let go of the file")
            #expect(AppEnvironment.isOnVolume(photo, mountedAt: stick.mountPoint))
            #expect(!AppEnvironment.isOnVolume(fixture.home, mountedAt: stick.mountPoint))
            #expect(!AppEnvironment.isOnVolume(photo, mountedAt: URL(fileURLWithPath: "/")), "the startup volume is never released")
        }

        /// DEV-101: a Trash over `files.trash.maxSizeGB` posts a notification whose [Delete Oldest
        /// Items] and [Not Now] are real notification actions; [Delete Oldest Items] reaches the
        /// model, which deletes the oldest items (the fixture's Trash holds a sparse 3 GB file).
        @Test func theTrashSizeLimitNotificationDeletesTheOldestItems() async throws {
            let center = RecordingNotificationCenter()
            let fixture = try await AppTestFixture.make { $0.notificationCenter = center }
            defer { fixture.tearDown() }
            let trash = try #require(fixture.environment.configuration.trashFolder)
            let movie = trash.appending(component: "Holiday.mov")
            #expect(FileManager.default.createFile(atPath: movie.path, contents: nil))
            let handle = try FileHandle(forWritingTo: movie)
            try handle.truncate(atOffset: 3_000_000_000)
            try handle.close()
            try await fixture.set(AppSettings.Keys.filesTrashMaxSizeGB, 1)
            fixture.app.trash.rescan()
            await fixture.app.trash.waitForScan()
            try await eventuallyOnMain(timeout: .seconds(10), "the size-limit notification is posted") { !center.added.isEmpty }

            let request = try #require(center.added.last)
            let category = try #require(center.registeredCategories.first { $0.identifier == request.content.categoryIdentifier },
                                        "the request's category is registered")
            let titles = category.actions.map(\.title)
            #expect(titles == [TrashModel.deleteOldestItemsTitle, TrashModel.notNowTitle], "the model's buttons are the notification's actions")
            let delete = try #require(category.actions.first)
            #expect(delete.options.contains(.destructive), "Delete Oldest Items is destructive")
            #expect(request.content.body == TrashModel.sizeLimitMessage(gigabytes: 1))

            var userInfo: [String: String] = [:]
            for (key, value) in request.content.userInfo {
                if let key = key as? String, let value = value as? String { userInfo[key] = value }
            }
            let presenter = try #require(fixture.environment.notifications)
            presenter.handleResponse(actionIdentifier: delete.identifier, userInfo: userInfo)
            try await eventuallyOnMain(timeout: .seconds(10), "the oldest item is deleted") { !FileManager.default.fileExists(atPath: movie.path) }
            #expect(fixture.dialogs.callNames.contains("confirmDelete"), "deleting permanently asks first")
        }
    }
}
