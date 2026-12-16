import AppKit
import ExplorerModel
import Foundation

/// A ``PasteboardAccessing`` over a private `NSPasteboard` that records every content read
/// (test-support API; OPS-012 tests: menu validation and cut tracking must only use the metadata
/// members). It forwards every call to a ``SystemPasteboard`` of the same pasteboard, so it
/// behaves exactly like the production access apart from the recording.
public final class SpyPasteboard: PasteboardAccessing {
    /// The production access it forwards to.
    private let system: SystemPasteboard
    /// The content reads, in order ("readFileURLs", "string(public.utf8-plain-text)" …).
    public private(set) var contentReads: [String] = []
    /// Makes the private pasteboard act as a drag's pasteboard (drop tests with file promises).
    public var actsAsDragPasteboard = false

    /// A spy over `pasteboard`.
    public init(_ pasteboard: NSPasteboard) {
        system = SystemPasteboard(pasteboard)
    }

    /// The pasteboard.
    public var pasteboard: NSPasteboard { system.pasteboard }

    /// Forgets the recorded reads.
    public func resetReads() { contentReads.removeAll() }

    // Metadata (not recorded).

    public var changeCount: Int { system.changeCount }
    public var types: [NSPasteboard.PasteboardType] { system.types }
    public var isDragPasteboard: Bool { actsAsDragPasteboard || system.isDragPasteboard }

    public func availableType(from types: [NSPasteboard.PasteboardType]) -> NSPasteboard.PasteboardType? {
        system.availableType(from: types)
    }

    // Contents (recorded).

    public func readFileURLs() -> [URL] {
        contentReads.append("readFileURLs")
        return system.readFileURLs()
    }

    public func string(forType type: NSPasteboard.PasteboardType) -> String? {
        contentReads.append("string(\(type.rawValue))")
        return system.string(forType: type)
    }

    public func data(forType type: NSPasteboard.PasteboardType) -> Data? {
        contentReads.append("data(\(type.rawValue))")
        return system.data(forType: type)
    }

    public func readWebURLs() -> [URL] {
        contentReads.append("readWebURLs")
        return system.readWebURLs()
    }

    public func readFilePromiseReceivers() -> [NSFilePromiseReceiver] {
        contentReads.append("readFilePromiseReceivers")
        return system.readFilePromiseReceivers()
    }

    public func readImage() -> NSImage? {
        contentReads.append("readImage")
        return system.readImage()
    }

    public func itemString(forType type: NSPasteboard.PasteboardType) -> String? {
        contentReads.append("itemString(\(type.rawValue))")
        return system.itemString(forType: type)
    }

    // Writing (not recorded).

    @discardableResult
    public func clearContents() -> Int { system.clearContents() }

    @discardableResult
    public func writeObjects(_ objects: [any NSPasteboardWriting]) -> Bool { system.writeObjects(objects) }

    @discardableResult
    public func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
        system.setString(string, forType: type)
    }

    @discardableResult
    public func declareTypes(_ types: [NSPasteboard.PasteboardType]) -> Int { system.declareTypes(types) }

    @discardableResult
    public func setData(_ data: Data, forType type: NSPasteboard.PasteboardType) -> Bool {
        system.setData(data, forType: type)
    }
}
