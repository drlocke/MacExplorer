import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-024: FileVault status and APFS encryption with passwords on standard input only.
@Suite(.timeLimit(.minutes(3)))
struct VolumeEncryptionServiceTests {
    static let apfsList = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict><key>Containers</key><array>
    <dict><key>ContainerReference</key><string>disk3</string>
      <key>PhysicalStores</key><array><dict><key>DeviceIdentifier</key><string>disk0s2</string></dict></array>
      <key>Volumes</key><array>
        <dict><key>DeviceIdentifier</key><string>disk3s1</string><key>Name</key><string>Macintosh HD - Data</string>
          <key>APFSVolumeUUID</key><string>8bf72056-f7cf-458b-852e-b0adeddca77e</string><key>Roles</key><array><string>Data</string></array>
          <key>Locked</key><false/><key>Encryption</key><true/><key>FileVault</key><true/><key>CapacityInUse</key><integer>1000</integer>
          <key>CapacityQuota</key><integer>0</integer><key>CapacityReserve</key><integer>0</integer></dict>
      </array></dict>
    <dict><key>ContainerReference</key><string>disk13</string>
      <key>PhysicalStores</key><array><dict><key>DeviceIdentifier</key><string>disk12s1</string></dict></array>
      <key>Volumes</key><array>
        <dict><key>DeviceIdentifier</key><string>disk13s1</string><key>Name</key><string>APFSX</string>
          <key>APFSVolumeUUID</key><string>8D0B723C-09CB-4855-A2F5-B79CCD8C3CB6</string><key>Roles</key><array/>
          <key>Locked</key><true/><key>Encryption</key><true/><key>FileVault</key><true/>
          <key>CapacityQuota</key><integer>5000000000</integer><key>CapacityReserve</key><integer>1000000000</integer></dict>
      </array></dict>
    </array></dict></plist>
    """

    @Test func apfsListIsParsed() throws {
        let volumes = APFSVolumeInfo.parse(Data(Self.apfsList.utf8))
        #expect(volumes.count == 2)
        let data = try #require(volumes.first)
        #expect(data.bsdName == "disk3s1")
        #expect(data.uuid == "8BF72056-F7CF-458B-852E-B0ADEDDCA77E", "UUIDs are upper case")
        #expect(data.roles == ["Data"])
        #expect(data.isEncrypted && data.isFileVault && !data.isLocked)
        #expect(data.containerBSDName == "disk3")
        #expect(data.physicalStores == ["disk0s2"])
        #expect(data.capacityInUse == 1000)
        let locked = volumes[1]
        #expect(locked.isLocked)
        #expect(locked.quota == 5_000_000_000)
        #expect(locked.reserve == 1_000_000_000)
        #expect(APFSVolumeInfo.parse(Data("not a plist".utf8)).isEmpty)
    }

    @Test func lockedVolumesAreCachedBriefly() async {
        let runner = DeviceScriptedRunner()
        runner.on("diskutil", ["apfs", "list"], output: Self.apfsList)
        let service = VolumeEncryptionService(runner: runner, cacheLifetime: .seconds(60))
        #expect(await service.lockedVolumeUUIDs() == ["8D0B723C-09CB-4855-A2F5-B79CCD8C3CB6"])
        #expect(await service.lockedVolumeUUIDs() == ["8D0B723C-09CB-4855-A2F5-B79CCD8C3CB6"])
        #expect(runner.requests.count == 1)
        service.invalidateCache()
        _ = await service.lockedVolumeUUIDs()
        #expect(runner.requests.count == 2)
        let failing = DeviceScriptedRunner(fallback: { _ in ProcessResult(exitStatus: 1) })
        #expect(await VolumeEncryptionService(runner: failing).lockedVolumeUUIDs().isEmpty)
    }

    @Test func fileVaultStatus() async {
        #expect(FileVaultStatus(fdesetupOutput: "FileVault is On.\n") == .on)
        #expect(FileVaultStatus(fdesetupOutput: "FileVault is Off.") == .off)
        #expect(FileVaultStatus(fdesetupOutput: "FileVault is On.\nEncryption in progress: Percent completed = 42") == .encrypting(percent: 42))
        #expect(FileVaultStatus(fdesetupOutput: "Decryption in progress: Percent completed = 7.5") == .decrypting(percent: 7))
        #expect(FileVaultStatus(fdesetupOutput: "Encryption in progress") == .encrypting(percent: nil))
        #expect(FileVaultStatus(fdesetupOutput: "?") == .unknown)
        #expect(LocalizationOverride.withLanguage("en") { FileVaultStatus.on.localizedDescription } == "FileVault: On")
        #expect(LocalizationOverride.withLanguage("de") { FileVaultStatus.off.localizedDescription } == "FileVault: Aus")
        #expect(LocalizationOverride.withLanguage("en") { FileVaultStatus.encrypting(percent: 42).localizedDescription } == "FileVault: Encrypting (42\u{00A0}%)")
        #expect(LocalizationOverride.withLanguage("de") { FileVaultStatus.decrypting(percent: nil).localizedDescription } == "FileVault: Wird entschlüsselt")
        #expect(FileVaultStatus.settingsURL.absoluteString == "x-apple.systempreferences:com.apple.preference.security?FileVault")
        let runner = DeviceScriptedRunner()
        runner.on("fdesetup", ["status"], output: "FileVault is On.\n")
        #expect(await VolumeEncryptionService(runner: runner).fileVaultStatus() == .on)
        #expect(runner.requests.first?.executable.path == "/usr/bin/fdesetup")
        #expect(await VolumeEncryptionService(runner: DeviceScriptedRunner(fallback: { _ in ProcessResult(exitStatus: 1) })).fileVaultStatus() == .unknown)
    }

    @Test func encryptionCommandsUseStandardInput() async throws {
        let runner = DeviceScriptedRunner()
        let service = VolumeEncryptionService(runner: runner)
        try await service.encrypt(bsdName: "disk13s1", password: DiskPassword("pw1"), hint: "  first pet ")
        try await service.unlock(bsdName: "disk13s1", password: DiskPassword("pw1"))
        try await service.unlock(bsdName: "disk13s1", password: DiskPassword("pw1"), mounts: false)
        try await service.changePassword(bsdName: "disk13s1", old: DiskPassword("pw1"), new: DiskPassword("pw2"))
        try await service.decrypt(bsdName: "disk13s1", password: DiskPassword("pw2"))
        #expect(runner.requests.map(\.arguments) == [
            ["apfs", "encryptVolume", "disk13s1", "-user", "disk", "-stdinpassphrase"],
            ["apfs", "setPassphraseHint", "disk13s1", "-user", "disk", "-hint", "first pet"],
            ["apfs", "unlockVolume", "disk13s1", "-stdinpassphrase"],
            ["apfs", "unlockVolume", "disk13s1", "-stdinpassphrase", "-nomount"],
            ["apfs", "changePassphrase", "disk13s1", "-user", "disk", "-oldStdinpassphrase", "-newStdinpassphrase"],
            ["apfs", "decryptVolume", "disk13s1", "-user", "disk", "-stdinpassphrase"],
        ])
        #expect(runner.requests.map(\.standardInput) == [Data("pw1".utf8), nil, Data("pw1".utf8), Data("pw1".utf8), Data("pw1\npw2\n".utf8),
                                                         Data("pw2".utf8)])
        for request in runner.requests {
            #expect(!request.arguments.contains { $0.contains("pw1") || $0.contains("pw2") })
        }
        try await service.encrypt(bsdName: "disk14s1", password: DiskPassword("x"), hint: "   ")
        #expect(runner.requests.last?.arguments.contains("setPassphraseHint") == false, "an empty hint is not set")
    }

    @Test func wrongPasswordsAreAccessDenied() async {
        let runner = DeviceScriptedRunner()
        runner.on("diskutil", ["apfs", "unlockVolume"], output: "", error: "Error unlocking APFS Volume: Passphrase incorrect (-69749)", status: 1)
        let service = VolumeEncryptionService(runner: runner)
        do {
            try await service.unlock(bsdName: "disk13s1", password: DiskPassword("bad"))
            Issue.record("a wrong password fails")
        } catch let error as ExplorerError {
            #expect(error.kind == .accessDenied)
            #expect(error.itemName == "disk13s1")
        } catch {
            Issue.record("\(error)")
        }
        runner.on("diskutil", ["apfs", "decryptVolume"], output: "", error: "Error: the disk is busy", status: 1)
        do {
            try await service.decrypt(bsdName: "disk13s1", password: DiskPassword("x"))
        } catch let error as ExplorerError {
            #expect(error.kind == .processFailed(exitStatus: 1), "other failures keep their reason")
        } catch {
            Issue.record("\(error)")
        }
    }

    @Test func texts() {
        #expect(LocalizationOverride.withLanguage("en") { VolumeEncryptionService.unlockPrompt(volumeName: "Backup") }
            == "Enter the password to unlock “Backup”.")
        #expect(LocalizationOverride.withLanguage("de") { VolumeEncryptionService.unlockPrompt(volumeName: "Backup") }
            == "Gib das Passwort ein, um „Backup“ zu entsperren.")
        #expect(LocalizationOverride.withLanguage("en") { VolumeEncryptionService.requiresEraseMessage(volumeName: "Old") }
            == "“Old” must be erased as APFS (Encrypted) first.")
        #expect(LocalizationOverride.withLanguage("de") { VolumeEncryptionService.requiresEraseMessage(volumeName: "Old") }
            == "„Old“ muss zuerst als APFS (verschlüsselt) gelöscht werden.")
        #expect(LocalizationOverride.withLanguage("en") { VolumeEncryptionService.encryptTitle(volumeName: "T7") } == "Encrypt “T7”…")
        #expect(LocalizationOverride.withLanguage("de") { VolumeEncryptionService.encryptTitle(volumeName: "T7") } == "„T7“ verschlüsseln\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { VolumeEncryptionService.decryptTitle(volumeName: "T7") } == "Decrypt “T7”…")
        #expect(LocalizationOverride.withLanguage("de") { VolumeEncryptionService.unlockTitle(volumeName: "T7") } == "„T7“ entsperren\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { VolumeEncryptionService.changePasswordTitle } == "Change Password…")
        #expect(LocalizationOverride.withLanguage("de") { VolumeEncryptionService.rememberPasswordLabel } == "Dieses Passwort im Schlüsselbund sichern")
    }
}

/// A real encrypted APFS disk image: encrypt, lock, unlock and change the password with the
/// passphrases on standard input (DEV-024, 6.8.20 rule 6).
@Suite(.timeLimit(.minutes(3)), .serialized, .enabled(if: DeviceDiskImageSupport.isAvailable))
struct VolumeEncryptionIntegrationTests {
    @Test func encryptLockUnlockAndChangeThePassword() async throws {
        let directory = try TemporaryDirectory()
        let image = directory.url("apfs.dmg")
        let runner = DeviceRecordingRunner()
        let create = try await DeviceDiskImageSupport.fixture(["create", "-size", "30m", "-fs", "APFS", "-volname", "ENCTEST", image.path],
                                                              output: image, runner: runner)
        try #require(create.succeeded, "\(create.standardErrorText)")
        let images = DiskImageService(runner: runner)
        let attach = try await images.attach(image, options: DiskImageAttachOptions(verify: false, mountPoint: directory.url("mnt")))
        guard case .attached(let attached, _) = attach, let whole = attached.wholeDiskBSDName else {
            Issue.record("attach failed: \(attach)")
            return
        }
        let service = VolumeEncryptionService(runner: runner)
        let volumes = try await service.apfsVolumes()
        guard let volume = volumes.first(where: { $0.name == "ENCTEST" }) else {
            try await images.detach(wholeDiskBSDName: whole, force: true)
            Issue.record("the APFS volume of the image is listed")
            return
        }
        do {
            try await service.encrypt(bsdName: volume.bsdName, password: DiskPassword("first secret"), hint: "hint")
            try await service.changePassword(bsdName: volume.bsdName, old: DiskPassword("first secret"), new: DiskPassword("second secret"))
            let lock = try await runner.run(ProcessRequest(executable: URL(fileURLWithPath: "/usr/sbin/diskutil"),
                                                           arguments: ["apfs", "lockVolume", volume.bsdName]))
            #expect(lock.succeeded, "\(lock.standardErrorText)")
            service.invalidateCache()
            #expect(await service.lockedVolumeUUIDs().contains(volume.uuid))
            do {
                try await service.unlock(bsdName: volume.bsdName, password: DiskPassword("first secret"), mounts: false)
                Issue.record("the old password no longer unlocks")
            } catch let error as ExplorerError {
                #expect(error.kind == .accessDenied)
            }
            // Unlocked without mounting, so no volume appears in Finder during the test.
            try await service.unlock(bsdName: volume.bsdName, password: DiskPassword("second secret"), mounts: false)
            #expect(!(await service.lockedVolumeUUIDs().contains(volume.uuid)))
        } catch {
            Issue.record("\(error)")
        }
        for request in runner.requests {
            #expect(!request.arguments.contains { $0.contains("secret") }, "no password in \(request.arguments)")
        }
        try await images.detach(wholeDiskBSDName: whole, force: true)
    }
}
