import AppKit
import Darwin
import ExplorerCore
import Foundation

/// Sets or removes the custom icon of a volume, folder or file (DEV-026 "Change volume icon",
/// the Customize tab): `NSWorkspace.setIcon(_:forFile:options:)` writes `.VolumeIcon.icns` for
/// volume roots (the `Icon\r` file for folders) and the custom-icon Finder flag; `nil` restores
/// the default icon. Undo restores the previous custom icon (or removes the new one).
public struct CustomIconJob: OperationJob {
    /// The undo value key: the previous custom icon as PNG (Base64), `null` for none.
    public static let undoKey = "attributes.customIcon"
    /// `kHasCustomIcon` in the Finder flags.
    static let customIconFlag: UInt16 = 0x0400

    public let target: URL
    /// The new icon (any image format NSImage reads), `nil` to restore the default icon.
    public let image: Data?
    private let now: @Sendable () -> Date

    public init(target: URL, image: Data?, now: @escaping @Sendable () -> Date = Date.init) {
        self.target = target
        self.image = image
        self.now = now
    }

    /// Whether the item has a custom icon (the Finder flag).
    public static func hasCustomIcon(_ url: URL) -> Bool {
        guard let info = try? WriterXattr.get(FinderMetadataWriter.finderInfoAttribute, of: url, followLinks: false) else {
            return WriterPOSIX.exists(url.appending(component: ".VolumeIcon.icns"))
        }
        return FinderMetadataWriter.finderFlags(of: info) & customIconFlag != 0
    }

    public var kind: FileOperationKind { .writeProperties }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: .writeProperties, phase: .running, sourceName: FileNameCodec.displayName(of: target), totalItems: 1,
                          totalBytes: 0, startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { [target] }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initialProgress, context: context, now: now)
        let io = WriterIOQueue(label: "icon")
        let target = target
        let image = image
        let result = try await WriterRecovery.perform(context: context, item: target) { () async throws -> Data? in
            try await io.run {
                let previous = Self.hasCustomIcon(target) ? NSWorkspace.shared.icon(forFile: target.path).pngData : nil
                let icon: NSImage?
                if let image {
                    guard let decoded = NSImage(data: image) else { throw ExplorerError(.unsupported, url: target, underlyingDescription: "unreadable image") }
                    icon = decoded
                } else {
                    icon = nil
                }
                guard NSWorkspace.shared.setIcon(icon, forFile: target.path, options: []) else {
                    throw ExplorerError(.accessDenied, url: target, underlyingDescription: "setIcon failed")
                }
                return previous
            }
        }
        switch result {
        case .done(let previous):
            progress.advance(items: 1)
            progress.finish(cancelled: false)
            let state = WriterItemState.capture(target)
            let undo = UndoRecord(action: .changeProperties, kind: .writeProperties, items: [UndoRecord.Item(
                before: .path(state), after: .path(state),
                metadataBefore: [Self.undoKey: previous.map { .string($0.base64EncodedString()) } ?? .null],
                metadataAfter: [Self.undoKey: image.map { .string($0.base64EncodedString()) } ?? .null]
            )], date: now())
            return OperationOutcome(affectedItems: [target], undo: undo)
        case .skipped(let failure):
            progress.finish(cancelled: false)
            return OperationOutcome(skippedItems: [target], failures: [failure])
        case .cancelled:
            progress.finish(cancelled: true)
            return OperationOutcome(wasCancelled: true)
        }
    }
}

private extension NSImage {
    /// The image as PNG.
    var pngData: Data? {
        guard let tiff = tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }
}
