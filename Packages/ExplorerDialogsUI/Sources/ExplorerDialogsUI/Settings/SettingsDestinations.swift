import ExplorerCore
import ExplorerModel
import Foundation

/// The settings Find Command or Folder… can jump to (PAL-005): every labeled row of
/// ``SettingsLayout``, the groups that only hold buttons or tables, and the light or dark
/// appearance, which macOS decides. Each is found by its name and its choices in every language.
enum SettingsDestinations {
    /// System Settings ▸ Appearance.
    static let appearanceSettingsURL = "x-apple.systempreferences:com.apple.Appearance-Settings.extension"
    /// The identity of the appearance entry.
    static let appearanceID = "system.appearance"

    /// The destinations in the order of the Settings window.
    static func all() -> [SettingsDestination] {
        var destinations = SettingsLayout.allSections.flatMap(destinations(of:))
        if let url = URL(string: appearanceSettingsURL) {
            destinations.append(SettingsDestination(id: appearanceID, target: .systemSettings(url), title: loc("settings.find.appearance"),
                                                    path: [loc("settings.find.systemSettings"), loc("settings.find.appearance.page")]
                                                        .joined(separator: CommandFinderCatalog.pathSeparator),
                                                    symbolName: "circle.lefthalf.filled", otherTitles: inEveryLanguage { [loc("settings.find.appearance")] },
                                                    keywords: inEveryLanguage { [loc("settings.find.appearance.keywords")] }))
        }
        return destinations
    }

    private static func destinations(of section: SettingsSection) -> [SettingsDestination] {
        let path = ([section.tab.title] + [section.title].compactMap { $0 }).joined(separator: CommandFinderCatalog.pathSeparator)
        // Rows for Apple Intelligence come and go with the Mac; its section is always there.
        let rows = section.rows.filter { $0.dependency != .requiresAppleIntelligence && $0.dependency != .requiresNoAppleIntelligence }
        var destinations: [SettingsDestination] = []
        for row in rows {
            guard let key = row.key, SettingsStrings.labels[key] != nil else { continue }
            destinations.append(SettingsDestination(id: key, target: .settings(section.tab, section: section.id, row: row.id),
                                                    title: SettingsStrings.plainLabel(for: key), path: path, symbolName: section.tab.symbolName,
                                                    otherTitles: inEveryLanguage { [SettingsStrings.plainLabel(for: key)] },
                                                    keywords: inEveryLanguage { choices(of: key) }))
        }
        if rows.contains(where: { $0.key == nil }), let title = title(of: section) {
            destinations.append(SettingsDestination(id: section.id, target: .settings(section.tab, section: section.id, row: nil), title: title,
                                                    path: section.title == nil ? path : section.tab.title, symbolName: section.tab.symbolName,
                                                    otherTitles: inEveryLanguage { self.title(of: section).map { [$0] } ?? [] }))
        }
        return destinations
    }

    /// The heading of a group, or the button of a group without a heading.
    private static func title(of section: SettingsSection) -> String? {
        if let title = section.title { return title }
        for row in section.rows {
            guard case .custom(let control) = row.control else { continue }
            switch control {
            case .clearHistory: return loc("settings.clearHistory.button")
            case .importFinderSidebar: return loc("settings.importFinderSidebar")
            case .accessibilitySettingsButton: return loc("settings.accessibility.openSystemSettings")
            default: continue
            }
        }
        return nil
    }

    /// The titles of a setting's choices ("Active tab", "New window").
    private static func choices(of key: String) -> [String] {
        (SettingsStrings.values[key] ?? [:]).sorted { $0.key < $1.key }.map { locDynamic($0.value) }
    }

    private static func inEveryLanguage(_ texts: () -> [String]) -> [String] {
        CommandFinderCatalog.languages.flatMap { language in LocalizationOverride.withLanguage(language) { texts() } }
    }
}
