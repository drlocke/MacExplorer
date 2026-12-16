import Accessibility
import AppKit
import ExplorerCore
import Foundation

/// The system state that thumbnails and previews depend on, injectable for tests.
///
/// Production code uses ``live``; tests pass closures that return fixed values, so no test
/// depends on the machine's thermal state, memory size or accessibility settings.
public struct PreviewSystemConditions: Sendable {
    /// `ProcessInfo.thermalState`; at `.serious` or above thumbnail concurrency drops to 1 (VIEWS-G284).
    public var thermalState: @Sendable () -> ProcessInfo.ThermalState
    /// `ProcessInfo.physicalMemory` in bytes (cache budgets, VIEWS-G282).
    public var physicalMemory: UInt64
    /// The number of active processors (local thumbnail concurrency, VIEW-157).
    public var processorCount: Int
    /// Whether Reduce Motion is on (system setting or `accessibility.reduceMotion = always`).
    public var reduceMotion: @Sendable () -> Bool
    /// Whether the system "Auto-play animated images" setting is on (A11Y-G101).
    public var animatedImagesEnabled: @Sendable () -> Bool
    /// Whether Invert Colours is on (A11Y-G094).
    public var invertColors: @Sendable () -> Bool

    public init(
        thermalState: @escaping @Sendable () -> ProcessInfo.ThermalState = { .nominal },
        physicalMemory: UInt64 = 8 << 30,
        processorCount: Int = 8,
        reduceMotion: @escaping @Sendable () -> Bool = { false },
        animatedImagesEnabled: @escaping @Sendable () -> Bool = { true },
        invertColors: @escaping @Sendable () -> Bool = { false }
    ) {
        self.thermalState = thermalState
        self.physicalMemory = physicalMemory
        self.processorCount = max(1, processorCount)
        self.reduceMotion = reduceMotion
        self.animatedImagesEnabled = animatedImagesEnabled
        self.invertColors = invertColors
    }

    /// The real system state. `reduceMotionSetting` is `accessibility.reduceMotion`
    /// (`always` forces Reduce Motion regardless of the system).
    public static func live(reduceMotionSetting: AppSettings.ReduceMotion = .followSystem) -> PreviewSystemConditions {
        PreviewSystemConditions(
            thermalState: { ProcessInfo.processInfo.thermalState },
            physicalMemory: ProcessInfo.processInfo.physicalMemory,
            processorCount: ProcessInfo.processInfo.activeProcessorCount,
            reduceMotion: {
                reduceMotionSetting == .always || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            },
            animatedImagesEnabled: { AccessibilitySettings.animatedImagesEnabled },
            invertColors: { NSWorkspace.shared.accessibilityDisplayShouldInvertColors }
        )
    }

    /// The live conditions with the default settings.
    public static var live: PreviewSystemConditions { live() }

    /// Whether the thermal state requires reduced background work (serious or critical).
    public var isThermallyConstrained: Bool {
        let state = thermalState()
        return state == .serious || state == .critical
    }
}

/// Byte budgets of the caches (plan §4.9, VIEWS-G282).
public enum PreviewMemoryBudget {
    /// One mebibyte (the plan's "MB" in memory budgets).
    public static let mebibyte = 1 << 20

    /// The thumbnail cache limit: clamp(physical memory × 3 %, 128 MB, 768 MB)
    /// (8 GB → 246 MB, 16 GB → 492 MB).
    public static func thumbnailCacheLimit(physicalMemory: UInt64) -> Int {
        let threePercent = Double(physicalMemory) * 0.03
        let lower = Double(128 * mebibyte), upper = Double(768 * mebibyte)
        return Int(min(max(threePercent, lower), upper))
    }

    /// The icon cache limit (32 MB).
    public static let iconCacheLimit = 32 * mebibyte

    /// The pixel cost of a bitmap: bytes per row × height (256 pt at 2× = 1 MiB).
    public static func cost(width: Int, height: Int, bytesPerRow: Int? = nil) -> Int {
        (bytesPerRow ?? width * 4) * height
    }
}
