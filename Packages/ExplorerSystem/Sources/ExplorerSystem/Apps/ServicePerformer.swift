import AppKit
import Foundation

/// Invokes a system service (the Services menu mechanism) with a folder, for Terminal's
/// "New Terminal Tab at Folder" (MAC-G091) and "Folder Actions Setup" (MAC-G090).
public protocol ServicePerforming: Sendable {
    /// Performs the service named `serviceName` (the English default title) with `folder` on a
    /// private pasteboard; `false` when the service is not available or failed.
    func perform(service serviceName: String, withFolder folder: URL) async -> Bool
}

/// The production ``ServicePerforming`` with `NSPerformService` and a private, uniquely named
/// pasteboard (the general pasteboard is never touched).
public struct SystemServicePerformer: ServicePerforming {
    public init() {}

    public func perform(service serviceName: String, withFolder folder: URL) async -> Bool {
        await MainActor.run {
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("de.macexplorer.services.\(UUID().uuidString)"))
            defer { pasteboard.releaseGlobally() }
            Self.write(folder, to: pasteboard)
            return NSPerformService(serviceName, pasteboard)
        }
    }

    /// Writes a folder in the forms services accept: file URL, the legacy file-name list and the
    /// plain path.
    static func write(_ folder: URL, to pasteboard: NSPasteboard) {
        let filenames = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        pasteboard.clearContents()
        pasteboard.declareTypes([.fileURL, filenames, .string], owner: nil)
        pasteboard.setString(folder.absoluteString, forType: .fileURL)
        pasteboard.setPropertyList([folder.path], forType: filenames)
        pasteboard.setString(folder.path, forType: .string)
    }
}
