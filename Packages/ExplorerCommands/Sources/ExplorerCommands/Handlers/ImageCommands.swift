import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// The image commands (DEV-131 … DEV-146, MAC-G009, CMD-257, PANE-064): Rotate Left / Right,
/// Set as Desktop Picture, Convert Image…, Create PDF, Remove Background, Blur Background, Visual
/// Look Up, Add Phone Photos… and Import from iPhone or iPad ▸ (the system's Continuity Camera
/// items, placed by the menus). Erase Objects is not provided (D-56).
///
/// Rotation, conversions and the background actions run as jobs of the file operation engine
/// (progress, cancellation); new images are selected afterwards.
final class ImageCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .imageMenu, .imageRotateLeft, .imageRotateRight, .imageSetDesktopPicture, .imageConvert, .imageCreatePDF, .imageRemoveBackground,
        .imageBlurBackground, .imageVisualLookUp, .imageAddPhonePhotos, .imageImportFromDevice,
    ]

    /// The types of the Vision background actions (JPEG, PNG, HEIC, TIFF, WebP).
    static let backgroundTypes: [UTType] = [.jpeg, .png, .heic, .heif, .tiff, .webP]

    // MARK: Targets

    /// The type of an item (its content type, else its extension); no file-system access.
    static func contentType(of item: FileItem) -> UTType? {
        item.contentType ?? UTType(filenameExtension: item.url.pathExtension)
    }

    /// The selected images, `nil` unless every targeted item is an image file.
    static func images(in context: CommandContext) -> [FileItem]? {
        let files = context.fileItems.filter { !$0.isFolderLike && $0.archivePath == nil }
        guard !files.isEmpty, files.count == context.items.count,
              files.allSatisfy({ contentType(of: $0)?.conforms(to: .image) == true }) else { return nil }
        return files
    }

    /// Whether the AI action is enabled in Settings ▸ Integrations (DEV-130).
    static func isAIActionEnabled(_ action: AppSettings.AIActionID, in context: CommandContext) -> Bool {
        let settings = context.app.settings
        return settings[AppSettings.Keys.integrationsAiEnabled] && !settings[AppSettings.Keys.integrationsAiDisabledActions].contains(action)
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let images = Self.images(in: context)
        let canWrite = !context.isInTrash && context.archiveFree
        switch command {
        case .imageMenu:
            return .enabledIf(images != nil)
        case .imageRotateLeft, .imageRotateRight:
            guard let images, canWrite, environment.images != nil else { return .disabled }
            return .enabledIf(images.allSatisfy { Self.contentType(of: $0).flatMap(ImageRotator.method(for:)) != nil })
        case .imageSetDesktopPicture:
            return .enabledIf(images != nil && environment.images != nil)
        case .imageConvert, .imageCreatePDF:
            return .enabledIf(images != nil && canWrite && environment.images != nil)
        case .imageRemoveBackground:
            guard let images, Self.isAIActionEnabled(.removeBackground, in: context) else { return .hidden }
            let supported = images.allSatisfy { item in Self.backgroundTypes.contains { Self.contentType(of: item)?.conforms(to: $0) == true } }
            return .enabledIf(supported && canWrite && environment.images != nil)
        case .imageBlurBackground:
            guard let images, images.count == 1, Self.isAIActionEnabled(.blurBackground, in: context) else { return .hidden }
            let supported = Self.backgroundTypes.contains { Self.contentType(of: images[0])?.conforms(to: $0) == true }
            return .enabledIf(supported && canWrite && environment.images != nil)
        case .imageVisualLookUp:
            guard let images, images.count == 1, Self.isAIActionEnabled(.visualLookUp, in: context), environment.panels != nil else { return .hidden }
            return .enabled
        case .imageAddPhonePhotos:
            return .enabledIf(environment.panels != nil && context.location == .gallery)
        case .imageImportFromDevice:
            return .enabledIf(context.app.dispatcher.environmentFacts().contains(.continuityCameraAvailable) && context.newItemFolder != nil)
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .imageMenu, .imageImportFromDevice:
            // The Continuity Camera items are the system's; they insert into the current folder.
            return .performed
        case .imageRotateLeft, .imageRotateRight:
            return await rotate(command == .imageRotateLeft ? .left : .right, in: context)
        case .imageSetDesktopPicture:
            return await setDesktopPicture(in: context)
        case .imageConvert:
            return await convert(in: context)
        case .imageCreatePDF:
            return await createPDF(in: context)
        case .imageRemoveBackground:
            return await removeBackground(in: context)
        case .imageBlurBackground:
            return await blurBackground(in: context)
        case .imageVisualLookUp:
            guard let image = Self.images(in: context)?.first, let panels = environment.panels else { return .unavailable }
            panels.showVisualLookUp(for: image.url)
        case .imageAddPhonePhotos:
            guard let panels = environment.panels else { return .unavailable }
            panels.addPhonePhotos(anchor: context.dialogAnchor)
        default:
            return .unhandled
        }
        _ = app
        return .performed
    }

    /// The failures of per-file results as engine failures (listed in the job's summary).
    nonisolated static func failures<Value>(_ results: [URL: Result<Value, ExplorerError>]) -> [OperationFailure] {
        results.compactMap { url, result in
            guard case .failure(let error) = result, error.kind != .cancelled else { return nil }
            return OperationFailure(error: error, item: url, isRetryable: false)
        }
    }

    /// Rotate Left / Right (DEV-145): lossless, one job for the batch. When it completes, the
    /// rotated images get one Edit ▸ Undo step that turns them back (and Redo again).
    private func rotate(_ direction: ImageRotationDirection, in context: CommandContext) async -> CommandResult {
        guard let images = Self.images(in: context)?.map(\.url), let service = environment.images else { return .unavailable }
        let app = context.app
        let origin = context.origin(selects: false)
        guard let id = await Self.submitRotation(images, direction: direction, service: service, app: app, origin: origin) else { return .cancelled }
        let actionName = CommandCatalog.title(of: direction == .left ? .imageRotateLeft : .imageRotateRight)
        Task { [weak app] in
            guard let app, let rotated = await Self.rotatedItems(of: id, app: app) else { return }
            app.undo.register(Self.rotationStep(rotated, applying: direction.inverse, actionName: actionName, service: service, app: app, origin: origin),
                              windowID: origin.windowID, tabID: origin.tabID)
        }
        return .performed
    }

    /// Submits the rotation job of `images`.
    static func submitRotation(_ images: [URL], direction: ImageRotationDirection, service: any ImageServicing, app: AppModel,
                               origin: OperationOrigin) async -> UUID? {
        let job = ServiceJob(kind: .writeProperties, sourceName: images.count == 1 ? FileNameCodec.displayName(of: images[0]) : nil,
                             destinationName: nil, totalItems: images.count, volumes: images) { progress in
            let results = await service.rotate(images, direction: direction) { done, total in progress.items(done, of: total) }
            return ServiceJob.Result(affectedItems: images.filter { if case .success = results[$0] { true } else { false } },
                                     failures: Self.failures(results))
        }
        return await app.operations.submit(.job(job), origin: origin, checksDestination: false)
    }

    /// The images a finished rotation job turned, `nil` when it was cancelled or turned none.
    static func rotatedItems(of id: UUID, app: AppModel) async -> [URL]? {
        guard let state = await app.operations.completion(of: id), let outcome = state.outcome, !outcome.wasCancelled,
              !outcome.affectedItems.isEmpty else { return nil }
        return outcome.affectedItems
    }

    /// The undo step of a rotation (DEV-145): it turns `images` in `direction` and returns the
    /// step that turns them back, so Undo and Redo alternate.
    static func rotationStep(_ images: [URL], applying direction: ImageRotationDirection, actionName: String, service: any ImageServicing,
                             app: AppModel, origin: OperationOrigin) -> ModelUndoStep {
        ModelUndoStep(actionName: actionName) { [weak app] in
            guard let app, let id = await submitRotation(images, direction: direction, service: service, app: app, origin: origin),
                  let rotated = await rotatedItems(of: id, app: app) else { return nil }
            return rotationStep(rotated, applying: direction.inverse, actionName: actionName, service: service, app: app, origin: origin)
        }
    }

    /// Set as Desktop Picture (DEV-144): one image on every display; several images ask whether
    /// to rotate through them every 30 minutes and, with more than one display, whether to set
    /// them on all displays or on this display only.
    private func setDesktopPicture(in context: CommandContext) async -> CommandResult {
        guard let images = Self.images(in: context)?.map(\.url), let service = environment.images else { return .unavailable }
        var mode = DesktopPictureMode.firstImage
        var target = DesktopPictureTarget.allDisplays
        if images.count > 1, let dialogs = context.app.dialogs {
            let request = AlertRequest(message: CommandTexts.desktopPictureQuestion(images.count), buttons: [
                AlertButton(id: "rotate", title: CommandTexts.desktopPictureRotateButton, role: .default),
                AlertButton(id: "first", title: CommandTexts.desktopPictureFirstButton), .cancel,
            ])
            switch await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID {
            case "rotate": mode = .rotateEvery30Minutes
            case "first": mode = .firstImage
            default: return .cancelled
            }
            if environment.displayCount() > 1 {
                let displays = AlertRequest(message: CommandTexts.desktopPictureDisplaysQuestion, buttons: [
                    AlertButton(id: "all", title: CommandTexts.desktopPictureAllDisplaysButton, role: .default),
                    AlertButton(id: "this", title: CommandTexts.desktopPictureThisDisplayButton), .cancel,
                ])
                switch await dialogs.showAlert(displays, anchor: context.dialogAnchor).buttonID {
                case "all": target = .allDisplays
                case "this": target = .currentDisplay
                default: return .cancelled
                }
            }
        }
        do throws(ExplorerError) {
            try await service.setDesktopPicture(images, target: target, mode: mode)
        } catch {
            context.report(error)
        }
        return .performed
    }

    /// Convert Image… (CMD-257): the format as an alert choice; converted copies are selected.
    private func convert(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let images = Self.images(in: context)?.map(\.url), let service = environment.images, let dialogs = app.dialogs else { return .unavailable }
        var buttons = ImageConversionFormat.allCases.map { AlertButton(id: $0.rawValue, title: $0.title) }
        buttons[0].role = .default
        buttons.append(.cancel)
        let answer = await dialogs.showAlert(AlertRequest(message: CommandTexts.convertImageQuestion(images.count), buttons: buttons), anchor: context.dialogAnchor)
        guard let format = ImageConversionFormat(rawValue: answer.buttonID) else { return .cancelled }
        let naming = app.settings[AppSettings.Keys.filesCopyNaming]
        let job = ServiceJob(kind: .newDocument, sourceName: images.count == 1 ? FileNameCodec.displayName(of: images[0]) : nil, destinationName: nil,
                             totalItems: images.count, volumes: images) { progress in
            let results = await service.convert(images, to: format, naming: naming) { done, total in progress.items(done, of: total) }
            let created = images.compactMap { if case .success(let url)? = results[$0] { url } else { nil } }
            return ServiceJob.Result(createdItems: created, failures: Self.failures(results))
        }
        return .submitted(await app.operations.submit(.job(job), origin: context.origin(), checksDestination: false))
    }

    /// Create PDF (CMD-257): one PDF of the selected images, named after the first one.
    private func createPDF(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let images = Self.images(in: context)?.map(\.url), let service = environment.images else { return .unavailable }
        let naming = app.settings[AppSettings.Keys.filesCopyNaming]
        let job = ServiceJob(kind: .newDocument, sourceName: FileNameCodec.displayName(of: images[0]), destinationName: nil, totalItems: 1,
                             volumes: images) { progress in
            progress.fraction(nil)
            let pdf = try await service.createPDF(from: images, naming: naming)
            return ServiceJob.Result(createdItems: [pdf])
        }
        return .submitted(await app.operations.submit(.job(job), origin: context.origin(renaming: true), checksDestination: false))
    }

    /// Remove Background (DEV-134): "Name - no background.png" for each image, one job; a single
    /// result enters rename mode. Edit ▸ Undo moves the new images to the Trash.
    private func removeBackground(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let images = Self.images(in: context)?.map(\.url), let service = environment.images else { return .unavailable }
        let naming = app.settings[AppSettings.Keys.filesCopyNaming]
        let job = ServiceJob(kind: .newDocument, sourceName: images.count == 1 ? FileNameCodec.displayName(of: images[0]) : nil, destinationName: nil,
                             totalItems: images.count, volumes: images) { progress in
            let results = await service.removeBackground(from: images, naming: naming) { done, total in progress.items(done, of: total) }
            let created = images.compactMap { if case .success(let output)? = results[$0] { output.output } else { nil } }
            return ServiceJob.Result(createdItems: created, failures: Self.failures(results), undo: await ServiceJob.creationUndo(of: created, kind: .newDocument))
        }
        return .submitted(await app.operations.submit(.job(job), origin: context.origin(renaming: images.count == 1), checksDestination: false))
    }

    /// Blur Background (DEV-132): the app's sheet with the preview and the intensity saves the
    /// copy, or replaces the original and registers Edit ▸ Undo. Without the sheet: Save as Copy
    /// (default) or Replace Original (confirmed; the original goes to the Trash and Edit ▸ Undo
    /// brings it back) with the default intensity.
    private func blurBackground(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let image = Self.images(in: context)?.first?.url, let service = environment.images else { return .unavailable }
        switch await environment.panels?.blurBackground(image, anchor: context.dialogAnchor) ?? .unsupported {
        case .completed: return .performed
        case .cancelled: return .cancelled
        case .unsupported: break
        }
        guard let dialogs = app.dialogs else { return .unavailable }
        let name = FileNameCodec.displayName(of: image)
        let choice = await dialogs.showAlert(AlertRequest(message: CommandTexts.blurBackgroundQuestion(name), buttons: [
            AlertButton(id: "copy", title: CommandTexts.saveAsCopyButton, role: .default), AlertButton(id: "replace", title: CommandTexts.replaceOriginalButton),
            .cancel,
        ]), anchor: context.dialogAnchor).buttonID
        let replaces: Bool
        switch choice {
        case "copy": replaces = false
        case "replace":
            let confirm = AlertRequest(message: CommandTexts.replaceOriginalQuestion(name), informativeText: CommandTexts.replaceOriginalDetail, buttons: [
                AlertButton(id: "replace", title: CommandTexts.replaceOriginalButton, role: .default), .cancel,
            ], style: .warning)
            guard await dialogs.showAlert(confirm, anchor: context.dialogAnchor).buttonID == "replace" else { return .cancelled }
            replaces = true
        default:
            return .cancelled
        }
        let naming = app.settings[AppSettings.Keys.filesCopyNaming]
        let replacementBox = ImageReplacementBox()
        let job = ServiceJob(kind: .newDocument, sourceName: name, destinationName: nil, totalItems: 1, volumes: [image]) { progress in
            progress.fraction(nil)
            if replaces {
                let replacement = try await service.replaceWithBlurred(image)
                replacementBox.store(replacement)
                return ServiceJob.Result(affectedItems: [replacement.url])
            }
            return ServiceJob.Result(createdItems: [try await service.saveBlurredCopy(of: image, naming: naming)])
        }
        let id = await app.operations.submit(.job(job), origin: context.origin(), checksDestination: false)
        if replaces, let id {
            let windowID = context.window?.id
            Task { [weak app] in
                guard let app, let state = await app.operations.completion(of: id), state.failure == nil, state.outcome?.wasCancelled == false,
                      let replacement = replacementBox.value else { return }
                app.undo.register(Self.undoReplace(replacement), windowID: windowID)
            }
        }
        return .submitted(id)
    }

    /// The undo of Replace Original (DEV-132): the original comes back from the Trash and the
    /// blurred picture goes there; its inverse replaces the original again (Redo).
    static func undoReplace(_ replacement: ImageReplacement) -> ModelUndoStep {
        ModelUndoStep(actionName: CommandCatalog.title(of: .imageBlurBackground)) {
            await ImageReplacementBox.swap(replacement).map(undoReplace)
        }
    }
}

/// The replacement of Replace Original, handed from the job to the undo registration on the
/// main actor.
nonisolated final class ImageReplacementBox: @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var stored: ImageReplacement?

    /// The replacement once the job made it.
    var value: ImageReplacement? { lock.withLock { stored } }

    func store(_ replacement: ImageReplacement) {
        lock.withLock { stored = replacement }
    }

    /// The queue of the file moves (never the cooperative pool).
    private static let queue = DispatchQueue(label: "de.macexplorer.commands.imageReplacement")

    /// Swaps the picture at `replacement.url` with the one in the Trash; returns the swapped
    /// replacement (whose undo swaps back), `nil` when a move failed (logged).
    static func swap(_ replacement: ImageReplacement) async -> ImageReplacement? {
        await withCheckedContinuation { continuation in
            queue.async {
                let manager = FileManager.default
                let parked = replacement.originalInTrash.deletingLastPathComponent()
                    .appending(component: UUID().uuidString + "-" + replacement.url.lastPathComponent) // posix-name: generated Trash name
                do {
                    try manager.moveItem(at: replacement.url, to: parked)
                    try manager.moveItem(at: replacement.originalInTrash, to: replacement.url)
                    continuation.resume(returning: ImageReplacement(url: replacement.url, originalInTrash: parked))
                } catch {
                    Log.system.error("Undoing Blur Background failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
