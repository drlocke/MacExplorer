import ExplorerCore
import Foundation
import IOKit.pwr_mgt
import Synchronization
import UniformTypeIdentifiers

/// The state of a slide show (DEV-146): the order, the position, play/pause, shuffle, loop and
/// speed. A value type without timers, so every rule is testable.
public struct SlideShowModel: Sendable, Hashable {
    /// The speeds (Slow 10 s, Medium 5 s — the default —, Fast 3 s).
    public enum Speed: Int, Sendable, Hashable, CaseIterable {
        case slow = 10
        case medium = 5
        case fast = 3

        /// The interval in seconds.
        public var interval: Duration { .seconds(rawValue) }

        /// "Slow (10 s)" / „Langsam (10 s)“.
        public var title: String {
            switch self {
            case .slow: loc("slideShow.speed.slow \(rawValue)")
            case .medium: loc("slideShow.speed.medium \(rawValue)")
            case .fast: loc("slideShow.speed.fast \(rawValue)")
            }
        }
    }

    /// The images in view order.
    public let items: [URL]
    /// The order of the indices (shuffled or not).
    public private(set) var order: [Int]
    /// The position in ``order``.
    public private(set) var position: Int
    /// Whether the slides advance by themselves.
    public var isPlaying: Bool
    /// Shuffle is on (``order`` is shuffled, the shown image first).
    public private(set) var isShuffled = false
    /// Loop: the end wraps to the first image.
    public var loops = false
    /// The interval between slides (Medium 5 s by default).
    public var speed: Speed = .medium

    /// A slide show of `items` starting at `startIndex` (clamped); an empty show never plays.
    public init(items: [URL], startIndex: Int = 0, isPlaying: Bool = true) {
        self.items = items
        order = Array(items.indices)
        position = items.isEmpty ? 0 : min(max(0, startIndex), items.count - 1)
        self.isPlaying = isPlaying && !items.isEmpty
    }

    /// The shown image.
    public var currentURL: URL? { order.indices.contains(position) ? items[order[position]] : nil }

    /// The index of the shown image in ``items``.
    public var currentIndex: Int? { order.indices.contains(position) ? order[position] : nil }

    /// Whether the last image of the order is shown.
    public var isAtEnd: Bool { position >= order.count - 1 }

    /// Advances; at the end it wraps with ``loops``, otherwise playback stops. Returns whether
    /// the image changed.
    @discardableResult
    public mutating func next() -> Bool {
        guard !order.isEmpty else { return false }
        if position < order.count - 1 {
            position += 1
            return true
        }
        if loops, order.count > 1 {
            position = 0
            return true
        }
        isPlaying = false
        return false
    }

    /// Starts again at the first image of the order.
    public mutating func restart() {
        position = 0
    }

    /// Goes back; wraps with ``loops``. Returns whether the image changed.
    @discardableResult
    public mutating func previous() -> Bool {
        guard !order.isEmpty else { return false }
        if position > 0 {
            position -= 1
            return true
        }
        if loops, order.count > 1 {
            position = order.count - 1
            return true
        }
        return false
    }

    /// Turns shuffle on or off; the shown image stays and comes first.
    public mutating func setShuffled<Generator: RandomNumberGenerator>(_ shuffled: Bool, using generator: inout Generator) {
        guard let current = currentIndex else { return }
        isShuffled = shuffled
        if shuffled {
            var rest = items.indices.filter { $0 != current }
            rest.shuffle(using: &generator)
            order = [current] + rest
            position = 0
        } else {
            order = Array(items.indices)
            position = current
        }
    }

    /// Turns shuffle on or off with the system generator.
    public mutating func setShuffled(_ shuffled: Bool) {
        var generator = SystemRandomNumberGenerator()
        setShuffled(shuffled, using: &generator)
    }

    /// The next images to preload (two, DEV-146).
    public func upcoming(_ count: Int = 2) -> [URL] {
        guard !order.isEmpty else { return [] }
        var result: [URL] = []
        var cursor = position
        for _ in 0..<count {
            if cursor < order.count - 1 {
                cursor += 1
            } else if loops {
                cursor = 0
            } else {
                break
            }
            let url = items[order[cursor]]
            if url != currentURL, !result.contains(url) { result.append(url) }
        }
        return result
    }

    /// The images of a slide show (DEV-146): the selected images when two or more are
    /// selected, otherwise every image of the folder starting at the selected one. `nil` when
    /// there is no image (the command opens Quick Look in full screen instead, MAC-G005).
    public static func items(selection: [URL], folderItems: [URL], isImage: (URL) -> Bool = SlideShowModel.isImage) -> (items: [URL], start: Int)? {
        let selectedImages = selection.filter(isImage)
        if selectedImages.count >= 2 { return (selectedImages, 0) }
        let folderImages = folderItems.filter(isImage)
        guard !folderImages.isEmpty else { return selectedImages.isEmpty ? nil : (selectedImages, 0) }
        let start = selectedImages.first.flatMap { selected in folderImages.firstIndex { $0.standardizedFileURL == selected.standardizedFileURL } } ?? 0
        return (folderImages, start)
    }

    /// Whether a file is an image by its name.
    public static func isImage(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) && !type.conforms(to: .pdf)
    }
}

/// Keeps the display awake while a slide show plays (DEV-146); tests inject a fake.
public protocol DisplaySleepPreventing: Sendable {
    /// Starts preventing idle display sleep; idempotent.
    func begin()
    /// Ends it; idempotent.
    func end()
    /// Whether an assertion is held.
    var isActive: Bool { get }
}

/// `IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep, …)`.
public final class PowerAssertionDisplaySleepPreventer: DisplaySleepPreventing {
    private let assertion = Mutex<IOPMAssertionID?>(nil)

    /// A preventer without an assertion.
    public init() {}

    public func begin() {
        assertion.withLock { current in
            guard current == nil else { return }
            var identifier = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                     "MacExplorer slide show" as CFString, &identifier)
            if result == kIOReturnSuccess { current = identifier } else { Log.preview.error("Display sleep assertion failed: \(result, privacy: .public)") }
        }
    }

    public func end() {
        assertion.withLock { current in
            guard let identifier = current else { return }
            IOPMAssertionRelease(identifier)
            current = nil
        }
    }

    public var isActive: Bool { assertion.withLock { $0 != nil } }

    deinit { end() }
}
