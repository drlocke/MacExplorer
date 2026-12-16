import Foundation
import Testing
@testable import ExplorerCore

struct SettingsMigrationTests {
    /// Fixture steps as a future version would add them: v1 → v2 renames a key and a stored enum
    /// value; v2 → v3 splits one key into two; v3 → v4 merges two keys.
    static let fixtureSteps: [Int: SettingsMigration.Step] = [
        1: { values in
            SettingsMigration.renameKey("view.showStatusBarOld", to: "view.showStatusBar", in: &values)
            SettingsMigration.renameEnumValues(forKey: "general.browseFolders", mapping: ["ownWindow": "newWindow"], in: &values)
        },
        2: { values in
            SettingsMigration.splitKey("legacy.paneWidths", in: &values) { value in
                guard let object = value.objectValue else { return [:] }
                var result: [String: SettingValue] = [:]
                if let details = object["details"] { result["ui.detailsPane.width"] = details }
                if let preview = object["preview"] { result["ui.previewPane.width"] = preview }
                return result
            }
        },
        3: { values in
            SettingsMigration.mergeKeys(["legacy.showA", "legacy.showB"], into: "view.showInfoTips", in: &values) { found in
                .bool(found.values.contains(.bool(true)))
            }
        },
    ]

    @Test func fixtureDocumentMigratesToTheExpectedDocument() {
        let input = AppSettings(schemaVersion: 1, values: [
            "view.showStatusBarOld": .bool(false),
            "general.browseFolders": .string("ownWindow"),
            "legacy.paneWidths": .object(["details": .int(320), "preview": .int(400)]),
            "legacy.showA": .bool(false),
            "legacy.showB": .bool(true),
            "future.unknown": .string("kept"),
        ])
        let outcome = SettingsMigration.migrate(input, to: 4, steps: Self.fixtureSteps)
        #expect(outcome.appliedSteps == [1, 2, 3])
        #expect(outcome.originalVersion == 1)
        #expect(outcome.needsBackup)
        #expect(!outcome.isFromNewerVersion)
        #expect(outcome.settings.schemaVersion == 4)
        #expect(outcome.settings.values == [
            "view.showStatusBar": .bool(false),
            "general.browseFolders": .string("newWindow"),
            "ui.detailsPane.width": .int(320),
            "ui.previewPane.width": .int(400),
            "view.showInfoTips": .bool(true),
            "future.unknown": .string("kept"),
        ])
        #expect(outcome.settings.general.browseFolders == .newWindow)
    }

    @Test func migratingTwiceChangesNothing() {
        let input = AppSettings(schemaVersion: 1, values: ["view.showStatusBarOld": .bool(false)])
        let once = SettingsMigration.migrate(input, to: 4, steps: Self.fixtureSteps)
        let twice = SettingsMigration.migrate(once.settings, to: 4, steps: Self.fixtureSteps)
        #expect(twice.settings == once.settings)
        #expect(twice.appliedSteps.isEmpty)
        #expect(!twice.needsBackup)
    }

    @Test func stepsAreIdempotentOnTheirOwnOutput() {
        var values: [String: SettingValue] = ["view.showStatusBar": .bool(true), "view.showStatusBarOld": .bool(false)]
        SettingsMigration.renameKey("view.showStatusBarOld", to: "view.showStatusBar", in: &values)
        #expect(values == ["view.showStatusBar": .bool(true)], "an existing value under the new key wins")
        SettingsMigration.renameKey("view.showStatusBarOld", to: "view.showStatusBar", in: &values)
        #expect(values == ["view.showStatusBar": .bool(true)])
        SettingsMigration.removeKey("view.showStatusBar", in: &values)
        #expect(values.isEmpty)
        SettingsMigration.transformValue(forKey: "missing", in: &values) { _ in .int(1) }
        #expect(values.isEmpty)
    }

    @Test func migrationStartsAtTheStoredVersion() {
        let input = AppSettings(schemaVersion: 3, values: ["legacy.showA": .bool(true)])
        let outcome = SettingsMigration.migrate(input, to: 4, steps: Self.fixtureSteps)
        #expect(outcome.appliedSteps == [3])
        #expect(outcome.settings.values == ["view.showInfoTips": .bool(true)])
    }

    @Test func missingStepsStillAdvanceTheVersion() {
        let input = AppSettings(schemaVersion: 1, values: ["x": .int(1)])
        let outcome = SettingsMigration.migrate(input, to: 3, steps: [:])
        #expect(outcome.settings.schemaVersion == 3)
        #expect(outcome.settings.values == ["x": .int(1)])
        #expect(!outcome.needsBackup)
    }

    @Test func newerDocumentsAreReadBestEffortAndNeverLowered() {
        let input = AppSettings(schemaVersion: 9, values: ["future.key": .bool(true), "view.compactView": .bool(true)])
        let outcome = SettingsMigration.migrate(input)
        #expect(outcome.isFromNewerVersion)
        #expect(outcome.settings.schemaVersion == 9)
        #expect(outcome.settings.values == input.values)
        #expect(outcome.settings.view.compactView)
        #expect(outcome.appliedSteps.isEmpty)
    }

    @Test func currentBuildHasNoStepsYet() {
        #expect(SettingsMigration.currentSchemaVersion == 1)
        #expect(SettingsMigration.steps.isEmpty)
        let outcome = SettingsMigration.migrate(AppSettings(schemaVersion: 1, values: ["view.compactView": .bool(true)]))
        #expect(outcome.settings.values == ["view.compactView": .bool(true)])
        #expect(!outcome.isFromNewerVersion)
    }

    @Test func backupNames() {
        let date = Date(timeIntervalSince1970: 1_790_000_000) // 2026-09-21 14:13:20 UTC
        #expect(SettingsMigration.backupFileName(fromVersion: 1, date: date) == "settings-v1-20260921-141320.json")
        #expect(SettingsMigration.corruptBackupFileName(date: date) == "settings-corrupt-20260921-141320.json")
    }

    @Test func onlyTheLastThreeBackupsAreKept() {
        let names = [
            "settings-v1-20260101-000000.json", "settings-v2-20260301-000000.json", "settings-corrupt-20260102-000000.json",
            "settings-v1-20260201-000000.json", "settings-v3-20260401-000000.json", "notes.txt",
        ]
        #expect(SettingsMigration.backupsToDelete(from: names) == ["settings-v1-20260101-000000.json"])
        #expect(SettingsMigration.backupsToDelete(from: names, keep: 1) == [
            "settings-v1-20260101-000000.json", "settings-v1-20260201-000000.json", "settings-v2-20260301-000000.json",
        ])
        #expect(SettingsMigration.backupsToDelete(from: ["settings-v1-20260101-000000.json"]).isEmpty)
    }

    @Test func noticesInBothLanguages() {
        LocalizationOverride.withLanguage("en") {
            #expect(SettingsMigration.newerVersionNotice == "Some settings were saved by a newer version of MacExplorer and are kept unchanged.")
            #expect(SettingsMigration.corruptDocumentNotice.hasPrefix("Your settings couldn’t be read"))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(SettingsMigration.newerVersionNotice == "Einige Einstellungen wurden von einer neueren Version von MacExplorer gespeichert und bleiben unverändert.")
            #expect(SettingsMigration.corruptDocumentNotice.hasPrefix("Deine Einstellungen konnten nicht gelesen werden"))
        }
    }
}
