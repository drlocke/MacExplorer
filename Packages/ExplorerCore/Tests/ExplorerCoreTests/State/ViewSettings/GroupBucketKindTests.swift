import Foundation
import Testing
@testable import ExplorerCore

extension ViewSettingsTests {
    /// DEV-110: Arrange By ▸ Month / Day of a Pictures library groups the date by calendar month
    /// or day; the bucket kind is a preset field that is stored, patched and copied with it.
    struct GroupBucketKind {
        private func pictures() throws -> ViewSettings.Preset {
            try #require(FolderTemplates.builtInPreset(for: .pictures))
        }

        @Test func theBucketKindIsAPresetFieldThatSurvivesCoding() throws {
            var preset = try pictures()
            #expect(preset.groupBucketKind == nil)
            preset.groupBy = .date
            preset.groupBucketKind = .month
            let decoded = try JSONDecoder().decode(ViewSettings.Preset.self, from: JSONEncoder().encode(preset))
            #expect(decoded == preset)
            #expect(decoded.groupBucketKind == .month)
            // Older records without the field decode with the key's own kind; an unknown kind
            // (a newer version) is ignored.
            var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(preset)) as? [String: Any])
            #expect(object["groupBucketKind"] as? String == "month")
            object.removeValue(forKey: "groupBucketKind")
            let old = try JSONDecoder().decode(ViewSettings.Preset.self, from: JSONSerialization.data(withJSONObject: object))
            #expect(old.groupBy == .date && old.groupBucketKind == nil)
            object["groupBucketKind"] = "fortnight"
            #expect(try JSONDecoder().decode(ViewSettings.Preset.self, from: JSONSerialization.data(withJSONObject: object)).groupBucketKind == nil)
        }

        @Test func withoutAGroupKeyThereIsNoBucketKind() throws {
            var preset = try pictures()
            preset.groupBucketKind = .day
            preset.normalize()
            #expect(preset.groupBucketKind == nil)
            #expect(ViewSettings.Preset(layout: .details, sort: [], groupBucketKind: .day, columns: []).groupBucketKind == nil)
            #expect(ViewSettings.Preset(layout: .details, sort: [], groupBy: .date, groupBucketKind: .day, columns: []).groupBucketKind == .day)
        }

        @Test func viewSettingsResetTheKindWhenTheKeyChanges() throws {
            var settings = try #require(ViewSettings(builtIn: .pictures, source: .detected))
            settings.setGrouping(by: .date, bucketKind: .month)
            #expect(settings.groupBy == .date && settings.groupBucketKind == .month)
            settings.groupBy = .date
            #expect(settings.groupBucketKind == .month, "the same key keeps its kind")
            settings.groupBy = .rating
            #expect(settings.groupBucketKind == nil)
            settings.groupBucketKind = .day
            #expect(settings.groupBucketKind == .day)
            settings.groupBy = nil
            #expect(settings.groupBucketKind == nil)
            settings.groupBucketKind = .day
            #expect(settings.groupBucketKind == nil, "ignored while nothing is grouped")
            settings.setGrouping(by: nil, bucketKind: .month)
            #expect(settings.groupBucketKind == nil)
        }

        @Test func patchesCarryTheBucketKind() throws {
            let base = try pictures()
            var month = base
            month.groupBy = .date
            month.groupBucketKind = .month
            let patch = ViewSettings.PresetPatch(from: base, to: month)
            #expect(patch.groupBy == .some(.date))
            #expect(patch.groupBucketKind == .some(.month))
            #expect(patch.applied(to: base) == month)
            let decoded = try JSONDecoder().decode(ViewSettings.PresetPatch.self, from: JSONEncoder().encode(patch))
            #expect(decoded == patch)
            // Back to the key's own kind is stored explicitly.
            var day = month
            day.groupBucketKind = nil
            let reset = ViewSettings.PresetPatch(from: month, to: day)
            #expect(reset.groupBucketKind == .some(nil))
            #expect(try JSONDecoder().decode(ViewSettings.PresetPatch.self, from: JSONEncoder().encode(reset)) == reset)
            #expect(reset.applied(to: month).groupBucketKind == nil)
            // An older patch that only changes the key does not inherit the base's kind.
            var keyOnly = ViewSettings.PresetPatch()
            keyOnly.groupBy = .some(.rating)
            #expect(keyOnly.applied(to: month).groupBucketKind == nil)
            #expect(keyOnly.applied(to: month).groupBy == .rating)
            // Complete patches (pinned folders) hold the kind.
            let complete = ViewSettings.PresetPatch(complete: month)
            #expect(complete.isComplete)
            #expect(complete.applied(to: base) == month)
        }

        /// The grouper takes the preset's kind: Month buckets for `date`.
        @Test func theGrouperUsesThePresetsKind() throws {
            var preset = try pictures()
            preset.groupBy = .date
            preset.groupBucketKind = .month
            let grouper = ItemGrouper(key: try #require(preset.groupBy), bucketKind: preset.groupBucketKind)
            #expect(grouper.bucketKind == .month)
            #expect(ItemGrouper(key: .date, bucketKind: nil).bucketKind == PropertyCatalog.descriptor(for: .date)?.bucketKind)
        }
    }
}
