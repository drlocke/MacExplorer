import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

// The camera and phone services of the device commands (DEV-028, DEV-031): Delete from Device
// and Import Pictures and Videos from a device browsed through ImageCaptureCore. The protocol is
// nonisolated and Sendable, so the import job reads the device off the main actor; tests inject
// a recording fake.

/// Deleting and importing the files of a connected camera or phone (ExplorerSystem's
/// `DeviceBrowser`).
public nonisolated protocol DeviceContentManaging: Sendable {
    /// Deletes files from the device (permanent); returns the paths that could not be deleted.
    func delete(_ paths: [String], from device: DeviceID) async throws -> [String]
    /// The import source of a device's pictures and videos for ``ImportJob`` (DEV-031): the
    /// given files plus the pictures and videos below `folders` ("" = the whole device).
    func importSource(for device: DeviceID, named name: String, files: [VirtualSourceItem], folders: [String]) -> any VirtualFileSource
}

/// The production ``DeviceContentManaging`` over the app's `DeviceBrowser` (the one the device
/// locations browse, so sessions and trust stay shared).
public nonisolated struct LiveDeviceContent: DeviceContentManaging {
    /// The browser.
    public let browser: DeviceBrowser
    /// Where imported files are downloaded before the engine copies them.
    public let temporaryFolder: URL

    /// The service over a device browser.
    public init(browser: DeviceBrowser,
                temporaryFolder: URL = FileManager.default.temporaryDirectory.appending(components: "MacExplorer", "DeviceImport", directoryHint: .isDirectory)) {
        self.browser = browser
        self.temporaryFolder = temporaryFolder
    }

    public func delete(_ paths: [String], from device: DeviceID) async throws -> [String] {
        try await browser.delete(paths, from: device)
    }

    public func importSource(for device: DeviceID, named name: String, files: [VirtualSourceItem], folders: [String]) -> any VirtualFileSource {
        DeviceImportSource(name: name, files: files, folders: folders, list: { [browser] path in
            try await browser.contents(of: device, innerPath: path)
        }, download: { [browser, temporaryFolder] path in
            let fileName = UUID().uuidString + "-" + (path.split(separator: "/").last.map(String.init) ?? "item")
            return try await browser.download(path, from: device, to: temporaryFolder, fileName: fileName, overwrite: true)
        }, delete: { [browser] path in
            let failed = try await browser.delete([path], from: device)
            if !failed.isEmpty { throw ExplorerError(.writeFailed, itemName: path) }
        })
    }
}

/// The pictures and videos of a camera or phone as an ``ImportJob`` source: folders below the
/// roots are listed recursively; each file is downloaded into a temporary file whose bytes are
/// streamed to the engine and which is removed afterwards.
nonisolated struct DeviceImportSource: VirtualFileSource {
    let name: String
    /// Files to import directly.
    let files: [VirtualSourceItem]
    /// Device folders searched recursively for pictures and videos ("" = the device root).
    let folders: [String]
    /// Lists a device folder.
    let list: @Sendable (String) async throws -> [CaptureItem]
    /// Downloads a device file into a temporary file.
    let download: @Sendable (String) async throws -> URL
    /// Deletes a device file.
    let delete: @Sendable (String) async throws -> Void

    /// The size of the chunks streamed to the engine.
    static let chunkSize = 1 << 20
    /// The queue that reads downloaded files (blocking reads never run on the cooperative pool).
    private static let readQueue = DispatchQueue(label: "de.macexplorer.commands.deviceImport")

    /// Whether a device item is a picture or a video (DEV-031 imports only those).
    static func isMedia(_ item: CaptureItem) -> Bool {
        if let identifier = item.contentType, let type = UTType(identifier) {
            return type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .audiovisualContent)
        }
        guard let type = UTType(filenameExtension: (item.name as NSString).pathExtension) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .audiovisualContent)
    }

    func items() async throws -> [VirtualSourceItem] {
        var result = files
        var pending = folders
        var visited = Set<String>()
        while !pending.isEmpty {
            let folder = pending.removeFirst()
            guard visited.insert(folder).inserted else { continue }
            try Task.checkCancellation()
            for item in try await list(folder) {
                if item.isFolder {
                    pending.append(item.path)
                } else if Self.isMedia(item), !result.contains(where: { $0.id == item.path }) {
                    result.append(Self.sourceItem(item))
                }
            }
        }
        return result
    }

    static func sourceItem(_ item: CaptureItem) -> VirtualSourceItem {
        VirtualSourceItem(id: item.path, name: item.name, size: item.size, dateCreated: item.creationDate ?? item.modificationDate, dateTaken: nil)
    }

    func contents(of item: VirtualSourceItem) -> AsyncThrowingStream<Data, any Error> {
        let download = download
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let file = try await download(item.id)
                    Self.readQueue.async {
                        Self.stream(file, into: continuation)
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Streams a downloaded file in chunks and removes it (on ``readQueue``). The file is gone
    /// before the stream finishes, so a consumer that has read every chunk never sees it again.
    private static func stream(_ file: URL, into continuation: AsyncThrowingStream<Data, any Error>.Continuation) {
        var failure: (any Error)?
        do {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                if case .terminated = continuation.yield(chunk) { break }
            }
        } catch {
            failure = error
        }
        try? FileManager.default.removeItem(at: file)
        if let failure {
            continuation.finish(throwing: failure)
        } else {
            continuation.finish()
        }
    }

    func delete(_ item: VirtualSourceItem) async throws {
        try await delete(item.id)
    }
}

// MARK: - Targets

/// The files and folders of one camera or phone that a command acts on (DEV-028).
struct DeviceTargets: Equatable {
    /// The device.
    var device: DeviceID
    /// The selected files as import items (their device path is the identifier).
    var files: [VirtualSourceItem]
    /// The selected folders' device paths ("" = the device root).
    var folders: [String]
    /// The display names of the selected items.
    var names: [String]

    /// Every targeted device path.
    var paths: [String] { files.map(\.id) + folders }
}

extension CommandContext {
    /// The device items the command acts on: the selected (or clicked) files and folders when
    /// every one lies on the same device; `nil` otherwise.
    var deviceItemTargets: DeviceTargets? {
        guard !items.isEmpty else { return nil }
        var targets: DeviceTargets?
        for item in items {
            let device: DeviceID
            var file: VirtualSourceItem?
            var folder: String?
            switch VirtualItems.target(of: item) {
            case .deviceFile(let id, let path)?:
                device = id
                file = VirtualSourceItem(id: path, name: item.displayName, size: item.size, dateCreated: item.dateCreated ?? item.dateModified)
            case .location(.device(let id, let innerPath))? where !innerPath.isEmpty:
                device = id
                folder = innerPath
            default:
                return nil
            }
            if let current = targets?.device, current != device { return nil }
            var next = targets ?? DeviceTargets(device: device, files: [], folders: [], names: [])
            if let file { next.files.append(file) }
            if let folder { next.folders.append(folder) }
            next.names.append(item.displayName)
            targets = next
        }
        return targets
    }

    /// The device Import acts on (DEV-031): a device item of This Mac or the tree (the whole
    /// device), the selected device items, or the device folder the tab browses; `nil` otherwise.
    var deviceImportTarget: DeviceTargets? {
        if let item = clickedItem ?? singleItem, case .location(.device(let id, let innerPath))? = VirtualItems.target(of: item), innerPath.isEmpty {
            return DeviceTargets(device: id, files: [], folders: [""], names: [item.displayName])
        }
        if case .device(let id, let innerPath)? = clickedLocation, items.isEmpty {
            return DeviceTargets(device: id, files: [], folders: [innerPath], names: [])
        }
        if let targets = deviceItemTargets { return targets }
        if case .device(let id, let innerPath)? = tab?.location, items.isEmpty {
            return DeviceTargets(device: id, files: [], folders: [innerPath], names: [])
        }
        return nil
    }
}

extension CommandEnvironment {
    /// The device service of a model: the injected one, else the one over the app's device
    /// browser; `nil` without devices.
    func deviceContent(in app: AppModel) -> (any DeviceContentManaging)? {
        if let deviceContent { return deviceContent }
        guard let live = app.services.locations.devices as? LiveDeviceBrowsing else { return nil }
        return LiveDeviceContent(browser: live.browser)
    }
}
