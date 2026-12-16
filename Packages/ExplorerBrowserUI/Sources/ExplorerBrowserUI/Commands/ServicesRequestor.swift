import AppKit
import ExplorerCore
import ExplorerModel
import Foundation
import UniformTypeIdentifiers

/// The AppKit Services integration of the item views (MAC-G092): the views are valid requestors
/// for file URLs, `NSFilenamesPboardType` and strings when a service returns nothing, and write
/// the selected items (on empty space: the current folder). Services that return data are not
/// offered for files. AppKit adds the applicable services to the context menus
/// (`NSMenu.allowsContextMenuPlugIns`), at the end of the menu (D-68).
@MainActor
enum ServicesRequestor {
    /// The legacy file-name type many services still declare.
    static let filenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")

    /// The send types the views provide.
    static let sendTypes: [NSPasteboard.PasteboardType] = [.fileURL, filenamesType, .string]

    /// Whether a view with `urls` serves a send/return type pair.
    static func serves(urls: [URL], sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Bool {
        guard returnType == nil, let sendType, sendTypes.contains(sendType) else { return false }
        return !urls.isEmpty
    }

    /// Writes URLs for a service request.
    static func write(_ urls: [URL], to pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard !urls.isEmpty, !types.isEmpty else { return false }
        pasteboard.clearContents()
        var wrote = false
        if types.contains(.fileURL) { wrote = pasteboard.writeObjects(urls.map { $0 as NSURL }) || wrote }
        if types.contains(filenamesType) {
            pasteboard.addTypes([filenamesType], owner: nil)
            wrote = pasteboard.setPropertyList(urls.map { $0.path(percentEncoded: false) }, forType: filenamesType) || wrote
        }
        if types.contains(.string) {
            pasteboard.addTypes([.string], owner: nil)
            wrote = pasteboard.setString(urls.map { $0.path(percentEncoded: false) }.joined(separator: "\n"), forType: .string) || wrote
        }
        return wrote
    }

    /// The URLs a service receives from a tab: the selected items, on empty space the current folder.
    static func urls(of tab: TabModel?) -> [URL] {
        guard let tab else { return [] }
        let selected = tab.selection.normalizedItems.filter { $0.kind != .virtual }.map(\.url)
        if !selected.isEmpty { return selected }
        return tab.folderURL.map { [$0] } ?? []
    }
}

/// Continuity Camera, "Import from iPhone or iPad ▸" of the background menu (CMD-273): AppKit
/// fills that menu item (`NSMenuItem.importFromDeviceIdentifier`) with the nearby devices' Take
/// Photo, Scan Documents and Add Sketch only while a responder of the chain accepts an image
/// return type; the item views do whenever their location takes new items (the folder Paste as
/// New File would write into), and write the received photo, scan or sketch into that folder as
/// a new file ("Image.jpeg" / „Bild.jpeg“, "Scan.pdf"), selected when it appears and undoable.
@MainActor
enum ContinuityCameraImport {
    /// How a received picture is stored.
    struct Payload: Equatable {
        /// The file's bytes, in the device's own format (PNG for TIFF data).
        var data: Data
        /// The file name extension.
        var fileExtension: String
        /// Whether it is a scanned document (a PDF).
        var isScan: Bool
    }

    /// The return types the item views accept: PDF (Scan Documents) and every image type
    /// `NSImage` reads.
    static var returnTypes: [NSPasteboard.PasteboardType] {
        [.pdf] + NSImage.imageTypes.map { NSPasteboard.PasteboardType($0) }
    }

    /// The folder a received picture goes into, `nil` when the tab's location takes no new
    /// items (Home, This Mac, search results, read-only folders).
    static func destination(of tab: TabModel?) -> URL? {
        guard let tab else { return nil }
        let capabilities = tab.capabilities
        guard capabilities.canCreateItems else { return nil }
        return capabilities.pasteDestination
    }

    /// Whether a view of `tab` is the requestor of a send/return type pair: nothing to send,
    /// an image or PDF to receive, and a folder to put it in.
    static func serves(tab: TabModel?, sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Bool {
        guard sendType == nil, let returnType, returnTypes.contains(returnType) else { return false }
        return destination(of: tab) != nil
    }

    /// The picture on a pasteboard: a PDF first (a scan keeps all its pages), then the
    /// compressed image formats as delivered, then any other image type converted to PNG.
    static func payload(of pasteboard: NSPasteboard) -> Payload? {
        if let data = pasteboard.data(forType: .pdf), !data.isEmpty { return Payload(data: data, fileExtension: "pdf", isScan: true) }
        let delivered: [(NSPasteboard.PasteboardType, String)] = [
            (NSPasteboard.PasteboardType(UTType.heic.identifier), "heic"), (NSPasteboard.PasteboardType(UTType.jpeg.identifier), "jpeg"),
            (.png, "png"),
        ]
        for (type, fileExtension) in delivered {
            if let data = pasteboard.data(forType: type), !data.isEmpty { return Payload(data: data, fileExtension: fileExtension, isScan: false) }
        }
        for type in returnTypes where pasteboard.availableType(from: [type]) != nil {
            guard let data = pasteboard.data(forType: type), let bitmap = NSBitmapImageRep(data: data),
                  let png = bitmap.representation(using: .png, properties: [:]) else { continue }
            return Payload(data: png, fileExtension: "png", isScan: false)
        }
        return nil
    }

    /// The new file's name: "Image.jpeg" / „Bild.jpeg“, "Scan.pdf"; the job numbers it when the
    /// name exists ("Image (2).jpeg").
    static func fileName(for payload: Payload) -> String {
        let base = payload.isScan ? loc("continuityCamera.fileName.scan") : loc("continuityCamera.fileName.image")
        return base + "." + payload.fileExtension // lint:allow file name: localized base name, then the extension
    }

    /// Writes the picture AppKit hands over into the tab's folder; returns whether it was taken.
    @discardableResult
    static func read(from pasteboard: NSPasteboard, into tab: TabModel?) -> Bool {
        guard let tab, let folder = destination(of: tab), let payload = payload(of: pasteboard) else { return false }
        let intent = FileOperationIntent.newDocument(in: folder, name: fileName(for: payload), content: .data(payload.data), kind: .pasteAsNewFile)
        let origin = OperationOrigin(windowID: tab.window?.id, tabID: tab.id, selectsResults: true)
        let operations = tab.app.operations
        Task { _ = await operations.submit(intent, origin: origin) }
        return true
    }
}

extension DetailsOutlineView: @preconcurrency NSServicesMenuRequestor {
    /// The URLs a service receives: the selected items, on empty space the current folder.
    var servicesURLs: [URL] { ServicesRequestor.urls(of: controller?.context?.tab) }

    func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        ServicesRequestor.write(servicesURLs, to: pboard, types: types)
    }

    /// A photo, scan or sketch from Continuity Camera (CMD-273).
    func readSelection(from pboard: NSPasteboard) -> Bool {
        ContinuityCameraImport.read(from: pboard, into: controller?.context?.tab)
    }
}

extension ItemCollectionView: @preconcurrency NSServicesMenuRequestor {
    /// The URLs a service receives: the selected items, on empty space the current folder.
    var servicesURLs: [URL] { ServicesRequestor.urls(of: controller?.context?.tab) }

    func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        ServicesRequestor.write(servicesURLs, to: pboard, types: types)
    }

    /// A photo, scan or sketch from Continuity Camera (CMD-273).
    func readSelection(from pboard: NSPasteboard) -> Bool {
        ContinuityCameraImport.read(from: pboard, into: controller?.context?.tab)
    }
}
