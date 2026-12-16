import AppKit
import ExplorerCore
import Foundation
import Synchronization

/// A display (`CGDirectDisplayID`).
public struct DisplayIdentifier: Sendable, Hashable, CustomStringConvertible {
    public var rawValue: UInt32

    public init(_ rawValue: UInt32) { self.rawValue = rawValue }

    public var description: String { "display \(rawValue)" }
}

/// Sets desktop pictures; tests inject a recording fake so the user's desktop never changes.
public protocol DesktopPictureSetting: Sendable {
    /// Every display, main display first.
    @MainActor func displays() -> [DisplayIdentifier]
    /// The display of the key window (This display).
    @MainActor func currentDisplay() -> DisplayIdentifier?
    /// Sets the picture of one display (current Space) with the options of DEV-144.
    @MainActor func setDesktopImage(_ url: URL, on display: DisplayIdentifier) throws
}

/// The production implementation on `NSWorkspace.setDesktopImageURL(_:for:options:)`.
public struct SystemDesktopPictureSetter: DesktopPictureSetting {
    public init() {}

    /// Scale proportionally up or down, clipping allowed (fills the display like the default).
    public static var options: [NSWorkspace.DesktopImageOptionKey: Any] {
        [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true]
    }

    @MainActor
    public func displays() -> [DisplayIdentifier] {
        NSScreen.screens.compactMap(Self.identifier)
    }

    @MainActor
    public func currentDisplay() -> DisplayIdentifier? {
        (NSApp?.keyWindow?.screen ?? NSScreen.main).flatMap(Self.identifier)
    }

    @MainActor
    public func setDesktopImage(_ url: URL, on display: DisplayIdentifier) throws {
        guard let screen = NSScreen.screens.first(where: { Self.identifier($0) == display }) else {
            throw ExplorerError(.deviceGone, itemName: display.description)
        }
        try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: Self.options)
    }

    @MainActor
    static func identifier(_ screen: NSScreen) -> DisplayIdentifier? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { DisplayIdentifier($0.uint32Value) }
    }
}

/// Where a desktop picture goes (DEV-144 sheet "Set on").
public enum DesktopPictureTarget: Sendable, Hashable {
    case allDisplays
    case currentDisplay
}

/// What happens with several images (DEV-144 sheet "Use").
public enum DesktopPictureMode: Sendable, Hashable {
    /// The first image only.
    case firstImage
    /// Rotate through the images every interval while MacExplorer is running.
    case rotate(every: Duration)

    /// The 30-minute rotation of DEV-144.
    public static let rotateEvery30Minutes = DesktopPictureMode.rotate(every: .seconds(30 * 60))
}

/// `image.setDesktopPicture` (DEV-144): sets the picture on all displays (or the current one) of
/// the current Space, and optionally rotates several images while the app runs (the API cannot
/// create a system slide show). The rotation stops at quit (``stopRotation()``).
public final class DesktopPictureService: Sendable {
    private let setter: any DesktopPictureSetting
    private let scheduler: any DeferredWorkScheduling
    private let rotation = Mutex<RotationState?>(nil)

    private struct RotationState {
        var images: [URL]
        var index: Int
        var target: DesktopPictureTarget
        var work: any DeferredWork
    }

    public init(setter: any DesktopPictureSetting = SystemDesktopPictureSetter(), scheduler: any DeferredWorkScheduling = DeferredWorkScheduler()) {
        self.setter = setter
        self.scheduler = scheduler
    }

    /// Sets the picture(s). Starting a new rotation or setting a single picture stops a running rotation.
    public func setDesktopPicture(_ images: [URL], target: DesktopPictureTarget = .allDisplays,
                                  mode: DesktopPictureMode = .firstImage) async throws(ExplorerError) {
        guard let first = images.first else { return }
        stopRotation()
        try await apply(first, target: target)
        guard case .rotate(let interval) = mode, images.count > 1 else { return }
        let work = scheduler.scheduleRepeating(every: interval) { [weak self] in
            await self?.advanceRotation()
        }
        rotation.withLock { $0 = RotationState(images: images, index: 0, target: target, work: work) }
    }

    /// Whether a rotation is running.
    public var isRotating: Bool { rotation.withLock { $0 != nil } }

    /// Stops the rotation (app quit, new picture).
    public func stopRotation() {
        let previous = rotation.withLock { state -> (any DeferredWork)? in
            defer { state = nil }
            return state?.work
        }
        previous?.cancel()
    }

    /// Shows the next image of the rotation.
    func advanceRotation() async {
        guard let (next, target) = rotation.withLock({ state -> (URL, DesktopPictureTarget)? in
            guard var current = state, !current.images.isEmpty else { return nil }
            current.index = (current.index + 1) % current.images.count
            state = current
            return (current.images[current.index], current.target)
        }) else { return }
        do throws(ExplorerError) {
            try await apply(next, target: target)
        } catch {
            Log.error(error, category: .system, context: "Desktop picture rotation failed")
        }
    }

    private func apply(_ url: URL, target: DesktopPictureTarget) async throws(ExplorerError) {
        let setter = setter
        let result: Result<Void, ExplorerError> = await MainActor.run {
            let displays: [DisplayIdentifier] = switch target {
            case .allDisplays: setter.displays()
            case .currentDisplay: setter.currentDisplay().map { [$0] } ?? setter.displays().prefix(1).map { $0 }
            }
            do {
                for display in displays { try setter.setDesktopImage(url, on: display) }
                return .success(())
            } catch {
                return .failure(ExplorerError(error, url: url))
            }
        }
        try result.get()
    }
}
