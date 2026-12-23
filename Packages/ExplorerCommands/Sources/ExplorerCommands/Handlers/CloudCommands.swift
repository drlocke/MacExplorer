import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// The cloud commands (DEV-062 … DEV-075, D-13): the provider submenu titled with the
/// provider's name, Download Now, Always Keep on This Device, Free Up Space (of items and of a
/// whole cloud, DEV-212), Pause / Resume Syncing, Don't Sync This Item, Resolve Conflicts…, Open <Provider> and iCloud Settings….
///
/// The items are those of iCloud Drive and File Provider domains; the location's folder is
/// the target when nothing is selected. The actions run through ExplorerSystem's
/// `CloudStatusService`; failed items are reported per item.
final class CloudCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .cloudMenu, .cloudProviderMenu, .cloudDownloadNow, .cloudKeepOnDevice, .cloudFreeUpSpace, .cloudFreeUpSpaceInCloud, .cloudPauseSync, .cloudExcludeFromSync,
        .cloudResolveConflicts, .cloudOpenProviderApp, .cloudICloudSettings,
    ]

    /// The Apple Account settings of System Settings (iCloud Settings…, DEV-072).
    static let iCloudSettingsURL = URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings")!

    // MARK: Targets

    /// The cloud items a command acts on: the selected items inside a cloud domain, else the
    /// folder of the location.
    private func targets(in context: CommandContext) -> [FileItem] {
        guard let cloud = environment.cloud else { return [] }
        if !context.items.isEmpty {
            let items = context.fileItems.filter { $0.archivePath == nil && cloud.provider(for: $0.url) != nil }
            return items.count == context.items.count ? items : []
        }
        guard let folder = context.locationFolder, cloud.provider(for: folder) != nil else { return [] }
        return [FileItem(url: folder, displayName: context.app.displayName(ofFolder: folder), kind: .folder)]
    }

    /// The provider of the targets or of the location.
    private func provider(in context: CommandContext) -> CloudProvider? {
        guard let cloud = environment.cloud else { return nil }
        if let item = context.fileItems.first { return cloud.provider(for: item.url) }
        return context.locationFolder.flatMap(cloud.provider(for:))
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let items = targets(in: context)
        switch command {
        case .cloudMenu:
            return .enabledIf(!items.isEmpty)
        case .cloudProviderMenu:
            guard let provider = provider(in: context) else { return .hidden }
            return CommandState(title: .text(provider.displayName))
        case .cloudDownloadNow:
            return .enabledIf(items.contains { $0.cloudStatus == .cloudOnly || $0.isFolderLike || $0.cloudStatus == nil })
        case .cloudKeepOnDevice:
            guard !items.isEmpty else { return .disabled }
            return .toggle(items.allSatisfy { $0.cloudStatus == .pinned })
        case .cloudFreeUpSpace:
            return .enabledIf(items.contains { $0.cloudStatus != .cloudOnly })
        case .cloudFreeUpSpaceInCloud:
            guard let provider = provider(in: context) else { return .hidden }
            guard environment.panels != nil, context.app.services.cloudSpace != nil else { return .disabled }
            return CommandState(title: .selection(.name(provider.displayName)))
        case .cloudPauseSync:
            guard !items.isEmpty else { return .disabled }
            let paused = items.contains { $0.cloudStatus == .paused }
            return CommandState(checkState: paused ? .on : .off, title: paused ? .selection(.variant(.alternate)) : nil)
        case .cloudExcludeFromSync:
            guard !items.isEmpty else { return .disabled }
            return .toggle(items.allSatisfy { $0.cloudStatus == .excluded })
        case .cloudResolveConflicts:
            guard items.count == 1, let item = items.first, !item.isFolderLike else { return .disabled }
            return .enabledIf(context.app.dialogs != nil || environment.panels != nil)
        case .cloudOpenProviderApp:
            guard let provider = provider(in: context), provider.kind != .iCloudDrive, provider.appBundleIdentifier != nil else { return .hidden }
            return CommandState(title: .selection(.name(provider.providerName)))
        case .cloudICloudSettings:
            guard let provider = provider(in: context) else { return .disabled }
            return provider.kind == .iCloudDrive ? .enabled : .hidden
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let cloud = environment.cloud else { return command == .cloudICloudSettings ? await openICloudSettings(in: context) : .unavailable }
        let items = targets(in: context)
        let urls = items.map(\.url)
        switch command {
        case .cloudMenu, .cloudProviderMenu:
            return .performed
        case .cloudDownloadNow:
            let result = await cloud.downloadNow(urls)
            report(result, in: context)
            // DEV-066: the status bar says what is downloading ("Downloading 3 items…"); the
            // Status column shows each item's progress.
            if result.failures.isEmpty, !result.processed.isEmpty {
                let processed = Set(result.processed)
                let downloading = items.filter { processed.contains($0.url) && ($0.cloudStatus == .cloudOnly || $0.isFolderLike) }.count
                context.report(CloudStatusService.downloadingItemsText(count: downloading > 0 ? downloading : result.processed.count))
            }
        case .cloudKeepOnDevice:
            let keep = !items.allSatisfy { $0.cloudStatus == .pinned }
            let result = await cloud.setKeepOnDevice(keep, for: urls)
            report(result, in: context)
            // DEV-064: one undo step restores the previous state of the items that changed.
            let unchanged = Set(items.filter { ($0.cloudStatus == .pinned) == keep }.map(\.url))
            let changed = result.processed.filter { !unchanged.contains($0) }
            if !changed.isEmpty {
                app.undo.register(Self.keepOnDeviceStep(changed, keep: !keep, cloud: cloud, app: app), windowID: context.window?.id, tabID: context.tab?.id)
            }
        case .cloudFreeUpSpace:
            // The folder of a whole cloud is nothing to free without looking first (DEV-212).
            if let provider = items.count == 1 ? provider(in: context) : nil, provider.rootURL.standardizedFileURL.path == urls[0].standardizedFileURL.path {
                return await freeUpSpace(in: provider, context: context)
            }
            report(await cloud.freeUpSpace(urls), in: context)
        case .cloudFreeUpSpaceInCloud:
            guard let provider = provider(in: context) else { return .unavailable }
            return await freeUpSpace(in: provider, context: context)
        case .cloudPauseSync:
            return await togglePause(items, cloud: cloud, in: context)
        case .cloudExcludeFromSync:
            let exclude = !items.allSatisfy { $0.cloudStatus == .excluded }
            if exclude, let dialogs = app.dialogs, let first = items.first {
                let request = AlertRequest(message: CloudStatusService.excludeWarning(first.displayName), buttons: [
                    AlertButton(id: "exclude", title: CloudStatusService.excludeConfirmTitle, role: .default), .cancel,
                ], style: .warning)
                guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "exclude" else { return .cancelled }
            }
            report(await cloud.setExcludedFromSync(exclude, for: urls), in: context)
        case .cloudResolveConflicts:
            return await resolveConflicts(items.first, cloud: cloud, in: context)
        case .cloudOpenProviderApp:
            guard let provider = provider(in: context) else { return .unavailable }
            do throws(ExplorerError) {
                try await cloud.openProviderApp(provider)
            } catch {
                context.report(error)
            }
        case .cloudICloudSettings:
            return await openICloudSettings(in: context)
        default:
            return .unhandled
        }
        Self.refreshCloudViews(of: app, cloud: cloud)
        return .performed
    }

    /// Free Up Space in a whole cloud (DEV-212): the sheet counts, frees and says what happened.
    private func freeUpSpace(in cloud: CloudProvider, context: CommandContext) async -> CommandResult {
        guard let panels = environment.panels else { return .unavailable }
        switch await panels.freeUpSpace(in: cloud, anchor: context.dialogAnchor) {
        case .completed:
            if let service = environment.cloud { Self.refreshCloudViews(of: context.app, cloud: service) }
            return .performed
        case .cancelled: return .cancelled
        case .unsupported: return .unavailable
        }
    }

    /// The undo step of Always Keep on This Device (DEV-064): it sets the state of `urls` to
    /// `keep` and returns the step that sets it back, so Undo and Redo alternate.
    static func keepOnDeviceStep(_ urls: [URL], keep: Bool, cloud: any CloudServicing, app: AppModel) -> ModelUndoStep {
        ModelUndoStep(actionName: CommandCatalog.title(of: .cloudKeepOnDevice)) { [weak app] in
            guard let app else { return nil }
            let result = await cloud.setKeepOnDevice(keep, for: urls)
            refreshCloudViews(of: app, cloud: cloud)
            guard !result.processed.isEmpty else { return nil }
            return keepOnDeviceStep(result.processed, keep: !keep, cloud: cloud, app: app)
        }
    }

    /// Refreshes the cloud roots and the tabs that show cloud folders.
    static func refreshCloudViews(of app: AppModel, cloud: any CloudServicing) {
        app.refreshCloudRoots()
        for tab in app.allTabs where tab.folderURL.map({ cloud.provider(for: $0) != nil }) ?? false { tab.refresh() }
    }

    private func openICloudSettings(in context: CommandContext) async -> CommandResult {
        _ = await context.app.services.applications.openWithDefaultHandler(Self.iCloudSettingsURL)
        return .performed
    }

    /// Reports the items a cloud action could not process (the first reason names the item).
    private func report(_ result: CloudActionResult, in context: CommandContext) {
        guard let (_, error) = result.failures.first else { return }
        let message = result.failures.count == 1 ? error.message : CommandTexts.cloudActionFailed(result.failures.count) + " " + error.message
        context.report(message, error: true)
    }

    /// Pause Syncing / Resume Syncing (DEV-069): resuming with a conflict asks Keep My Changes or
    /// Use the Version in the Cloud.
    private func togglePause(_ items: [FileItem], cloud: any CloudServicing, in context: CommandContext) async -> CommandResult {
        let resume = items.contains { $0.cloudStatus == .paused }
        for item in items {
            do throws(ExplorerError) {
                if !resume {
                    try await cloud.pauseSync(item.url)
                    continue
                }
                guard try await cloud.resumeSync(item.url, choice: nil) == .conflict else { continue }
                guard let dialogs = context.app.dialogs else { continue }
                let request = AlertRequest(message: CommandTexts.cloudResumeConflict(item.displayName), buttons: [
                    AlertButton(id: "mine", title: CloudStatusService.keepMyChangesTitle, role: .default),
                    AlertButton(id: "cloud", title: CloudStatusService.useCloudVersionTitle), .cancel,
                ], style: .warning)
                switch await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID {
                case "mine": _ = try await cloud.resumeSync(item.url, choice: .keepLocalChanges)
                case "cloud": _ = try await cloud.resumeSync(item.url, choice: .useCloudVersion)
                default: return .cancelled
                }
            } catch {
                context.report(error)
            }
        }
        return .performed
    }

    /// Resolve Conflicts… (DEV-068): the app's sheet lists the current and the conflicting
    /// versions (Keep This Version, Keep Both, Keep All) and resolves the conflict itself.
    /// Without it an alert keeps every conflicting version as its own file, or the current one.
    private func resolveConflicts(_ item: FileItem?, cloud: any CloudServicing, in context: CommandContext) async -> CommandResult {
        guard let item else { return .unavailable }
        switch await environment.panels?.resolveCloudConflicts(of: item.url, anchor: context.dialogAnchor) ?? .unsupported {
        case .completed:
            Self.refreshCloudViews(of: context.app, cloud: cloud)
            return .performed
        case .cancelled:
            return .cancelled
        case .unsupported:
            break
        }
        guard let dialogs = context.app.dialogs else { return .unavailable }
        let versions: [CloudFileVersion]
        do throws(ExplorerError) {
            versions = try await cloud.conflictVersions(of: item.url)
        } catch {
            context.report(error)
            return .performed
        }
        guard versions.count > 1, let current = versions.first(where: \.isCurrent) ?? versions.first else {
            context.report(CommandTexts.cloudNoConflicts(item.displayName))
            return .performed
        }
        let request = AlertRequest(message: CommandTexts.cloudConflictQuestion(item.displayName, count: versions.count), buttons: [
            AlertButton(id: "all", title: CloudConflictResolver.keepAllTitle, role: .default),
            AlertButton(id: "current", title: CloudConflictResolver.keepThisVersionTitle), .cancel,
        ], style: .warning)
        do throws(ExplorerError) {
            switch await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID {
            case "all": _ = try await cloud.keepAllVersions(of: item.url, namingStyle: context.app.settings[AppSettings.Keys.filesCopyNaming])
            case "current": try await cloud.keepVersion(current.id, of: item.url)
            default: return .cancelled
            }
        } catch {
            context.report(error)
        }
        return .performed
    }
}
