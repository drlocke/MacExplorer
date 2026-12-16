import AppKit
import ExplorerCore
import Foundation

/// The system accessibility display options that change MacExplorer's drawing (A11Y area).
public struct AccessibilityDisplayOptions: Sendable, Hashable {
    /// System Settings ▸ Accessibility ▸ Motion ▸ Reduce motion.
    public var reduceMotion: Bool
    /// Display ▸ Reduce transparency.
    public var reduceTransparency: Bool
    /// Display ▸ Increase contrast.
    public var increaseContrast: Bool
    /// Display ▸ Differentiate without colour.
    public var differentiateWithoutColor: Bool
    /// Display ▸ Invert colours.
    public var invertColors: Bool
    /// VoiceOver is running (D-60).
    public var voiceOverEnabled: Bool
    /// Switch Control is running.
    public var switchControlEnabled: Bool

    public init(
        reduceMotion: Bool = false, reduceTransparency: Bool = false, increaseContrast: Bool = false,
        differentiateWithoutColor: Bool = false, invertColors: Bool = false, voiceOverEnabled: Bool = false,
        switchControlEnabled: Bool = false
    ) {
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.increaseContrast = increaseContrast
        self.differentiateWithoutColor = differentiateWithoutColor
        self.invertColors = invertColors
        self.voiceOverEnabled = voiceOverEnabled
        self.switchControlEnabled = switchControlEnabled
    }

    /// The defaults of a system without accessibility options.
    public static let standard = AccessibilityDisplayOptions()
}

/// Reads the accessibility display options (`NSWorkspace` accessors, main actor).
public protocol AccessibilityDisplayOptionsReading: Sendable {
    @MainActor func displayOptions() -> AccessibilityDisplayOptions
}

/// The production reader on `NSWorkspace.shared`.
public struct SystemAccessibilityDisplayOptions: AccessibilityDisplayOptionsReading {
    public init() {}

    @MainActor
    public func displayOptions() -> AccessibilityDisplayOptions {
        let workspace = NSWorkspace.shared
        return AccessibilityDisplayOptions(
            reduceMotion: workspace.accessibilityDisplayShouldReduceMotion,
            reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency,
            increaseContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
            differentiateWithoutColor: workspace.accessibilityDisplayShouldDifferentiateWithoutColor,
            invertColors: workspace.accessibilityDisplayShouldInvertColors,
            voiceOverEnabled: workspace.isVoiceOverEnabled,
            switchControlEnabled: workspace.isSwitchControlEnabled
        )
    }
}

/// Reads the system text size (A11Y-G080), the pointer size (A11Y-G110) and the accessibility
/// display options.
///
/// The text size comes from the private, undocumented preference `FontSizeCategory` of
/// `com.apple.universalaccess`, which System Settings ▸ Accessibility ▸ Display ▸ Text size
/// writes: a dictionary with `global` (the "Preferred reading size" slider), `version = "3.0"`
/// and per-app entries (`UseGlobal`, `Custom` or a size). The values were recorded on macOS
/// 27.0.1 (26A434) from the System Settings Accessibility extension itself
/// (`AccessibilitySettingsExtension`, `UAPFontDefaultsHandler`): its size table lists the fifteen
/// slider positions in slider order with the value each position stores and the point size its
/// label shows ("9 pt" … "42 pt", "Default" for `DEFAULT`), see ``recordedSliderPositions``. The
/// test suite reads the same table from the System Settings of the macOS it runs on and
/// compares it with the recording, so running it on macOS 26 and 27 checks both releases (a
/// read-only lookup that changes no setting). The stored values are these short names, not
/// Dynamic Type category names: System Settings converts them to `UICTContentSizeCategory…`
/// only for apps that read `UIPreferredContentSizeCategoryName`.
///
/// Each position maps to the D-66 step nearest to its point size over MacExplorer's 13-pt body
/// (``textScale(forSliderPoints:)``), so MacExplorer's text comes closest to the size the slider
/// shows; "Default" is 100 %. The reader never crashes on unexpected values: a missing,
/// malformed or unknown value yields 100 %. There is no documented change notification, so the
/// value is re-read on app activation. Third-party apps cannot add themselves to the per-app
/// list, but an entry for MacExplorer's bundle identifier with a size is honoured when present.
public final class AccessibilityPreferencesReader: Sendable {
    /// The preference key of the text size.
    public static let fontSizeCategoryKey = "FontSizeCategory"

    /// The `version` of the `FontSizeCategory` dictionary the positions were recorded with.
    public static let recordedPreferenceVersion = "3.0"

    /// The text scale steps of MacExplorer: 85, 100, 125, 150, 175, 200 and 225 % (D-66, which
    /// supersedes the steps of A11Y-G081).
    public static let textScaleSteps: [Double] = [0.85, 1.0, 1.25, 1.5, 1.75, 2.0, 2.25]

    /// MacExplorer's body text size at 100 % (A11Y-G081).
    public static let bodyPointSize = 13.0

    /// The positions of the System Settings text-size slider, smallest first, as recorded on
    /// macOS 27.0.1 (26A434): the value a position stores in `FontSizeCategory` and the point
    /// size its label shows (`nil` for the "Default" position, which sits between 12 and 13 pt).
    public static let recordedSliderPositions: [(name: String, points: Int?)] = [
        ("XXXS", 9), ("XXS", 10), ("XS", 11), ("S", 12), ("DEFAULT", nil), ("M", 13), ("L", 14), ("XL", 15),
        ("XXL", 16), ("XXXL", 17), ("AX1", 20), ("AX2", 24), ("AX3", 29), ("AX4", 35), ("AX5", 42),
    ]

    /// The per-app values that name no size: the app follows the slider (`UseGlobal`) or was
    /// customised inside the app (`Custom`); MacExplorer then follows `global`.
    public static let perAppValuesWithoutSize: Set<String> = ["USEGLOBAL", "CUSTOM"]

    /// The D-66 step of every recorded position by normalized name (see ``normalized(_:)``).
    public static let categoryScales: [String: Double] = Dictionary(
        recordedSliderPositions.map { (normalized($0.name), textScale(forSliderPoints: $0.points)) }, uniquingKeysWith: { first, _ in first }
    )

    /// The step of a slider position: the D-66 step nearest to `points / 13` (85 % … 225 %),
    /// 100 % for "Default" (`nil`). 9–12 pt → 85 %, 13–14 pt → 100 %, 15–17 pt → 125 %, 20 pt →
    /// 150 %, 24 pt → 175 %, 29 pt and larger → 225 %.
    public static func textScale(forSliderPoints points: Int?) -> Double {
        guard let points else { return 1.0 }
        return nearestStep(to: Double(points) / bodyPointSize)
    }

    private let preferences: any SystemPreferencesStore
    private let displayOptionsReader: any AccessibilityDisplayOptionsReading
    private let bundleIdentifier: String

    /// - Parameters:
    ///   - preferences: the preference store (tests inject values).
    ///   - displayOptionsReader: reads the `NSWorkspace` display options.
    ///   - bundleIdentifier: the app's bundle identifier for a per-app entry.
    public init(
        preferences: any SystemPreferencesStore = CFPreferencesStore(),
        displayOptionsReader: any AccessibilityDisplayOptionsReading = SystemAccessibilityDisplayOptions(),
        bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "de.macexplorer.MacExplorer"
    ) {
        self.preferences = preferences
        self.displayOptionsReader = displayOptionsReader
        self.bundleIdentifier = bundleIdentifier
    }

    /// The system text scale (1.0 = 100 %) for `accessibility.textSize = nil` (A11Y-G080).
    public func systemTextScale() -> Double {
        let value = preferences.value(forKey: Self.fontSizeCategoryKey, in: .universalAccess)
        return Self.textScale(fromFontSizeCategory: value, bundleIdentifier: bundleIdentifier)
    }

    /// Maps the raw `FontSizeCategory` value to a text scale step; anything unexpected is 1.0.
    public static func textScale(fromFontSizeCategory value: Any?, bundleIdentifier: String) -> Double {
        let category: String?
        switch value {
        case let dictionary as [String: Any]:
            let perApp = PreferenceValue.string(dictionary[bundleIdentifier])
            if let perApp, !perAppValuesWithoutSize.contains(normalized(perApp)) {
                category = perApp
            } else {
                category = PreferenceValue.string(dictionary["global"])
            }
        case let text as String:
            category = text
        default:
            category = nil
        }
        guard let category else { return 1.0 }
        return categoryScales[normalized(category)] ?? 1.0
    }

    /// The comparison form of a stored value: upper case, letters and digits only (`xl` → `XL`,
    /// `ax1` → `AX1`). Dynamic Type names such as `UICTContentSizeCategoryXL` stay distinct:
    /// System Settings never stores them here, and their letters mean other sizes (Dynamic Type
    /// `XL` is the 14-pt position `L`), so they count as unknown (100 %).
    static func normalized(_ category: String) -> String {
        category.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    // MARK: - Pointer size (A11Y-G110)

    /// The preference key of System Settings ▸ Accessibility ▸ Display ▸ Pointer size in
    /// `com.apple.universalaccess` (private; absent until the slider was moved).
    public static let pointerSizeKey = "mouseDriverCursorSize"

    /// The range of the system's pointer size slider (1 = normal, 4 = largest).
    public static let pointerSizeRange: ClosedRange<Double> = 1.0 ... 4.0

    /// The pointer size factor (1.0 = normal) that scales drag labels and badges (A11Y-G110).
    /// Re-read on app activation: the preference has no documented change notification.
    public func pointerSizeFactor() -> Double {
        Self.pointerSizeFactor(from: preferences.value(forKey: Self.pointerSizeKey, in: .universalAccess))
    }

    /// Converts the raw `mouseDriverCursorSize` value: a missing, malformed or non-positive value
    /// yields 1.0; values beyond the slider range are clamped to it.
    public static func pointerSizeFactor(from value: Any?) -> Double {
        guard let factor = PreferenceValue.double(value), factor > 0 else { return 1.0 }
        return min(max(factor, pointerSizeRange.lowerBound), pointerSizeRange.upperBound)
    }

    // MARK: - Slow Keys (A11Y-G112)

    /// The preference key of System Settings ▸ Accessibility ▸ Keyboard ▸ Slow Keys in
    /// `com.apple.universalaccess` (private; the name is verified on each macOS release).
    public static let slowKeysKey = "slowKey"

    /// Whether Slow Keys is on; a missing or unreadable value means off. Re-read on app
    /// activation (type-ahead then waits at least 3 s, A11Y-G112).
    public func isSlowKeysEnabled() -> Bool {
        PreferenceValue.bool(preferences.value(forKey: Self.slowKeysKey, in: .universalAccess)) ?? false
    }

    /// The nearest MacExplorer text scale step (D-66) for a factor (clamped to 85–225 %).
    public static func nearestStep(to factor: Double) -> Double {
        guard factor.isFinite else { return 1.0 }
        return textScaleSteps.min { abs($0 - factor) < abs($1 - factor) } ?? 1.0
    }

    /// The current accessibility display options.
    @MainActor
    public func displayOptions() -> AccessibilityDisplayOptions {
        displayOptionsReader.displayOptions()
    }
}
