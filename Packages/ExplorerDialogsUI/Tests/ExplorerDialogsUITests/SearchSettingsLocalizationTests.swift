import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The German review of the search UI of the dialogs (SRCH-110): Settings ▸ Search (sections,
/// labels, choices, the Index table's commands and the automatic locations) and the onboarding's
/// Searching page show no English string.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SearchSettingsLocalizationTests {
    @Test func settingsSearchShowsNoEnglishStringInGerman() async throws {
        let fixture = try await SettingsFixture.make()
        let englishOnly = try PropertiesLocalizationReviewTests.englishOnlyTexts()
        var texts: [String] = []
        inLanguageSync("de") {
            texts.append(SettingsTab.search.title)
            for section in fixture.model.sections(for: .search) {
                if let title = section.title { texts.append(title) }
                for key in section.keys {
                    texts.append(SettingsStrings.plainLabel(for: key))
                    texts += fixture.model.choices(for: key).map(\.title)
                }
            }
            texts.append(loc("settings.index.spotlightSettings"))
            texts.append(loc("settings.index.rebuild"))
            texts.append(loc("settings.list.empty"))
        }
        let findings = texts.filter { englishOnly.contains(OpsCatalogTests.normalized($0)) }
        #expect(texts.count >= 10, "\(texts.count) texts reviewed")
        #expect(findings.isEmpty, "English in the German Settings ▸ Search: \(findings)")
    }

    @Test func theOnboardingSearchingPageShowsNoEnglishStringInGerman() throws {
        let englishOnly = try PropertiesLocalizationReviewTests.englishOnlyTexts()
        let texts = inLanguageSync("de") {
            AppSettings.SearchDefaultScope.allCases.map { scope in SettingsStrings.valueTitle(key: AppSettings.Keys.searchDefaultScope.name, value: scope.rawValue) }
        }
        let findings = texts.filter { englishOnly.contains(OpsCatalogTests.normalized($0)) }
        #expect(!texts.isEmpty)
        #expect(findings.isEmpty, "English in the German search scope choices: \(findings)")
    }
}
