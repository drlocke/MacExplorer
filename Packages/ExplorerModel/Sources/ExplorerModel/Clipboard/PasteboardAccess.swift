import AppKit
import Foundation

/// The pasteboard the file clipboard works with (the general pasteboard in the app, a private
/// named pasteboard in tests).
///
/// OPS-012: the *metadata* members (``changeCount``, ``types``, ``availableType(from:)``) never
/// trigger the pasteboard privacy alert; the *content* members read contents and are only called
/// inside user-originated Paste, Move Item Here, Paste Alias, Paste as New File and drop actions.
/// ExplorerModelTestSupport's `SpyPasteboard` records content reads so tests can assert that
/// validation never reads.
public protocol PasteboardAccessing: AnyObject {
    // Metadata (validation, cut tracking).

    /// The change count; reading it never triggers a privacy alert.
    var changeCount: Int { get }
    /// The types on the pasteboard.
    var types: [NSPasteboard.PasteboardType] { get }
    /// The first available type of `types`.
    func availableType(from types: [NSPasteboard.PasteboardType]) -> NSPasteboard.PasteboardType?
    /// Whether it is the dragging pasteboard of a drag (file promises can be received only
    /// from it, while the drag is performed).
    var isDragPasteboard: Bool { get }

    // Contents (user-originated actions only).

    /// The file URLs on the pasteboard.
    func readFileURLs() -> [URL]
    /// The string of a type.
    func string(forType type: NSPasteboard.PasteboardType) -> String?
    /// The data of a type.
    func data(forType type: NSPasteboard.PasteboardType) -> Data?
    /// The web URLs (not file URLs) on the pasteboard.
    func readWebURLs() -> [URL]
    /// The file promises on the pasteboard.
    func readFilePromiseReceivers() -> [NSFilePromiseReceiver]
    /// An image on the pasteboard.
    func readImage() -> NSImage?
    /// The string of the first pasteboard item that has `type` (the private marker item).
    func itemString(forType type: NSPasteboard.PasteboardType) -> String?

    // Writing.

    /// Clears the pasteboard; returns the new change count.
    @discardableResult
    func clearContents() -> Int
    /// Writes pasteboard items.
    @discardableResult
    func writeObjects(_ objects: [any NSPasteboardWriting]) -> Bool
    /// Adds a string of a type to the first item (after `writeObjects`).
    @discardableResult
    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool
    /// Declares types for a following `setString`/`setData`.
    @discardableResult
    func declareTypes(_ types: [NSPasteboard.PasteboardType]) -> Int
    /// Sets data of a type.
    @discardableResult
    func setData(_ data: Data, forType type: NSPasteboard.PasteboardType) -> Bool
}

public extension PasteboardAccessing {
    /// Pasteboards are not a drag's pasteboard unless they say so.
    var isDragPasteboard: Bool { false }
}

/// ``PasteboardAccessing`` over an `NSPasteboard`.
public final class SystemPasteboard: PasteboardAccessing {
    /// The pasteboard.
    public let pasteboard: NSPasteboard

    /// A wrapper of `pasteboard`.
    public init(_ pasteboard: NSPasteboard) {
        self.pasteboard = pasteboard
    }

    public var changeCount: Int { pasteboard.changeCount }
    public var types: [NSPasteboard.PasteboardType] { pasteboard.types ?? [] }
    public var isDragPasteboard: Bool { pasteboard.name == .drag }

    public func availableType(from types: [NSPasteboard.PasteboardType]) -> NSPasteboard.PasteboardType? {
        pasteboard.availableType(from: types)
    }

    public func readFileURLs() -> [URL] {
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    public func string(forType type: NSPasteboard.PasteboardType) -> String? { pasteboard.string(forType: type) }

    public func data(forType type: NSPasteboard.PasteboardType) -> Data? { pasteboard.data(forType: type) }

    public func readWebURLs() -> [URL] {
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]) ?? []
        return urls.filter { !$0.isFileURL }
    }

    public func readFilePromiseReceivers() -> [NSFilePromiseReceiver] {
        (pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver]) ?? []
    }

    public func readImage() -> NSImage? {
        (pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage])?.first
    }

    public func itemString(forType type: NSPasteboard.PasteboardType) -> String? {
        pasteboard.pasteboardItems?.lazy.compactMap { $0.string(forType: type) }.first
    }

    @discardableResult
    public func clearContents() -> Int { pasteboard.clearContents() }

    @discardableResult
    public func writeObjects(_ objects: [any NSPasteboardWriting]) -> Bool { pasteboard.writeObjects(objects) }

    @discardableResult
    public func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
        pasteboard.setString(string, forType: type)
    }

    @discardableResult
    public func declareTypes(_ types: [NSPasteboard.PasteboardType]) -> Int {
        pasteboard.declareTypes(types, owner: nil)
    }

    @discardableResult
    public func setData(_ data: Data, forType type: NSPasteboard.PasteboardType) -> Bool {
        pasteboard.setData(data, forType: type)
    }
}
