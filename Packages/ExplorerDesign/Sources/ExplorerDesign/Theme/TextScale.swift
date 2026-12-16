import ExplorerCore
import Foundation
import Observation

/// The app-wide text scale (A11Y-G081, VIEWS-G241, D-66).
///
/// `accessibility.textSize` is either `nil` (follow the system per-app text size, A11Y-G080,
/// read by ExplorerSystem and pushed through ``systemFactor``) or a custom factor 0.85–2.25.
/// *View ▸ Text Size ▸ Bigger / Smaller* step through the binding table of D-66 — 85, 100, 125,
/// 150, 175, 200, 225 % — and *Default Size* returns to "follow system". Every custom view takes
/// its fonts from ``typography`` (``Typography``), so a change relayouts live.
///
/// The type is `@Observable`; AppKit views subscribe with ``ObservationTracker``, SwiftUI views
/// read ``factor`` directly.
@Observable
@MainActor
public final class TextScale {
    /// The step table of D-66 (supersedes the 115/130 % steps of A11Y-G081).
    public nonisolated static let steps: [Double] = [0.85, 1.0, 1.25, 1.5, 1.75, 2.0, 2.25]
    /// The smallest factor.
    public nonisolated static let minimum = 0.85
    /// The largest factor.
    public nonisolated static let maximum = 2.25

    /// `accessibility.textSize`: `nil` follows the system. Non-finite values count as 100 %.
    public var customFactor: Double?

    /// The system per-app text size (A11Y-G080), 1 when unknown.
    public var systemFactor: Double

    /// A text scale.
    public init(customFactor: Double? = nil, systemFactor: Double = 1) {
        self.customFactor = customFactor.flatMap { $0.isFinite ? $0 : nil }
        self.systemFactor = systemFactor.isFinite ? systemFactor : 1
    }

    /// The effective factor, clamped to 85–225 %.
    public var factor: Double { Self.clamped(customFactor ?? systemFactor) }

    /// Whether the scale follows the system (Settings ▸ Accessibility "Follow system").
    public var followsSystem: Bool { customFactor == nil }

    /// The typography tokens at the current factor.
    public var typography: Typography { Typography(scale: factor) }

    /// Whether *Bigger* is enabled (disabled at 225 %).
    public var canIncrease: Bool { Self.step(after: factor) != nil }

    /// Whether *Smaller* is enabled (disabled at 85 %).
    public var canDecrease: Bool { Self.step(before: factor) != nil }

    /// *Bigger*: the next step above the current factor becomes the custom factor. Returns the
    /// new `accessibility.textSize` value, or `nil` (unchanged) at the maximum.
    @discardableResult
    public func increase() -> Double? {
        guard let next = Self.step(after: factor) else { return nil }
        customFactor = next
        return next
    }

    /// *Smaller*: the next step below the current factor becomes the custom factor. Returns the
    /// new value, or `nil` (unchanged) at the minimum.
    @discardableResult
    public func decrease() -> Double? {
        guard let previous = Self.step(before: factor) else { return nil }
        customFactor = previous
        return previous
    }

    /// *Default Size*: follow the system again (`accessibility.textSize = nil`).
    public func resetToDefault() {
        customFactor = nil
    }

    /// Applies `accessibility.textSize` from the settings.
    public func apply(settings: AppSettings) {
        let value = settings.accessibility.textSize
        if value != customFactor { customFactor = value }
    }

    // MARK: Pure helpers

    /// The factor clamped to 85–225 %; non-finite values give 100 %.
    public nonisolated static func clamped(_ factor: Double) -> Double {
        guard factor.isFinite else { return 1 }
        return min(max(factor, minimum), maximum)
    }

    /// The smallest step strictly above `factor` (a tolerance of 0.001 treats 1.2499 as 125 %).
    public nonisolated static func step(after factor: Double) -> Double? {
        steps.first { $0 > factor + 0.001 }
    }

    /// The largest step strictly below `factor`.
    public nonisolated static func step(before factor: Double) -> Double? {
        steps.last { $0 < factor - 0.001 }
    }

    /// The step nearest to `factor`.
    public nonisolated static func nearestStep(to factor: Double) -> Double {
        let value = clamped(factor)
        return steps.min { abs($0 - value) < abs($1 - value) } ?? 1
    }

    /// The percentage shown in Settings ("125 %"), rounded.
    public nonisolated static func percent(_ factor: Double) -> Int {
        Int((clamped(factor) * 100).rounded())
    }
}
