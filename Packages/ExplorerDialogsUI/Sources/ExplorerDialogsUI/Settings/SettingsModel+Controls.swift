import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

// MARK: - Generic controls

extension SettingsModel {
    /// Writes a switch. Turning off "Hide protected operating system files" asks first (VIEW-110);
    /// every other switch applies at once.
    public func setToggle(_ value: Bool, forKey key: String) {
        if key == AppSettings.Keys.viewHideProtectedSystemFiles.name, !value {
            Task { await setHidesProtectedSystemFiles(false) }
            return
        }
        setBool(value, forKey: key)
    }

    /// The valid range of a numeric key (Appendix B; optionals use the wrapped range).
    public func numberRange(forKey key: String) -> ClosedRange<Double> {
        guard let type = AppSettings.descriptor(forKey: key)?.valueType else { return 0...Double(Int.max) }
        return Self.range(of: type)
    }

    private static func range(of type: SettingValueType) -> ClosedRange<Double> {
        switch type {
        case .integer(let range): Double(range.lowerBound)...Double(range.upperBound)
        case .number(let range): range
        case .optional(let wrapped): range(of: wrapped)
        default: 0...Double(Int.max)
        }
    }

    /// Whether a numeric key stores integers.
    public func isIntegerKey(_ key: String) -> Bool {
        guard let type = AppSettings.descriptor(forKey: key)?.valueType else { return true }
        switch type {
        case .integer, .optional(.integer): return true
        default: return false
        }
    }

    /// Writes a number clamped to the key's range (integers are rounded).
    public func setNumber(_ value: Double, forKey key: String) {
        let range = numberRange(forKey: key)
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        if isIntegerKey(key) {
            write(.int(Int(clamped.rounded())), forKey: key)
        } else {
            write(.double(clamped), forKey: key)
        }
    }

    /// The unit shown after a number field ("MB", „Sekunden“).
    public func unitTitle(forKey key: String) -> String? {
        AppSettings.descriptor(forKey: key)?.unit.map(Self.unitTitle)
    }

    /// The localized title of a unit.
    public static func unitTitle(_ unit: SettingUnit) -> String {
        switch unit {
        case .megabytes: loc("settings.unit.megabytes")
        case .gigabytes: loc("settings.unit.gigabytes")
        case .points: loc("settings.unit.points")
        case .seconds: loc("settings.unit.seconds")
        case .items: loc("settings.unit.items")
        case .folders: loc("settings.unit.folders")
        case .factor: loc("settings.unit.factor")
        }
    }

    /// Whether animations are reduced (the scroll to a deep-linked section jumps).
    public var reducesMotion: Bool {
        settings[AppSettings.Keys.accessibilityReduceMotion] == .always || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}
