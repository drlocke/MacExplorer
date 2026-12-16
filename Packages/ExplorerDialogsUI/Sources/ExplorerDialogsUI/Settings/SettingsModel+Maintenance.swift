import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerStores
import Foundation

/// The rows of Reset All Settings… (MAC-G074): the store selection plus "Also restore Finder as
/// the default file manager" (a `System` row the app performs).
public struct SettingsResetChoices: Hashable, Sendable {
    /// `settings.v1` including `ui.*`, `KeyBindings.json` and the command bar layout (checked).
    public var settingsAndShortcuts = true
    /// `view-settings.json` (checked).
    public var folderViews = true
    /// Quick access pins and favorites.
    public var pinsAndFavorites = false
    /// The tag registry.
    public var tagRegistry = false
    /// Custom actions.
    public var customActions = false
    /// Also restore Finder as the default file manager.
    public var restoresFinder = false

    /// The default rows (the two checked ones).
    public init() {}

    /// The store selection.
    public var selection: StoreSet.ResetSelection {
        var selection: StoreSet.ResetSelection = []
        if settingsAndShortcuts { selection.insert(.settingsAndShortcuts) }
        if folderViews { selection.insert(.folderViews) }
        if pinsAndFavorites { selection.insert(.pinsAndFavorites) }
        if tagRegistry { selection.insert(.tagRegistry) }
        if customActions { selection.insert(.customActions) }
        return selection
    }

    /// Whether anything is checked.
    public var hasSelection: Bool { !selection.isEmpty || restoresFinder }
}

/// A settings file chosen for Import Settings… with its preview (MAC-G075).
public struct SettingsImportPreview: Hashable, Sendable {
    /// The file.
    public var url: URL
    /// The file's bytes.
    public var data: Data
    /// The sections with their counts.
    public var preview: SettingsTransfer.Preview

    /// "Exported from MacExplorer 1.0 on 29.09.2026." (the sheet's explanation).
    public var summary: String {
        let date = preview.exportedAt.formatted(Date.FormatStyle(date: .numeric, time: .omitted).locale(LocalizationOverride.formattingLocale))
        return loc("settings.import.summary \(preview.appVersion) \(date)")
    }
}

extension SettingsModel {
    /// The row identifier of the Maintenance section's inline messages.
    public static let maintenanceRow = "advanced.maintenance"

    /// The app version written into exports (`CFBundleShortVersionString`).
    public var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    /// "MacExplorer Settings 2026-09-30.mexsettings".
    public var exportFileName: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd" // lint:allow ISO date in the export file name, not a displayed date
        return loc("settings.export.fileName \(formatter.string(from: Date()))") + "." + SettingsTransfer.fileExtension // lint:allow file name: localized base name, then the extension
    }

    // MARK: Export and import (MAC-G075)

    /// Export Settings…: the save panel, then the document with the chosen sections.
    public func exportSettings(sections: Set<SettingsTransfer.Section>) async {
        maintenanceMessage = nil
        guard !sections.isEmpty, let url = await environment.panels.chooseExportDestination(suggestedName: exportFileName) else { return }
        do {
            try await app.stores.transfer(appVersion: appVersion).export(sections: sections, to: url)
            setError(nil, for: Self.maintenanceRow)
            maintenanceMessage = loc("settings.export.done \(url.lastPathComponent)")
            environment.announce(maintenanceMessage ?? "")
        } catch {
            let failure = ExplorerError(error, url: url)
            setError(failure.message, for: Self.maintenanceRow)
            Log.ui.error("Exporting settings failed: \(String(describing: failure.kind), privacy: .public)")
        }
    }

    /// Import Settings…: the open panel and the file's preview; `nil` when cancelled or the file
    /// is not a MacExplorer settings file (the error shows inline).
    public func prepareImport() async -> SettingsImportPreview? {
        maintenanceMessage = nil
        guard let url = await environment.panels.chooseSettingsFile() else { return nil }
        let loaded: Result<(Data, SettingsTransfer.Preview), ExplorerError> = await Task.detached {
            do {
                let data = try Data(contentsOf: url) // lint:allow reads the settings file the user chose in the open panel
                return .success((data, try SettingsTransfer.preview(of: data)))
            } catch {
                return .failure(ExplorerError(error, url: url))
            }
        }.value
        switch loaded {
        case .success(let (data, preview)):
            setError(nil, for: Self.maintenanceRow)
            return SettingsImportPreview(url: url, data: data, preview: preview)
        case .failure:
            setError(loc("settings.import.invalid \(url.lastPathComponent)"), for: Self.maintenanceRow)
            return nil
        }
    }

    /// Imports the chosen sections with Merge or Replace.
    public func importSettings(_ file: SettingsImportPreview, sections: Set<SettingsTransfer.Section>, mode: SettingsTransfer.ImportMode) async {
        guard !sections.isEmpty else { return }
        do {
            let result = try await app.stores.transfer(appVersion: appVersion).importDocument(file.data, sections: sections, mode: mode)
            app.keyBindings.reload()
            refresh()
            setError(nil, for: Self.maintenanceRow)
            var lines = [loc("settings.import.done \(result.importedSections.count)")]
            if !result.unresolvedPins.isEmpty { lines.append(loc("settings.import.unresolvedPins \(result.unresolvedPins.count)")) }
            if !result.actionsAwaitingApproval.isEmpty { lines.append(loc("settings.import.actionsNeedReview \(result.actionsAwaitingApproval.count)")) }
            maintenanceMessage = lines.joined(separator: " ")
            environment.announce(maintenanceMessage ?? "")
        } catch {
            let failure = ExplorerError(error, url: file.url)
            setError(failure.message, for: Self.maintenanceRow)
        }
    }

    // MARK: Reset All Settings (MAC-G074)

    /// Resets the chosen data (backups are written first), restores Finder when asked, then
    /// relaunches.
    public func resetAllSettings(_ choices: SettingsResetChoices) async {
        guard choices.hasSelection else { return }
        if choices.restoresFinder {
            do throws(ExplorerError) {
                try await environment.system.restoreFinderAsDefault()
            } catch {
                setError(error.message, for: Self.maintenanceRow)
                return
            }
        }
        if !choices.selection.isEmpty { _ = app.stores.resetAll(choices.selection) }
        Log.ui.notice("Reset All Settings from the Settings window; relaunching")
        environment.system.relaunch()
    }
}
