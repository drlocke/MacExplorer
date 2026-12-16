import ExplorerCore
import Foundation

/// Moves an item to the Trash of its volume. Actions that replace a file (restore a previous
/// version, Replace Original) keep the replaced content in the Trash so the user can undo;
/// tests inject a fake that moves into a temporary folder, so the real Trash is never touched.
public protocol ItemTrashing: Sendable {
    /// Moves `url` to the Trash and returns its URL there.
    func trashItem(at url: URL) throws -> URL
}

/// The production implementation on `FileManager.trashItem(at:resultingItemURL:)`.
public struct FileManagerTrash: ItemTrashing {
    public init() {}

    public func trashItem(at url: URL) throws -> URL {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        return (resulting as URL?) ?? url
    }
}

/// Coordinates writes with other processes (`NSFileCoordinator`, DEV-153); tests record the calls.
public protocol FileCoordinating: Sendable {
    /// Runs `body` while holding a coordinated write (`.forReplacing`) on `url`.
    func coordinateReplacing(at url: URL, _ body: (URL) throws -> Void) throws
}

/// The production coordinator.
public struct SystemFileCoordinator: FileCoordinating {
    public init() {}

    public func coordinateReplacing(at url: URL, _ body: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var bodyError: (any Error)?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { coordinatedURL in
            do { try body(coordinatedURL) } catch { bodyError = error }
        }
        if let coordinationError { throw coordinationError }
        if let bodyError { throw bodyError }
    }
}

/// Unique output names for actions that write next to the original (DEV-132, DEV-134, §6.8.20
/// rule 4): "Name - blurred.jpg", then "Name - blurred (2).jpg" (Windows style) or
/// "Name - blurred 2.jpg" (Finder style).
public enum ActionOutputNaming {
    /// The first free file URL in `folder` for `baseName` + `pathExtension`.
    public static func uniqueURL(in folder: URL, baseName: String, pathExtension: String, style: NameGenerator.Style) -> URL {
        let generator = NameGenerator(style: style)
        let displayName = pathExtension.isEmpty ? baseName : baseName + "." + pathExtension
        let name = generator.uniqueName(for: displayName, isFolder: false, strategy: .numbered) { candidate in
            FileManager.default.fileExists(atPath: folder.appendingPathComponent(FileNameCodec.posix(fromDisplay: candidate)).path)
        }
        return folder.appendingPathComponent(FileNameCodec.posix(fromDisplay: name))
    }
}
