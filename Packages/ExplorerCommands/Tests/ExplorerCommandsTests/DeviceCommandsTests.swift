import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// A ``DeviceContentManaging`` that records deletes and hands out scripted import sources.
nonisolated final class RecordingDeviceContent: DeviceContentManaging, @unchecked Sendable {
    struct State {
        var deletes: [(device: DeviceID, paths: [String])] = []
        var failedPaths: [String] = []
        var importRequests: [(device: DeviceID, files: [String], folders: [String])] = []
    }

    let state = Guarded(State())

    func delete(_ paths: [String], from device: DeviceID) async throws -> [String] {
        state.update { state in
            state.deletes.append((device, paths))
            return state.failedPaths
        }
    }

    func importSource(for device: DeviceID, named name: String, files: [VirtualSourceItem], folders: [String]) -> any VirtualFileSource {
        state.update { $0.importRequests.append((device, files.map(\.id), folders)) }
        return DeviceImportSource(name: name, files: files, folders: folders, list: { _ in [] }, download: { _ in URL(filePath: "/dev/null") },
                                  delete: { _ in })
    }
}

/// Cameras and phones (DEV-028, DEV-031): Delete from Device… and Import Pictures and Videos.
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct DeviceCommandsTests {
    static let phone = DeviceID(rawValue: "phone-1")

    private func setup() async throws -> (CommandFixture, TabModel, RecordingDeviceContent) {
        let fixture = try await CommandFixture.make()
        let browser = fixture.fakes.deviceBrowser
        browser.setDevices([CaptureDevice(id: Self.phone, name: "Alex’s iPhone", kind: .iPhone, isReady: true)])
        browser.setContents([CaptureItem(path: "DCIM", name: "DCIM", isFolder: true)], of: Self.phone)
        browser.setContents([
            CaptureItem(path: "DCIM/IMG_0001.JPG", name: "IMG_0001.JPG", isFolder: false, size: 1_000, contentType: "public.jpeg"),
            CaptureItem(path: "DCIM/IMG_0002.MOV", name: "IMG_0002.MOV", isFolder: false, size: 2_000, contentType: "com.apple.quicktime-movie"),
            CaptureItem(path: "DCIM/Sub", name: "Sub", isFolder: true),
        ], of: Self.phone, innerPath: "DCIM")
        let content = RecordingDeviceContent()
        fixture.environment.deviceContent = content
        let window = try await fixture.openWindow(at: .device(Self.phone, innerPath: "DCIM"))
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the device folder lists") { tab.contents.snapshot.items.count == 3 }
        return (fixture, tab, content)
    }

    private func select(_ names: [String], in tab: TabModel) throws {
        let ids = tab.contents.snapshot.items.filter { names.contains($0.displayName) }.map(\.id)
        try #require(ids.count == names.count)
        tab.selection.setSelection(ids, focus: ids.first)
    }

    // MARK: DEV-029

    /// The iPhone's context menu offers Show in Finder: it opens Finder, where the device's app
    /// documents are, and says where to find the device; cameras have no such entry.
    @Test func showInFinderOnAnIPhoneOpensFinder() async throws {
        let (fixture, tab, _) = try await setup()
        let camera = DeviceID(rawValue: "camera-1")
        fixture.fakes.deviceBrowser.setDevices([
            CaptureDevice(id: Self.phone, name: "Alex’s iPhone", kind: .iPhone, isReady: true),
            CaptureDevice(id: camera, name: "EOS", kind: .camera, isReady: true),
        ])
        try await eventuallyOnMain("both devices are known") { fixture.app.devices.devices.count == 2 }
        func deviceContext(_ id: DeviceID, name: String) -> CommandContext {
            let item = VirtualItems.item(id: VirtualItems.id("device", id.rawValue), target: .location(.device(id, innerPath: "")), name: name)
            return fixture.app.dispatcher.contextMenuContext(tab: tab, targetKind: .file, clickedItem: item)
        }
        let phone = deviceContext(Self.phone, name: "Alex’s iPhone")
        #expect(fixture.app.dispatcher.state(of: .fileShowInFinder, in: phone).isEnabled)
        // The device menu lists it under the `.mobileDevice` fact; the command agrees there.
        let phoneItem = VirtualItems.item(id: VirtualItems.id("device", Self.phone.rawValue), target: .location(.device(Self.phone, innerPath: "")),
                                          name: "Alex’s iPhone")
        let deviceTarget = fixture.app.dispatcher.contextMenuContext(tab: tab, targetKind: .device, clickedItem: phoneItem)
        #expect(fixture.app.dispatcher.state(of: .fileShowInFinder, in: deviceTarget).isEnabled)
        let phoneMenu = ContextMenuLayout.resolve(.init(kind: .device, facts: [.mobileDevice])).elements
        #expect(MenuLayout.commandIDs(in: phoneMenu).contains(.fileShowInFinder))
        #expect(!MenuLayout.commandIDs(in: ContextMenuLayout.resolve(.init(kind: .device)).elements).contains(.fileShowInFinder), "cameras have none")
        #expect(await fixture.app.dispatcher.perform(.fileShowInFinder, in: phone) == .performed)
        #expect(fixture.finder.openedFinder == 1)
        #expect(fixture.finder.revealed.isEmpty, "no file is revealed")
        #expect(fixture.app.feedback.message(for: tab.window?.id)?.text == CommandTexts.chooseDeviceInFinder("Alex’s iPhone"))
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.chooseDeviceInFinder("Alex’s iPhone") == "Wähle im Finder „Alex’s iPhone“ in der Seitenleiste, um die Dateien zu sehen.")
        }
        #expect(!fixture.app.dispatcher.state(of: .fileShowInFinder, in: deviceContext(camera, name: "EOS")).isEnabled)
    }

    // MARK: DEV-028

    /// ⌘C and Copy To… on files of a camera or phone copy their originals: the files are
    /// downloaded first, then copied like any other files. They cannot be cut or moved, and a
    /// device folder is not copied this way.
    @Test func copyAndCopyToTakeTheOriginalsOfDeviceFiles() async throws {
        let (fixture, tab, _) = try await setup()
        try select(["IMG_0001.JPG"], in: tab)
        #expect(fixture.state(.editCopy).isEnabled)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.editCopy, in: fixture.context()) == "Copy “IMG_0001.JPG”") }
        #expect(fixture.state(.editCopyTo).isEnabled && fixture.state(.editCopyToFolder).isEnabled)
        #expect(!fixture.state(.editCut).isEnabled && !fixture.state(.editMoveTo).isEnabled, "nothing is moved off the device")
        #expect(await fixture.perform(.editCopy) == .performed)
        #expect(fixture.fakes.deviceBrowser.requestedDownloads.map(\.path) == ["DCIM/IMG_0001.JPG"])
        let copied = fixture.testPasteboard.pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        #expect(copied.map(\.lastPathComponent) == ["IMG_0001.JPG"])
        #expect(fixture.app.clipboard.canPaste)

        #expect(await fixture.perform(.editCopyTo, payload: .url(fixture.folderURL("Pictures"))) == .performed)
        guard case .copy(let sources, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy of the original, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(sources.map(\.lastPathComponent) == ["IMG_0001.JPG"])
        #expect(destination.commandPath == fixture.folderURL("Pictures").commandPath)
        #expect(fixture.fakes.deviceBrowser.requestedDownloads.count == 2, "Copy To downloads the original too")

        try select(["Sub"], in: tab)
        #expect(!fixture.state(.editCopy).isEnabled, "a device folder is not copied out this way")
        // A device that went away reports it instead of copying.
        try select(["IMG_0002.MOV"], in: tab)
        fixture.fakes.deviceBrowser.setDevices([])
        #expect(await fixture.perform(.editCopy) == .unavailable)
    }

    @Test func deleteOnDeviceFilesReadsDeleteFromDevice() async throws {
        let (fixture, tab, _) = try await setup()
        try select(["IMG_0001.JPG"], in: tab)
        for command in [CommandID.fileMoveToTrash, .fileDeletePermanently] {
            let state = fixture.state(command)
            #expect(state.isEnabled, "\(command)")
            #expect(state.title == .text(DeviceBrowser.deleteFromDeviceTitle))
        }
        try select(["Sub"], in: tab)
        #expect(!fixture.state(.fileMoveToTrash).isEnabled, "folders on a device cannot be deleted")
    }

    @Test func deleteFromDeviceAsksAndDeletesTheFiles() async throws {
        let (fixture, tab, content) = try await setup()
        try select(["IMG_0001.JPG", "IMG_0002.MOV"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.fileMoveToTrash) == .cancelled)
        #expect(content.state.current.deletes.isEmpty)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        #expect(request.buttons.first?.role == .destructive)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "delete") }
        #expect(await fixture.perform(.fileMoveToTrash) == .performed)
        let delete = try #require(content.state.current.deletes.last)
        #expect(delete.device == Self.phone)
        #expect(Set(delete.paths) == ["DCIM/IMG_0001.JPG", "DCIM/IMG_0002.MOV"])
        #expect(fixture.jobs.deleteRequests.isEmpty && fixture.jobs.intents.isEmpty, "nothing goes through the Trash")
    }

    @Test func deleteConfirmationNamesTheItemAndTheDevice() async throws {
        let (fixture, tab, _) = try await setup()
        try select(["IMG_0001.JPG"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        await fixture.perform(.fileDeletePermanently)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        let name = fixture.app.devices.device(Self.phone)?.displayName ?? Self.phone.rawValue
        #expect(request.message == DeviceBrowser.deleteConfirmation(itemName: "IMG_0001.JPG", deviceName: name))
    }

    @Test func failedDeletesAreReported() async throws {
        let (fixture, tab, content) = try await setup()
        content.state.update { $0.failedPaths = ["DCIM/IMG_0001.JPG"] }
        try select(["IMG_0001.JPG"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "delete") }
        await fixture.perform(.fileMoveToTrash)
        let window = try #require(tab.window)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.deviceDeleteFailed(1))
    }

    @Test func regularFilesStillGoToTheTrash() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/a.txt"], in: window.activeTab)
        #expect(fixture.state(.fileMoveToTrash).title != .text(DeviceBrowser.deleteFromDeviceTitle))
        await fixture.perform(.fileMoveToTrash)
        #expect(!fixture.jobs.deleteRequests.isEmpty || !fixture.jobs.intents.isEmpty)
    }

    // MARK: DEV-031

    @Test func importFromTheBrowsedDeviceFolder() async throws {
        let (fixture, _, content) = try await setup()
        #expect(fixture.state(.driveImportPictures).isEnabled)
        #expect(await fixture.perform(.driveImportPictures) == .performed)
        let request = try #require(content.state.current.importRequests.last)
        #expect(request.device == Self.phone && request.folders == ["DCIM"] && request.files.isEmpty)
        let job = try #require(fixture.submittedJobs.last as? ImportJob)
        #expect(job.destination.commandPath == fixture.folderURL("Pictures").commandPath)
    }

    @Test func theImportSheetChoosesTheDestinationSubfoldersAndDeletion() async throws {
        let (fixture, _, _) = try await setup()
        let destination = fixture.folderURL("Desktop")
        fixture.panels.importChoice = .importItems(ImportPicturesOptions(destination: destination, subfolders: .dateTaken, deletesAfterImport: true))
        #expect(await fixture.perform(.driveImportPictures) == .performed)
        let request = try #require(fixture.panels.importRequests.last)
        #expect(request.sourceName == fixture.app.devices.device(Self.phone)?.displayName ?? Self.phone.rawValue)
        #expect(request.options.destination.commandPath == fixture.folderURL("Pictures").commandPath, "the sheet starts with ~/Pictures")
        #expect(request.options.subfolders == .yearMonth && !request.options.deletesAfterImport)
        let job = try #require(fixture.submittedJobs.last as? ImportJob)
        #expect(job.destination.commandPath == destination.commandPath)
        #expect(job.subfolders == .dateTaken && job.deletesAfterImport)
        fixture.panels.importChoice = .cancelled
        let count = fixture.submittedJobs.count
        #expect(await fixture.perform(.driveImportPictures) == .cancelled)
        #expect(fixture.submittedJobs.count == count, "a cancelled sheet imports nothing")
    }

    @Test func importTheSelectedDeviceItems() async throws {
        let (fixture, tab, content) = try await setup()
        try select(["IMG_0001.JPG", "Sub"], in: tab)
        #expect(await fixture.perform(.driveImportPictures) == .performed)
        let request = try #require(content.state.current.importRequests.last)
        #expect(request.files == ["DCIM/IMG_0001.JPG"] && request.folders == ["DCIM/Sub"])
    }

    @Test func importFromADeviceItemImportsTheWholeDevice() async throws {
        let (fixture, tab, content) = try await setup()
        try await eventuallyOnMain("the device is known") { fixture.app.devices.device(Self.phone) != nil }
        let device = try #require(fixture.app.devices.device(Self.phone))
        let item = DevicesModel.item(for: device)
        let context = CommandContext(app: fixture.app, window: tab.window, surface: .contextMenu, targetKind: .removableVolume, clickedItem: item, items: [item])
        #expect(fixture.app.dispatcher.state(of: .driveImportPictures, in: context).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.driveImportPictures, in: context) == .performed)
        #expect(content.state.current.importRequests.last?.folders == [""])
    }

    @Test func theImportSourceListsPicturesAndVideosRecursively() async throws {
        let listing: [String: [CaptureItem]] = [
            "": [CaptureItem(path: "DCIM", name: "DCIM", isFolder: true), CaptureItem(path: "notes.txt", name: "notes.txt", isFolder: false)],
            "DCIM": [CaptureItem(path: "DCIM/a.jpg", name: "a.jpg", isFolder: false, size: 5), CaptureItem(path: "DCIM/100", name: "100", isFolder: true)],
            "DCIM/100": [CaptureItem(path: "DCIM/100/b.mov", name: "b.mov", isFolder: false), CaptureItem(path: "DCIM/100/c.aae", name: "c.aae", isFolder: false)],
        ]
        let source = DeviceImportSource(name: "Phone", files: [], folders: [""], list: { listing[$0] ?? [] }, download: { _ in URL(filePath: "/dev/null") },
                                        delete: { _ in })
        let items = try await source.items()
        #expect(items.map(\.id) == ["DCIM/a.jpg", "DCIM/100/b.mov"])
        #expect(items.first?.size == 5)
    }

    @Test func theImportSourceStreamsTheDownloadedFileAndRemovesIt() async throws {
        let temp = try TemporaryDirectory(prefix: "DeviceImportSource")
        let file = temp.url("IMG.jpg")
        try Data(repeating: 7, count: DeviceImportSource.chunkSize + 10).write(to: file)
        let source = DeviceImportSource(name: "Phone", files: [VirtualSourceItem(id: "DCIM/IMG.jpg", name: "IMG.jpg")], folders: [],
                                        list: { _ in [] }, download: { _ in file }, delete: { _ in })
        var received = Data()
        for try await chunk in source.contents(of: VirtualSourceItem(id: "DCIM/IMG.jpg", name: "IMG.jpg")) { received.append(chunk) }
        #expect(received.count == DeviceImportSource.chunkSize + 10)
        #expect(!FileManager.default.fileExists(atPath: file.path), "the temporary download is removed")
    }

    @Test func aStreamEndedEarlyRemovesTheDownloadToo() async throws {
        let temp = try TemporaryDirectory(prefix: "DeviceImportSource")
        let file = temp.url("MOV.mov")
        try Data(repeating: 3, count: DeviceImportSource.chunkSize * 3).write(to: file)
        let source = DeviceImportSource(name: "Phone", files: [], folders: [], list: { _ in [] }, download: { _ in file }, delete: { _ in })
        for try await chunk in source.contents(of: VirtualSourceItem(id: "DCIM/MOV.mov", name: "MOV.mov")) {
            #expect(!chunk.isEmpty)
            break
        }
        try await eventuallyOnMain("the temporary download of a cancelled import is removed") { !FileManager.default.fileExists(atPath: file.path) }
    }
}
