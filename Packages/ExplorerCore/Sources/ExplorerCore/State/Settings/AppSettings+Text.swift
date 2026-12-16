import Foundation

extension SettingsTab {
    /// The Restore Defaults question: "Restore the default settings on the “View” tab?" /
    /// „Standardwerte auf dem Tab „Ansicht“ wiederherstellen?“ (§B.5.6).
    public var restoreDefaultsQuestion: String {
        loc("settings.restoreDefaults.question \(title)")
    }

    /// The informative text: "N settings will change." / „N Einstellungen werden geändert.“
    public static func restoreDefaultsChangeCount(_ count: Int) -> String {
        loc("settings.restoreDefaults.changeCount \(count)")
    }
}

extension AppSettings {
    /// The footnote of settings forced by a configuration profile (§B.1.1, §B.5.5):
    /// "This setting is managed by your organization." / „Diese Einstellung wird von deiner
    /// Organisation verwaltet.“
    public static var managedSettingFootnote: String { loc("settings.managedFootnote") }
}
