import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation
import UniformTypeIdentifiers

/// The share commands (DEV-138 … DEV-143, CMD-209 … CMD-220, DEV-120, D-68): Share…, the Share ▸
/// services, AirDrop, Mail Recipient, Send To ▸ (Compressed (zipped) Folder, Desktop (Create
/// Alias), Documents, Bluetooth Device, the mounted volumes and the Send To folder's entries),
/// Customize Send To… and Give Access To ▸.
///
/// Send To folder targets always copy (D-68); the conflict dialog and undo come from the
/// engine's copy job. The Send To folder is `<stores directory>/SendTo`.
final class ShareCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .shareShare, .shareShareMenu, .shareAirDrop, .shareEmail, .shareSendToMenu, .shareSendToCompressedFolder, .shareSendToDesktop,
        .shareSendToDocuments, .shareSendToBluetooth, .shareSendToVolume, .shareSendToCustom, .shareCustomizeSendTo, .shareGiveAccessMenu,
        .shareRemoveAccess, .shareSpecificPeople, .shareAdvancedSharing,
    ]

    /// The sharing service of AirDrop.
    static let airDropService = NSSharingService.Name.sendViaAirDrop.rawValue
    /// The sharing service of Mail Recipient.
    static let mailService = NSSharingService.Name.composeEmail.rawValue
    /// The bundle identifier of Bluetooth File Exchange.
    static let bluetoothFileExchangeIdentifier = "com.apple.BluetoothFileExchange"

    /// The Send To folder (DEV-120).
    static func sendToFolder(in app: AppModel) -> URL {
        app.stores.environment.directory.url.appending(component: "SendTo", directoryHint: .isDirectory)
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        let canSend = !context.fileItems.isEmpty && context.fileItems.count == context.items.count && context.archiveFree && !context.isInTrash
        switch command {
        case .shareShare, .shareShareMenu:
            return .enabledIf(canSend && app.sharing != nil)
        case .shareAirDrop:
            return .enabledIf(canSend && app.sharing != nil)
        case .shareEmail:
            return .enabledIf(canSend && app.sharing != nil && environment.canComposeMail(context.fileItems.map(\.url)))
        case .shareSendToMenu:
            return .enabledIf(canSend)
        case .shareSendToCompressedFolder:
            return .enabledIf(canSend && !context.items.contains { $0.url.parentFolder.commandPath == "/" })
        case .shareSendToDesktop, .shareSendToDocuments, .shareSendToCustom:
            if command == .shareSendToCustom, context.payload == nil { return .enabledIf(canSend) }
            return .enabledIf(canSend)
        case .shareSendToBluetooth:
            return .enabledIf(canSend && app.dispatcher.environmentFacts().contains(.bluetoothFileExchangeInstalled))
        case .shareSendToVolume:
            guard canSend else { return .disabled }
            guard case .url(let root)? = context.payload else { return .enabled }
            guard let volume = app.volumes.volume(mountedAt: root) else { return .disabled }
            return .enabledIf(volume.isWritable)
        case .shareCustomizeSendTo:
            return .enabledIf(context.window != nil || !app.windows.isEmpty)
        case .shareGiveAccessMenu:
            return .enabledIf(sharedFolder(in: context) != nil)
        case .shareRemoveAccess:
            return .enabledIf(sharedFolder(in: context) != nil && environment.folderSharing != nil)
        case .shareSpecificPeople:
            return .enabledIf(sharedFolder(in: context) != nil && app.dialogs != nil)
        case .shareAdvancedSharing:
            return .enabledIf(sharedFolder(in: context) != nil && app.dialogs != nil)
        default:
            return .disabled
        }
    }

    /// The one local folder Give Access To acts on.
    private func sharedFolder(in context: CommandContext) -> URL? {
        guard let item = context.singleItem, item.isFolderLike, item.kind != .package, !VirtualItems.isVirtual(item), context.archiveFree,
              !context.isInTrash else { return nil }
        if let volume = context.app.volumes.volume(containing: item.url), volume.isNetworkVolume { return nil }
        return item.url
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let urls = context.fileItems.map(\.url)
        let anchor = SharingAnchor(windowID: context.window?.id, surface: context.surface, rect: context.anchorRect)
        switch command {
        case .shareShare:
            guard let sharing = app.sharing else { return .unavailable }
            sharing.share(urls, anchor: anchor)
        case .shareShareMenu:
            guard case .string(let service)? = context.payload else { return .performed }
            guard let sharing = app.sharing else { return .unavailable }
            sharing.share(urls, serviceName: service, anchor: anchor)
        case .shareAirDrop:
            guard let sharing = app.sharing else { return .unavailable }
            sharing.share(urls, serviceName: Self.airDropService, anchor: anchor)
        case .shareEmail:
            guard let sharing = app.sharing else { return .unavailable }
            return await sendByMail(urls, sharing: sharing, anchor: anchor, in: context)
        case .shareSendToMenu, .shareGiveAccessMenu:
            return .performed
        case .shareSendToCompressedFolder:
            // CMD-210: the archive is named after the clicked item and enters rename mode.
            let intent = FileOperationIntent.compress(items: urls, clickedItem: context.clickedItem?.url, destination: nil, baseName: nil,
                                                      options: .zip(settings: app.settings))
            return .submitted(await app.operations.submit(intent, origin: context.origin(renaming: true)))
        case .shareSendToDesktop:
            let desktop = app.homeDirectory.appending(component: "Desktop", directoryHint: .isDirectory)
            let intent = FileOperationIntent.createAliases(targets: urls, in: desktop, kind: .createAlias)
            return .submitted(await app.operations.submit(intent, origin: context.origin(selects: false)))
        case .shareSendToDocuments:
            return await copy(urls, to: app.homeDirectory.appending(component: "Documents", directoryHint: .isDirectory), in: context)
        case .shareSendToBluetooth:
            return await sendViaBluetooth(urls, in: context)
        case .shareSendToVolume:
            guard case .url(let root)? = context.payload else { return .performed }
            return await copy(urls, to: root, in: context)
        case .shareSendToCustom:
            guard case .url(let entry)? = context.payload else { return .performed }
            return await sendToEntry(entry, items: urls, in: context)
        case .shareCustomizeSendTo:
            return await customizeSendTo(in: context)
        case .shareRemoveAccess:
            return await removeAccess(in: context)
        case .shareSpecificPeople, .shareAdvancedSharing:
            // Give Access To ▸ Specific People… and Advanced Sharing… open the folder's Sharing
            // tab, whose [Share…] and [Advanced Sharing…] edit the people and the share (PANE-137).
            guard let folder = sharedFolder(in: context), let dialogs = app.dialogs else { return .unavailable }
            dialogs.showProperties(PropertiesRequest(items: [folder], tab: .sharing))
        default:
            return .unhandled
        }
        return .performed
    }

    /// Whether an item is a picture Mail Recipient can send smaller (DEV-141): a raster image
    /// ImageIO reads (not vector formats, icons or PDF).
    static func isResizablePicture(_ item: FileItem) -> Bool {
        guard !item.isFolderLike, item.archivePath == nil, let type = ImageCommands.contentType(of: item), type.conforms(to: .image) else { return false }
        return ![UTType.svg, .icns, .pdf].contains { type.conforms(to: $0) }
    }

    /// Mail Recipient (CMD-216, DEV-141): with pictures in the selection the Attach Files sheet
    /// offers smaller copies first; the copies are written to a temporary folder and attached in
    /// the selection's order.
    private func sendByMail(_ urls: [URL], sharing: any SharingPresenting, anchor: SharingAnchor, in context: CommandContext) async -> CommandResult {
        let pictures = context.fileItems.filter(Self.isResizablePicture).map(\.url)
        guard !pictures.isEmpty, let images = environment.images, let panels = environment.panels else {
            sharing.share(urls, serviceName: Self.mailService, anchor: anchor)
            return .performed
        }
        let others = urls.filter { !pictures.contains($0) }
        let totals = await images.mailAttachmentEstimates(pictures: pictures, otherFiles: others)
        let request = AttachFilesRequest(pictures: pictures, otherFiles: others, estimatedTotals: totals)
        guard let size = await panels.chooseMailPictureSize(request, anchor: context.dialogAnchor) else { return .cancelled }
        var attachments = urls
        if size != .original {
            do throws(ExplorerError) {
                let resized = try await images.resizeForMail(pictures, size: size)
                let replacements = Dictionary(zip(pictures, resized), uniquingKeysWith: { first, _ in first })
                attachments = urls.map { replacements[$0] ?? $0 }
            } catch {
                context.report(error)
                return .performed
            }
        }
        sharing.share(attachments, serviceName: Self.mailService, anchor: anchor)
        return .performed
    }

    /// Send To a folder: a copy (D-68) with the engine's conflict dialog and undo.
    private func copy(_ urls: [URL], to folder: URL, in context: CommandContext) async -> CommandResult {
        guard !urls.isEmpty else { return .unavailable }
        return .submitted(await context.app.operations.submit(.copy(sources: urls, destination: folder), origin: context.origin(selects: false)))
    }

    /// A Send To folder entry (DEV-120): an alias or link to a folder copies into the folder, an
    /// app opens the items, a plain folder receives a copy.
    private func sendToEntry(_ entry: URL, items: [URL], in context: CommandContext) async -> CommandResult {
        let app = context.app
        let target: URL
        do {
            target = try await app.services.links.resolveAliasForOpening(at: entry, allowsMounting: false)
        } catch {
            context.report(error)
            return .performed
        }
        if target.pathExtension.lowercased() == "app" {
            await app.openIntents.open(items, withApplication: target, window: context.window)
            return .performed
        }
        return await copy(items, to: target, in: context)
    }

    /// Bluetooth Device (CMD-218): the items open in Bluetooth File Exchange.
    private func sendViaBluetooth(_ urls: [URL], in context: CommandContext) async -> CommandResult {
        guard let application = await InstalledApplications.url(forBundleIdentifier: Self.bluetoothFileExchangeIdentifier) else {
            return .unavailable
        }
        await context.app.openIntents.open(urls, withApplication: application, window: context.window)
        return .performed
    }

    /// Customize Send To… (DEV-120): the Send To folder, created when missing, opens in a new tab.
    private func customizeSendTo(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let folder = Self.sendToFolder(in: app)
        let created: Result<Void, ExplorerError> = await Task.detached {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                return .success(())
            } catch {
                return .failure(ExplorerError(error, url: folder))
            }
        }.value
        if case .failure(let error) = created {
            context.report(error)
            return .performed
        }
        if let window = context.window ?? app.targetWindow {
            window.openTab(at: .folder(at: folder), activate: true)
        } else {
            await app.openWindow(at: .folder(at: folder))
        }
        return .performed
    }

    /// Remove Access (Give Access To ▸): stops sharing the folder on the network.
    private func removeAccess(in context: CommandContext) async -> CommandResult {
        guard let folder = sharedFolder(in: context), let sharing = environment.folderSharing else { return .unavailable }
        guard await sharing.isShared(folder) else {
            context.report(CommandTexts.folderNotShared(FileNameCodec.displayName(of: folder)))
            return .performed
        }
        do throws(ExplorerError) {
            try await sharing.stopSharing(folder)
        } catch {
            if error.kind == .cancelled { return .cancelled }
            context.report(error)
        }
        return .performed
    }
}
