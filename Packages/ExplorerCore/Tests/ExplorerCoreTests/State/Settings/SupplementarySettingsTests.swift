import Foundation
import Testing
@testable import ExplorerCore

/// Rows the app stores that Appendix B does not list yet: `view.commandBarLabels` (CMD-001).
struct SupplementarySettingsTests {
    typealias Keys = AppSettings.Keys

    @Test func commandBarLabelsIsTypedButNotACatalogRow() throws {
        let descriptor = try #require(AppSettings.descriptor(forKey: "view.commandBarLabels"))
        #expect(AppSettings.supplementaryCatalog.map(\.key) == ["view.commandBarLabels"])
        #expect(!AppSettings.catalog.contains { $0.key == "view.commandBarLabels" })
        #expect(!AppSettings.descriptors(for: .view).contains { $0.key == "view.commandBarLabels" })
        #expect(descriptor.valueType == .enumeration(["automatic", "alwaysShowLabels", "iconsOnly"]))
        #expect(descriptor.defaultValue == .string("automatic"))
        #expect(!descriptor.resetByRestoreDefaults)
        #expect(descriptor.isStoredInSettingsDocument)
        #expect(Keys.viewCommandBarLabels.name == "view.commandBarLabels")
    }

    @Test func readsTheValuesTheCommandBarAlreadyStores() {
        // ChromeUI and ExplorerCommands stored the raw value under this key before it was typed.
        var settings = AppSettings(schemaVersion: AppSettings.currentSchemaVersion, values: ["view.commandBarLabels": .string("iconsOnly")])
        #expect(settings[Keys.viewCommandBarLabels] == .iconsOnly)
        settings[Keys.viewCommandBarLabels] = .alwaysShowLabels
        #expect(settings.storedValue(forKey: "view.commandBarLabels") == .string("alwaysShowLabels"))
        settings.reset(Keys.viewCommandBarLabels)
        #expect(settings[Keys.viewCommandBarLabels] == .automatic)
    }

    @Test func invalidValuesFallBackAndAreReportedLikeCatalogRows() {
        let settings = AppSettings(schemaVersion: AppSettings.currentSchemaVersion, values: ["view.commandBarLabels": .string("sideways")])
        #expect(settings[Keys.viewCommandBarLabels] == .automatic)
        #expect(settings.validationIssues() == [AppSettings.Issue(key: "view.commandBarLabels", kind: .invalid)])
        #expect(settings.unknownKeys.isEmpty)
    }

    @Test func theValueIsExportedAndSurvivesRestoreDefaults() {
        var settings = AppSettings()
        settings[Keys.viewCommandBarLabels] = .iconsOnly
        settings[Keys.viewShowHiddenItems] = true
        #expect(settings.exportableValues["view.commandBarLabels"] == .string("iconsOnly"))
        settings.restoreDefaults(for: .view)
        #expect(settings[Keys.viewCommandBarLabels] == .iconsOnly)
        #expect(settings[Keys.viewShowHiddenItems] == false)
    }
}
