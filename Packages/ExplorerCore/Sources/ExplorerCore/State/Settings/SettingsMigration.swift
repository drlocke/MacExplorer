import Foundation

/// Schema versioning and migrations of the settings document (Appendix B §B.5.3, MAC-G073).
///
/// `schemaVersion` starts at 1 and increases only when a key is renamed, split, merged or
/// removed, a type changes, or the meaning of a stored value changes; adding a key needs no
/// migration because an absent key resolves to its default. A migration is an ordered,
/// idempotent, pure function over the flat value map. `SettingsStore` (ExplorerStores) runs
/// `migrate(_:)` at launch before anything reads a setting, writes the backup named by
/// `backupFileName(fromVersion:date:)` first and keeps the last three backups.
public enum SettingsMigration {
    /// A migration step from version *n* to *n + 1*.
    public typealias Step = @Sendable (inout [String: SettingValue]) -> Void

    /// The schema version this build writes.
    public static let currentSchemaVersion = 1

    /// The built-in steps, keyed by the version they migrate **from** (step `n` produces `n + 1`).
    /// Version 1 is the first schema, so no step exists yet; new steps are added here together
    /// with a fixture test (input map → expected map).
    public static let steps: [Int: Step] = [:]

    /// The number of backups `SettingsStore` keeps (§B.5.3).
    public static let backupsToKeep = 3

    /// The result of migrating a document.
    public struct Outcome: Sendable {
        /// The migrated settings (unchanged when no step applied).
        public var settings: AppSettings
        /// The version the document had when it was read.
        public var originalVersion: Int
        /// The versions whose steps ran, in order.
        public var appliedSteps: [Int]
        /// The document was written by a newer version (downgrade): it is read best-effort, its
        /// unknown keys are preserved and `schemaVersion` is never lowered (§B.5.4).
        public var isFromNewerVersion: Bool

        /// Whether the document changed and must be backed up before it is written back.
        public var needsBackup: Bool { !appliedSteps.isEmpty }
    }

    /// Migrates `settings` from its stored version up to `targetVersion` with `steps`.
    ///
    /// - A document newer than `targetVersion` is returned unchanged (`isFromNewerVersion`).
    /// - A missing step leaves the map as it is and still advances the version, because a gap
    ///   means "no change needed for that version".
    /// - Running the migration again on its own output changes nothing (idempotence), because the
    ///   output carries the target version.
    public static func migrate(
        _ settings: AppSettings,
        to targetVersion: Int = currentSchemaVersion,
        steps: [Int: Step] = steps
    ) -> Outcome {
        let original = settings.schemaVersion
        guard original < targetVersion else {
            if original > targetVersion {
                Log.stores.notice("Settings schema \(original, privacy: .public) is newer than \(targetVersion, privacy: .public); unknown keys are preserved")
            }
            return Outcome(settings: settings, originalVersion: original, appliedSteps: [], isFromNewerVersion: original > targetVersion)
        }
        var values = settings.values
        var applied: [Int] = []
        for version in max(original, 0)..<targetVersion {
            if let step = steps[version] {
                step(&values)
                applied.append(version)
            }
        }
        Log.stores.notice("Settings migrated from schema \(original, privacy: .public) to \(targetVersion, privacy: .public) (steps \(applied.map(String.init).joined(separator: ","), privacy: .public))")
        return Outcome(
            settings: AppSettings(schemaVersion: targetVersion, values: values),
            originalVersion: original,
            appliedSteps: applied,
            isFromNewerVersion: false
        )
    }

    // MARK: Building blocks for steps

    /// Renames a key, keeping its value. An existing value under the new key wins (the step is
    /// idempotent when it runs twice).
    public static func renameKey(_ oldKey: String, to newKey: String, in values: inout [String: SettingValue]) {
        guard let value = values.removeValue(forKey: oldKey) else { return }
        if values[newKey] == nil { values[newKey] = value }
    }

    /// Removes a key.
    public static func removeKey(_ key: String, in values: inout [String: SettingValue]) {
        values.removeValue(forKey: key)
    }

    /// Replaces the stored value of a key with `transform(value)`; `nil` removes the key.
    public static func transformValue(
        forKey key: String,
        in values: inout [String: SettingValue],
        _ transform: (SettingValue) -> SettingValue?
    ) {
        guard let value = values[key] else { return }
        values[key] = transform(value)
    }

    /// Renames stored enum raw values of a key (for example after an enum case was renamed).
    public static func renameEnumValues(forKey key: String, mapping: [String: String], in values: inout [String: SettingValue]) {
        transformValue(forKey: key, in: &values) { value in
            guard let raw = value.stringValue, let renamed = mapping[raw] else { return value }
            return .string(renamed)
        }
    }

    /// Splits one key into several: `split` maps the old value to the new keys' values; existing
    /// values of the new keys win.
    public static func splitKey(
        _ key: String,
        in values: inout [String: SettingValue],
        _ split: (SettingValue) -> [String: SettingValue]
    ) {
        guard let value = values.removeValue(forKey: key) else { return }
        for (newKey, newValue) in split(value) where values[newKey] == nil {
            values[newKey] = newValue
        }
    }

    /// Merges several keys into one: `merge` receives the stored values of `keys` (missing keys
    /// are absent) and returns the value of `newKey`, or `nil` to store nothing.
    public static func mergeKeys(
        _ keys: [String],
        into newKey: String,
        in values: inout [String: SettingValue],
        _ merge: ([String: SettingValue]) -> SettingValue?
    ) {
        var found: [String: SettingValue] = [:]
        for key in keys {
            if let value = values.removeValue(forKey: key) { found[key] = value }
        }
        guard !found.isEmpty, values[newKey] == nil, let merged = merge(found) else { return }
        values[newKey] = merged
    }

    // MARK: Backups and notices

    private static func timestamp(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func two(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
        return String(format: "%04d", c.year ?? 0) + two(c.month) + two(c.day) + "-" + two(c.hour) + two(c.minute) + two(c.second)
    }

    /// The backup file name written before a migration:
    /// `settings-v<n>-<yyyyMMdd-HHmmss>.json` (UTC), in `Backups/` (§B.5.3).
    public static func backupFileName(fromVersion version: Int, date: Date) -> String {
        "settings-v\(version)-\(timestamp(date)).json"
    }

    /// The file name an unreadable document is moved to: `settings-corrupt-<yyyyMMdd-HHmmss>.json`.
    public static func corruptBackupFileName(date: Date) -> String {
        "settings-corrupt-\(timestamp(date)).json"
    }

    /// The migration backups among `fileNames` that exceed the last `keep` (oldest first), so
    /// the store can delete them. Only `settings-v*` files count; corrupt-document copies are kept.
    public static func backupsToDelete(from fileNames: [String], keep: Int = backupsToKeep) -> [String] {
        let backups = fileNames.filter { $0.hasPrefix("settings-v") && $0.hasSuffix(".json") }
        let sorted = backups.sorted { lhs, rhs in
            let l = backupSortKey(lhs), r = backupSortKey(rhs)
            return l == r ? lhs < rhs : l < r
        }
        return Array(sorted.dropLast(max(keep, 0)))
    }

    private static func backupSortKey(_ name: String) -> String {
        // settings-v<n>-<yyyyMMdd-HHmmss>.json → the timestamp.
        let stem = name.dropFirst("settings-v".count).dropLast(".json".count)
        guard let dash = stem.firstIndex(of: "-") else { return String(stem) }
        return String(stem[stem.index(after: dash)...])
    }

    /// The one-line notice of the Settings window for a document from a newer version (§B.5.4).
    public static var newerVersionNotice: String { loc("settings.notice.newerVersion") }

    /// The one-time notice after an unreadable document was replaced by defaults (MAC-G073).
    public static var corruptDocumentNotice: String { loc("settings.notice.corruptDocument") }
}
