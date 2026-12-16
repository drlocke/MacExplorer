import AppKit
import ExplorerCore
import ExplorerPreview
import Foundation
import Synchronization
import UniformTypeIdentifiers
@testable import ExplorerDesign

/// A command source that reports configured states and records performed commands.
@MainActor
final class FakeCommandSource: MenuCommandSource {
    var states: [CommandID: MenuItemState] = [:]
    var defaultState = MenuItemState.enabled
    private(set) var performed: [(CommandID, MenuPayload?)] = []
    private(set) var stateQueries: [CommandID] = []
    var result = true

    func state(for command: CommandID) -> MenuItemState {
        stateQueries.append(command)
        return states[command] ?? defaultState
    }

    @discardableResult
    func perform(_ command: CommandID, payload: MenuPayload?) -> Bool {
        performed.append((command, payload))
        return result
    }

    var performedCommands: [CommandID] { performed.map(\.0) }
}

/// An accessibility source with settable values.
@MainActor
final class FakeAccessibilitySource: AccessibilityEnvironment.Source {
    var current: AccessibilityEnvironment.Snapshot
    private var handler: (@MainActor () -> Void)?

    init(_ snapshot: AccessibilityEnvironment.Snapshot = .standard) {
        current = snapshot
    }

    func snapshot() -> AccessibilityEnvironment.Snapshot { current }

    func observeChanges(_ handler: @escaping @MainActor () -> Void) -> AnyObject {
        self.handler = handler
        return self
    }

    /// Changes the values and notifies like a system notification.
    func change(_ update: (inout AccessibilityEnvironment.Snapshot) -> Void) {
        update(&current)
        handler?()
    }
}

/// Test images.
nonisolated enum TestImages {
    /// A solid square bitmap of `pixels` × `pixels`.
    static func solid(pixels: Int = 32, gray: CGFloat = 0.5) -> CGImage {
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(CGColor(gray: gray, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: pixels, height: pixels))
        guard let image = context?.makeImage() else { preconditionFailure("bitmap context") }
        return image
    }
}

/// An image provider that returns distinct solid images and counts requests.
final class FakeImageProvider: ItemImageProviding, @unchecked Sendable {
    struct Counts: Sendable {
        var placeholders = 0
        var icons = 0
        var cachedThumbnails = 0
        var thumbnails = 0
        var badges: [IconBadge] = []
        var applicationIcons = 0
    }

    let placeholderImage = TestImages.solid(gray: 0.1)
    let iconImage = TestImages.solid(gray: 0.3)
    let thumbnailImage = TestImages.solid(gray: 0.7)
    let applicationImage = TestImages.solid(gray: 0.9)
    let thumbnailDelay: Duration
    let providesThumbnails: Bool
    let mediaDuration: Double?
    private let counts = Mutex(Counts())

    init(thumbnailDelay: Duration = .zero, providesThumbnails: Bool = true, mediaDuration: Double? = nil) {
        self.thumbnailDelay = thumbnailDelay
        self.providesThumbnails = providesThumbnails
        self.mediaDuration = mediaDuration
    }

    var snapshot: Counts { counts.withLock { $0 } }

    func placeholderIcon(for request: IconRequest) -> IconImage? {
        counts.withLock { $0.placeholders += 1 }
        return IconImage(cgImage: placeholderImage, pointSize: request.pointSize, scale: request.scale)
    }

    func icon(for request: IconRequest) async -> IconImage? {
        counts.withLock { $0.icons += 1 }
        return IconImage(cgImage: iconImage, pointSize: request.pointSize, scale: request.scale, badges: request.intrinsicBadges)
    }

    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? {
        counts.withLock { $0.cachedThumbnails += 1 }
        return nil
    }

    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome {
        counts.withLock { $0.thumbnails += 1 }
        if thumbnailDelay > .zero { try? await Task.sleep(for: thumbnailDelay) }
        guard providesThumbnails else { return .unavailable(.noThumbnail) }
        return .thumbnail(ThumbnailImage(cgImage: thumbnailImage, scale: request.scale, source: .quickLook, mediaDuration: mediaDuration))
    }

    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? {
        counts.withLock { $0.badges.append(badge) }
        return IconImage(cgImage: TestImages.solid(pixels: 8), pointSize: pointSize, scale: scale, badges: [badge])
    }

    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? {
        counts.withLock { $0.applicationIcons += 1 }
        return IconImage(cgImage: applicationImage, pointSize: pointSize, scale: scale)
    }
}

/// Fixture items (no file system access).
enum TestItems {
    static func file(_ name: String, kind: ItemKind = .file, type: UTType? = nil, flags: ItemFlags = [], size: Int64? = 2_202_010,
                     tags: [FinderTag] = [], cloud: CloudItemStatus? = nil, linkTarget: URL? = nil, typeDescription: String = "PDF document") -> FileItem {
        FileItem(
            url: URL(fileURLWithPath: "/Fixtures/\(name)"), name: name, kind: kind, contentType: type ?? UTType(filenameExtension: (name as NSString).pathExtension),
            typeDescription: typeDescription, size: size, dateModified: Date(timeIntervalSinceReferenceDate: 780_000_000), flags: flags,
            tags: tags, cloudStatus: cloud, linkTarget: linkTarget
        )
    }

    static func folder(_ name: String, flags: ItemFlags = []) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/Fixtures/\(name)", isDirectory: true), name: name, kind: .folder, contentType: .folder,
                 typeDescription: "Folder", flags: flags)
    }
}

/// An offscreen window hosting a view.
@MainActor
func makeWindow(size: NSSize = NSSize(width: 400, height: 300), origin: NSPoint = NSPoint(x: 100, y: 100)) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(origin: origin, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    return window
}

/// Waits until the main queue has run the blocks queued so far (ObservationTracker updates).
@MainActor
func drainMainQueue(turns: Int = 2) async {
    for _ in 0..<turns {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}

/// Waits until `condition` holds or the timeout passes.
@MainActor
func waitUntil(timeout: Duration = .seconds(3), _ condition: @MainActor () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}
