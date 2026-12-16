import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation

// DEV-024: Encrypt “NAME”…, Decrypt “NAME”…, Unlock “NAME”… and Change Password… of APFS
// volumes. The password sheet of the app asks for the passwords (new password with verification
// and hint, current password, "Remember this password in my keychain"); `diskutil` gets them on
// standard input only. Encrypting runs as a job of the File Operations window; a wrong password
// asks again with "The password is incorrect.". An HFS+ volume must be erased as APFS
// (Encrypted) first, which the explanation offers through Format… (the app's Format sheet).
// Without the app's sheets the commands continue in Disk Utility.

extension DriveCommands {
    /// The volume or locked disk an encryption command acts on.
    struct EncryptionTarget: Equatable {
        /// The BSD name `diskutil` gets.
        var bsdName: String
        /// The display name.
        var name: String
        /// The mounted volume (`nil` for a locked disk).
        var volume: VolumeRecord?
    }

    /// Whether the encryption commands can run (through the sheet or Disk Utility).
    var canChangeEncryption: Bool {
        (environment.drives != nil && environment.panels != nil) || environment.systemLinks != nil
    }

    /// The target of an encryption command: the one mounted volume, else the locked disk.
    static func encryptionTarget(in context: CommandContext) -> EncryptionTarget? {
        if let volume = singleVolume(in: context), let bsdName = volume.bsdName {
            return EncryptionTarget(bsdName: bsdName, name: VolumeNaming.displayName(for: volume), volume: volume)
        }
        if let disk = unmountedDisk(in: context) {
            return EncryptionTarget(bsdName: disk.bsdName, name: VolumeNaming.displayName(for: disk), volume: nil)
        }
        return nil
    }

    /// The password sheet of a command.
    static func passwordRequest(for command: CommandID, target: EncryptionTarget, problem: String?) -> VolumePasswordRequest {
        let name = target.name
        switch command {
        case .driveEncrypt:
            return VolumePasswordRequest(purpose: .encrypt, volumeName: name, title: withoutEllipsis(VolumeEncryptionService.encryptTitle(volumeName: name)),
                                         message: CommandTexts.encryptPasswordPrompt(name), confirmTitle: CommandTexts.encryptButton, problem: problem)
        case .driveDecrypt:
            return VolumePasswordRequest(purpose: .decrypt, volumeName: name, title: withoutEllipsis(VolumeEncryptionService.decryptTitle(volumeName: name)),
                                         message: CommandTexts.decryptPasswordPrompt(name), confirmTitle: CommandTexts.decryptButton, problem: problem)
        case .driveUnlock:
            return VolumePasswordRequest(purpose: .unlock, volumeName: name, title: withoutEllipsis(VolumeEncryptionService.unlockTitle(volumeName: name)),
                                         message: VolumeEncryptionService.unlockPrompt(volumeName: name), confirmTitle: CommandTexts.unlockButton,
                                         problem: problem)
        default:
            return VolumePasswordRequest(purpose: .changePassword, volumeName: name, title: withoutEllipsis(VolumeEncryptionService.changePasswordTitle),
                                         message: CommandTexts.changePasswordPrompt(name), confirmTitle: CommandTexts.changePasswordButton,
                                         problem: problem)
        }
    }

    /// A menu title as a sheet title ("Encrypt “KINGSTON”").
    static func withoutEllipsis(_ title: String) -> String {
        var text = title
        for suffix in ["\u{00A0}…", " …", "…"] where text.hasSuffix(suffix) {
            text.removeLast(suffix.count)
            break
        }
        return text
    }

    /// Runs Encrypt, Decrypt, Unlock or Change Password.
    func changeEncryption(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        if command == .driveEncrypt, let volume = Self.singleVolume(in: context), volume.capabilities.encryption == .requiresErase {
            return await explainEraseFirst(VolumeNaming.displayName(for: volume), in: context)
        }
        guard let target = Self.encryptionTarget(in: context) else { return await continueInDiskUtility(command, in: context) }
        guard let drives = environment.drives, let panels = environment.panels else { return await continueInDiskUtility(command, in: context) }
        if command == .driveUnlock, let remembered = await drives.rememberedVolumePassword(bsdName: target.bsdName) {
            // The password from the keychain unlocks without asking; a changed one asks again.
            do throws(ExplorerError) {
                try await drives.unlockVolume(bsdName: target.bsdName, password: remembered)
                context.report(CommandTexts.volumeUnlocked(target.name))
                return .performed
            } catch {
                guard error.kind == .accessDenied else {
                    context.report(error)
                    return .performed
                }
            }
        }
        var problem: String?
        while true {
            switch await panels.askVolumePassword(Self.passwordRequest(for: command, target: target, problem: problem), anchor: context.dialogAnchor) {
            case .unsupported:
                return await continueInDiskUtility(command, in: context)
            case .cancelled:
                return .cancelled
            case .entered(let answer):
                if command == .driveEncrypt { return await encrypt(target, answer: answer, drives: drives, in: context) }
                do throws(ExplorerError) {
                    try await apply(command, answer: answer, target: target, drives: drives, in: context)
                    return .performed
                } catch {
                    if error.kind == .accessDenied {
                        problem = CommandTexts.wrongVolumePassword
                        continue
                    }
                    if error.kind != .cancelled { context.report(error) }
                    return .performed
                }
            }
        }
    }

    /// Decrypt, Unlock and Change Password with the entered passwords.
    private func apply(_ command: CommandID, answer: VolumePasswordAnswer, target: EncryptionTarget, drives: any DriveServicing,
                       in context: CommandContext) async throws(ExplorerError) {
        guard let current = answer.currentPassword else { throw ExplorerError(.accessDenied, itemName: target.name) }
        switch command {
        case .driveDecrypt:
            try await drives.decryptVolume(bsdName: target.bsdName, password: current)
            context.report(CommandTexts.decryptionStarted(target.name))
        case .driveUnlock:
            try await drives.unlockVolume(bsdName: target.bsdName, password: current)
            context.report(CommandTexts.volumeUnlocked(target.name))
            if answer.remembersInKeychain {
                do throws(ExplorerError) {
                    try await drives.rememberVolumePassword(current, bsdName: target.bsdName, volumeName: target.name)
                } catch {
                    context.report(error)
                }
            }
        default:
            guard let new = answer.newPassword else { throw ExplorerError(.invalidName, itemName: target.name) }
            try await drives.changeVolumePassword(bsdName: target.bsdName, old: current, new: new, hint: answer.hint)
            context.report(CommandTexts.volumePasswordChanged(target.name))
        }
    }

    /// Encrypt: the conversion starts as a job of the File Operations window.
    private func encrypt(_ target: EncryptionTarget, answer: VolumePasswordAnswer, drives: any DriveServicing,
                         in context: CommandContext) async -> CommandResult {
        guard let password = answer.newPassword else { return .unavailable }
        let bsdName = target.bsdName
        let hint = answer.hint
        let volumes = target.volume.map { [$0.mountPoint] } ?? []
        let job = ServiceJob(kind: .writeProperties, sourceName: target.name, destinationName: nil, totalItems: 1, volumes: volumes) { progress in
            progress.fraction(nil)
            try await drives.encryptVolume(bsdName: bsdName, password: password, hint: hint)
            progress.items(1, of: 1)
            return ServiceJob.Result(affectedItems: volumes)
        }
        let id = await context.app.operations.submit(.job(job), origin: context.origin(selects: false), checksDestination: false)
        if id != nil { context.report(CommandTexts.encryptionStarted(target.name)) }
        return .submitted(id)
    }

    /// An HFS+ volume: "“NAME” must be erased as APFS (Encrypted) first." with [Format…], which
    /// performs Format… (`drive.format`): the app's Format sheet offers APFS (Encrypted); only
    /// without the sheet does the drive continue in Disk Utility.
    private func explainEraseFirst(_ name: String, in context: CommandContext) async -> CommandResult {
        guard let dialogs = context.app.dialogs else { return await format(in: context) }
        let request = AlertRequest(message: VolumeEncryptionService.requiresEraseMessage(volumeName: name),
                                   informativeText: CommandTexts.eraseFirstDetail(name), buttons: [
                                       AlertButton(id: "format", title: CommandCatalog.title(of: .driveFormat), role: .default), .cancel,
                                   ])
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "format" else { return .cancelled }
        return await format(in: context)
    }
}
